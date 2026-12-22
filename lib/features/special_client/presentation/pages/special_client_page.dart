import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../auth/domain/staff_access.dart';
import '../../../inventory/data/repositories/product_repository.dart';
import '../../../inventory/domain/entities/product_entity.dart';
import '../../../inventory/domain/services/stock_requirement_calculator.dart';
import '../../../inventory/presentation/widgets/product_sale_card.dart';
import '../../../players/data/repositories/player_repository.dart';
import '../../../players/domain/entities/player_stats.dart';
import '../../../sales/data/repositories/sales_repository.dart';
import '../../../sales/data/repositories/stock_reservation_service.dart';
import '../../../sales/domain/entities/sale_item_entity.dart';
import '../../../sales/presentation/services/ticket_service.dart';
import '../../data/personal_client_repository.dart';
import '../../data/staff_personal_account_adapter.dart';
import '../../data/staff_personal_account_checkout.dart';
import '../../data/staff_personal_account_versioned.dart';

const _versionedPersonalAccountDefault = bool.fromEnvironment(
  'STAFF_PERSONAL_ACCOUNT_VERSIONED',
);

class SpecialClientPage extends StatefulWidget {
  const SpecialClientPage({
    super.key,
    this.staffIntegration = false,
    this.staffModules = const {},
    this.versionedAccountEnabled = _versionedPersonalAccountDefault,
  });

  final bool staffIntegration;
  final Set<StaffModule> staffModules;
  final bool versionedAccountEnabled;

  @override
  State<SpecialClientPage> createState() => _SpecialClientPageState();
}

class _PersonalCustomerOption {
  final String key;
  final String name;
  final String detail;

  const _PersonalCustomerOption({
    required this.key,
    required this.name,
    required this.detail,
  });
}

class _SpecialClientPageState extends State<SpecialClientPage> {
  final _clientRepository = PersonalClientRepository();
  final _playerRepository = PlayerRepository();
  final _productRepository = ProductRepository();
  final _salesRepository = SalesRepository();
  final _reservations = StockReservationService();
  final _ticket = TicketService();
  final _prefs = PreferencesService();
  final _searchController = TextEditingController();
  StaffPersonalAccountAdapter? _staffAdapter;
  StaffPersonalAccountCheckout? _staffCheckout;
  StaffPersonalAccountVersioned? _staffVersioned;

  List<ProductEntity> _products = [];
  Map<int, Map<int, int>> _promoComponents = {};
  List<PlayerEntity> _players = [];
  List<PersonalClient> _clients = [];
  List<StaffPersonalAccountTarget> _transferTargets = const [];
  final Map<String, PersonalCustomerAccount> _openAccounts = {};
  final Map<String, StaffPersonalCheckpoint> _accountCheckpoints = {};
  final Map<String, List<Map<String, dynamic>>> _unsavedDrafts = {};
  Map<int, double> _reservedStock = {};
  List<SaleItemEntity> _items = [];
  List<StaffPersonalChange> _personalChanges = const [];
  List<StaffPersonalReview> _remoteReviews = const [];
  int? _reviewBeforeOrdinal;
  bool _hasMoreRemoteReviews = false;
  bool _isLoadingReviews = false;
  PendingStaffPersonalAccountCheckout? _pendingCheckout;
  String? _selectedKey;
  String? _selectedName;
  bool _isLoading = true;
  bool _hasLoaded = false;
  bool _isSaving = false;
  String _search = '';

  bool get _canOpen =>
      !widget.staffIntegration ||
      widget.staffModules.contains(StaffModule.personalAccountOpen);

  bool get _canConsume =>
      !widget.staffIntegration ||
      widget.staffModules.contains(StaffModule.personalAccountConsume);

  bool get _canCharge =>
      !widget.staffIntegration ||
      widget.staffModules.contains(StaffModule.personalAccountCharge);

  bool get _canTransfer =>
      widget.staffIntegration &&
      widget.staffModules.contains(StaffModule.personalAccountTransfer);
  bool get _useVersionedAccount =>
      widget.staffIntegration && widget.versionedAccountEnabled;

  Future<StaffPersonalAccountVersioned> _versionedAccount() async {
    final existing = _staffVersioned;
    if (existing != null) return existing;
    final adapter = _staffAdapter;
    if (adapter == null) {
      throw StateError('La cuenta versionada requiere una sesión de personal.');
    }
    final versioned = StaffPersonalAccountVersioned(
      client: Supabase.instance.client,
      database: await DatabaseHelper.instance.database,
      requireSession: adapter.requireSession,
    );
    return _staffVersioned ??= versioned;
  }

