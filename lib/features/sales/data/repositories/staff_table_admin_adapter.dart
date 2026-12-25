import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/account_storage.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../../core/utils/uuid_v4.dart';
import '../../../auth/domain/staff_access.dart';
import '../../../inventory/domain/entities/product_entity.dart';
import '../../../quick_sale/data/staff_quick_sale_stock_reservation.dart';
import '../../../quick_sale/data/staff_sale_cache.dart';
import '../../../quick_sale/data/staff_sale_catalog_repository.dart';
import 'staff_table_checkout_outbox.dart';
import 'staff_table_checkout_snapshot_repository.dart';
import 'staff_table_service_outbox.dart';
import 'staff_table_service_sync.dart';
import 'staff_table_stock_repository.dart';
import 'staff_table_visibility_repository.dart';

class StaffTableAdminAdapter {
  static const pendingStockMessage =
      'Apertura pendiente de confirmar. La disponibilidad global no está '
      'disponible; los consumos se validarán al sincronizar.';
  StaffTableAdminAdapter({
    required this.tableType,
    required Set<StaffModule> allowedModules,
    this.globalStockEnabled = const bool.fromEnvironment(
      'STAFF_TABLE_GLOBAL_STOCK',
    ),
    this.reservedCheckoutEnabled = const bool.fromEnvironment(
      'STAFF_TABLE_RESERVED_CHECKOUT',
    ),
  }) : allowedModules = Set.unmodifiable(allowedModules);

  final String tableType;
  final Set<StaffModule> allowedModules;
  final bool globalStockEnabled;
  final bool reservedCheckoutEnabled;

  SyncSession? _session;
  StaffTableServiceOutbox? _outbox;
  StaffTableServiceSync? _sync;
  StaffTableVisibilityRepository? _visibility;
  StaffSaleCache? _saleCache;
  StaffTableStockRepository? _stockRepository;
  StaffTableCheckoutSnapshotRepository? _checkoutSnapshots;
  StaffTableCheckoutOutbox? _checkoutOutbox;
  StaffTableCheckoutSender? _checkoutSender;
  List<ProductEntity> _products = const [];
  List<ProductEntity> _stockProducts = const [];
  Map<int, Map<int, int>> _promoComponents = const {};
  DateTime? cachedAt;
  bool usingCache = false;
  String? catalogMessage;
  String? tableStockMessage;

  StaffModule get openPermission =>
      tableType == 'Comanda'
          ? StaffModule.dineInOpen
          : StaffModule.billiardTablesOpen;
  StaffModule get consumePermission =>
      tableType == 'Comanda'
          ? StaffModule.dineInConsume
          : StaffModule.billiardTablesConsume;
  StaffModule get chargePermission =>
      tableType == 'Comanda'
          ? StaffModule.dineInCharge
          : StaffModule.billiardTablesCharge;
  StaffModule get viewAllPermission =>
      tableType == 'Comanda'
          ? StaffModule.dineInViewAll
          : StaffModule.billiardTablesViewAll;

  bool get canOpen => allowedModules.contains(openPermission);
  bool get canConsume => allowedModules.contains(consumePermission);
  bool get canViewCatalog =>
      canConsume || allowedModules.contains(StaffModule.quickSale);
  bool get canCharge => allowedModules.contains(chargePermission);
  bool get canViewAll => allowedModules.contains(viewAllPermission);
  List<ProductEntity> get products => _products;

  static bool checkoutMatchesTable(
    PendingStaffTableCheckout checkout,
    Map<String, dynamic> table,
  ) =>
      checkout.tableId == table['id'] &&
      checkout.serviceId == table['service_id'] &&
      checkout.serviceActorId == table['service_actor_id'];

  static const _stockReviewMessage =
      'Hay consumos rechazados por falta de existencia (código PST04). '
      'Requieren revisión manual y no se reintentarán automáticamente.';

