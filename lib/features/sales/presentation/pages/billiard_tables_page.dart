import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/repositories/sales_repository.dart';
import '../../data/repositories/staff_table_admin_adapter.dart';
import '../../data/repositories/staff_table_checkout_outbox.dart';
import '../../data/repositories/staff_table_checkout_snapshot_repository.dart';
import '../../domain/entities/sale_item_entity.dart';
import '../../../inventory/data/repositories/product_repository.dart';
import '../../../inventory/domain/entities/product_entity.dart';
import '../../../inventory/domain/services/stock_requirement_calculator.dart';
import '../../../inventory/presentation/widgets/product_sale_card.dart';
import '../services/ticket_service.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../../core/services/product_realtime_service.dart';
import '../../../../core/theme/theme_provider.dart';
import '../../../../core/utils/scoped_remote_image.dart';
import '../widgets/table_status_card.dart';

class BilliardTablesPage extends StatefulWidget {
  final String tableType;
  final StaffTableAdminAdapter? staffAdapter;

  const BilliardTablesPage({
    super.key,
    this.tableType = 'Billar',
    this.staffAdapter,
  });

  @override
  State<BilliardTablesPage> createState() => _BilliardTablesPageState();
}

class _BilliardTablesPageState extends State<BilliardTablesPage> {
  final _repo = SalesRepository();
  final _ticket = TicketService();
  final _prefs = PreferencesService();
  List<Map<String, dynamic>> _tables = [];
  Set<int> _conflictingTableIds = {};
  bool _isLoading = true;
  bool _isRefreshingCloud = false;
  bool _isRefreshingStaff = false;
  bool _isRecoveringStaffCheckout = false;
  List<PendingStaffTableCheckout> _pendingStaffCheckouts = [];
  String? _loadError;
  Timer? _ticker;
  RealtimeChannel? _tablesChannel;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.staffAdapter == null) {
      _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) _load(refreshCloud: true);
      });
      _subscribeToTableChanges();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _tablesChannel?.unsubscribe();
    super.dispose();
  }

  Future<void> _load({bool refreshCloud = true}) async {
    try {
      if (widget.staffAdapter case final adapter?) {
        if (_isRefreshingStaff) return;
        _isRefreshingStaff = true;
        if (!_isLoading && mounted) setState(() {});
        try {
          final tables = await adapter.load();
          final pending = await adapter.pendingCheckouts();
          if (!mounted) return;
          setState(() {
            _tables = tables;
            _pendingStaffCheckouts = pending;
            _conflictingTableIds = {};
            _isLoading = false;
            _loadError = null;
          });
        } finally {
          _isRefreshingStaff = false;
          if (mounted) setState(() {});
        }
        return;
      }
      final tables = await _repo.getTables(tableType: widget.tableType);
      final conflicts = await _repo.getTableSyncConflictIds();
      if (!mounted) return;
      setState(() {
        _tables = tables;
        _conflictingTableIds = conflicts;
        _isLoading = false;
        _loadError = null;
      });
    } catch (e, st) {
      debugPrint('[BilliardTablesPage] Error cargando mesas locales: $e\n$st');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError =
              'No se pudieron cargar las comandas. Intenta actualizar.';
        });
      }
      return;
    }

    if (refreshCloud) {
      await _reloadFromCloud();
    }
  }

  Future<void> _recoverStaffCheckout() async {
    final adapter = widget.staffAdapter;
    if (adapter == null || _isRecoveringStaffCheckout || _isRefreshingStaff) {
      return;
    }
    setState(() => _isRecoveringStaffCheckout = true);
    try {
      final pending = await adapter.pendingCheckouts();
      if (pending.length != 1) {
        throw StateError('El cobro pendiente no es único.');
      }
      final result = await adapter.recoverCheckout(pending.single);
      if (result.localSaleId == null) {
        throw StateError('El cobro sigue pendiente de aplicarse localmente.');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cobro recuperado y aplicado.')),
      );
      await _load();
    } catch (error, stackTrace) {
      debugPrint(
        '[BilliardTablesPage] Error recuperando cobro: $error\n$stackTrace',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo recuperar el cobro: $error')),
        );
        await _load();
      }
    } finally {
      if (mounted) setState(() => _isRecoveringStaffCheckout = false);
    }
  }

  Future<void> _reloadFromCloud() async {
    if (_isRefreshingCloud) return;
    _isRefreshingCloud = true;
    try {
      await _repo.refreshTablesFromCloud().timeout(const Duration(seconds: 8));
      final tables = await _repo.getTables(tableType: widget.tableType);
      final conflicts = await _repo.getTableSyncConflictIds();
      if (mounted) {
        setState(() {
          _tables = tables;
          _conflictingTableIds = conflicts;
          _loadError = null;
        });
      }
    } catch (e, st) {
      debugPrint('[BilliardTablesPage] Error sincronizando mesas: $e\n$st');
      if (mounted) {
        setState(() {
          _loadError =
              'No se pudo actualizar desde la nube. Mostrando datos guardados.';
        });
      }
    } finally {
      _isRefreshingCloud = false;
    }
  }

  /// Escucha cambios en `billiard_tables` para que este dispositivo refleje en
  /// tiempo real lo que pasa en otro (celular <-> exe). Filtra por `billar_id`.
  void _subscribeToTableChanges() {
    final billarId = _prefs.billarId;
    debugPrint('[BilliardTablesPage] subscribeTables billarId=$billarId');
    if (billarId.isEmpty) return;

    _tablesChannel = Supabase.instance.client
        .channel('public:billiard_tables')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'billiard_tables',
          callback: (payload) async {
            final changedRecord =
                payload.newRecord.isNotEmpty
                    ? payload.newRecord
                    : payload.oldRecord;
            if (changedRecord.isEmpty) return;
            // Filtrar manualmente por billar_id (Realtime no permite filtros simples aquí).
            final recordBillarId = changedRecord['billar_id']?.toString();
            if (recordBillarId != billarId) {
              debugPrint(
                '[BilliardTablesPage] Cambio descartado (otro billar)',
              );
              return;
            }
            debugPrint(
              '[BilliardTablesPage] Realtime cambio en billiard_tables: $changedRecord',
            );
            await _reloadFromCloud();
          },
        )
        .subscribe((status, [error]) {
          debugPrint(
            '[BilliardTablesPage] Realtime status: $status error: $error',
          );
        });
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.watch<ThemeProvider>().primaryColor;
    final isComanda = widget.tableType == 'Comanda';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isComanda ? 'COMANDAS' : 'MESAS DE BILLAR',
          style: TextStyle(
            color:
                isComanda ? const Color(0xFFE91E63) : const Color(0xFF1E88E5),
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed:
                _isRefreshingStaff ? null : () => _load(refreshCloud: true),
          ),
        ],
      ),
      body:
          _isLoading
              ? Center(child: CircularProgressIndicator(color: primary))
              : Column(
                children: [
                  if (_conflictingTableIds.isNotEmpty)
                    MaterialBanner(
                      content: Text(
                        'Hay ${_conflictingTableIds.length} mesa(s) o comanda(s) '
                        'con cambios pendientes de revisión. Los datos locales '
                        'se conservaron; no se pueden cobrar aquí.',
                      ),
                      leading: const Icon(
                        Icons.warning_amber,
                        color: Colors.orange,
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => _load(refreshCloud: true),
                          child: const Text('ACTUALIZAR'),
                        ),
                      ],
                    ),
                  if (widget.staffAdapter?.usingCache == true)
                    MaterialBanner(
                      content: Text(
                        'Sin conexión. Mostrando la consulta de mesas '
                        '${widget.staffAdapter?.cachedAt?.toLocal()}; la apertura '
                        'se confirmará al volver a conectar.',
                      ),
                      leading: const Icon(Icons.cloud_off),
                      actions: [
                        TextButton(
                          onPressed: () => _load(refreshCloud: true),
                          child: const Text('ACTUALIZAR'),
                        ),
                      ],
                    ),
                  if (_pendingStaffCheckouts.isNotEmpty)
                    MaterialBanner(
                      content: const Text(
                        'Hay un cobro pendiente. Recupéralo antes de modificar '
                        'la mesa o iniciar otro cobro.',
                      ),
                      leading: const Icon(Icons.sync_problem),
                      actions: [
                        TextButton(
                          onPressed:
                              widget.staffAdapter?.canCharge == true &&
                                      widget
                                              .staffAdapter
                                              ?.reservedCheckoutEnabled ==
                                          true &&
                                      !_isRefreshingStaff &&
                                      !_isRecoveringStaffCheckout
                                  ? _recoverStaffCheckout
                                  : null,
                          child: const Text('RECUPERAR COBRO'),
                        ),
                      ],
                    ),
                  if (widget.staffAdapter?.catalogMessage case final message?)
                    MaterialBanner(
                      content: Text(message),
                      leading: const Icon(
                        Icons.warning_amber,
                        color: Colors.orange,
                      ),
                      actions: [
                        TextButton(
                          onPressed:
                              _isRefreshingStaff
                                  ? null
                                  : () => _load(refreshCloud: true),
                          child: Text(
                            _isRefreshingStaff
                                ? 'ACTUALIZANDO...'
                                : 'ACTUALIZAR',
                          ),
                        ),
                      ],
                    ),
                  if (_loadError != null)
                    MaterialBanner(
                      content: Text(_loadError!),
                      leading: const Icon(
                        Icons.cloud_off,
                        color: Colors.orange,
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => _load(refreshCloud: true),
                          child: const Text('REINTENTAR'),
                        ),
                      ],
                    ),
                  Expanded(
                    child:
                        _tables.isEmpty
                            ? EmptyState(
                              message:
                                  isComanda
                                      ? 'No hay comandas configuradas.\nAgrégalas en Ajustes > Billar/Comanda'
                                      : 'No hay mesas configuradas.\nConfigúralas en Ajustes > Billar',
                              icon:
                                  isComanda
                                      ? Icons.restaurant_menu
                                      : Icons.table_bar,
                            )
                            : GridView.builder(
                              padding: const EdgeInsets.all(16),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 200,
                                    mainAxisSpacing: 16,
                                    crossAxisSpacing: 16,
                                    childAspectRatio: 0.88,
                                  ),
                              itemCount: _tables.length,
                              itemBuilder: (_, i) {
                                final t = _tables[i];
                                final isOccupied =
                                    (t['is_occupied'] as num?)?.toInt() == 1;
                                final rawOrders =
                                    t['orders']?.toString() ?? '[]';
                                final orders = jsonDecode(rawOrders) as List;
                                final consumo = orders.fold<double>(
                                  0,
                                  (acc, e) =>
                                      acc +
                                      ((e['price'] as num) *
                                          (e['quantity'] as num)),
                                );
                                final startTime =
                                    t['start_time'] != null
                                        ? DateTime.tryParse(
                                          t['start_time'].toString(),
                                        )
                                        : null;
                                return TableStatusCard(
                                  name: t['name']?.toString() ?? 'Mesa',
                                  isOccupied: isOccupied,
                                  consumption: consumo,
                                  startTime: startTime,
                                  primaryColor: primary,
                                  style:
                                      context.read<ThemeProvider>().cardStyle,
                                  hasTimer: !isComanda,
                                  onTap: () => _openTable(t),
                                );
                              },
                            ),
                  ),
                ],
              ),
    );
  }

  Future<void> _openTable(Map<String, dynamic> tableData) async {
    if (_conflictingTableIds.contains(tableData['id'])) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esta mesa tiene cambios pendientes de revisión.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    final saleData = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder:
            (_) => _TableDetailPage(
              tableData: tableData,
              staffAdapter: widget.staffAdapter,
            ),
      ),
    );
    if (mounted) {
      _load();
      // Mostrar ticket si la mesa devolvió datos de venta
      if (saleData != null) {
        final items = saleData['items'] as List<SaleItemEntity>;
        final total = saleData['total'] as double;
        final paid = saleData['paid'] as double;
        final method = saleData['method'] as String;
        final saleType = saleData['saleType'] as String;
        _ticket.showPreviewSheet(
          context: context,
          items: items,
          total: total,
          paid: paid,
          paymentMethod: method,
          saleType: saleType,
        );
      }
    }
  }
}