  @override
  void initState() {
    super.initState();
    _searchController.addListener(() {
      if (mounted) {
        setState(() => _search = _searchController.text.trim().toLowerCase());
      }
    });
    if (widget.staffIntegration) {
      final client = Supabase.instance.client;
      final guard = SyncSessionGuard(client, PreferencesService());
      _staffAdapter = StaffPersonalAccountAdapter(client, guard.require);
      _staffCheckout = StaffPersonalAccountCheckout(
        client: client,
        requireSession: guard.require,
      );
    }
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    try {
      List<ProductEntity> products;
      List<PlayerEntity> players;
      List<PersonalClient> clients;
      List<PersonalCustomerAccount> accounts;
      Map<int, Map<int, int>> promoComponents = {};
      final staffAdapter = _staffAdapter;
      if (staffAdapter != null) {
        final data = await staffAdapter.load();
        products = data.products;
        players = const [];
        clients = data.clients;
        accounts = data.accounts;
        _transferTargets = data.transferTargets;
      } else {
        products = await _productRepository.getAll();
        for (final product in products) {
          if (product.isPromo == 1 && product.id != null) {
            promoComponents[product.id!] = await _productRepository
                .getPromoComponents(product.id!);
          }
        }
        players = await _playerRepository.getAll();
        clients = await _clientRepository.getClients();
        accounts = await _clientRepository.getOpenAccounts();
      }
      PendingStaffPersonalAccountCheckout? pendingCheckout;
      if (staffAdapter != null && _canCharge) {
        pendingCheckout = await _staffCheckout!.pending(staffAdapter.capture());
      }
      final personalChanges =
          _useVersionedAccount && staffAdapter != null
              ? await (await _versionedAccount()).changes(
                staffAdapter.capture(),
              )
              : const <StaffPersonalChange>[];
      final reviewPage =
          _useVersionedAccount && staffAdapter != null
              ? await (await _versionedAccount()).reviewPending(
                staffAdapter.capture(),
              )
              : const StaffPersonalReviewPage(items: [], hasMore: false);
      for (final change in personalChanges) {
        final requested = change.payload['requested_items'];
        if (requested is List && requested.every((item) => item is Map)) {
          _unsavedDrafts.putIfAbsent(
            change.clientKey,
            () =>
                requested
                    .map((item) => Map<String, dynamic>.from(item as Map))
                    .toList(),
          );
        }
      }
      final loadedAccounts = <String, PersonalCustomerAccount>{};
      for (final account in accounts) {
        loadedAccounts[account.clientKey] = account;
        if (staffAdapter == null) {
          await _reservations.setCustomerReservation(
            account.clientKey,
            _itemsFromMap(account.items, products),
          );
        }
      }
      final reserved =
          staffAdapter == null
              ? await _salesRepository.getReservedQuantities()
              : _staffReservedQuantities(loadedAccounts.values, products);
      if (!mounted) return;
      setState(() {
        _openAccounts
          ..clear()
          ..addAll(loadedAccounts);
        _products = products;
        _promoComponents = promoComponents;
        _players = players;
        _clients = clients;
        _reservedStock = reserved;
        _pendingCheckout = pendingCheckout;
        _personalChanges = personalChanges;
        _remoteReviews = reviewPage.items;
        _reviewBeforeOrdinal = reviewPage.beforeOrdinal;
        _hasMoreRemoteReviews = reviewPage.hasMore;
        _isLoadingReviews = false;
        if (_selectedKey != null) {
          final account = _openAccounts[_selectedKey];
          final draft = _unsavedDrafts[_selectedKey];
          _items =
              draft != null
                  ? _itemsFromMap(draft, products)
                  : account == null
                  ? []
                  : _itemsFromMap(account.items, products);
          _selectedName =
              _customerOptions
                  .where((option) => option.key == _selectedKey)
                  .firstOrNull
                  ?.name ??
              _selectedName;
        }
        _hasLoaded = true;
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not load point of sale: $error\n$stackTrace',
      );
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isLoadingReviews = false;
        });
        _showMessage(
          'No se pudo cargar el punto de venta: $error',
          isError: true,
        );
      }
    }
  }

  Map<int, double> _staffReservedQuantities(
    Iterable<PersonalCustomerAccount> accounts,
    List<ProductEntity> products,
  ) {
    final reserved = <int, double>{};
    for (final account in accounts) {
      for (final item in _itemsFromMap(account.items, products)) {
        final id = item.productId;
        if (id != null) {
          reserved[id] = (reserved[id] ?? 0) + item.quantity;
        }
      }
    }
    return reserved;
  }

  Future<void> _recoverPendingCheckout() async {
    if (_isSaving || !_canCharge || _staffAdapter == null) return;
    final session = _staffAdapter!.capture();
    final pending = _pendingCheckout;
    setState(() => _isSaving = true);
    try {
      final localSaleId = await _staffCheckout!.recover(session);
      if (localSaleId == null) {
        if (mounted) setState(() => _pendingCheckout = null);
        return;
      }
      if (pending != null) {
        _openAccounts.remove(pending.clientKey);
        _accountCheckpoints.remove(pending.clientKey);
      }
      if (!mounted) return;
      setState(() {
        if (_selectedKey == pending?.clientKey) {
          _selectedKey = null;
          _selectedName = null;
          _items = [];
        }
        _pendingCheckout = null;
      });
      await _load();
      if (mounted) {
        _showMessage(
          'Cobro recuperado y conciliado. Venta local #$localSaleId.',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not recover checkout: $error\n$stackTrace',
      );
      if (mounted) {
        _showMessage('No se pudo recuperar el cobro: $error', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _recoverPersonalChange(StaffPersonalChange change) async {
    if (_isSaving || !_useVersionedAccount || change.status != 'pending') {
      return;
    }
    final adapter = _staffAdapter!;
    setState(() => _isSaving = true);
    try {
      final queue = await _versionedAccount();
      final result = await queue.recover(adapter.capture(), change.requestId);
      if (result.status == 'applied' && result.checkpoint != null) {
        _accountCheckpoints[change.clientKey] = result.checkpoint!;
        _unsavedDrafts.remove(change.clientKey);
      }
      _personalChanges = await queue.changes(adapter.capture());
      await _load();
      if (mounted) {
        _showMessage(
          result.status == 'applied'
              ? 'Cambio confirmado y cuenta actualizada.'
              : 'La cuenta cambió. La propuesta permanece para revisión manual.',
          isError: result.status != 'applied',
        );
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not recover personal account change: '
        '$error\n$stackTrace',
      );
      if (mounted) {
        _showMessage(
          'No se pudo recuperar el cambio: $error. El borrador se conserva.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _loadMorePersonalReviews(
    StateSetter setDialogState,
    BuildContext dialogContext,
  ) async {
    if (_isLoadingReviews || !_hasMoreRemoteReviews) return;
    final adapter = _staffAdapter;
    if (adapter == null) return;
    setState(() => _isLoadingReviews = true);
    setDialogState(() {});
    try {
      final page = await (await _versionedAccount()).reviewPending(
        adapter.capture(),
        beforeOrdinal: _reviewBeforeOrdinal,
      );
      if (!mounted) return;
      setState(() {
        final seen = _remoteReviews.map((review) => review.requestId).toSet();
        _remoteReviews = [
          ..._remoteReviews,
          ...page.items.where((review) => seen.add(review.requestId)),
        ];
        _reviewBeforeOrdinal = page.beforeOrdinal ?? _reviewBeforeOrdinal;
        _hasMoreRemoteReviews = page.hasMore;
        _isLoadingReviews = false;
      });
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not load personal account reviews: '
        '$error\n$stackTrace',
      );
      if (mounted) {
        setState(() => _isLoadingReviews = false);
        _showMessage(
          'No se pudieron cargar más revisiones: $error',
          isError: true,
        );
      }
    } finally {
      if (mounted && dialogContext.mounted) setDialogState(() {});
    }
  }

  Future<void> _showPersonalChanges() async {
    await showDialog<void>(
      context: context,
      builder:
          (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) {
              final changes = _personalChanges
                  .where(
                    (change) =>
                        change.status != 'review_required' &&
                        !_remoteReviews.any(
                          (review) => review.requestId == change.requestId,
                        ),
                  )
                  .toList(growable: false);
              final itemCount = _remoteReviews.length + changes.length;
              String details(List<Map<String, dynamic>> items) =>
                  items.isEmpty
                      ? 'cuenta vacía'
                      : items
                          .map(
                            (item) =>
                                '${item['product_name'] ?? 'Producto'} × '
                                '${item['quantity'] ?? '?'}',
                          )
                          .join(', ');
              return AlertDialog(
                title: const Text('REVISIÓN MANUAL DE CUENTA'),
                content: SizedBox(
                  width: 480,
                  child:
                      itemCount == 0
                          ? const Text('No hay cambios pendientes de revisión.')
                          : ListView.separated(
                            shrinkWrap: true,
                            itemCount: itemCount,
                            separatorBuilder: (_, _) => const Divider(),
                            itemBuilder: (context, index) {
                              if (index < _remoteReviews.length) {
                                final review = _remoteReviews[index];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${review.clientName} · REVISIÓN REMOTA',
                                  ),
                                  subtitle: Text(
                                    'Base: ${details(review.baseItems)}\n'
                                    'Propuesta: ${details(review.requestedItems)}\n'
                                    '${review.createdAt.toLocal()}\n'
                                    'No se aplica automáticamente ni modifica un cobro cerrado.',
                                  ),
                                );
                              }
                              final change =
                                  changes[index - _remoteReviews.length];
                              final clientName =
                                  change.payload['requested_client_name']
                                      ?.toString() ??
                                  change.clientKey;
                              final requested =
                                  change.payload['requested_items'];
                              final requestedItems =
                                  requested is List
                                      ? requested
                                          .whereType<Map>()
                                          .map(
                                            (item) =>
                                                Map<String, dynamic>.from(item),
                                          )
                                          .toList()
                                      : <Map<String, dynamic>>[];
                              final currentItems =
                                  _openAccounts[change.clientKey]?.items ??
                                  const <Map<String, dynamic>>[];
                              final status = switch (change.status) {
                                'pending' => 'CONFIRMACIÓN INCIERTA',
                                'review_required' => 'REQUIERE REVISIÓN',
                                'stock_rejected' => 'RECHAZADO POR EXISTENCIAS',
                                _ =>
                                  'RECHAZADO · ${change.errorCode ?? 'sin código'}',
                              };
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('$clientName · $status'),
                                subtitle: Text(
                                  'Actual: ${details(currentItems)}\n'
                                  'Propuesta: ${details(requestedItems)}\n'
                                  'No se aplica automáticamente ni modifica un cobro cerrado.',
                                ),
                                trailing:
                                    change.status == 'pending'
                                        ? TextButton(
                                          onPressed:
                                              _isSaving
                                                  ? null
                                                  : () {
                                                    Navigator.pop(
                                                      dialogContext,
                                                    );
                                                    _recoverPersonalChange(
                                                      change,
                                                    );
                                                  },
                                          child: const Text('RECUPERAR'),
                                        )
                                        : null,
                              );
                            },
                          ),
                ),
                actions: [
                  if (_hasMoreRemoteReviews)
                    TextButton.icon(
                      onPressed:
                          _isLoadingReviews
                              ? null
                              : () => _loadMorePersonalReviews(
                                setDialogState,
                                dialogContext,
                              ),
                      icon:
                          _isLoadingReviews
                              ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                              : const Icon(Icons.expand_more),
                      label: const Text('CARGAR MÁS'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('CERRAR'),
                  ),
                ],
              );
            },
          ),
    );
  }

  List<_PersonalCustomerOption> get _customerOptions => [
    for (final player in _players)
      if (player.enrollmentIsActive)
        _PersonalCustomerOption(
          key:
              'player:${player.clientId.isEmpty ? player.id : player.clientId}',
          name: player.displayName,
          detail:
              'Jugador inscrito${player.phone.isEmpty ? '' : ' · ${player.phone}'}',
        ),
    for (final client in _clients)
      if (client.isActive)
        _PersonalCustomerOption(
          key: 'client:${client.clientId}',
          name: client.name,
          detail: 'Cliente${client.phone.isEmpty ? '' : ' · ${client.phone}'}',
        ),
  ];

  List<ProductEntity> get _visibleProducts =>
      _products.where((product) {
        if (_search.isNotEmpty &&
            !product.name.toLowerCase().contains(_search)) {
          return false;
        }
        if (_prefs.allowNegativeStockSales) return true;
        return _availableStock(product) > 0;
      }).toList();

  double _availableStock(ProductEntity product) {
    if (_staffAdapter != null) {
      final id = product.id;
      return id == null
          ? 0
          : (product.stock - (_reservedStock[id] ?? 0))
              .clamp(0, double.infinity)
              .toDouble();
    }
    final productsById = {
      for (final item in _products)
        if (item.id != null) item.id!: item,
    };
    return StockRequirementCalculator.availableUnits(
      product,
      productsById: productsById,
      promoComponents: _promoComponents,
      reservedByBaseProduct: _reservedStock,
    );
  }

  double get _total =>
      _items.fold<double>(0, (total, item) => total + item.subtotal);

  int _quantityFor(int? productId) {
    if (productId == null) return 0;
    return _items
        .where((item) => item.productId == productId)
        .fold(0, (total, item) => total + item.quantity.toInt());
  }

  List<SaleItemEntity> _itemsFromMap(
    List<Map<String, dynamic>> savedItems,
    List<ProductEntity> products,
  ) {
    return savedItems
        .map((saved) {
          final productCloudId = saved['product_cloud_id']?.toString();
          final productId = (saved['product_id'] as num?)?.toInt();
          final product =
              products.where((candidate) {
                if (productCloudId != null && productCloudId.isNotEmpty) {
                  return candidate.cloudId == productCloudId;
                }
                return candidate.id == productId;
              }).firstOrNull;
          return SaleItemEntity(
            productId: product?.id,
            productCloudId: productCloudId,
            productName:
                saved['product_name']?.toString() ?? product?.name ?? '',
            price: (saved['price'] as num?)?.toDouble() ?? product?.price ?? 0,
            quantity: (saved['quantity'] as num?)?.toDouble() ?? 0,
          );
        })
        .where((item) => item.quantity > 0)
        .toList();
  }

  List<Map<String, dynamic>> _itemsToMap(List<SaleItemEntity> items) => [
    for (final item in items)
      {
        'product_id': item.productId,
        'product_cloud_id': item.productCloudId,
        'product_name': item.productName,
        'price': item.price,
        'quantity': item.quantity,
      },
  ];

  Future<void> _chooseCustomer() async {
    final result = await showModalBottomSheet<(bool, _PersonalCustomerOption?)>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final options = _customerOptions;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text('SELECCIONAR CLIENTE O JUGADOR'),
                subtitle: Text(
                  'Se conservará una cuenta de consumo abierta por persona.',
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final option in options)
                      ListTile(
                        leading: Icon(
                          option.key.startsWith('player:')
                              ? Icons.sports_esports
                              : Icons.person_outline,
                        ),
                        title: Text(option.name),
                        subtitle: Text(option.detail),
                        trailing:
                            _openAccounts.containsKey(option.key)
                                ? const Chip(label: Text('CONSUMO ABIERTO'))
                                : null,
                        onTap: () => Navigator.pop(context, (false, option)),
                      ),
                    if (options.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No hay jugadores o clientes activos.'),
                      ),
                  ],
                ),
              ),
              if (_canOpen)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context, (true, null)),
                    icon: const Icon(Icons.person_add),
                    label: const Text('ADMINISTRAR CLIENTES'),
                  ),
                ),
            ],
          ),
        );
      },
    );
    if (!mounted || result == null) return;
    if (result.$1) {
      await _manageClients();
      return;
    }
    final selected = result.$2;
    if (selected == null) return;
    setState(() => _isSaving = true);
    try {
      if (_useVersionedAccount) {
        final adapter = _staffAdapter!;
        final session = adapter.capture();
        final queue = await _versionedAccount();
        final changes = await queue.changes(session);
        final hasPendingSave = changes.any(
          (change) =>
              change.clientKey == selected.key && change.status == 'pending',
        );
        final checkpoint =
            hasPendingSave
                ? await queue.cachedCheckpoint(session, selected.key)
                : await queue.checkpoint(session, selected.key);
        if (checkpoint == null) {
          throw StateError(
            'No existe una instantánea local para recuperar el cambio.',
          );
        }
        _accountCheckpoints[selected.key] = checkpoint;
        if (checkpoint.items.isEmpty) {
          _openAccounts.remove(selected.key);
        } else {
          _openAccounts[selected.key] = PersonalCustomerAccount(
            clientKey: selected.key,
            clientName: checkpoint.clientName ?? selected.name,
            items: checkpoint.items,
          );
        }
      }
      final account = _openAccounts[selected.key];
      final draft = _unsavedDrafts[selected.key];
      if (mounted) {
        setState(() {
          _selectedKey = selected.key;
          _selectedName = selected.name;
          _items =
              draft != null
                  ? _itemsFromMap(draft, _products)
                  : account == null
                  ? []
                  : _itemsFromMap(account.items, _products);
        });
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not load account checkpoint: '
        '$error\n$stackTrace',
      );
      if (mounted) {
        _showMessage('No se pudo consultar la cuenta: $error', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<PersonalClient?> _showClientForm({PersonalClient? client}) async {
    final name = TextEditingController(text: client?.name ?? '');
    final phone = TextEditingController(text: client?.phone ?? '');
    final email = TextEditingController(text: client?.email ?? '');
    final notes = TextEditingController(text: client?.notes ?? '');
    var error = '';
    final route = DialogRoute<PersonalClient>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: Text(
                    client == null ? 'AGREGAR CLIENTE' : 'EDITAR CLIENTE',
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: name,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [
                            TextInputFormatter.withFunction(
                              (_, value) => value.copyWith(
                                text: value.text.toUpperCase(),
                              ),
                            ),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Nombre *',
                          ),
                        ),
                        TextField(
                          controller: phone,
                          keyboardType: TextInputType.phone,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                            TextInputFormatter.withFunction((_, value) {
                              if (value.text.isEmpty) return value;
                              final text = value.text;
                              if (text.length <= 3) {
                                return value.copyWith(text: text);
                              } else if (text.length <= 6) {
                                return value.copyWith(
                                  text:
                                      '${text.substring(0, 3)}-${text.substring(3)}',
                                  selection: TextSelection.fromPosition(
                                    TextPosition(offset: value.text.length + 1),
                                  ),
                                );
                              } else {
                                return value.copyWith(
                                  text:
                                      '${text.substring(0, 3)}-${text.substring(3, 6)}-${text.substring(6)}',
                                  selection: TextSelection.fromPosition(
                                    TextPosition(offset: value.text.length + 2),
                                  ),
                                );
                              }
                            }),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Teléfono (10 dígitos)',
                            hintText: 'XXX-XXX-XXXX',
                          ),
                        ),
                        TextField(
                          controller: email,
                          keyboardType: TextInputType.emailAddress,
                          inputFormatters: [
                            TextInputFormatter.withFunction(
                              (_, value) => value.copyWith(
                                text: value.text.toLowerCase(),
                              ),
                            ),
                          ],
                          decoration: const InputDecoration(
                            labelText: 'Correo',
                          ),
                        ),
                        TextField(
                          controller: notes,
                          maxLines: 2,
                          decoration: const InputDecoration(labelText: 'Notas'),
                        ),
                        if (error.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              error,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('CANCELAR'),
                    ),
                    ElevatedButton(
                      onPressed: () {
                        if (name.text.trim().isEmpty) {
                          setDialogState(
                            () => error = 'Escribe el nombre del cliente.',
                          );
                          return;
                        }
                        // Remover caracteres de la máscara del teléfono
                        final phoneCleaned = phone.text.replaceAll(
                          RegExp(r'[^\d]'),
                          '',
                        );
                        Navigator.pop(
                          context,
                          PersonalClient(
                            id: client?.id,
                            clientId: client?.clientId ?? '',
                            name: name.text.trim().toUpperCase(),
                            phone: phoneCleaned,
                            email: email.text.trim().toLowerCase(),
                            notes: notes.text.trim(),
                          ),
                        );
                      },
                      child: const Text('GUARDAR'),
                    ),
                  ],
                ),
          ),
    );
    try {
      return await Navigator.of(context, rootNavigator: true).push(route);
    } finally {
      await route.completed;
      name.dispose();
      phone.dispose();
      email.dispose();
      notes.dispose();
    }
  }

  Future<void> _manageClients() async {
    var clients =
        _staffAdapter != null
            ? (await _staffAdapter!.load()).clients
            : await _clientRepository.getClients(includeInactive: true);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('CLIENTES FRECUENTES'),
                  content: SizedBox(
                    width: 460,
                    height: 420,
                    child:
                        clients.isEmpty
                            ? const Center(
                              child: Text('Aún no hay clientes guardados.'),
                            )
                            : ListView.builder(
                              itemCount: clients.length,
                              itemBuilder: (context, index) {
                                final client = clients[index];
                                return ListTile(
                                  title: Text(client.name),
                                  subtitle: Text(
                                    '${client.isActive ? 'Activo' : 'Archivado'}'
                                    '${client.phone.isEmpty ? '' : ' · ${client.phone}'}',
                                  ),
                                  leading: const Icon(Icons.person_outline),
                                  trailing: PopupMenuButton<String>(
                                    onSelected: (action) async {
                                      try {
                                        if (action == 'edit') {
                                          final edited = await _showClientForm(
                                            client: client,
                                          );
                                          if (edited != null) {
                                            if (_staffAdapter
                                                case final adapter?) {
                                              await adapter.saveClient(edited);
                                            } else {
                                              await _clientRepository
                                                  .saveClient(edited);
                                            }
                                          }
                                        } else if (action == 'archive' &&
                                            client.isActive) {
                                          if (_staffAdapter
                                              case final adapter?) {
                                            await adapter.archiveClient(
                                              client.clientId,
                                            );
                                          } else {
                                            await _clientRepository
                                                .archiveClient(client.clientId);
                                          }
                                        } else if (action == 'restore') {
                                          if (_staffAdapter
                                              case final adapter?) {
                                            await adapter.saveClient(client);
                                          } else {
                                            await _clientRepository.saveClient(
                                              client,
                                            );
                                          }
                                        }
                                        clients =
                                            _staffAdapter != null
                                                ? (await _staffAdapter!.load())
                                                    .clients
                                                : await _clientRepository
                                                    .getClients(
                                                      includeInactive: true,
                                                    );
                                        if (mounted && context.mounted) {
                                          await _load();
                                          if (context.mounted) {
                                            setDialogState(() {});
                                          }
                                        }
                                      } catch (error, stackTrace) {
                                        debugPrint(
                                          '[SpecialClientPage] Client update failed: '
                                          '$error\n$stackTrace',
                                        );
                                        if (mounted) {
                                          _showMessage(
                                            error.toString(),
                                            isError: true,
                                          );
                                        }
                                      }
                                    },
                                    itemBuilder:
                                        (_) => [
                                          const PopupMenuItem(
                                            value: 'edit',
                                            child: Text('Editar'),
                                          ),
                                          PopupMenuItem(
                                            value:
                                                client.isActive
                                                    ? 'archive'
                                                    : 'restore',
                                            child: Text(
                                              client.isActive
                                                  ? 'Archivar'
                                                  : 'Reactivar',
                                            ),
                                          ),
                                        ],
                                  ),
                                );
                              },
                            ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('CERRAR'),
                    ),
                    ElevatedButton.icon(
                      onPressed: () async {
                        final client = await _showClientForm();
                        if (client == null) return;
                        try {
                          if (_staffAdapter case final adapter?) {
                            await adapter.saveClient(client);
                            clients = (await adapter.load()).clients;
                          } else {
                            await _clientRepository.saveClient(client);
                            clients = await _clientRepository.getClients(
                              includeInactive: true,
                            );
                          }
                          if (mounted && context.mounted) {
                            await _load();
                            if (context.mounted) {
                              setDialogState(() {});
                            }
                          }
                        } catch (error, stackTrace) {
                          debugPrint(
                            '[SpecialClientPage] Could not save client: $error\n$stackTrace',
                          );
                          if (mounted) {
                            _showMessage(
                              'No se pudo guardar el cliente: $error',
                              isError: true,
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.person_add_alt_1),
                      label: const Text('AGREGAR'),
                    ),
                  ],
                ),
          ),
    );
  }

  Future<void> _addProduct(ProductEntity product) async {
    if (_isSaving) return;
    if (!_canConsume) {
      _showMessage('No tienes permiso para anotar consumos.', isError: true);
      return;
    }
    if (_selectedKey == null || product.id == null) {
      _showMessage(
        'Selecciona un cliente antes de agregar productos.',
        isError: true,
      );
      return;
    }
    if (_unsavedDrafts.containsKey(_selectedKey)) {
      _showMessage(
        'Hay un borrador sin confirmar. Recupéralo o revísalo antes de editar.',
        isError: true,
      );
      return;
    }
    if (!_prefs.allowNegativeStockSales && _availableStock(product) <= 0) {
      _showMessage(
        'Existencias insuficientes: ${product.name}.',
        isError: true,
      );
      return;
    }
    final index = _items.indexWhere((item) => item.productId == product.id);
    setState(() {
      if (index >= 0) {
        _items[index].quantity += 1;
      } else {
        _items.add(
          SaleItemEntity(
            productId: product.id,
            productCloudId: product.cloudId,
            productName: product.name,
            price: product.price,
          ),
        );
      }
    });
    await _saveAccount();
  }

  Future<void> _changeQuantity(int index, int delta) async {
    if (_isSaving) return;
    if (_selectedKey != null && _unsavedDrafts.containsKey(_selectedKey)) {
      _showMessage(
        'Hay un borrador sin confirmar. Recupéralo o revísalo antes de editar.',
        isError: true,
      );
      return;
    }
    if (!_canConsume) {
      _showMessage('No tienes permiso para anotar consumos.', isError: true);
      return;
    }
    if (index < 0 || index >= _items.length) return;
    final item = _items[index];
    if (delta > 0 &&
        !_prefs.allowNegativeStockSales &&
        item.productId != null) {
      final product =
          _products.where((entry) => entry.id == item.productId).firstOrNull;
      if (product == null || _availableStock(product) <= 0) {
        _showMessage(
          'Existencias insuficientes: ${item.productName}.',
          isError: true,
        );
        return;
      }
    }
    setState(() {
      item.quantity += delta;
      if (item.quantity <= 0) _items.removeAt(index);
    });
    await _saveAccount();
  }

  Future<void> _saveAccount() async {
    final key = _selectedKey;
    final name = _selectedName;
    if (key == null || name == null) return;
    setState(() => _isSaving = true);
    final draft = _itemsToMap(_items);
    var serverConfirmed = false;
    var reviewRequired = false;
    try {
      final staffAdapter = _staffAdapter;
      if (_useVersionedAccount) {
        final checkpoint = _accountCheckpoints[key];
        if (checkpoint == null) {
          throw StateError(
            'Consulta la versión actual de la cuenta antes de guardar.',
          );
        }
        final queue = await _versionedAccount();
        final result = await queue.save(
          session: staffAdapter!.capture(),
          checkpoint: checkpoint,
          clientName: name,
          items: draft,
        );
        if (result.status != 'applied' || result.checkpoint == null) {
          reviewRequired = result.status == 'review_required';
          _personalChanges = await queue.changes(staffAdapter.capture());
          throw StateError(
            'La cuenta cambió mientras la editabas. El borrador quedó para revisión manual.',
          );
        }
        _accountCheckpoints[key] = result.checkpoint!;
        serverConfirmed = true;
        _personalChanges = await queue.changes(staffAdapter.capture());
      } else if (staffAdapter != null) {
        await staffAdapter.saveAccount(
          clientKey: key,
          clientName: name,
          items: draft,
        );
        serverConfirmed = true;
      } else {
        await _clientRepository.saveAccount(
          clientKey: key,
          clientName: name,
          items: draft,
        );
        serverConfirmed = true;
      }
      _unsavedDrafts.remove(key);
      if (_items.isEmpty) {
        _openAccounts.remove(key);
      } else {
        _openAccounts[key] = PersonalCustomerAccount(
          clientKey: key,
          clientName: name,
          items: draft,
        );
      }
      final Map<int, double> reserved;
      if (staffAdapter == null) {
        await _reservations.setCustomerReservation(key, _items);
        reserved = await _salesRepository.getReservedQuantities();
      } else {
        reserved = _staffReservedQuantities(_openAccounts.values, _products);
      }
      if (mounted) {
        setState(() {
          _reservedStock = reserved;
          _isSaving = false;
        });
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not save open account: $error\n$stackTrace',
      );
      if (!serverConfirmed) {
        _unsavedDrafts[key] = draft;
        if (_useVersionedAccount) {
          if (reviewRequired) {
            await _load();
          } else {
            try {
              _personalChanges = await (await _versionedAccount()).changes(
                _staffAdapter!.capture(),
              );
            } catch (changesError, changesStackTrace) {
              debugPrint(
                '[SpecialClientPage] Could not refresh account changes: '
                '$changesError\n$changesStackTrace',
              );
            }
          }
        }
      }
      if (mounted) {
        setState(() => _isSaving = false);
        _showMessage(
          serverConfirmed
              ? 'El consumo se guardó, pero no se pudo actualizar la pantalla: $error.'
              : 'No se pudo confirmar el consumo: $error. El borrador se conservó; revisa el estado antes de reintentar.',
          isError: true,
        );
      }
    }
  }

  Future<void> _showConsumption() async {
    if (_items.isEmpty) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setSheetState) => SafeArea(
                  child: SizedBox(
                    height: MediaQuery.of(context).size.height * 0.65,
                    child: Column(
                      children: [
                        ListTile(
                          title: Text('CONSUMO · ${_selectedName ?? ''}'),
                          subtitle: Text(
                            '${_items.length} productos · \$${_total.toStringAsFixed(2)}',
                          ),
                        ),
                        Expanded(
                          child: ListView.builder(
                            itemCount: _items.length,
                            itemBuilder: (context, index) {
                              final item = _items[index];
                              return ListTile(
                                title: Text(item.productName),
                                subtitle: Text(
                                  '\$${item.price.toStringAsFixed(2)} c/u',
                                ),
                                trailing: SizedBox(
                                  width: 150,
                                  child: Row(
                                    children: [
                                      IconButton(
                                        onPressed: () async {
                                          await _changeQuantity(index, -1);
                                          if (context.mounted) {
                                            setSheetState(() {});
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.remove_circle_outline,
                                        ),
                                      ),
                                      Text(item.quantity.toInt().toString()),
                                      IconButton(
                                        onPressed: () async {
                                          await _changeQuantity(index, 1);
                                          if (context.mounted) {
                                            setSheetState(() {});
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.add_circle_outline,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ),
    );
  }

  Future<void> _transferAccount() async {
    final clientKey = _selectedKey;
    final clientName = _selectedName;
    if (!_canTransfer || clientKey == null || clientName == null) return;
    if (_unsavedDrafts.containsKey(clientKey)) {
      _showMessage(
        'Hay un borrador sin confirmar. Revísalo antes de pasar la cuenta.',
        isError: true,
      );
      return;
    }
    if (_transferTargets.isEmpty) {
      _showMessage(
        'No hay otro personal activo con acceso a Cuenta personal.',
        isError: true,
      );
      return;
    }
    final target = await showDialog<StaffPersonalAccountTarget>(
      context: context,
      builder:
          (context) => SimpleDialog(
            title: Text('PASAR CUENTA · $clientName'),
            children: [
              for (final person in _transferTargets)
                ListTile(
                  leading: const Icon(Icons.swap_horiz),
                  title: Text(person.fullName),
                  subtitle: Text('@${person.username} · ${person.jobTitle}'),
                  onTap: () => Navigator.pop(context, person),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('CANCELAR'),
              ),
            ],
          ),
    );
    if (!mounted || target == null) return;
    setState(() => _isSaving = true);
    try {
      await _staffAdapter!.transferAccount(
        clientKey: clientKey,
        targetActorId: target.userId,
      );
      if (!mounted) return;
      setState(() {
        _selectedKey = null;
        _selectedName = null;
        _items = [];
      });
      await _load();
      if (mounted) {
        _showMessage('Cuenta pasada a ${target.fullName}.');
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not transfer customer account: '
        '$error\n$stackTrace',
      );
      if (mounted) {
        setState(() => _isSaving = false);
        _showMessage('No se pudo pasar la cuenta: $error', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<(double, String)?> _paymentDialog(double total) async {
    var method = 'Efectivo';
    var paid = total;
    final controller = TextEditingController(text: total.toStringAsFixed(2));
    final route = DialogRoute<(double, String)>(
      context: context,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setDialogState) => AlertDialog(
                  title: const Text('CERRAR CUENTA'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Total: \$${total.toStringAsFixed(2)}'),
                      const SizedBox(height: 12),
                      DropdownButton<String>(
                        value: method,
                        isExpanded: true,
                        items: const [
                          DropdownMenuItem(
                            value: 'Efectivo',
                            child: Text('Efectivo'),
                          ),
                          DropdownMenuItem(
                            value: 'Tarjeta',
                            child: Text('Tarjeta'),
                          ),
                          DropdownMenuItem(
                            value: 'Transferencia',
                            child: Text('Transferencia'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setDialogState(() {
                            method = value;
                            paid = total;
                            controller.text = total.toStringAsFixed(2);
                          });
                        },
                      ),
                      if (method == 'Efectivo')
                        TextField(
                          controller: controller,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Recibido',
                          ),
                          onTap: () {
                            controller.clear();
                            setDialogState(() => paid = 0);
                          },
                          onChanged:
                              (value) => setDialogState(() {
                                final amount = double.tryParse(value);
                                paid =
                                    amount != null && amount.isFinite
                                        ? amount
                                        : 0;
                              }),
                        ),
                      if (paid < total)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Text(
                            'El monto recibido no cubre el total.',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      if (method == 'Efectivo' && paid >= total)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Cambio: \$${(paid - total).toStringAsFixed(2)}',
                            style: const TextStyle(color: Colors.greenAccent),
                          ),
                        ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('CANCELAR'),
                    ),
                    ElevatedButton(
                      onPressed:
                          paid < total
                              ? null
                              : () => Navigator.pop(context, (paid, method)),
                      child: const Text('COBRAR'),
                    ),
                  ],
                ),
          ),
    );
    try {
      return await Navigator.of(context, rootNavigator: true).push(route);
    } finally {
      await route.completed;
      controller.dispose();
    }
  }

  Future<void> _checkout() async {
    if (_isSaving || _selectedKey == null || _items.isEmpty) return;
    if (_unsavedDrafts.containsKey(_selectedKey)) {
      _showMessage(
        'Hay un borrador sin confirmar. Recupéralo o revísalo antes de cobrar.',
        isError: true,
      );
      return;
    }
    if (!_canCharge) {
      _showMessage(
        'No tienes permiso para cobrar cuentas personales.',
        isError: true,
      );
      return;
    }
    if (_pendingCheckout != null) {
      _showMessage(
        'Hay un cobro pendiente. Recupéralo antes de cobrar otra cuenta.',
        isError: true,
      );
      return;
    }
    if (_items.any((item) => item.productId == null)) {
      _showMessage(
        'Hay productos del consumo que no están disponibles en este dispositivo. '
        'Sincroniza el inventario antes de cerrar la cuenta.',
        isError: true,
      );
      return;
    }
    final total = _total;
    final session = widget.staffIntegration ? _staffAdapter!.capture() : null;
    final payment = await _paymentDialog(total);
    if (payment == null || !mounted) return;
    setState(() => _isSaving = true);
    final items = List<SaleItemEntity>.from(_items);
    final customerKey = _selectedKey!;
    final customerName = _selectedName ?? '';
    try {
      if (widget.staffIntegration) {
        final checkoutItems = _itemsToMap(items);
        final localSaleId =
            _useVersionedAccount
                ? await _staffCheckout!.checkoutVersioned(
                  session: session!,
                  snapshotId:
                      _accountCheckpoints[customerKey]?.snapshotId ??
                      (throw StateError(
                        'Consulta la versión actual antes de cobrar.',
                      )),
                  clientKey: customerKey,
                  clientName: customerName,
                  accountItems: checkoutItems,
                  paymentMethod: payment.$2,
                  total: total,
                  paid: payment.$1,
                )
                : await _staffCheckout!.checkout(
                  session: session!,
                  clientKey: customerKey,
                  clientName: customerName,
                  accountItems: checkoutItems,
                  paymentMethod: payment.$2,
                  total: total,
                  paid: payment.$1,
                );
        if (!mounted) return;
        setState(() {
          _items = [];
          _openAccounts.remove(customerKey);
          _accountCheckpoints.remove(customerKey);
          _unsavedDrafts.remove(customerKey);
          _selectedKey = null;
          _selectedName = null;
          _pendingCheckout = null;
        });
        _ticket.showPreviewSheet(
          context: context,
          items: items,
          total: total,
          paid: payment.$1,
          paymentMethod: payment.$2,
          saleType: 'Cuenta personal · $customerName',
        );
        await _load();
        if (mounted) _showMessage('Cuenta cobrada. Venta local #$localSaleId.');
        return;
      }
      await _salesRepository.saveSale(
        items: items,
        total: total,
        paid: payment.$1,
        paymentMethod: payment.$2,
        saleType: 'Cuenta personal · $customerName',
        origin: SaleOrigin.personalAccount,
        customerKey: customerKey,
      );
      for (final item in items) {
        final product = _products.firstWhere(
          (product) => product.id == item.productId,
        );
        await _productRepository.decreaseStock(product, item.quantity);
      }
      await _clientRepository.saveAccount(
        clientKey: customerKey,
        clientName: customerName,
        items: const [],
      );
      await _reservations.setCustomerReservation(customerKey, const []);
      if (!mounted) return;
      setState(() {
        _items = [];
        _openAccounts.remove(customerKey);
        _selectedKey = null;
        _selectedName = null;
      });
      _ticket.showPreviewSheet(
        context: context,
        items: items,
        total: total,
        paid: payment.$1,
        paymentMethod: payment.$2,
        saleType: 'Cuenta personal · $customerName',
      );
      await _load();
    } catch (error, stackTrace) {
      debugPrint(
        '[SpecialClientPage] Could not close customer account: $error\n$stackTrace',
      );
      if (widget.staffIntegration && session != null) {
        try {
          final pending = await _staffCheckout!.pending(session);
          if (mounted) setState(() => _pendingCheckout = pending);
        } catch (pendingError, pendingStackTrace) {
          debugPrint(
            '[SpecialClientPage] Could not refresh pending checkout: '
            '$pendingError\n$pendingStackTrace',
          );
        }
      }
      if (mounted) {
        _showMessage('No se pudo cerrar la cuenta: $error', isError: true);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final selected =
        _customerOptions
            .where((option) => option.key == _selectedKey)
            .firstOrNull;
    final products = _visibleProducts;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'CUENTA PERSONAL',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.1),
        ),
        actions: [
          if (_pendingCheckout != null && _canCharge)
            IconButton(
              tooltip: 'Recuperar cobro pendiente',
              onPressed: _isSaving ? null : _recoverPendingCheckout,
              icon: const Icon(Icons.cloud_sync_outlined),
            ),
          if (_useVersionedAccount &&
              (_personalChanges.isNotEmpty || _remoteReviews.isNotEmpty))
            IconButton(
              tooltip: 'Revisión manual de cambios',
              onPressed: _isSaving ? null : _showPersonalChanges,
              icon: const Icon(Icons.rule_folder_outlined),
            ),
          if (_canOpen)
            IconButton(
              tooltip: 'Administrar clientes',
              onPressed: _manageClients,
              icon: const Icon(Icons.manage_accounts_outlined),
            ),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _isLoading || _isSaving ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body:
          _isLoading && !_hasLoaded
              ? Center(child: CircularProgressIndicator(color: primary))
              : !_hasLoaded
              ? Center(
                child: TextButton(
                  onPressed: _load,
                  child: const Text('No se pudo cargar. Intentar de nuevo'),
                ),
              )
              : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _isSaving ? null : _chooseCustomer,
                            icon: Icon(
                              selected?.key.startsWith('player:') == true
                                  ? Icons.sports_esports
                                  : Icons.person_search,
                            ),
                            label: Text(
                              selected?.name ?? 'SELECCIONAR JUGADOR O CLIENTE',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_canOpen)
                          IconButton.filledTonal(
                            tooltip: 'Agregar cliente',
                            onPressed: () async {
                              final client = await _showClientForm();
                              if (client == null) return;
                              try {
                                if (_staffAdapter case final adapter?) {
                                  await adapter.saveClient(client);
                                } else {
                                  await _clientRepository.saveClient(client);
                                }
                                await _load();
                                if (mounted) _showMessage('Cliente guardado.');
                              } catch (error, stackTrace) {
                                debugPrint(
                                  '[SpecialClientPage] Could not save client: $error\n$stackTrace',
                                );
                                if (mounted) {
                                  _showMessage(
                                    'No se pudo guardar el cliente: $error',
                                    isError: true,
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.person_add_alt_1),
                          ),
                      ],
                    ),
                  ),
                  if (selected != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _unsavedDrafts.containsKey(_selectedKey)
                              ? 'BORRADOR LOCAL SIN CONFIRMAR · '
                                  '${_items.length} productos'
                              : _items.isEmpty
                              ? 'Sin consumo pendiente'
                              : 'CUENTA ABIERTA · ${_items.length} productos · '
                                  '\$${_total.toStringAsFixed(2)}',
                          style: TextStyle(
                            color:
                                _unsavedDrafts.containsKey(_selectedKey)
                                    ? Colors.orangeAccent
                                    : _items.isEmpty
                                    ? Colors.white54
                                    : Colors.greenAccent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        hintText: 'Buscar producto...',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child:
                        selected == null
                            ? const Center(
                              child: Text(
                                'Selecciona un cliente o jugador para iniciar su consumo.',
                              ),
                            )
                            : products.isEmpty
                            ? const Center(
                              child: Text('No hay productos disponibles.'),
                            )
                            : GridView.builder(
                              padding: const EdgeInsets.all(10),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 190,
                                    mainAxisSpacing: 10,
                                    crossAxisSpacing: 10,
                                    childAspectRatio: 0.9,
                                  ),
                              itemCount: products.length,
                              itemBuilder: (context, index) {
                                final product = products[index];
                                final quantity = _quantityFor(product.id);
                                final stockAvailable = _availableStock(product);
                                final shownStock =
                                    stockAvailable < 0 ? 0.0 : stockAvailable;
                                return GestureDetector(
                                  onTap:
                                      _canConsume
                                          ? () => _addProduct(product)
                                          : null,
                                  child: ProductSaleCard(
                                    product: product.copyWith(
                                      stock: shownStock,
                                    ),
                                    stockIsSaleUnits:
                                        widget.staffIntegration ||
                                        product.parentId != null,
                                    quantity: quantity,
                                    onAdd:
                                        _canConsume
                                            ? () => _addProduct(product)
                                            : () {},
                                    onRemove:
                                        _canConsume
                                            ? () {
                                              final itemIndex = _items
                                                  .indexWhere(
                                                    (item) =>
                                                        item.productId ==
                                                        product.id,
                                                  );
                                              if (itemIndex >= 0) {
                                                _changeQuantity(itemIndex, -1);
                                              }
                                            }
                                            : () {},
                                    showButtons: true,
                                    quantityControlsEnabled: _canConsume,
                                    allowOutOfStock:
                                        _prefs.allowNegativeStockSales,
                                  ),
                                );
                              },
                            ),
                  ),
                ],
              ),
      bottomNavigationBar:
          selected == null || _items.isEmpty
              ? null
              : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'TOTAL',
                              style: TextStyle(color: Colors.white54),
                            ),
                            Text(
                              '\$${_total.toStringAsFixed(2)}',
                              style: const TextStyle(
                                color: Colors.greenAccent,
                                fontWeight: FontWeight.bold,
                                fontSize: 20,
                              ),
                            ),
                          ],
                        ),
                      ),
                      OutlinedButton(
                        onPressed: _showConsumption,
                        child: Text('CONSUMO (${_items.length})'),
                      ),
                      const SizedBox(width: 8),
                      if (_canCharge)
                        ElevatedButton.icon(
                          onPressed:
                              _isSaving ||
                                      _unsavedDrafts.containsKey(_selectedKey)
                                  ? null
                                  : _checkout,
                          icon:
                              _isSaving
                                  ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                  : const Icon(Icons.point_of_sale),
                          label: const Text('COBRAR'),
                        ),
                      if (widget.staffIntegration && _canTransfer)
                        ElevatedButton.icon(
                          onPressed:
                              _isSaving ||
                                      _unsavedDrafts.containsKey(_selectedKey)
                                  ? null
                                  : _transferAccount,
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('PASAR CUENTA'),
                        ),
                    ],
                  ),
                ),
              ),
    );
  }
}