  void _reportStockReview() {
    if (catalogMessage?.contains(_stockReviewMessage) != true) {
      catalogMessage = [
        if (catalogMessage != null) catalogMessage!,
        _stockReviewMessage,
      ].join('\n');
    }
  }

  void _reportPendingSync(Object error, StackTrace stackTrace) {
    log(
      'No se pudo confirmar el servicio o consumo',
      error: error,
      stackTrace: stackTrace,
    );
    final code = error is PostgrestException ? error.code : null;
    if (code == 'PST04') {
      _reportStockReview();
      return;
    }
    final message =
        'Hay servicios o consumos guardados en este teléfono sin confirmar'
        '${code == null ? '' : ' (código $code)'}. '
        'Actualiza y revisa antes de cobrar.';
    if (catalogMessage?.contains(message) != true) {
      catalogMessage = [
        if (catalogMessage != null) catalogMessage!,
        message,
      ].join('\n');
    }
  }

  Future<void> _initialize() async {
    if (_outbox != null) return;
    if (!AccountStorage.instance.isActive) {
      throw StateError('La base local de la cuenta no está activa.');
    }
    final client = Supabase.instance.client;
    final guard = SyncSessionGuard(client, PreferencesService());
    final session = guard.capture();
    final database = await DatabaseHelper.instance.database;
    guard.require(session);
    _session = session;
    _outbox = StaffTableServiceOutbox(database, guard.require);
    _saleCache = StaffSaleCache(database, guard.require);
    _stockRepository = StaffTableStockRepository(
      database,
      StaffQuickSaleStockReservation(client, guard.require),
      guard.require,
    );
    _checkoutSnapshots = StaffTableCheckoutSnapshotRepository(
      client,
      guard.require,
    );
    _checkoutOutbox = StaffTableCheckoutOutbox(database, guard.require);
    _checkoutSender = StaffTableCheckoutSender(
      client,
      _checkoutOutbox!,
      reserved: true,
    );
    _sync = StaffTableServiceSync(client, _outbox!);
    _visibility = StaffTableVisibilityRepository(
      client,
      guard.require,
      database: database,
    );
  }

  Future<List<PendingStaffTableCheckout>> pendingCheckouts() async {
    await _initialize();
    return _checkoutOutbox!.pending(_session!);
  }

  void _requireCheckout() {
    if (!canCharge) {
      throw StateError('No tienes permiso para cobrar este servicio.');
    }
    if (!reservedCheckoutEnabled) {
      throw StateError('El cobro seguro todavía no está habilitado.');
    }
  }

  Future<StaffTableCheckoutSnapshot> checkoutSnapshot(
    Map<String, dynamic> table,
  ) async {
    await _initialize();
    _requireCheckout();
    final serviceId = table['service_id'];
    if (serviceId is! String ||
        table['service_state'] != 'active' ||
        table['_has_pending_consumption'] == true) {
      throw StateError(
        'El servicio debe estar activo y sin consumos pendientes para cobrar.',
      );
    }
    if ((await pendingCheckouts()).isNotEmpty) {
      throw StateError('Hay un cobro pendiente que debe recuperarse primero.');
    }
    final snapshot = await _checkoutSnapshots!.read(
      session: _session!,
      tableType: tableType,
      serviceId: serviceId,
    );
    if (snapshot.tableId != table['id'] ||
        snapshot.actorId != table['service_actor_id']) {
      throw StateError('El servicio cambió; actualiza antes de cobrar.');
    }
    return snapshot;
  }

  Future<PendingStaffTableCheckout> checkout({
    required StaffTableCheckoutSnapshot snapshot,
    required String paymentMethod,
    required double paid,
  }) async {
    await _initialize();
    _requireCheckout();
    if (snapshot.tableType != tableType) {
      throw StateError('El servicio no corresponde a esta pantalla.');
    }
    final request = await _checkoutOutbox!.prepare(
      session: _session!,
      snapshot: snapshot,
      paymentMethod: paymentMethod,
      paid: paid,
    );
    return _checkoutSender!.send(session: _session!, request: request);
  }