// ─── DETALLE DE MESA ──────────────────────────────────────────────────────────
class _TableDetailPage extends StatefulWidget {
  final Map<String, dynamic> tableData;
  final StaffTableAdminAdapter? staffAdapter;
  const _TableDetailPage({required this.tableData, this.staffAdapter});

  @override
  State<_TableDetailPage> createState() => _TableDetailPageState();
}

class _TableDetailPageState extends State<_TableDetailPage> {
  final _salesRepo = SalesRepository();
  final _productRepo = ProductRepository();
  final _ticket = TicketService();
  final _prefs = PreferencesService();
  List<SaleItemEntity> _orders = [];
  List<ProductEntity> _products = [];
  Map<int, Map<int, int>> _promoComponents = {};
  Map<int, double> _reservedOthers = {};
  bool _staffStockKnown = true;
  List<PendingStaffTableCheckout> _pendingStaffCheckouts = [];
  bool _isLoading = true;
  bool _isInitializing = false;
  bool _isRecoveringPromo = false;
  String? _detailLoadError;
  bool _askedTimer = false;
  bool _isCheckingOut = false;
  bool _isOpeningTicket = false; // Evita abrir dos tickets por taps rápidos.
  bool _initialized = false;
  Timer? _timer;
  Timer? _productRefreshDebounce;
  StreamSubscription<void>? _productChangesSubscription;
  bool _refreshingProductsFromRealtime = false;
  bool _productRefreshRequestedWhileRunning = false;
  bool _refreshingStaffStock = false;
  bool _staffStockMutation = false;
  RealtimeChannel? _tablesChannel;
  Duration _elapsed = Duration.zero;
  DateTime? _startTime;
  late Map<String, dynamic> _staffTableData;
  bool _resolvingStock = false;