  Future<PendingStaffTableCheckout> recoverCheckout(
    PendingStaffTableCheckout request,
  ) async {
    await _initialize();
    _requireCheckout();
    return _checkoutSender!.send(session: _session!, request: request);
  }

  Future<List<Map<String, dynamic>>> load() async {
    await _initialize();
    final session = _session!;
    final visibility = _visibility!;
    List<Map<String, dynamic>> visible;
    usingCache = false;
    cachedAt = null;
    try {
      visible = await visibility.read(session: session, tableType: tableType);
    } on SocketException {
      final snapshot = await _cached(session);
      visible = snapshot.tables;
      usingCache = true;
      cachedAt = snapshot.fetchedAt;
    } on TimeoutException {
      final snapshot = await _cached(session);
      visible = snapshot.tables;
      usingCache = true;
      cachedAt = snapshot.fetchedAt;
    } on http.ClientException {
      final snapshot = await _cached(session);
      visible = snapshot.tables;
      usingCache = true;
      cachedAt = snapshot.fetchedAt;
    }
    final existingDrafts = await _outbox!.drafts(session);
    for (final table in visible) {
      if (table['service_actor_id'] == session.actorId &&
          table['service_id'] is String &&
          table['start_time'] is String &&
          !existingDrafts.any(
            (draft) =>
                draft.tableType == tableType &&
                draft.tableId == table['id'] &&
                (draft.id != table['service_id'] || draft.state == 'conflict'),
          )) {
        await _outbox!.adoptVisibleActive(
          session: session,
          serviceId: table['service_id'] as String,
          serviceActorId: session.actorId,
          tableId: table['id'] as int,
          tableType: tableType,
          openedAt: DateTime.parse(table['start_time'] as String),
          items: List<Map<String, dynamic>>.from(
            (table['service_items'] as List).map(
              (item) => Map<String, dynamic>.from(item as Map),
            ),
          ),
        );
      }
    }
    if (canViewCatalog) {
      var offline = false;
      var catalogFailed = false;
      String? catalogFailureCode;
      try {
        final catalog = await StaffSaleCatalogRepository(
          Supabase.instance.client,
          _saleCache!.requireSession,
        ).load(
          session,
          permission: canConsume ? consumePermission : StaffModule.quickSale,
        );
        await _saleCache!.replaceCatalog(session, catalog);
      } on SocketException {
        offline = true;
      } on TimeoutException {
        offline = true;
      } on http.ClientException {
        offline = true;
      } on PostgrestException catch (error, stack) {
        log(
          'No se pudo cargar el catálogo de consumo',
          error: error,
          stackTrace: stack,
        );
        catalogFailed = true;
        catalogFailureCode = error.code;
      } on FormatException catch (error, stack) {
        log(
          'El catálogo de consumo no es válido',
          error: error,
          stackTrace: stack,
        );
        catalogFailed = true;
        catalogFailureCode = 'FORMATO';
      }
      if (catalogFailed) {
        _products = const [];
        _stockProducts = const [];
        _promoComponents = const {};
        catalogMessage =
            'No se pudo cargar el catálogo de productos '
            '(código ${catalogFailureCode ?? 'sin código'}). '
            'Actualiza o comparte ese código.';
      } else {
        final catalog = await _saleCache!.catalog(session);
        final byId = {for (final item in catalog) item.id: item};
        _promoComponents = {
          for (final item in catalog)
            if (item.isPromo) item.id: item.components,
        };
        _stockProducts = catalog
            .map(
              (item) => ProductEntity(
                id: item.id,
                barcode: item.barcode,
                name: item.name,
                description: item.description,
                price: item.price,
                stock:
                    item.parentId == null && !item.isPromo
                        ? item.inventoryStock
                        : item.availableStock(byId, const {}),
                imagePath: item.imagePath,
                isPromo: item.isPromo ? 1 : 0,
                parentId: item.parentId,
                piecesPerUnit: item.piecesPerUnit,
                category: item.category,
                presentation: item.presentation,
                isActive: item.isActive,
              ),
            )
            .where(
              (item) =>
                  item.id != null &&
                  item.id! > 0 &&
                  item.price.isFinite &&
                  item.price >= 0,
            )
            .toList(growable: false);
        _products = _stockProducts
            .where((item) => item.isActive)
            .toList(growable: false);
        catalogMessage =
            offline
                ? catalog.isEmpty
                    ? 'Sin conexión y sin catálogo guardado. Conéctate y actualiza para cargar productos.'
                    : 'Sin conexión. Mostrando el catálogo guardado; las existencias pueden haber cambiado.'
                : null;
      }
    } else {
      _products = const [];
      _stockProducts = const [];
      _promoComponents = const {};
      catalogMessage = 'No tienes permiso para consultar el catálogo.';
    }
    final pending = await _checkoutOutbox!.pending(session);
    final pendingServiceIds = pending.map((item) => item.serviceId).toSet();
    final drafts = await _outbox!.drafts(session);
    if (!usingCache) {
      for (final draft in drafts.where(
        (draft) =>
            draft.tableType == tableType &&
            !pendingServiceIds.contains(draft.id) &&
            (draft.state == 'pending' || draft.state == 'active'),
      )) {
        try {
          await _sync!.synchronize(session, draft.id);
        } on SocketException catch (error, stackTrace) {
          _reportPendingSync(error, stackTrace);
        } on TimeoutException catch (error, stackTrace) {
          _reportPendingSync(error, stackTrace);
        } on http.ClientException catch (error, stackTrace) {
          _reportPendingSync(error, stackTrace);
        } on PostgrestException catch (error, stackTrace) {
          _reportPendingSync(error, stackTrace);
        } on StateError catch (error, stackTrace) {
          _reportPendingSync(error, stackTrace);
        }
      }
      for (final draft in drafts.where(
        (draft) =>
            draft.state == 'active' && !pendingServiceIds.contains(draft.id),
      )) {
        Map<String, dynamic>? remote;
        for (final table in visible) {
          if (table['id'] == draft.tableId) {
            remote = table;
            break;
          }
        }
        if (draft.tableType == tableType &&
            remote != null &&
            (remote['service_id'] != draft.id ||
                remote['service_actor_id'] != session.actorId)) {
          await _outbox!.reconcileClosed(session, draft.id);
        }
      }
    }
    final currentDrafts = await _outbox!.drafts(session);
    for (final draft in currentDrafts.where(
      (draft) => draft.tableType == tableType,
    )) {
      if ((await _outbox!.consumptions(
        session,
        draft.id,
      )).any((item) => item.stockRejected)) {
        _reportStockReview();
        break;
      }
    }
    return _merge(visible, currentDrafts);
  }

  Future<
    ({
      List<ProductEntity> products,
      Map<int, Map<int, int>> promoComponents,
      Map<int, double> reservedOthers,
      bool stockKnown,
    })
  >
  stockForTable(Map<String, dynamic> table) async {
    await _initialize();
    tableStockMessage = null;
    if (!globalStockEnabled || !canViewCatalog || _products.isEmpty) {
      return (
        products: _products,
        promoComponents: _promoComponents,
        reservedOthers: <int, double>{},
        stockKnown: true,
      );
    }
    final serviceId = table['service_id'];
    final state = table['service_state'];
    if (serviceId is String && state == 'pending') {
      tableStockMessage = pendingStockMessage;
      return (
        products: _stockProducts,
        promoComponents: _promoComponents,
        reservedOthers: <int, double>{},
        stockKnown: false,
      );
    }
    final activeService =
        serviceId is String && (state == 'active' || state == 'conflict');
    final context = activeService ? 'table_service' : 'all';
    final contextId = activeService ? serviceId : null;
    final session = _session!;
    final repository = _stockRepository!;
    StaffTableStockSnapshot? snapshot;
    var offline = false;
    if (!offline) {
      try {
        snapshot = await repository.read(
          session: session,
          context: context,
          contextId: contextId,
        );
      } on SocketException {
        offline = true;
      } on TimeoutException {
        offline = true;
      } on http.ClientException {
        offline = true;
      }
    }
    if (offline) {
      snapshot = await repository.readCached(
        session: session,
        context: context,
        contextId: contextId,
      );
      tableStockMessage =
          snapshot == null
              ? 'Sin conexión y sin disponibilidad global confirmada. '
                  'Los consumos se validarán al sincronizar.'
              : 'Sin conexión. Disponibilidad confirmada el '
                  '${snapshot.fetchedAt.toLocal()}; puede haber cambiado.';
    }
    if (snapshot == null) {
      return (
        products: _stockProducts,
        promoComponents: _promoComponents,
        reservedOthers: <int, double>{},
        stockKnown: false,
      );
    }
    for (final product in _stockProducts) {
      if (product.isActive &&
          product.parentId == null &&
          product.isPromo == 0 &&
          !snapshot.resources.containsKey(product.id)) {
        throw const FormatException(
          'Falta un producto en la disponibilidad global confirmada.',
        );
      }
    }
    return (
      products: [
        for (final product in _stockProducts)
          if (snapshot.resources[product.id] case final resource?
              when product.parentId == null && product.isPromo == 0)
            product.copyWith(stock: resource.physicalStock)
          else
            product,
      ],
      promoComponents: _promoComponents,
      reservedOthers: {
        for (final resource in snapshot.resources.values)
          resource.productId: resource.reservedQuantity,
      },
      stockKnown: true,
    );
  }