  bool get _isComanda => widget.tableData['table_type'] == 'Comanda';
  bool get _canStartTimer =>
      widget.staffAdapter?.canOpen ?? (_prefs.hourlyRate > 0);
  String get _tableSaleType =>
      _isComanda
          ? 'Comanda: ${widget.tableData['name'] ?? 'Mesa'}'
          : widget.tableData['name'] ?? 'Mesa';

  /// Cantidad de un producto ya agregado en la orden actual. Devuelve 0 si no
  /// está, para evitar que el default `quantity=1` de [SaleItemEntity] cuente
  /// como una pieza fantasma en el stock.
  double _quantityInOrder(int? productId) {
    if (productId == null) return 0;
    return _orders.fold(
      0.0,
      (total, item) =>
          total + (item.productId == productId ? item.quantity : 0),
    );
  }

  @override
  void initState() {
    super.initState();
    _staffTableData = Map<String, dynamic>.from(widget.tableData);
    if (widget.staffAdapter == null) {
      _productChangesSubscription = ProductRealtimeService.instance.changes
          .listen((_) {
            _productRefreshDebounce?.cancel();
            _productRefreshDebounce = Timer(
              const Duration(milliseconds: 250),
              _refreshProductsFromRealtime,
            );
          });
      _subscribeToReservationChanges();
    }
    _init();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Inicializar una sola vez; evita reiniciar el cronómetro y doble cobro.
    if (!_initialized) {
      _initialized = true;
      _init();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _productRefreshDebounce?.cancel();
    _productChangesSubscription?.cancel();
    _tablesChannel?.unsubscribe();
    super.dispose();
  }

  Future<void> _init() async {
    if (_isInitializing) return;
    _isInitializing = true;
    if (_detailLoadError != null && mounted) {
      setState(() {
        _isLoading = true;
        _detailLoadError = null;
      });
    }
    try {
      await _loadDetail();
    } catch (error, stackTrace) {
      debugPrint(
        '[TableDetailPage] Error cargando la mesa: $error\n$stackTrace',
      );
      if (mounted) {
        setState(() {
          _isLoading = false;
          _detailLoadError = 'No se pudo cargar la mesa: $error';
        });
      }
    } finally {
      _isInitializing = false;
    }
  }

  Future<void> _recoverPromo() async {
    if (_isRecoveringPromo) return;
    setState(() => _isRecoveringPromo = true);
    try {
      final products = await _productRepo.getAll(
        syncRemote: false,
        includeArchived: true,
      );
      final missing = <ProductEntity>[];
      for (final product in products) {
        if (product.isPromo == 1 &&
            product.id != null &&
            (await _productRepo.getPromoComponents(product.id!)).isEmpty) {
          missing.add(product);
        }
      }
      if (!mounted) return;
      if (missing.isEmpty) {
        throw StateError(
          'No hay promociones sin componentes en este teléfono.',
        );
      }
      final selected = await showDialog<ProductEntity>(
        context: context,
        builder:
            (context) => SimpleDialog(
              title: const Text('Selecciona la promoción a revisar'),
              children: [
                for (final product in missing)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, product),
                    child: Text(product.name),
                  ),
              ],
            ),
      );
      if (selected == null || !mounted) return;
      final preview = await _productRepo.previewPromoRecovery(selected.id!);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder:
            (context) => AlertDialog(
              title: Text('Revisar ${preview.name}'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pausa la edición de promociones en todos los teléfonos. '
                      'Confirma que esta composición está completa:',
                    ),
                    const SizedBox(height: 12),
                    for (final entry in preview.components.entries)
                      Text(
                        '${entry.value} x ${preview.componentNames[entry.key]}',
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('CANCELAR'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('RESTAURAR EN ESTE TELÉFONO'),
                ),
              ],
            ),
      );
      if (confirmed != true || !mounted) return;
      await _productRepo.restorePromoComponents(preview);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Componentes restaurados en este teléfono.'),
        ),
      );
      await _init();
    } catch (error, stackTrace) {
      debugPrint(
        '[TableDetailPage] Error recuperando promoción: $error\n$stackTrace',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo restaurar la promoción: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isRecoveringPromo = false);
    }
  }

  Future<void> _loadDetail() async {
    final raw = jsonDecode(widget.tableData['orders'] ?? '[]') as List;
    _orders =
        raw
            .map(
              (e) => SaleItemEntity(
                productId: e['productId'],
                productName: e['productName'],
                price: (e['price'] as num).toDouble(),
                quantity: (e['quantity'] as num).toDouble(),
              ),
            )
            .toList();

    if (!_isComanda && widget.tableData['start_time'] != null) {
      _startTime = DateTime.tryParse(widget.tableData['start_time']);
      if (_startTime != null) {
        _elapsed = DateTime.now().difference(_startTime!);
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted && _startTime != null) {
            setState(() => _elapsed = DateTime.now().difference(_startTime!));
          }
        });
      }
    }

    final staffStock = await widget.staffAdapter?.stockForTable(
      _staffTableData,
    );
    final pending =
        await widget.staffAdapter?.pendingCheckouts() ??
        const <PendingStaffTableCheckout>[];
    final prods = staffStock?.products ?? await _productRepo.getAll();
    final promoComponents =
        staffStock?.promoComponents ?? await _loadPromoComponents(prods);
    final reservedOthers =
        staffStock?.reservedOthers ??
        await _salesRepo.getReservedQuantities(
          excludeTableId: widget.tableData['id'],
        );
    if (widget.staffAdapter == null ||
        (widget.staffAdapter!.globalStockEnabled &&
            (staffStock?.stockKnown ?? true) &&
            prods.isNotEmpty)) {
      _validateDetailStock(prods, promoComponents, reservedOthers);
    }
    if (mounted) {
      setState(() {
        _products = prods;
        _promoComponents = promoComponents;
        _reservedOthers = reservedOthers;
        _staffStockKnown = staffStock?.stockKnown ?? true;
        _pendingStaffCheckouts = pending;
        _isLoading = false;
      });
      // Solo preguntar si hay tarifa, no hay timer, no hay ordenes, y no hemos preguntado antes
      if (!_isComanda &&
          _startTime == null &&
          _canStartTimer &&
          !_pendingStaffCheckouts.any(
            (pending) => pending.tableId == widget.tableData['id'],
          ) &&
          _orders.isEmpty &&
          !_askedTimer) {
        _askedTimer = true;
        _askStartTimer();
      }
    }
  }

  void _validateDetailStock(
    List<ProductEntity> products,
    Map<int, Map<int, int>> promoComponents,
    Map<int, double> reservedOthers,
  ) {
    final productsById = {
      for (final product in products)
        if (product.id != null) product.id!: product,
    };
    StockRequirementCalculator.forLines(
      {
        for (final item in _orders)
          if (item.productId != null) item.productId!: item.quantity,
      },
      productsById: productsById,
      promoComponents: promoComponents,
    );
    for (final product in products) {
      StockRequirementCalculator.availableUnits(
        product,
        productsById: productsById,
        promoComponents: promoComponents,
        reservedByBaseProduct: reservedOthers,
      );
    }
  }

  void _subscribeToReservationChanges() {
    final billarId = _prefs.billarId;
    if (billarId.isEmpty) return;
    final currentTableId = widget.tableData['id'];
    _tablesChannel =
        Supabase.instance.client
            .channel('public:billiard_tables:reservations-$currentTableId')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'billiard_tables',
              callback: (payload) async {
                final record =
                    payload.newRecord.isNotEmpty
                        ? payload.newRecord
                        : payload.oldRecord;
                if (record['billar_id']?.toString() != billarId ||
                    record['id']?.toString() == currentTableId.toString()) {
                  return;
                }
                try {
                  await _salesRepo.refreshTablesFromCloud();
                  final reservedOthers = await _salesRepo.getReservedQuantities(
                    excludeTableId: currentTableId,
                  );
                  if (mounted) setState(() => _reservedOthers = reservedOthers);
                } catch (e) {
                  debugPrint('[TableDetail] Error actualizando apartados: $e');
                }
              },
            )
            .subscribe();
  }

  Future<void> _refreshProductsFromRealtime() async {
    if (_refreshingProductsFromRealtime) {
      _productRefreshRequestedWhileRunning = true;
      return;
    }
    _refreshingProductsFromRealtime = true;
    try {
      do {
        _productRefreshRequestedWhileRunning = false;
        final products = await _productRepo.refreshFromCloud();
        final promoComponents = await _loadPromoComponents(products);
        final reservedOthers = await _salesRepo.getReservedQuantities(
          excludeTableId: widget.tableData['id'],
        );
        if (!mounted) return;
        setState(() {
          _products = products;
          _promoComponents = promoComponents;
          _reservedOthers = reservedOthers;
        });
      } while (_productRefreshRequestedWhileRunning);
    } catch (e) {
      debugPrint('[TableDetail] Error actualizando productos por Realtime: $e');
    } finally {
      _refreshingProductsFromRealtime = false;
    }
  }

  Future<void> _refreshStaffStock() async {
    final adapter = widget.staffAdapter;
    if (adapter == null || _refreshingStaffStock || _staffStockMutation) return;
    setState(() => _refreshingStaffStock = true);
    try {
      final stock = await adapter.stockForTable(_staffTableData);
      if (!mounted) return;
      setState(() {
        _products = stock.products;
        _promoComponents = stock.promoComponents;
        _reservedOthers = stock.reservedOthers;
        _staffStockKnown = stock.stockKnown;
      });
    } catch (error, stackTrace) {
      debugPrint(
        '[TableDetailPage] Error actualizando existencias: $error\n$stackTrace',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudieron actualizar las existencias: $error'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshingStaffStock = false);
    }
  }

  Future<void> _askStartTimer() async {
    if (_isComanda) return;
    await Future.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                const Icon(Icons.timer, color: Colors.orangeAccent, size: 28),
                const SizedBox(width: 10),
                Text(
                  widget.tableData['name'] ?? 'Mesa',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Inicia el cronómetro para cobrar el tiempo de uso de la mesa.',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(
                      Icons.attach_money,
                      color: Colors.orangeAccent,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Tarifa: \$${_prefs.hourlyRate.toStringAsFixed(2)} / hora',
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'CANCELAR',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, false),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.orangeAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(
                        Icons.timer,
                        color: Colors.black,
                        size: 18,
                      ),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'INICIAR TIEMPO',
                          style: TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
    );
    if (confirmed == true && mounted) {
      final adapter = widget.staffAdapter;
      if (adapter == null) {
        await _salesRepo.occupyTable(widget.tableData['id']);
      } else {
        setState(() => _staffStockMutation = true);
        try {
          _staffTableData = await adapter.open(_staffTableData);
          if (adapter.globalStockEnabled &&
              _staffTableData['service_state'] == 'pending') {
            _staffStockKnown = false;
            adapter.tableStockMessage =
                StaffTableAdminAdapter.pendingStockMessage;
          }
        } finally {
          if (mounted) setState(() => _staffStockMutation = false);
        }
      }
      if (!mounted) return;
      setState(() {
        _startTime =
            adapter == null
                ? DateTime.now()
                : DateTime.tryParse(_staffTableData['start_time'].toString());
        _elapsed = Duration.zero;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _elapsed = DateTime.now().difference(_startTime!));
        }
      });
    } else if (mounted) {
      Navigator.of(context).pop();
    }
  }

  double get _consumoTotal => _orders.fold(0, (acc, e) => acc + e.subtotal);

  double get _timeCost {
    if (_isComanda) return 0;
    final rate = _prefs.hourlyRate;
    if (rate <= 0 || _startTime == null) return 0;
    final raw = (_elapsed.inSeconds / 3600) * rate;
    return raw.ceilToDouble();
  }

  /// Item de tiempo para ticket/venta: cantidad fija = 1 unidad de tiempo,
  /// precio unitario = el mismo costo proporcional que se muestra y cobra en
  /// vivo (_timeCost), para que el ticket y el registro de venta coincidan
  /// exactamente con lo cobrado (proporcional a los minutos jugados, no
  /// redondeado a la hora completa). Así el PDF muestra
  /// "Tiempo de juego (00:10) P.U. $10.00 CANT 1 IMPORTE $10.00".
  SaleItemEntity _buildTimeItem() {
    return SaleItemEntity(
      productName: 'Tiempo de juego ($_elapsedStr)',
      price: _timeCost,
      quantity: 1,
    );
  }

  double get _grandTotal => _consumoTotal + _timeCost;

  String get _elapsedStr {
    final h = _elapsed.inHours;
    final m = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  /// Logo circular del negocio para mostrar junto al nombre de la mesa.
  Widget _buildLogoCircle(BuildContext context, double radius) {
    final logoUrl = _prefs.logoUrl;
    final logoPath = _prefs.logoPath;
    final hasLogo = logoUrl.isNotEmpty || logoPath.isNotEmpty;
    final primaryColor = Theme.of(context).colorScheme.primary;
    Widget? image;
    if (logoUrl.isNotEmpty) {
      image = ScopedRemoteImage(
        url: logoUrl,
        width: radius * 2,
        height: radius * 2,
        error: Icon(Icons.image_not_supported_outlined, color: primaryColor),
      );
    } else if (logoPath.isNotEmpty && File(logoPath).existsSync()) {
      image = Image.file(
        File(logoPath),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        errorBuilder: (_, error, stackTrace) {
          log('[TableHeader] Error cargando logo: $error');
          return Icon(Icons.image_not_supported_outlined, color: primaryColor);
        },
      );
    }
    return Container(
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: primaryColor.withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      child: CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFF1A1A1A),
        child:
            hasLogo
                ? (image == null ? null : ClipOval(child: image))
                : Icon(
                  Icons.sports_bar_outlined,
                  color: primaryColor,
                  size: radius * 0.9,
                ),
      ),
    );
  }

  /// Panel lateral/inferior con el resumen de consumo, tiempo y orden actual.
  Widget _buildSidePanel() {
    return Container(
      color: const Color(0xFF1A1A1A),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            color: const Color(0xFF1A1A1A),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Flexible(
                      child: Text(
                        'CONSUMO',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white54,
                          letterSpacing: 2,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Text(
                      '\$${_consumoTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                if (_timeCost > 0) ...[
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TIEMPO',
                        style: TextStyle(
                          color: Colors.white54,
                          letterSpacing: 2,
                          fontSize: 11,
                        ),
                      ),
                      Text(
                        '\$${_timeCost.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
                const Divider(color: Colors.white10, height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TOTAL',
                      style: TextStyle(
                        color: Colors.white54,
                        letterSpacing: 2,
                        fontSize: 11,
                      ),
                    ),
                    Text(
                      '\$${_grandTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Colors.greenAccent,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Flexible(
            child:
                _orders.isEmpty
                    ? const EmptyState(
                      message: 'Sin productos',
                      icon: Icons.receipt_long_outlined,
                    )
                    : ListView.builder(
                      padding: const EdgeInsets.all(8),
                      itemCount: _orders.length,
                      itemBuilder:
                          (_, i) => ListTile(
                            dense: true,
                            title: Text(
                              _orders[i].productName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Text(
                              '${_orders[i].qtyLabel} x \$${_orders[i].price.toStringAsFixed(2)}',
                              style: const TextStyle(
                                color: Colors.white38,
                                fontSize: 11,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '\$${_orders[i].subtotal.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    color: Colors.greenAccent,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.remove_circle,
                                    color: Colors.white24,
                                    size: 18,
                                  ),
                                  onPressed: () => _removeItem(i),
                                ),
                              ],
                            ),
                          ),
                    ),
          ),
        ],
      ),
    );
  }

  Future<Map<int, Map<int, int>>> _loadPromoComponents(
    List<ProductEntity> products,
  ) async {
    final components = <int, Map<int, int>>{};
    for (final product in products) {
      if (product.isPromo == 1 && product.id != null) {
        components[product.id!] = await _productRepo.getPromoComponents(
          product.id!,
        );
      }
    }
    return components;
  }

  double _availableStock(ProductEntity product) {
    if (widget.staffAdapter != null && !_staffStockKnown) {
      return product.stock;
    }
    if (widget.staffAdapter != null &&
        !widget.staffAdapter!.globalStockEnabled) {
      return product.stock - _quantityInOrder(product.id);
    }
    final productsById = {
      for (final item in _products)
        if (item.id != null) item.id!: item,
    };
    final reserved = Map<int, double>.from(_reservedOthers);
    final quantities = <int, double>{};
    for (final item in _orders) {
      if (item.productId case final id?) {
        quantities.update(
          id,
          (quantity) => quantity + item.quantity,
          ifAbsent: () => item.quantity,
        );
      }
    }
    final orderRequirements = StockRequirementCalculator.forLines(
      quantities,
      productsById: productsById,
      promoComponents: _promoComponents,
    );
    for (final entry in orderRequirements.entries) {
      reserved.update(
        entry.key,
        (quantity) => quantity + entry.value,
        ifAbsent: () => entry.value,
      );
    }
    return StockRequirementCalculator.availableUnits(
      product,
      productsById: productsById,
      promoComponents: _promoComponents,
      reservedByBaseProduct: reserved,
    );
  }

  Future<void> _addProduct(ProductEntity p) async {
    if (_isCheckingOut) return;
    if (widget.staffAdapter != null && !widget.staffAdapter!.canConsume) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No tienes permiso para anotar consumos.'),
        ),
      );
      return;
    }
    if (_staffStockMutation) return;
    if (_refreshingStaffStock) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Espera a que se actualicen las existencias.'),
        ),
      );
      return;
    }
    final availableStock = _availableStock(p);
    if (_staffStockKnown &&
        !_prefs.allowNegativeStockSales &&
        availableStock <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Stock insuficiente: ${p.name}'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final adapter = widget.staffAdapter;
    if (adapter != null) {
      setState(() => _staffStockMutation = true);
      try {
        _staffTableData = await adapter.addConsumption(_staffTableData, p);
        if (adapter.globalStockEnabled &&
            _staffTableData['service_state'] == 'pending') {
          _staffStockKnown = false;
          adapter.tableStockMessage =
              StaffTableAdminAdapter.pendingStockMessage;
        }
      } on Exception catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(error.toString())));
        }
        return;
      } finally {
        if (mounted) setState(() => _staffStockMutation = false);
      }
    }
    if (!mounted) return;
    setState(() {
      final idx = _orders.indexWhere((e) => e.productId == p.id);
      if (idx >= 0) {
        _orders[idx].quantity += 1;
      } else {
        _orders.add(
          SaleItemEntity(productId: p.id, productName: p.name, price: p.price),
        );
      }
    });
    if (adapter == null) await _save();
  }

  Future<void> _removeItem(int idx) async {
    if (_isCheckingOut) return;
    final adapter = widget.staffAdapter;
    if (adapter != null) {
      if (_resolvingStock) return;
      final rejected =
          (_staffTableData['service_items'] as List? ?? const [])
              .whereType<Map>()
              .where(
                (item) =>
                    item['productId'] == _orders[idx].productId &&
                    item['stock_rejected'] == true &&
                    item['request_id'] is String,
              )
              .toList();
      if (rejected.isNotEmpty) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder:
              (context) => AlertDialog(
                title: const Text('Revisar consumo rechazado'),
                content: Text(
                  'Se verificará en el servidor antes de retirar una unidad de '
                  '${_orders[idx].productName}. Los consumos confirmados no se eliminan.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('CANCELAR'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('VERIFICAR Y RETIRAR'),
                  ),
                ],
              ),
        );
        if (confirmed != true || !mounted) return;
        setState(() => _resolvingStock = true);
        try {
          final updated = await adapter.removeRejectedConsumption(
            _staffTableData,
            rejected.first['request_id'] as String,
          );
          if (!mounted) return;
          setState(() {
            _staffTableData = updated;
            _orders =
                (updated['service_items'] as List)
                    .whereType<Map>()
                    .map(
                      (item) => SaleItemEntity(
                        productId: item['productId'] as int,
                        productName: item['productName'] as String,
                        price: (item['price'] as num).toDouble(),
                        quantity: (item['quantity'] as num).toDouble(),
                      ),
                    )
                    .toList();
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Consumo rechazado retirado tras verificar el servidor.',
              ),
            ),
          );
        } on Exception catch (error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('No se pudo retirar el consumo: $error')),
            );
          }
        } finally {
          if (mounted) setState(() => _resolvingStock = false);
        }
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Los consumos confirmados del personal no se eliminan. Usa revisión de conflictos.',
          ),
        ),
      );
      return;
    }
    setState(() {
      if (_orders[idx].quantity > 1) {
        _orders[idx].quantity -= 1;
      } else {
        _orders.removeAt(idx);
      }
    });
    _save();
  }

  Future<void> _save() async {
    if (widget.staffAdapter != null) return;
    await _salesRepo.saveTableOrder(
      tableId: widget.tableData['id'],
      items: _orders,
      tableName: widget.tableData['name'],
    );
    // Ya no iniciamos timer automáticamente aquí, solo guardamos ordenes
  }

  Future<(double, String)?> _staffPaymentDialog(
    StaffTableCheckoutSnapshot snapshot,
  ) async {
    var paidText = snapshot.total.toStringAsFixed(2);
    var method = 'Efectivo';
    String? error;
    return showDialog<(double, String)>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder:
                (dialogContext, setDialogState) => AlertDialog(
                  title: Text('COBRAR - ${widget.tableData['name']}'),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (snapshot.timeCost > 0)
                          ListTile(
                            title: const Text('Tiempo de juego'),
                            trailing: Text(
                              '\$${snapshot.timeCost.toStringAsFixed(2)}',
                            ),
                          ),
                        for (final item in snapshot.items)
                          ListTile(
                            title: Text(
                              '${item.productName} × ${item.quantity}',
                            ),
                            trailing: Text(
                              '\$${(item.price * item.quantity).toStringAsFixed(2)}',
                            ),
                          ),
                        Text('Total: \$${snapshot.total.toStringAsFixed(2)}'),
                        DropdownButton<String>(
                          value: method,
                          isExpanded: true,
                          items:
                              ['Efectivo', 'Tarjeta', 'Transferencia']
                                  .map(
                                    (value) => DropdownMenuItem(
                                      value: value,
                                      child: Text(value),
                                    ),
                                  )
                                  .toList(),
                          onChanged: (value) {
                            if (value != null) {
                              setDialogState(() => method = value);
                            }
                          },
                        ),
                        if (method == 'Efectivo')
                          TextFormField(
                            initialValue: paidText,
                            onChanged: (value) => paidText = value,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Monto recibido',
                            ),
                          ),
                        if (error != null)
                          Text(
                            error!,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('Cancelar'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        final paid =
                            method == 'Efectivo'
                                ? double.tryParse(
                                  paidText.trim().replaceAll(',', '.'),
                                )
                                : snapshot.total;
                        if (paid == null ||
                            !paid.isFinite ||
                            paid < snapshot.total) {
                          setDialogState(
                            () => error = 'El monto debe cubrir el total.',
                          );
                          return;
                        }
                        Navigator.pop(dialogContext, (paid, method));
                      },
                      child: const Text('CONFIRMAR'),
                    ),
                  ],
                ),
          ),
    );
  }

  void _finishStaffCheckout(PendingStaffTableCheckout checkout) {
    final receipt = checkout.receipt;
    if (checkout.localSaleId == null || receipt == null) {
      throw StateError('El cobro sigue pendiente de confirmación.');
    }
    final items =
        (receipt['items'] as List)
            .map(
              (raw) => SaleItemEntity(
                productId: (raw as Map)['product_id'] as int?,
                productName: raw['product_name'] as String,
                price: (raw['price_at_sale'] as num).toDouble(),
                quantity: (raw['quantity'] as num).toDouble(),
              ),
            )
            .toList();
    Navigator.of(context).pop({
      'items': items,
      'total': (receipt['total'] as num).toDouble(),
      'paid': (receipt['paid'] as num).toDouble(),
      'method': receipt['payment_method'] as String,
      'saleType': receipt['sale_type'] as String,
    });
  }

  Future<void> _staffCheckout({bool recover = false}) async {
    final adapter = widget.staffAdapter;
    if (adapter == null || _isCheckingOut) return;
    setState(() => _isCheckingOut = true);
    try {
      final pending = await adapter.pendingCheckouts();
      PendingStaffTableCheckout result;
      if (recover) {
        if (pending.length != 1 ||
            !StaffTableAdminAdapter.checkoutMatchesTable(
              pending.single,
              _staffTableData,
            )) {
          throw StateError('Recupera el cobro desde la lista de mesas.');
        }
        result = await adapter.recoverCheckout(pending.single);
      } else {
        if (pending.isNotEmpty) {
          throw StateError('Recupera el cobro pendiente antes de continuar.');
        }
        final snapshot = await adapter.checkoutSnapshot(_staffTableData);
        if (snapshot.total <= 0) {
          throw StateError('El servicio no tiene un importe para cobrar.');
        }
        if (!mounted) return;
        final payment = await _staffPaymentDialog(snapshot);
        if (payment == null || !mounted) return;
        result = await adapter.checkout(
          snapshot: snapshot,
          paid: payment.$1,
          paymentMethod: payment.$2,
        );
      }
      if (result.localSaleId == null || result.receipt == null) {
        throw StateError('El cobro sigue pendiente de confirmación.');
      }
      if (mounted) {
        try {
          _finishStaffCheckout(result);
        } catch (error, stackTrace) {
          debugPrint(
            '[TableDetailPage] Cobro confirmado; error en comprobante: '
            '$error\n$stackTrace',
          );
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cobro confirmado, pero no se pudo abrir el comprobante.',
              ),
            ),
          );
          Navigator.of(context).pop();
        }
      }
    } catch (error, stackTrace) {
      debugPrint('[TableDetailPage] Error en cobro: $error\n$stackTrace');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se confirmó el cobro: $error')),
        );
        try {
          final pending = await adapter.pendingCheckouts();
          if (mounted) setState(() => _pendingStaffCheckouts = pending);
        } catch (pendingError, pendingStack) {
          debugPrint(
            '[TableDetailPage] Error consultando cobros pendientes: '
            '$pendingError\n$pendingStack',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'No se pudo consultar el cobro pendiente: $pendingError',
                ),
              ),
            );
          }
        }
      }
    } finally {
      if (mounted) setState(() => _isCheckingOut = false);
    }
  }

  Future<void> _checkout() async {
    if (_isCheckingOut) return; // Evita doble cobro por taps rápidos.
    if (_orders.isEmpty && _timeCost == 0) return;
    debugPrint(
      '[Checkout] Iniciando checkout para mesa: ${widget.tableData['name']}',
    );
    String method = 'Efectivo';
    final ctrl = TextEditingController(text: _grandTotal.toStringAsFixed(2));
    double? paid = double.tryParse(ctrl.text);
    String? paymentError;
    final primary = context.read<ThemeProvider>().primaryColor;

    final result = await showDialog<(double, String)>(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder:
                (_, ss) => AlertDialog(
                  backgroundColor: const Color(0xFF1A1A1A),
                  title: Text(
                    'COBRAR - ${widget.tableData['name']}',
                    style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_startTime != null) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Tiempo:',
                              style: TextStyle(color: Colors.white54),
                            ),
                            Text(
                              _elapsedStr,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        if (_timeCost > 0)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Costo tiempo:',
                                style: TextStyle(color: Colors.white54),
                              ),
                              Text(
                                '\$${_timeCost.toStringAsFixed(2)}',
                                style: const TextStyle(
                                  color: Colors.orangeAccent,
                                ),
                              ),
                            ],
                          ),
                        if (_consumoTotal > 0)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Consumo:',
                                style: TextStyle(color: Colors.white54),
                              ),
                              Text(
                                '\$${_consumoTotal.toStringAsFixed(2)}',
                                style: const TextStyle(color: Colors.white54),
                              ),
                            ],
                          ),
                        const Divider(color: Colors.white10),
                      ],
                      Text(
                        'Total: \$${_grandTotal.toStringAsFixed(2)}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      DropdownButton<String>(
                        value: method,
                        dropdownColor: const Color(0xFF1A1A1A),
                        style: const TextStyle(color: Colors.white),
                        onChanged:
                            (v) => ss(() {
                              method = v!;
                              paymentError = null;
                            }),
                        items:
                            ['Efectivo', 'Tarjeta', 'Transferencia']
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e,
                                    child: Text(e),
                                  ),
                                )
                                .toList(),
                      ),
                      if (method == 'Efectivo') ...[
                        const SizedBox(height: 8),
                        TextField(
                          controller: ctrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: const TextStyle(color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Monto recibido',
                            labelStyle: TextStyle(color: Colors.white38),
                          ),
                          onTap:
                              () => ss(() {
                                ctrl.clear();
                                paid = null;
                                paymentError = null;
                              }),
                          onChanged:
                              (v) => ss(() {
                                paid = double.tryParse(v);
                                paymentError = null;
                              }),
                        ),
                        const SizedBox(height: 8),
                        Builder(
                          builder: (_) {
                            if (paid == null || !paid!.isFinite) {
                              return const Text(
                                'Ingresa un importe válido.',
                                style: TextStyle(color: Colors.redAccent),
                              );
                            }
                            final diff = paid! - _grandTotal;
                            final isShort = diff < 0;
                            return Text(
                              isShort
                                  ? 'Falta: \$${diff.abs().toStringAsFixed(2)}'
                                  : 'Cambio: \$${diff.toStringAsFixed(2)}',
                              style: TextStyle(
                                color:
                                    isShort
                                        ? Colors.redAccent
                                        : Colors.greenAccent,
                                fontWeight: FontWeight.bold,
                              ),
                            );
                          },
                        ),
                      ],
                      if (paymentError != null)
                        Text(
                          paymentError!,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text(
                        'Cancelar',
                        style: TextStyle(color: Colors.white38),
                      ),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: primary),
                      onPressed: () {
                        if (method == 'Efectivo' &&
                            (paid == null ||
                                !paid!.isFinite ||
                                paid! < 0 ||
                                paid! + 0.000000001 < _grandTotal)) {
                          ss(
                            () =>
                                paymentError =
                                    'El monto recibido debe cubrir el total.',
                          );
                          return;
                        }
                        Navigator.pop(ctx, (
                          method == 'Efectivo' ? paid! : _grandTotal,
                          method,
                        ));
                      },
                      child: const Text(
                        'CONFIRMAR',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
          ),
    );

    if (result == null) return;
    final (received, finalMethod) = result;

    if (_isCheckingOut) {
      return; // Doble verificación antes de persistir la venta.
    }
    _isCheckingOut = true;

    final allItems = List<SaleItemEntity>.from(_orders);
    if (_timeCost > 0) {
      allItems.add(_buildTimeItem());
    }
    // Total calculado desde los items finales (evita desincronización con el cronómetro)
    final finalTotal = allItems.fold<double>(
      0,
      (acc, e) => acc + e.price * e.quantity,
    );
    final finalPaid = finalMethod == 'Efectivo' ? received : finalTotal;

    try {
      await _salesRepo.saveSale(
        items: allItems,
        total: finalTotal,
        paid: finalPaid,
        paymentMethod: finalMethod,
        saleType: _tableSaleType,
        origin: _isComanda ? SaleOrigin.dineIn : SaleOrigin.billiardTables,
        tableId: widget.tableData['id'] as int,
      );
    } on SaleScopeException catch (error) {
      _isCheckingOut = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message), backgroundColor: Colors.red),
        );
      }
      return;
    }
    if (!mounted) return;
    for (final item in _orders) {
      final p = _products.firstWhere(
        (x) => x.id == item.productId,
        orElse:
            () => ProductEntity(
              name: item.productName,
              price: item.price,
              stock: 0,
            ),
      );
      await _productRepo.decreaseStock(p, item.quantity.toDouble());
    }
    _timer?.cancel();
    _timer = null;
    _startTime = null;
    await _salesRepo.freeTable(widget.tableData['id']);
    if (!mounted) return;

    // Devolver datos al grid para que muestre el ticket
    Navigator.of(context).pop({
      'items': allItems,
      'total': finalTotal,
      'paid': finalPaid,
      'method': finalMethod,
      'saleType': _tableSaleType,
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = context.watch<ThemeProvider>().primaryColor;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        actions: [
          if (widget.staffAdapter?.globalStockEnabled == true &&
              widget.staffAdapter?.canViewCatalog == true)
            IconButton(
              tooltip: 'Actualizar existencias',
              icon: const Icon(Icons.refresh),
              onPressed:
                  _refreshingStaffStock || _staffStockMutation || _isLoading
                      ? null
                      : _refreshStaffStock,
            ),
        ],
        title: Row(
          children: [
            const SizedBox(width: 8),
            _buildLogoCircle(context, 16),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.tableData['name'] ?? 'Mesa',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: primary, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
      body:
          _isLoading
              ? Center(child: CircularProgressIndicator(color: primary))
              : _detailLoadError != null
              ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_detailLoadError!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _init,
                        child: const Text('REINTENTAR'),
                      ),
                      if (widget.staffAdapter == null)
                        TextButton(
                          onPressed: _isRecoveringPromo ? null : _recoverPromo,
                          child: const Text(
                            'REVISAR PROMOCIONES SIN COMPONENTES',
                          ),
                        ),
                    ],
                  ),
                ),
              )
              : Column(
                children: [
                  // Comandas no tienen cronómetro; el ticket sigue disponible antes del cobro.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    color: (_isComanda
                            ? Colors.pinkAccent
                            : Colors.orangeAccent)
                        .withValues(alpha: 0.12),
                    child: Row(
                      children: [
                        Icon(
                          _isComanda ? Icons.restaurant_menu : Icons.timer,
                          color:
                              _isComanda
                                  ? Colors.pinkAccent
                                  : Colors.orangeAccent,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        if (_isComanda)
                          const Expanded(
                            child: Text(
                              'COMANDA · PRODUCTOS APARTADOS',
                              style: TextStyle(
                                color: Colors.pinkAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                              ),
                            ),
                          )
                        else
                          Expanded(
                            child:
                                _startTime != null
                                    ? Text(
                                      _elapsedStr,
                                      style: const TextStyle(
                                        color: Colors.orangeAccent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 26,
                                        fontFeatures: [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    )
                                    : const Text(
                                      'Cronómetro no iniciado',
                                      style: TextStyle(
                                        color: Colors.orangeAccent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                      ),
                                    ),
                          ),
                        if (!_isComanda && _startTime == null && _canStartTimer)
                          TextButton.icon(
                            icon: const Icon(
                              Icons.play_circle,
                              color: Colors.orangeAccent,
                            ),
                            label: const Text(
                              'INICIAR',
                              style: TextStyle(color: Colors.orangeAccent),
                            ),
                            onPressed: _askStartTimer,
                          ),
                        if (_orders.isNotEmpty)
                          TextButton.icon(
                            icon: const Icon(
                              Icons.receipt_long,
                              color: Colors.white,
                            ),
                            label: const Text(
                              'VER TICKET',
                              style: TextStyle(color: Colors.white),
                            ),
                            onPressed: () async {
                              if (_isOpeningTicket) {
                                return;
                              }
                              // Evita abrir dos tickets por taps rápidos.
                              _isOpeningTicket = true;
                              final items = List<SaleItemEntity>.from(_orders);
                              if (_timeCost > 0) {
                                items.add(_buildTimeItem());
                              }
                              final previewTotal = items.fold<double>(
                                0,
                                (acc, e) => acc + e.price * e.quantity,
                              );
                              await _ticket.showPreviewSheet(
                                context: context,
                                items: items,
                                total: previewTotal,
                                paid: 0,
                                paymentMethod: 'Efectivo',
                                saleType: _tableSaleType,
                              );
                              _isOpeningTicket = false;
                            },
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth > 700;
                        return Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                children: [
                                  if (widget.staffAdapter?.catalogMessage
                                      case final message?)
                                    Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Text(message),
                                    ),
                                  if (widget.staffAdapter?.tableStockMessage
                                      case final message?)
                                    Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Text(message),
                                    ),
                                  Expanded(
                                    child: Builder(
                                      builder: (_) {
                                        final visibleProducts =
                                            _products.where((p) {
                                              if (!p.isActive) return false;
                                              final availableStock =
                                                  _availableStock(p);
                                              final inThisOrder =
                                                  _quantityInOrder(p.id);
                                              return !_staffStockKnown ||
                                                  _prefs
                                                      .allowNegativeStockSales ||
                                                  availableStock > 0 ||
                                                  inThisOrder > 0;
                                            }).toList();
                                        return GridView.builder(
                                          padding: const EdgeInsets.all(10),
                                          gridDelegate:
                                              ProductSaleCard.gridDelegate,
                                          itemCount: visibleProducts.length,
                                          itemBuilder: (_, i) {
                                            final p = visibleProducts[i];
                                            final q = _quantityInOrder(p.id);
                                            final displayStock =
                                                _availableStock(p);
                                            final canConsume =
                                                widget
                                                    .staffAdapter
                                                    ?.canConsume ??
                                                true;
                                            return GestureDetector(
                                              onTap:
                                                  canConsume
                                                      ? () => _addProduct(p)
                                                      : null,
                                              child: ProductSaleCard(
                                                product: p.copyWith(
                                                  stock:
                                                      displayStock < 0
                                                          ? 0
                                                          : displayStock,
                                                ),
                                                quantity: q.toInt(),
                                                onAdd: () => _addProduct(p),
                                                onRemove: () {
                                                  final idx = _orders
                                                      .indexWhere(
                                                        (e) =>
                                                            e.productId == p.id,
                                                      );
                                                  if (idx >= 0) {
                                                    _removeItem(idx);
                                                  }
                                                },
                                                showButtons: true,
                                                quantityControlsEnabled:
                                                    canConsume,
                                                stockIsSaleUnits:
                                                    widget.staffAdapter !=
                                                        null ||
                                                    p.parentId != null,
                                                stockKnown: _staffStockKnown,
                                                allowOutOfStock:
                                                    _prefs
                                                        .allowNegativeStockSales,
                                              ),
                                            );
                                          },
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isWide)
                              Container(width: 1, color: Colors.white10),
                            if (isWide)
                              SizedBox(width: 200, child: _buildSidePanel()),
                          ],
                        );
                      },
                    ),
                  ),
                  // Panel de consumo/tiempo/total en la parte inferior en pantallas angostas.
                  LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth > 700) {
                        return const SizedBox.shrink();
                      }
                      return SizedBox(height: 220, child: _buildSidePanel());
                    },
                  ),
                ],
              ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        color: const Color(0xFF1A1A1A),
        child:
            widget.staffAdapter != null
                ? widget.staffAdapter!.canCharge
                    ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!widget.staffAdapter!.reservedCheckoutEnabled)
                          const Text(
                            'Cobro seguro aún no habilitado.',
                            style: TextStyle(color: Colors.orangeAccent),
                          ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            minimumSize: const Size(double.infinity, 52),
                          ),
                          onPressed:
                              !widget.staffAdapter!.reservedCheckoutEnabled ||
                                      _isLoading ||
                                      _detailLoadError != null ||
                                      _isCheckingOut ||
                                      _staffStockMutation ||
                                      _refreshingStaffStock ||
                                      (_pendingStaffCheckouts.isEmpty &&
                                          (_staffTableData['service_state'] !=
                                                  'active' ||
                                              _staffTableData['_has_pending_consumption'] ==
                                                  true)) ||
                                      (_pendingStaffCheckouts.isNotEmpty &&
                                          _pendingStaffCheckouts.every(
                                            (pending) =>
                                                !StaffTableAdminAdapter.checkoutMatchesTable(
                                                  pending,
                                                  _staffTableData,
                                                ),
                                          ))
                                  ? null
                                  : () => _staffCheckout(
                                    recover: _pendingStaffCheckouts.isNotEmpty,
                                  ),
                          child: Text(
                            _pendingStaffCheckouts.isNotEmpty
                                ? 'RECUPERAR COBRO'
                                : _isComanda
                                ? 'COBRAR / CERRAR COMANDA'
                                : 'COBRAR',
                          ),
                        ),
                      ],
                    )
                    : const SizedBox.shrink()
                : ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    minimumSize: const Size(double.infinity, 52),
                  ),
                  onPressed:
                      _isLoading || _detailLoadError != null ? null : _checkout,
                  child: Text(
                    '${_isComanda ? 'COBRAR / CERRAR COMANDA' : 'COBRAR'}  \$${_grandTotal.toStringAsFixed(2)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
      ),
    );
  }
}