  Future<StaffTableVisibilitySnapshot> _cached(SyncSession session) async {
    final snapshot = await _visibility!.readCached(
      session: session,
      tableType: tableType,
      canViewAll: canViewAll,
    );
    if (snapshot == null) {
      throw StateError('Sin conexión y sin una consulta anterior de mesas.');
    }
    return snapshot;
  }

  Future<List<Map<String, dynamic>>> _merge(
    List<Map<String, dynamic>> visible,
    List<StaffTableServiceDraft> drafts,
  ) async {
    final session = _session!;
    final tables = <int, Map<String, dynamic>>{
      for (final table in visible) table['id'] as int: _normalized(table),
    };
    final separatedDrafts = <Map<String, dynamic>>[];
    for (final draft in drafts.where((draft) => draft.tableType == tableType)) {
      final localItems = await _outbox!.consumptions(session, draft.id);
      final visibleTable = tables[draft.tableId];
      final separate =
          visibleTable?['service_id'] != null &&
          (visibleTable!['service_id'] != draft.id ||
              visibleTable['service_actor_id'] != session.actorId);
      final table =
          (separate
              ? {
                ...visibleTable,
                'name': '${visibleTable['name']} · borrador local',
                'service_id': null,
                'service_actor_id': null,
                'service_state': null,
                'service_items': <Map<String, dynamic>>[],
                'orders': '[]',
              }
              : visibleTable) ??
          {
            'id': draft.tableId,
            'billar_id': session.billarId,
            'name': 'Mesa ${draft.tableId}',
            'table_type': tableType,
            'is_occupied': 1,
            'start_time': draft.openedAt.toIso8601String(),
            'orders': '[]',
            'is_deleted': 0,
            'service_id': null,
            'service_actor_id': null,
            'service_state': null,
            'service_items': <Map<String, dynamic>>[],
          };
      final items = <String, Map<String, dynamic>>{
        for (final item
            in (table['service_items'] as List? ?? const []).whereType<Map>())
          if (item['request_id'] is String)
            item['request_id'] as String: Map<String, dynamic>.from(item),
      };
      for (final item in localItems) {
        items[item.requestId] = {
          'request_id': item.requestId,
          'productId': item.productId,
          'productName': item.productName,
          'quantity': item.quantity,
          'price': item.price,
          'recorded_at': item.recordedAt.toIso8601String(),
          'late': item.late,
          'stock_rejected': item.stockRejected,
        };
      }
      final merged = {
        ...table,
        'service_items': items.values.toList(growable: false),
        '_has_pending_consumption': localItems.any((item) => !item.confirmed),
      };
      merged
        ..['service_id'] = draft.id
        ..['service_actor_id'] = session.actorId
        ..['service_state'] = draft.state
        ..['_local_draft_state'] = draft.state
        ..['is_occupied'] = 1
        ..['start_time'] = draft.openedAt.toIso8601String();
      if (separate) {
        separatedDrafts.add(_normalized(merged));
      } else {
        tables[draft.tableId] = _normalized(merged);
      }
    }
    return [...tables.values, ...separatedDrafts]
      ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
  }

  Map<String, dynamic> _normalized(Map<String, dynamic> table) {
    final items = List<Map<String, dynamic>>.from(
      (table['service_items'] as List? ?? const []).whereType<Map>().map(
        Map<String, dynamic>.from,
      ),
    );
    return {
      ...table,
      'service_items': items,
      'orders': jsonEncode(items),
      'is_occupied': table['service_id'] == null ? table['is_occupied'] : 1,
    };
  }

  Future<Map<String, dynamic>> open(Map<String, dynamic> table) async {
    await _initialize();
    final session = _session!;
    if (!canOpen) {
      throw StateError('No tienes permiso para abrir este servicio.');
    }
    if (table['service_id'] != null || table['is_occupied'] == 1) {
      throw StateError('La mesa ya tiene un servicio.');
    }
    if ((await _checkoutOutbox!.pending(
      session,
    )).any((pending) => pending.tableId == table['id'])) {
      throw StateError('Recupera el cobro pendiente antes de abrir la mesa.');
    }
    final draft = await _outbox!.open(
      session: session,
      serviceId: newUuidV4(),
      tableId: table['id'] as int,
      tableType: tableType,
      openedAt: DateTime.now().toUtc(),
    );
    StaffTableServiceDraft confirmed = draft;
    try {
      confirmed = await _sync!.synchronize(session, draft.id);
    } on SocketException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
    } on TimeoutException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
    } on http.ClientException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
    }
    return _normalized({
      ...table,
      'is_occupied': 1,
      'start_time': draft.openedAt.toIso8601String(),
      'service_id': draft.id,
      'service_actor_id': session.actorId,
      'service_state': confirmed.state,
      '_local_draft_state': confirmed.state,
      '_pending_service_id': draft.id,
    });
  }

  Future<Map<String, dynamic>> addConsumption(
    Map<String, dynamic> table,
    ProductEntity product,
  ) async {
    await _initialize();
    final session = _session!;
    if (!canConsume) {
      throw StateError('No tienes permiso para anotar consumos.');
    }
    if ((await _checkoutOutbox!.pending(
      session,
    )).any((pending) => pending.tableId == table['id'])) {
      throw StateError('Recupera el cobro pendiente antes de anotar consumos.');
    }
    var current = table;
    if ((current['_pending_service_id'] != null &&
            current['_pending_service_id'] != current['service_id']) ||
        (current['service_id'] != null &&
            (current['service_actor_id'] != session.actorId ||
                current['service_state'] == 'conflict'))) {
      throw StateError('El servicio no está disponible para anotar consumos.');
    }
    final existingService = current['service_id'];
    if (existingService is! String) {
      current = await open(current);
    } else if (!(await _outbox!.drafts(session)).any(
      (draft) =>
          draft.id == existingService &&
          draft.tableId == current['id'] &&
          draft.tableType == tableType,
    )) {
      throw StateError('El servicio local no está disponible.');
    }
    final serviceId = current['service_id'] as String;
    final item = await _outbox!.addConsumption(
      session: session,
      requestId: newUuidV4(),
      serviceId: serviceId,
      productId: product.id!,
      productName: product.name,
      quantity: 1,
      price: product.price,
      recordedAt: DateTime.now().toUtc(),
    );
    StaffTableServiceDraft state = (await _outbox!.drafts(
      session,
    )).singleWhere((draft) => draft.id == serviceId);
    try {
      state = await _sync!.synchronizeConsumption(session, item, tableType);
    } on SocketException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
    } on TimeoutException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
    } on http.ClientException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
    } on PostgrestException catch (error, stackTrace) {
      _reportPendingSync(error, stackTrace);
      if (error.code != 'PST04') rethrow;
    }
    final pendingItems = await _outbox!.consumptions(session, serviceId);
    final savedItem = pendingItems.singleWhere(
      (saved) => saved.requestId == item.requestId,
    );
    final items = List<Map<String, dynamic>>.from(
      (current['service_items'] as List? ?? const []).whereType<Map>().map(
        Map<String, dynamic>.from,
      ),
    )..add({
      'request_id': item.requestId,
      'productId': item.productId,
      'productName': item.productName,
      'quantity': item.quantity,
      'price': item.price,
      'recorded_at': item.recordedAt.toIso8601String(),
      'late': state.state == 'closed',
      'stock_rejected': savedItem.stockRejected,
    });
    return _normalized({
      ...current,
      'service_items': items,
      'service_state': state.state,
      '_local_draft_state': state.state,
      '_has_pending_consumption':
          state.state == 'pending' ||
          pendingItems.any((item) => !item.confirmed),
    });
  }

  Future<Map<String, dynamic>> removeRejectedConsumption(
    Map<String, dynamic> table,
    String requestId,
  ) async {
    await _initialize();
    if (!canConsume) {
      throw StateError('No tienes permiso para revisar consumos.');
    }
    final session = _session!;
    if ((await _checkoutOutbox!.pending(
      session,
    )).any((pending) => pending.tableId == table['id'])) {
      throw StateError(
        'Recupera el cobro pendiente antes de revisar consumos.',
      );
    }
    final serviceId = table['service_id'];
    if (serviceId is! String ||
        table['service_actor_id'] != session.actorId ||
        (table['_pending_service_id'] != null &&
            table['_pending_service_id'] != serviceId)) {
      throw StateError('El servicio no está disponible.');
    }
    final drafts = await _outbox!.drafts(session);
    if (!drafts.any(
      (draft) =>
          draft.id == serviceId &&
          draft.tableId == table['id'] &&
          draft.tableType == tableType,
    )) {
      throw StateError('El servicio local no está disponible.');
    }
    final matches =
        (await _outbox!.consumptions(session, serviceId))
            .where((item) => item.requestId == requestId && item.stockRejected)
            .toList();
    if (matches.length != 1) {
      throw StateError('El consumo ya no está pendiente de revisión.');
    }
    if (!await _sync!.cancelRejectedConsumption(
      session,
      matches.single,
      tableType,
    )) {
      throw StateError(
        'El servidor ya confirmó el consumo. Actualiza la pantalla.',
      );
    }
    final remaining = await _outbox!.consumptions(session, serviceId);
    var hasReview = false;
    for (final draft in (await _outbox!.drafts(
      session,
    )).where((draft) => draft.tableType == tableType)) {
      if ((await _outbox!.consumptions(
        session,
        draft.id,
      )).any((item) => item.stockRejected)) {
        hasReview = true;
        break;
      }
    }
    if (!hasReview && catalogMessage != null) {
      final messages = catalogMessage!.split('\n')..remove(_stockReviewMessage);
      catalogMessage = messages.isEmpty ? null : messages.join('\n');
    }
    final items =
        (table['service_items'] as List? ?? const [])
            .whereType<Map>()
            .where((item) => item['request_id'] != requestId)
            .map(Map<String, dynamic>.from)
            .toList();
    return _normalized({
      ...table,
      'service_items': items,
      '_has_pending_consumption': remaining.any((item) => !item.confirmed),
    });
  }
}
