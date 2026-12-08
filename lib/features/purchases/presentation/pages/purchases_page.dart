import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/business_logo_loader.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../inventory/data/repositories/product_repository.dart';
import '../../../inventory/domain/entities/product_entity.dart';
import '../../../inventory/presentation/pages/inventory_page.dart';
import '../../data/repositories/purchases_repository.dart';
import '../../data/repositories/staff_purchases_admin_adapter.dart';
import '../../domain/entities/provider_entity.dart';
import '../../domain/entities/purchase_entity.dart';
import '../../domain/entities/purchase_payment_terms.dart';
import '../../domain/entities/staff_purchase.dart';
import '../widgets/purchase_payment_dialog.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/empty_state.dart';
import '../../../../core/widgets/admin_pin_dialog.dart';
import '../../../auth/domain/staff_access.dart';

class PurchasesPage extends StatefulWidget {
  const PurchasesPage({
    super.key,
    this.staffIntegration = false,
    this.staffModules,
  });

  final bool staffIntegration;
  final Set<StaffModule>? staffModules;

  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

enum _PurchaseSection { record, providers, history }

class _PurchasesPageState extends State<PurchasesPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late final List<_PurchaseSection> _sections;
  final _repo = PurchasesRepository();
  final _productRepo = ProductRepository();
  final _prefs = PreferencesService();

  List<ProviderEntity> _providers = [];
  List<ProductEntity> _products = [];
  List<Map<String, dynamic>> _history = [];
  bool _isLoading = true;
  RealtimeChannel? _providersChannel;
  RealtimeChannel? _purchasesChannel;
  final StaffPurchasesAdminAdapter _staffAdapter = StaffPurchasesAdminAdapter();

  @override
  void initState() {
    super.initState();
    _sections = [
      if (_hasAccess(StaffModule.purchasesRecord)) _PurchaseSection.record,
      if (_hasAccess(StaffModule.purchasesManageProviders) ||
          _hasAccess(StaffModule.purchasesArchiveProviders))
        _PurchaseSection.providers,
      if (_hasAccess(StaffModule.purchasesHistory)) _PurchaseSection.history,
    ];
    _tabs = TabController(length: _sections.length, vsync: this);
    _load();
    if (!widget.staffIntegration) _subscribeToChanges();
  }

  bool _hasAccess(StaffModule module) {
    if (!widget.staffIntegration) return true;
    final granted = widget.staffModules;
    return granted == null ||
        granted.contains(StaffModule.purchases) ||
        granted.contains(module);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _providersChannel?.unsubscribe();
    _purchasesChannel?.unsubscribe();
    super.dispose();
  }

  /// Escucha cambios en `providers` y `purchases` para reflejar en tiempo real
  /// lo que pasa en otro dispositivo (celular <-> exe). Filtra por `billar_id`.
  void _subscribeToChanges() {
    final billarId = _prefs.billarId;
    if (billarId.isEmpty) return;

    _providersChannel = Supabase.instance.client
        .channel('public:providers')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'providers',
          callback: (payload) async {
            final newRecord = payload.newRecord;
            if (newRecord.isEmpty) return;
            if (newRecord['billar_id']?.toString() != billarId) return;
            debugPrint(
              '[PurchasesPage] Realtime cambio en providers: $newRecord',
            );
            await _load();
          },
        )
        .subscribe((status, [error]) {
          debugPrint(
            '[PurchasesPage] Realtime providers status: $status error: $error',
          );
        });

    _purchasesChannel = Supabase.instance.client
        .channel('public:purchases')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'purchases',
          callback: (payload) async {
            final newRecord = payload.newRecord;
            if (newRecord.isEmpty) return;
            if (newRecord['billar_id']?.toString() != billarId) return;
            debugPrint(
              '[PurchasesPage] Realtime cambio en purchases: $newRecord',
            );
            await _load();
          },
        )
        .subscribe((status, [error]) {
          debugPrint(
            '[PurchasesPage] Realtime purchases status: $status error: $error',
          );
        });
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    if (widget.staffIntegration) {
      final data = await _staffAdapter.load(staffModules: widget.staffModules);
      if (mounted) {
        setState(() {
          _providers = data.providers;
          _products = data.products;
          _history = data.history;
          _isLoading = false;
        });
      }
      return;
    }
    final p = await _repo.getProviders();
    final pr = await _productRepo.getAll();
    final h = await _repo.getHistory();
    if (mounted) {
      setState(() {
        _providers = p;
        _products = pr;
        _history = h;
        _isLoading = false;
      });
    }
  }

  static const Color _headerColor = Color(0xFFFB8C00);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'COMPRAS',
          style: TextStyle(color: _headerColor, fontWeight: FontWeight.bold),
        ),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: _headerColor,
          unselectedLabelColor: Colors.white38,
          indicatorColor: _headerColor,
          tabs: [
            for (final section in _sections)
              Tab(
                text: switch (section) {
                  _PurchaseSection.record => 'NUEVA COMPRA',
                  _PurchaseSection.providers => 'PROVEEDORES',
                  _PurchaseSection.history => 'HISTORIAL',
                },
              ),
          ],
        ),
      ),
      body:
          _isLoading
              ? const Center(
                child: CircularProgressIndicator(color: _headerColor),
              )
              : TabBarView(
                controller: _tabs,
                children: [
                  for (final section in _sections)
                    switch (section) {
                      _PurchaseSection.record => _NewPurchaseTab(
                        providers: _providers,
                        products: _products,
                        onSaved: _load,
                        onRecord:
                            widget.staffIntegration
                                ? _staffAdapter.record
                                : null,
                        canChoosePaymentTerms: _hasAccess(
                          StaffModule.purchasesPaymentTerms,
                        ),
                      ),
                      _PurchaseSection.providers => _ProvidersTab(
                        providers: _providers,
                        products: _products,
                        repo: _repo,
                        onChanged: _load,
                        canManageProviders: _hasAccess(
                          StaffModule.purchasesManageProviders,
                        ),
                        canArchiveProviders: _hasAccess(
                          StaffModule.purchasesArchiveProviders,
                        ),
                        canManagePaymentTerms: _hasAccess(
                          StaffModule.purchasesPaymentTerms,
                        ),
                        getProviderProductIds:
                            widget.staffIntegration
                                ? _staffAdapter.providerProductIds
                                : null,
                        onSaveProvider:
                            widget.staffIntegration
                                ? (provider, productIds) =>
                                    _staffAdapter.saveProvider(
                                      provider,
                                      productIds,
                                      includePaymentTerms: _hasAccess(
                                        StaffModule.purchasesPaymentTerms,
                                      ),
                                    )
                                : null,
                        onArchiveProvider:
                            widget.staffIntegration
                                ? _staffAdapter.archiveProvider
                                : null,
                      ),
                      _PurchaseSection.history => _HistoryTab(
                        history: _history,
                        onPurchaseCancelled:
                            widget.staffIntegration ? null : _load,
                        canInspect: !widget.staffIntegration,
                      ),
                    },
                ],
              ),
    );
  }
}

class _NewPurchaseTab extends StatefulWidget {
  final List<ProviderEntity> providers;
  final List<ProductEntity> products;
  final VoidCallback onSaved;
  final Future<StaffPurchaseReceipt> Function(PurchaseEntity)? onRecord;
  final bool canChoosePaymentTerms;
  const _NewPurchaseTab({
    required this.providers,
    required this.products,
    required this.onSaved,
    this.onRecord,
    this.canChoosePaymentTerms = true,
  });

  @override
  State<_NewPurchaseTab> createState() => _NewPurchaseTabState();
}

class _CartItem {
  final ProductEntity product;
  double quantity;
  double? cost;
  _CartItem({
    required this.product,
    required this.quantity,
    required this.cost,
  });
  double? get subtotal => cost == null ? null : quantity * cost!;
}

class _NewPurchaseTabState extends State<_NewPurchaseTab>
    with AutomaticKeepAliveClientMixin {
  final _repo = PurchasesRepository();
  final _refCtrl = TextEditingController();
  ProviderEntity? _provider;
  final List<_CartItem> _cart = [];
  bool _saving = false;

  // Mantiene vivo el carrito mientras se permanezca dentro del apartado de
  // compras (al cambiar de pestana NUEVA COMPRA/PROVEEDORES/HISTORIAL).
  @override
  bool get wantKeepAlive => true;

  final List<TextEditingController> _qtyControllers = [];
  final List<TextEditingController> _costControllers = [];

  // En compras SÍ se permite comprar por caja/cajetilla (para eso existe la
  // conversión automática caja->piezas en PurchasesRepository.savePurchase),
  // solo se excluyen las promociones (no tiene sentido comprar una promo).
  List<ProductEntity> get _purchaseProducts =>
      widget.products.where((p) => p.isPromo != 1).toList();

  @override
  void dispose() {
    _refCtrl.dispose();
    for (final c in _qtyControllers) {
      c.dispose();
    }
    for (final c in _costControllers) {
      c.dispose();
    }
    super.dispose();
  }

  double? _calcTotal() =>
      _cart.any((item) => item.cost == null)
          ? null
          : _cart.fold<double>(0, (a, c) => a + c.subtotal!);

  Future<void> _save() async {
    if (_saving) return;
    if (_cart.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agrega al menos un producto'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    if (_cart.any((item) => item.cost == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Ingresa un costo válido para cada producto.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final session =
          widget.onRecord == null
              ? SyncService().captureProviderSession()
              : null;
      final provider =
          _provider == null
              ? null
              : widget.providers
                  .where((provider) => provider.id == _provider!.id)
                  .firstOrNull;
      if (_provider != null && provider == null) {
        throw StateError(
          'El proveedor ya no está disponible; vuelve a seleccionarlo.',
        );
      }
      final reference = _refCtrl.text.toUpperCase();
      final items = List<PurchaseItemEntity>.unmodifiable(
        _cart.map(
          (c) => PurchaseItemEntity(
            productId: c.product.id!,
            productName: c.product.name,
            quantity: c.quantity,
            costPerUnit: c.cost!,
          ),
        ),
      );
      final total = items.fold<double>(0, (sum, item) => sum + item.subtotal);
      final payment = await showDialog<PurchasePaymentTerms>(
        context: context,
        builder:
            (_) => PurchasePaymentDialog(
              provider: provider,
              total: total,
              canChooseTerms: widget.canChoosePaymentTerms,
            ),
      );
      if (payment == null || !mounted) return;
      if (session != null) SyncService().requireProviderSession(session);
      final purchase = PurchaseEntity(
        providerId: provider?.id,
        reference: reference,
        cashSource: payment.legacyCashSource,
        paymentTerms: payment,
        items: items,
      );
      final StaffPurchaseReceipt? receipt =
          widget.onRecord == null ? null : await widget.onRecord!(purchase);
      final purchaseId =
          receipt?.purchaseId ??
          await _repo.savePurchase(
            purchase: purchase,
            expectedSession: session!,
          );
      if (!mounted) return;

      final itemsForPdf =
          items
              .map(
                (c) => _PurchasePdfItem(
                  name: c.productName,
                  quantity: c.quantity,
                  cost: c.costPerUnit,
                  subtotal: c.subtotal,
                ),
              )
              .toList();
      final oldControllers = [..._qtyControllers, ..._costControllers];
      setState(() {
        _refCtrl.clear();
        _provider = null;
        _qtyControllers.clear();
        _costControllers.clear();
        _cart.clear();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final controller in oldControllers) {
          controller.dispose();
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            receipt == null
                ? 'Compra guardada localmente y stock actualizado. La sincronización queda pendiente.'
                : 'Compra confirmada con el servidor.',
          ),
          backgroundColor: Colors.green,
        ),
      );
      try {
        final header =
            receipt == null
                ? await _repo.getPurchaseHeader(purchaseId, session: session!)
                : Map<String, dynamic>.from(receipt.json['purchase'] as Map);
        if (!mounted) return;
        await _showPurchasePdf(
          context: context,
          purchaseId: purchaseId,
          providerName: provider?.name ?? 'SIN PROVEEDOR',
          reference: reference,
          items: itemsForPdf,
          total: total,
          createdBy: (header['created_by'] ?? '').toString(),
          paymentDescription: _purchasePaymentDescription(header),
        );
      } catch (error, stackTrace) {
        debugPrint(
          '[Compras] Comprobante de compra guardada no disponible: $error\n$stackTrace',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'La compra se guardó. No se pudo mostrar el comprobante; puedes reimprimirlo desde el historial.',
              ),
            ),
          );
        }
        if (mounted) widget.onSaved();
      }
    } catch (error, stackTrace) {
      debugPrint(
        '[Compras] No se pudo confirmar la compra: $error\n$stackTrace',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('No se pudo registrar la compra: $error'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _addToCart(ProductEntity p) {
    final existing = _cart.where((c) => c.product.id == p.id).firstOrNull;
    if (existing != null) {
      setState(() => existing.quantity++);
      final idx = _cart.indexOf(existing);
      _qtyControllers[idx].text = existing.quantity.toStringAsFixed(
        existing.quantity == existing.quantity.toInt() ? 0 : 2,
      );
      return;
    }
    final item = _CartItem(product: p, quantity: 1, cost: p.costOrNull);
    setState(() {
      _cart.add(item);
      _qtyControllers.add(
        TextEditingController(text: item.quantity.toStringAsFixed(0)),
      );
      _costControllers.add(
        TextEditingController(text: item.cost?.toStringAsFixed(2) ?? ''),
      );
    });
  }

  void _removeFromCart(int index) {
    final quantityController = _qtyControllers[index];
    final costController = _costControllers[index];
    setState(() {
      _qtyControllers.removeAt(index);
      _costControllers.removeAt(index);
      _cart.removeAt(index);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      quantityController.dispose();
      costController.dispose();
    });
  }

  void _updateQty(int index, double v) {
    setState(() => _cart[index].quantity = v > 0 ? v : 1);
  }

  void _updateCost(int index, String value) {
    final parsed = double.tryParse(value);
    setState(
      () => _cart[index].cost =
          parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null,
    );
  }

  void _selectAll(TextEditingController controller) {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }

  Future<void> _openProductPicker() async {
    final searchCtrl = TextEditingController();
    var filtered = List<ProductEntity>.from(_purchaseProducts);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final primary = Theme.of(ctx).colorScheme.primary;
        return StatefulBuilder(
          builder: (ctx2, ss) {
            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.7,
              maxChildSize: 0.95,
              builder:
                  (_, ctrl) => Padding(
                    padding: EdgeInsets.only(
                      bottom: MediaQuery.of(ctx2).viewInsets.bottom,
                      left: 16,
                      right: 16,
                      top: 16,
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'AGREGAR PRODUCTOS',
                          style: TextStyle(
                            color: primary,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            letterSpacing: 1,
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: primary,
                              side: BorderSide(
                                color: primary.withValues(alpha: 0.5),
                              ),
                            ),
                            icon: const Icon(Icons.add_box_outlined),
                            label: const Text(
                              'NUEVO PRODUCTO',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            onPressed: () async {
                              // Cerrar el picker y abrir el formulario de crear producto.
                              Navigator.of(ctx).pop();
                              await showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: const Color(0xFF1A1A1A),
                                shape: const RoundedRectangleBorder(
                                  borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(25),
                                  ),
                                ),
                                builder:
                                    (_) => ProductFormSheet(
                                      product: null,
                                      onSaved: () {
                                        Navigator.of(context).pop();
                                        widget.onSaved();
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text('Producto creado'),
                                            backgroundColor: Colors.green,
                                          ),
                                        );
                                      },
                                    ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: searchCtrl,
                          onChanged: (q) {
                            ss(() {
                              final text = q.toLowerCase();
                              filtered =
                                  _purchaseProducts
                                      .where(
                                        (p) =>
                                            p.name.toLowerCase().contains(text),
                                      )
                                      .toList();
                            });
                          },
                          style: const TextStyle(color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'Buscar producto...',
                            hintStyle: const TextStyle(color: Colors.white24),
                            prefixIcon: const Icon(
                              Icons.search,
                              color: Colors.white38,
                            ),
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.05),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Expanded(
                          child:
                              filtered.isEmpty
                                  ? const Center(
                                    child: Text(
                                      'Sin coincidencias',
                                      style: TextStyle(color: Colors.white24),
                                    ),
                                  )
                                  : ListView.builder(
                                    controller: ctrl,
                                    itemCount: filtered.length,
                                    itemBuilder: (_, i) {
                                      final p = filtered[i];
                                      final inCart = _cart.any(
                                        (c) => c.product.id == p.id,
                                      );
                                      return ListTile(
                                        leading: CircleAvatar(
                                          backgroundColor: primary.withValues(
                                            alpha: 0.15,
                                          ),
                                          child: Text(
                                            p.name
                                                .substring(0, 1)
                                                .toUpperCase(),
                                            style: TextStyle(
                                              color: primary,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                        title: Text(
                                          p.name,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '${widget.onRecord == null ? 'Stock: ${p.stock.toStringAsFixed(0)}  |  ' : ''}'
                                          '${p.costOrNull == null ? 'Costo anterior no disponible' : 'Costo: \$${p.cost.toStringAsFixed(2)}'}',
                                          style: const TextStyle(
                                            color: Colors.white38,
                                            fontSize: 11,
                                          ),
                                        ),
                                        trailing: ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                inCart ? Colors.green : primary,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                            ),
                                          ),
                                          onPressed: () {
                                            _addToCart(p);
                                            ss(() {});
                                            if (_cart
                                                    .where(
                                                      (c) =>
                                                          c.product.id == p.id,
                                                    )
                                                    .length ==
                                                1) {
                                              Navigator.of(ctx).pop();
                                            }
                                          },
                                          child: Text(
                                            inCart ? '+' : 'Agregar',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                        ),
                      ],
                    ),
                  ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        // Header
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [primary.withValues(alpha: 0.12), Colors.transparent],
            ),
            border: const Border(bottom: BorderSide(color: Colors.white10)),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<ProviderEntity>(
                      initialValue: _provider,
                      dropdownColor: const Color(0xFF1A1A1A),
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'Proveedor (opcional)',
                        labelStyle: const TextStyle(
                          color: Colors.white38,
                          fontSize: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.05),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      items:
                          widget.providers
                              .map(
                                (p) => DropdownMenuItem(
                                  value: p,
                                  child: Text(p.name),
                                ),
                              )
                              .toList(),
                      onChanged: (v) => setState(() => _provider = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _refCtrl,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [_UpperCaseFormatter()],
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'Referencia / Factura',
                        labelStyle: const TextStyle(
                          color: Colors.white38,
                          fontSize: 12,
                        ),
                        prefixIcon: const Icon(
                          Icons.receipt,
                          color: Colors.white38,
                          size: 18,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.05),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                widget.canChoosePaymentTerms
                    ? 'La forma de pago y el origen del efectivo se eligen al confirmar la compra.'
                    : 'El registro se hará de contado y se cargará a caja.',
                style: const TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ],
          ),
        ),
        // Toolbar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.shopping_cart,
                color: primary.withValues(alpha: 0.7),
                size: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                'CARRITO (${_cart.length})',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white38,
                  fontSize: 12,
                  letterSpacing: 1,
                  fontWeight: FontWeight.bold,
                ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                ),
                icon: const Icon(Icons.add, size: 16, color: Colors.white),
                label: const Text(
                  'AGREGAR PRODUCTO',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: _openProductPicker,
              ),
            ],
          ),
        ),
        const Divider(color: Colors.white10, height: 1),
        // Tabla carrito
        Expanded(
          child:
              _cart.isEmpty
                  ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.shopping_basket_outlined,
                          color: Colors.white.withValues(alpha: 0.08),
                          size: 72,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'CARRITO VACIO',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.2),
                            fontSize: 14,
                            letterSpacing: 2,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Presiona "Agregar Producto" para empezar',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.15),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  )
                  : Column(
                    children: [
                      // Encabezados tabla
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        color: Colors.white.withValues(alpha: 0.02),
                        child: Row(
                          children: [
                            const Expanded(
                              flex: 4,
                              child: Text(
                                'PRODUCTO',
                                style: TextStyle(
                                  color: Colors.white30,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                            const Expanded(
                              flex: 2,
                              child: Text(
                                'CANT',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white30,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                            const Expanded(
                              flex: 2,
                              child: Text(
                                'COSTO',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white30,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                            const Expanded(
                              flex: 2,
                              child: Text(
                                'SUBTOTAL',
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: Colors.white30,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                            const SizedBox(width: 36),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          itemCount: _cart.length,
                          itemBuilder: (_, i) {
                            final item = _cart[i];
                            final quantityField = TextField(
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.05),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                              ),
                              controller: _qtyControllers[i],
                              onTap: () => _selectAll(_qtyControllers[i]),
                              onChanged:
                                  (v) => _updateQty(i, double.tryParse(v) ?? 1),
                            );
                            final costField = TextField(
                              key: ValueKey('purchase-cost-${item.product.id}'),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                              decoration: InputDecoration(
                                prefixText: '\$',
                                prefixStyle: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 10,
                                ),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: 0.05),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide.none,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                              ),
                              controller: _costControllers[i],
                              onTap: () => _selectAll(_costControllers[i]),
                              onChanged: (v) => _updateCost(i, v),
                            );
                            final subtotal = Text(
                              item.subtotal == null
                                  ? '--'
                                  : '\$${item.subtotal!.toStringAsFixed(2)}',
                              textAlign: TextAlign.right,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.greenAccent,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            );
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.05),
                                  ),
                                ),
                              ),
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  final name = Text(
                                    item.product.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  );
                                  final deleteButton = SizedBox(
                                    width: 36,
                                    child: IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        color: Colors.redAccent,
                                        size: 18,
                                      ),
                                      onPressed: () => _removeFromCart(i),
                                      padding: EdgeInsets.zero,
                                    ),
                                  );
                                  if (constraints.maxWidth < 420) {
                                    return Column(
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(child: name),
                                            deleteButton,
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Text(
                                                    'CANTIDAD',
                                                    style: TextStyle(
                                                      color: Colors.white30,
                                                      fontSize: 9,
                                                    ),
                                                  ),
                                                  quantityField,
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  const Text(
                                                    'COSTO',
                                                    style: TextStyle(
                                                      color: Colors.white30,
                                                      fontSize: 9,
                                                    ),
                                                  ),
                                                  costField,
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: [
                                                  const Text(
                                                    'SUBTOTAL',
                                                    style: TextStyle(
                                                      color: Colors.white30,
                                                      fontSize: 9,
                                                    ),
                                                  ),
                                                  SizedBox(
                                                    height: 42,
                                                    child: Align(
                                                      alignment:
                                                          Alignment.centerRight,
                                                      child: subtotal,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    );
                                  }
                                  return Row(
                                    children: [
                                      Expanded(flex: 4, child: name),
                                      Expanded(
                                        flex: 2,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: quantityField,
                                        ),
                                      ),
                                      Expanded(
                                        flex: 2,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          child: costField,
                                        ),
                                      ),
                                      Expanded(flex: 2, child: subtotal),
                                      deleteButton,
                                    ],
                                  );
                                },
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
        ),
        // Footer totales
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF121212),
            border: const Border(top: BorderSide(color: Colors.white10)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 8,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'TOTAL COMPRA',
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 12,
                      letterSpacing: 1,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    _calcTotal() == null
                        ? '--'
                        : '\$${_calcTotal()!.toStringAsFixed(2)}',
                    style: TextStyle(
                      color: primary,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFB8C00),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon:
                      _saving
                          ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                          : const Icon(Icons.check_circle, color: Colors.white),
                  label: Text(
                    _saving ? 'REGISTRANDO...' : 'REGISTRAR COMPRA',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProvidersTab extends StatefulWidget {
  final List<ProviderEntity> providers;
  final List<ProductEntity> products;
  final PurchasesRepository repo;
  final VoidCallback onChanged;
  final bool canManageProviders;
  final bool canArchiveProviders;
  final bool canManagePaymentTerms;
  final Future<List<int>> Function(int)? getProviderProductIds;
  final Future<void> Function(ProviderEntity, List<int>)? onSaveProvider;
  final Future<void> Function(int)? onArchiveProvider;
  const _ProvidersTab({
    required this.providers,
    required this.products,
    required this.repo,
    required this.onChanged,
    this.canManageProviders = true,
    this.canArchiveProviders = true,
    this.canManagePaymentTerms = true,
    this.getProviderProductIds,
    this.onSaveProvider,
    this.onArchiveProvider,
  });

  @override
  State<_ProvidersTab> createState() => _ProvidersTabState();
}

class _ProvidersTabState extends State<_ProvidersTab> {
  List<ProductEntity> get _parentProducts =>
      widget.products
          .where((p) => p.parentId == null && p.isPromo != 1)
          .toList();

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        if (widget.canManageProviders)
          Padding(
            padding: const EdgeInsets.all(12),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.add),
              label: const Text('AGREGAR PROVEEDOR'),
              onPressed: () => _editProvider(context, null),
            ),
          ),
        Expanded(
          child:
              widget.providers.isEmpty
                  ? const EmptyState(
                    message: 'No hay proveedores',
                    icon: Icons.store_outlined,
                  )
                  : ListView.builder(
                    itemCount: widget.providers.length,
                    itemBuilder: (_, i) {
                      final p = widget.providers[i];
                      return ListTile(
                        leading: Icon(Icons.store, color: primary),
                        title: Text(
                          p.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: Text(
                          '${p.phone.isNotEmpty ? p.phone : ''}${p.category.isNotEmpty ? ' | ${p.category}' : ''}${p.visitDays.isNotEmpty ? ' | ${p.visitDays.join(', ')}' : ''}',
                          style: const TextStyle(
                            color: Colors.white38,
                            fontSize: 12,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.canManageProviders)
                              IconButton(
                                icon: const Icon(
                                  Icons.edit,
                                  color: Colors.white38,
                                ),
                                onPressed: () => _editProvider(context, p),
                              ),
                            if (widget.canArchiveProviders)
                              IconButton(
                                tooltip: 'Archivar proveedor',
                                icon: const Icon(
                                  Icons.archive_outlined,
                                  color: Colors.red,
                                ),
                                onPressed: () async {
                                  try {
                                    if (widget.onArchiveProvider != null) {
                                      await widget.onArchiveProvider!(p.id!);
                                    } else {
                                      await widget.repo.deleteProvider(p.id!);
                                    }
                                    widget.onChanged();
                                  } catch (error) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(error.toString()),
                                          backgroundColor: Colors.red,
                                        ),
                                      );
                                    }
                                  }
                                },
                              ),
                          ],
                        ),
                      );
                    },
                  ),
        ),
      ],
    );
  }

  Future<void> _editProvider(
    BuildContext context,
    ProviderEntity? existing,
  ) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final addressCtrl = TextEditingController(text: existing?.address ?? '');
    final contactCtrl = TextEditingController(
      text: existing?.contactName ?? '',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    final categoryCtrl = TextEditingController(
      text: existing?.category ?? 'General',
    );
    var preferredPaymentMethod = existing?.preferredPaymentMethod;
    String? creditDaysError;
    final List<String> days = [
      'Lunes',
      'Martes',
      'Miércoles',
      'Jueves',
      'Viernes',
      'Sábado',
      'Domingo',
    ];
    final selectedDays = List<String>.from(existing?.visitDays ?? []);
    final selectedProductIds =
        widget.getProviderProductIds != null
            ? List<int>.from(
              await widget.getProviderProductIds!(existing?.id ?? -1),
            )
            : List<int>.from(
              await widget.repo.getProviderProductIds(existing?.id ?? -1),
            );

    if (!context.mounted) return;
    final creditDaysCtrl = TextEditingController(
      text: existing?.creditDays?.toString() ?? '',
    );
    await showDialog(
      context: context,
      builder:
          (_) => StatefulBuilder(
            builder:
                (ctx, ss) => AlertDialog(
                  backgroundColor: const Color(0xFF1A1A1A),
                  title: Text(
                    existing == null ? 'NUEVO PROVEEDOR' : 'EDITAR PROVEEDOR',
                    style: const TextStyle(color: Color(0xFFFB8C00)),
                  ),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppTextField(
                          controller: nameCtrl,
                          label: 'Nombre',
                          icon: Icons.store,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [_UpperCaseFormatter()],
                        ),
                        _PhoneField(controller: phoneCtrl, label: 'Teléfono'),
                        AppTextField(
                          controller: emailCtrl,
                          label: 'Correo',
                          icon: Icons.email,
                          keyboardType: TextInputType.emailAddress,
                          textCapitalization: TextCapitalization.none,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[a-zA-Z0-9@.\-_]+'),
                            ),
                          ],
                        ),
                        AppTextField(
                          controller: addressCtrl,
                          label: 'Dirección',
                          icon: Icons.location_on,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [_UpperCaseFormatter()],
                        ),
                        AppTextField(
                          controller: contactCtrl,
                          label: 'Nombre de contacto',
                          icon: Icons.person,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [_UpperCaseFormatter()],
                        ),
                        AppTextField(
                          controller: notesCtrl,
                          label: 'Notas',
                          icon: Icons.notes,
                          maxLines: 2,
                          textCapitalization: TextCapitalization.characters,
                          inputFormatters: [_UpperCaseFormatter()],
                        ),
                        if (widget.canManagePaymentTerms) ...[
                          TextField(
                            controller: creditDaysCtrl,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: 'Días de crédito',
                              helperText:
                                  'Vacío: sin definir. 0: vence el mismo día.',
                              errorText: creditDaysError,
                            ),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            initialValue: preferredPaymentMethod,
                            decoration: const InputDecoration(
                              labelText: 'Pago preferido del proveedor',
                            ),
                            items: [
                              const DropdownMenuItem<String>(
                                value: null,
                                child: Text('Sin definir'),
                              ),
                              ...PurchasePaymentOption.values.map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(
                                    PurchasePaymentOption.label(value),
                                  ),
                                ),
                              ),
                            ],
                            onChanged:
                                (value) =>
                                    ss(() => preferredPaymentMethod = value),
                          ),
                          const SizedBox(height: 8),
                        ],
                        const Text(
                          'Son preferencias para la próxima compra; no cambian compras anteriores ni registran pagos.',
                          style: TextStyle(color: Colors.white38, fontSize: 12),
                        ),
                        const SizedBox(height: 12),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'DÍAS DE VISITA',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children:
                              days
                                  .map(
                                    (d) => FilterChip(
                                      label: Text(
                                        d,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      selected: selectedDays.contains(d),
                                      selectedColor: const Color(
                                        0xFFFB8C00,
                                      ).withValues(alpha: 0.3),
                                      backgroundColor: Colors.white10,
                                      checkmarkColor: const Color(0xFFFB8C00),
                                      onSelected: (sel) {
                                        ss(() {
                                          if (sel) {
                                            selectedDays.add(d);
                                          } else {
                                            selectedDays.remove(d);
                                          }
                                        });
                                      },
                                    ),
                                  )
                                  .toList(),
                        ),
                        const SizedBox(height: 16),
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'PRODUCTOS QUE SURTE',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children:
                              _parentProducts
                                  .map(
                                    (pr) => FilterChip(
                                      label: Text(
                                        pr.name,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      selected: selectedProductIds.contains(
                                        pr.id,
                                      ),
                                      selectedColor: const Color(
                                        0xFFFB8C00,
                                      ).withValues(alpha: 0.3),
                                      backgroundColor: Colors.white10,
                                      checkmarkColor: const Color(0xFFFB8C00),
                                      onSelected: (sel) {
                                        ss(() {
                                          if (sel) {
                                            selectedProductIds.add(pr.id!);
                                          } else {
                                            selectedProductIds.remove(pr.id);
                                          }
                                        });
                                      },
                                    ),
                                  )
                                  .toList(),
                        ),
                      ],
                    ),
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
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFB8C00),
                      ),
                      onPressed: () async {
                        if (nameCtrl.text.isEmpty) return;
                        final rawCreditDays = creditDaysCtrl.text.trim();
                        final creditDays = int.tryParse(rawCreditDays);
                        if (rawCreditDays.isNotEmpty &&
                            (creditDays == null ||
                                creditDays < 0 ||
                                creditDays > 2147483647)) {
                          ss(
                            () =>
                                creditDaysError =
                                    'Ingresa un número entero de días entre 0 y 2147483647.',
                          );
                          return;
                        }
                        ss(() => creditDaysError = null);
                        final provider = ProviderEntity(
                          id: existing?.id,
                          name: nameCtrl.text.trim(),
                          phone: phoneCtrl.text.trim(),
                          email: emailCtrl.text.trim(),
                          address: addressCtrl.text.trim(),
                          contactName: contactCtrl.text.trim(),
                          notes: notesCtrl.text.trim(),
                          category:
                              categoryCtrl.text.trim().isEmpty
                                  ? 'General'
                                  : categoryCtrl.text.trim(),
                          visitDays: selectedDays,
                          creditDays: creditDays,
                          preferredPaymentMethod: preferredPaymentMethod,
                        );
                        try {
                          if (widget.onSaveProvider != null) {
                            await widget.onSaveProvider!(
                              provider,
                              selectedProductIds,
                            );
                          } else {
                            await widget.repo.saveProvider(
                              provider,
                              selectedProductIds,
                            );
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          widget.onChanged();
                        } catch (error) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(error.toString()),
                                backgroundColor: Colors.red,
                              ),
                            );
                          }
                        }
                      },
                      child: const Text(
                        'GUARDAR',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
          ),
    );
    creditDaysCtrl.dispose();
  }
}

class _PhoneField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  const _PhoneField({required this.controller, required this.label});

  @override
  State<_PhoneField> createState() => _PhoneFieldState();
}

class _PhoneFieldState extends State<_PhoneField> {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: widget.controller,
        keyboardType: TextInputType.phone,
        maxLength: 12,
        buildCounter:
            (
              context, {
              required currentLength,
              required isFocused,
              maxLength,
            }) => null,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          _PhoneMaskFormatter(),
        ],
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: widget.label,
          hintText: '000-000-0000',
          labelStyle: const TextStyle(color: Colors.white38, fontSize: 14),
          hintStyle: const TextStyle(color: Colors.white24),
          prefixIcon: const Icon(Icons.phone, color: Colors.white60),
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.05),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 16,
          ),
        ),
      ),
    );
  }
}

class _PhoneMaskFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 10) return oldValue;
    String masked;
    if (digits.length >= 7) {
      masked =
          '${digits.substring(0, 3)}-${digits.substring(3, 6)}-${digits.substring(6)}';
    } else if (digits.length >= 4) {
      masked = '${digits.substring(0, 3)}-${digits.substring(3)}';
    } else {
      masked = digits;
    }
    final selectionIndex = masked.length;
    return TextEditingValue(
      text: masked,
      selection: TextSelection.collapsed(offset: selectionIndex),
    );
  }
}

class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return TextEditingValue(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
      composing: newValue.composing,
    );
  }
}

class _PurchasePdfItem {
  final String name;
  final double quantity;
  final double cost;
  final double subtotal;
  _PurchasePdfItem({
    required this.name,
    required this.quantity,
    required this.cost,
    required this.subtotal,
  });
}

Future<void> _showPurchasePdf({
  required BuildContext context,
  required int purchaseId,
  required String providerName,
  required String reference,
  required List<_PurchasePdfItem> items,
  required double total,
  String createdBy = '',
  String cashSource = CashSource.caja,
  String? paymentDescription,
}) async {
  final prefs = PreferencesService();
  final businessName =
      prefs.businessName.trim().isEmpty
          ? 'MI NEGOCIO'
          : prefs.businessName.trim();
  final atendio =
      createdBy.trim().isNotEmpty ? createdBy.trim() : prefs.userName;

  pw.MemoryImage? logoImage;
  final logoBytes = await _loadLogoBytes();
  if (logoBytes != null) {
    logoImage = pw.MemoryImage(logoBytes);
  }

  final regularFont = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Lato-Regular.ttf'),
  );
  final boldFont = pw.Font.ttf(
    await rootBundle.load('assets/fonts/Lato-Bold.ttf'),
  );
  final pdf = pw.Document(
    theme: pw.ThemeData.withFont(
      base: regularFont,
      bold: boldFont,
      italic: regularFont,
      boldItalic: boldFont,
    ),
  );
  final now = DateTime.now();
  final dateStr =
      '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}  ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

  const black = PdfColors.black;
  final primaryColor = PdfColor.fromInt(prefs.primaryColorValue);
  const grey = PdfColors.grey700;

  final titleStyle = pw.TextStyle(
    fontWeight: pw.FontWeight.bold,
    fontSize: 12,
    color: black,
    letterSpacing: 1,
  );
  final normalStyle = pw.TextStyle(fontSize: 9.5, color: black);
  final boldStyle = pw.TextStyle(
    fontWeight: pw.FontWeight.bold,
    fontSize: 10,
    color: black,
  );
  final italicStyle = pw.TextStyle(
    fontStyle: pw.FontStyle.italic,
    fontSize: 8.5,
    color: grey,
  );
  final smallStyle = pw.TextStyle(fontSize: 8, color: grey);
  final tinyStyle = pw.TextStyle(fontSize: 7.5, color: grey);

  // Dirección formateada en líneas (igual que el encabezado de ventas).
  final headerLines = <String>[];
  final addressPart1 =
      [
        prefs.businessStreet,
        if (prefs.businessExtNumber.isNotEmpty)
          'No. ${prefs.businessExtNumber}${prefs.businessIntNumber.isNotEmpty ? ' Int. ${prefs.businessIntNumber}' : ''}',
      ].where((s) => s.isNotEmpty).toList();
  final addressPart2 =
      [
        prefs.businessColony,
        if (prefs.businessCity.isNotEmpty) prefs.businessCity,
      ].where((s) => s.isNotEmpty).toList();
  final addressPart3 =
      [
        if (prefs.businessState.isNotEmpty) prefs.businessState,
        if (prefs.businessZipCode.isNotEmpty) 'CP ${prefs.businessZipCode}',
      ].where((s) => s.isNotEmpty).toList();
  if (addressPart1.isNotEmpty) headerLines.add(addressPart1.join(' | '));
  if (addressPart2.isNotEmpty) headerLines.add(addressPart2.join(' | '));
  if (addressPart3.isNotEmpty) headerLines.add(addressPart3.join(' | '));

  pdf.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.roll80,
      build: (pw.Context ctx) {
        return pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.SizedBox(height: 4),
            if (logoImage != null) ...[
              pw.Center(child: pw.Image(logoImage, width: 56, height: 56)),
              pw.SizedBox(height: 4),
            ],
            pw.Center(
              child: pw.Text(businessName.toUpperCase(), style: titleStyle),
            ),
            pw.SizedBox(height: 1),
            if (prefs.businessSlogan.isNotEmpty)
              pw.Center(
                child: pw.Text('"${prefs.businessSlogan}"', style: italicStyle),
              ),
            pw.SizedBox(height: 2),
            ...headerLines.map(
              (line) => pw.Center(child: pw.Text(line, style: tinyStyle)),
            ),
            if (prefs.businessWhatsapp.isNotEmpty)
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.center,
                children: [
                  pw.Text('Whats: ', style: tinyStyle),
                  pw.Text(prefs.businessWhatsapp, style: smallStyle),
                ],
              ),
            pw.SizedBox(height: 2),
            pw.Divider(color: primaryColor, thickness: 0.8),
            pw.Center(
              child: pw.Text(
                'COMPROBANTE DE COMPRA',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: black,
                ),
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Center(
              child: pw.Text(
                'Folio: C-$purchaseId  |  $dateStr',
                style: smallStyle,
              ),
            ),
            if (atendio.isNotEmpty)
              pw.Center(child: pw.Text('Atendio: $atendio', style: smallStyle)),
            pw.Center(
              child: pw.Text(
                paymentDescription ?? 'Origen: ${CashSource.label(cashSource)}',
                style: smallStyle,
              ),
            ),
            pw.SizedBox(height: 2),
            pw.Divider(color: primaryColor, thickness: 0.8),
            pw.Text('Proveedor:', style: boldStyle),
            pw.Text(providerName, style: normalStyle),
            if (reference.isNotEmpty) ...[
              pw.SizedBox(height: 2),
              pw.Text('Referencia: $reference', style: normalStyle),
            ],
            pw.SizedBox(height: 2),
            pw.Divider(color: primaryColor, thickness: 0.8),
            pw.Row(
              children: [
                pw.Expanded(
                  flex: 4,
                  child: pw.Text(
                    'PRODUCTO',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text(
                    'CANT',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text(
                    'P.UNIT',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text(
                    'TOTAL',
                    style: pw.TextStyle(
                      fontSize: 9,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            pw.Divider(thickness: 0.5),
            ...items.map((i) {
              return pw.Row(
                children: [
                  pw.Expanded(
                    flex: 4,
                    child: pw.Text(
                      i.name,
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Text(
                      i.quantity.toStringAsFixed(0),
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Text(
                      '\$${i.cost.toStringAsFixed(2)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Text(
                      '\$${i.subtotal.toStringAsFixed(2)}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                ],
              );
            }),
            pw.Divider(),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'TOTAL',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  '\$${total.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Center(
              child: pw.Text(
                'Documento interno / control de inventario',
                style: const pw.TextStyle(fontSize: 7),
              ),
            ),
          ],
        );
      },
    ),
  );

  final bytes = await pdf.save();
  if (!context.mounted) return;

  final fileName = 'compra_$purchaseId.pdf';
  await showDialog(
    context: context,
    barrierColor: Colors.black54,
    builder:
        (ctx) => Dialog(
          backgroundColor: const Color(0xFF1A1A1A),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: SizedBox(
            width: 420,
            height: 560,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'COMPRA',
                        style: TextStyle(
                          color: Color(0xFFFB8C00),
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.share, color: Colors.blue),
                        onPressed:
                            () => Printing.sharePdf(
                              bytes: bytes,
                              filename: fileName,
                            ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.print, color: Color(0xFFFB8C00)),
                        onPressed:
                            () => Printing.layoutPdf(
                              onLayout: (_) async => bytes,
                              name: fileName,
                            ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white54),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PdfPreview(
                    padding: const EdgeInsets.all(12),
                    build: (_) => Future.value(bytes),
                    allowSharing: false,
                    allowPrinting: false,
                    initialPageFormat: const PdfPageFormat(
                      80 * PdfPageFormat.mm,
                      200 * PdfPageFormat.mm,
                    ),
                    pageFormats: const {},
                  ),
                ),
              ],
            ),
          ),
        ),
  );
}

Future<Uint8List?> _loadLogoBytes() => loadBusinessLogo(PreferencesService());

class _HistoryTab extends StatelessWidget {
  final List<Map<String, dynamic>> history;
  final Future<void> Function()? onPurchaseCancelled;
  final bool canInspect;
  const _HistoryTab({
    required this.history,
    this.onPurchaseCancelled,
    this.canInspect = true,
  });

  Future<void> _showDetail(BuildContext context, Map<String, dynamic> h) async {
    final repo = PurchasesRepository();
    final details = await repo.getPurchaseDetails(h['id'] as int);
    if (!context.mounted) return;
    final date = DateTime.tryParse(h['date'] ?? '') ?? DateTime.now();
    await showDialog(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            title: const Text(
              'DETALLE DE COMPRA',
              style: TextStyle(color: Color(0xFFFB8C00)),
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      h['provider_name'] ?? 'Sin proveedor',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${date.day}/${date.month}/${date.year}${(h['reference'] ?? '').toString().isNotEmpty ? ' | ${h['reference']}' : ''}',
                      style: const TextStyle(
                        color: Colors.white38,
                        fontSize: 12,
                      ),
                    ),
                    if ((h['created_by'] ?? '').toString().trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Usuario: ${h['created_by']}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        _purchasePaymentDescription(h),
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const Divider(color: Colors.white24, height: 24),
                    if (details.isEmpty)
                      const Text(
                        'Sin detalle disponible',
                        style: TextStyle(color: Colors.white38),
                      )
                    else
                      ...details.map((d) {
                        final qty = (d['quantity'] as num).toDouble();
                        final cost = (d['cost_per_unit'] as num).toDouble();
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 4,
                                child: Text(
                                  d['product_name']?.toString() ??
                                      'Producto eliminado',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  '${qty.toStringAsFixed(0)} x \$${cost.toStringAsFixed(2)}',
                                  style: const TextStyle(
                                    color: Colors.white38,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Expanded(
                                flex: 2,
                                child: Text(
                                  '\$${(qty * cost).toStringAsFixed(2)}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    color: Colors.greenAccent,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    const Divider(color: Colors.white24, height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'TOTAL',
                          style: TextStyle(
                            color: Colors.white38,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          '\$${(h['total'] as num).toStringAsFixed(2)}',
                          style: const TextStyle(
                            color: Color(0xFFFB8C00),
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  final pdfItems =
                      details.map((d) {
                        final qty = (d['quantity'] as num).toDouble();
                        final cost = (d['cost_per_unit'] as num).toDouble();
                        return _PurchasePdfItem(
                          name: d['product_name']?.toString() ?? 'Producto',
                          quantity: qty,
                          cost: cost,
                          subtotal: qty * cost,
                        );
                      }).toList();
                  final total = (h['total'] as num).toDouble();
                  Navigator.pop(ctx);
                  _showPurchasePdf(
                    context: context,
                    purchaseId: h['id'] as int,
                    providerName:
                        h['provider_name']?.toString() ?? 'Sin proveedor',
                    reference: (h['reference'] ?? '').toString(),
                    items: pdfItems,
                    total: total,
                    createdBy: (h['created_by'] ?? '').toString(),
                    cashSource: (h['cash_source'] ?? 'caja').toString(),
                    paymentDescription: _purchasePaymentDescription(h),
                  );
                },
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFFB8C00),
                ),
                icon: const Icon(Icons.print, size: 18),
                label: const Text('REIMPRIMIR PDF'),
              ),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _cancelPurchase(context, h);
                },
                style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
                icon: const Icon(Icons.cancel_outlined, size: 18),
                label: const Text('ANULAR COMPRA'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text(
                  'CERRAR',
                  style: TextStyle(color: Colors.white38),
                ),
              ),
            ],
          ),
    );
  }

  /// Anulación de compra: misma autorización que ventas (Administrador sin
  /// PIN; otro usuario con PIN debe ingresarlo; sin PIN se permite con aviso).
  /// Descuenta el stock que la compra sumó y genera ticket de anulación.
  Future<void> _cancelPurchase(
    BuildContext context,
    Map<String, dynamic> purchase,
  ) async {
    final prefs = PreferencesService();
    final isAdmin = prefs.userName.trim().toLowerCase() == 'administrador';

    if (!isAdmin) {
      if (prefs.adminPin.isNotEmpty) {
        final authorized = await AdminPinDialog.authorize(
          context,
          accion: 'ANULAR COMPRA',
        );
        if (!authorized || !context.mounted) return;
      } else if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Anulando sin PIN. Configura un PIN en Configuración para proteger esta acción.',
            ),
            backgroundColor: Colors.orange,
            duration: Duration(seconds: 3),
          ),
        );
      }
    }

    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1A1A1A),
            title: const Text(
              'ANULAR COMPRA',
              style: TextStyle(
                color: Colors.redAccent,
                fontWeight: FontWeight.bold,
                fontSize: 15,
              ),
            ),
            content: Text(
              'Se anulará la compra de \$${(purchase['total'] as num).toStringAsFixed(2)}.\n\n'
              'El stock que la compra sumó será descontado del inventario y la compra dejará de contar en informes y caja.\n\n¿Continuar?',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text(
                  'Cancelar',
                  style: TextStyle(color: Colors.white38),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text(
                  'ANULAR',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
    );
    if (confirmed != true || !context.mounted) return;

    final ok = await PurchasesRepository().cancelPurchase(
      purchase['id'] as int,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Compra anulada. Stock descontado del inventario.'
              : 'No se pudo anular la compra.',
        ),
        backgroundColor: ok ? Colors.green : Colors.red,
      ),
    );
    if (ok) {
      // El ticket ANTES de la recarga: onPurchaseCancelled hace setState en el
      // padre y reconstruye la pestaña; si se recargara primero, este context
      // queda desmontado y el ticket nunca se muestra (falla sobre todo en el
      // celular, donde el rebuild es más agresivo).
      if (context.mounted) await _showCancelPurchasePdf(context, purchase);
      await onPurchaseCancelled?.call();
    }
  }

  /// Ticket de anulación de compra (mismo formato de tickets de caja).
  Future<void> _showCancelPurchasePdf(
    BuildContext context,
    Map<String, dynamic> purchase,
  ) async {
    final prefs = PreferencesService();
    final businessName =
        prefs.businessName.trim().isEmpty
            ? 'MI NEGOCIO'
            : prefs.businessName.trim();
    final primaryColor = PdfColor.fromInt(prefs.primaryColorValue);

    pw.MemoryImage? logoImage;
    final logoBytes = await _loadLogoBytes();
    if (logoBytes != null) logoImage = pw.MemoryImage(logoBytes);

    final pdf = pw.Document();
    final now = DateTime.now();
    final dateStr =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}  ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final saleDate = DateTime.tryParse(purchase['date'] ?? '') ?? now;
    final saleDateStr = '${saleDate.day}/${saleDate.month}/${saleDate.year}';
    final total = (purchase['total'] as num?)?.toDouble() ?? 0;

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        build:
            (pw.Context ctx) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.SizedBox(height: 4),
                if (logoImage != null) ...[
                  pw.Center(child: pw.Image(logoImage, width: 56, height: 56)),
                  pw.SizedBox(height: 4),
                ],
                pw.Center(
                  child: pw.Text(
                    businessName.toUpperCase(),
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 12,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Center(
                  child: pw.Text(
                    'COMPRA ANULADA',
                    style: pw.TextStyle(
                      fontWeight: pw.FontWeight.bold,
                      fontSize: 10,
                    ),
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Center(
                  child: pw.Text(
                    dateStr,
                    style: const pw.TextStyle(
                      fontSize: 8,
                      color: PdfColors.grey700,
                    ),
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Divider(color: primaryColor, thickness: 0.8),
                pw.Text(
                  'Proveedor: ${purchase['provider_name'] ?? 'Sin proveedor'}',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.Text(
                  'Fecha original: $saleDateStr',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.Text(
                  'Anuló: ${prefs.userName}',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.Divider(color: primaryColor, thickness: 0.8),
                pw.Text(
                  'Monto anulado: \$${total.toStringAsFixed(2)}',
                  style: pw.TextStyle(
                    fontWeight: pw.FontWeight.bold,
                    fontSize: 10,
                  ),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'El stock de los productos fue descontado del inventario.',
                  style: const pw.TextStyle(
                    fontSize: 8,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.SizedBox(height: 10),
                pw.Center(
                  child: pw.Text(
                    'Documento interno / control de caja',
                    style: const pw.TextStyle(fontSize: 7),
                  ),
                ),
              ],
            ),
      ),
    );

    final bytes = await pdf.save();
    if (!context.mounted) return;

    final fileName = 'anulacion_compra_${now.millisecondsSinceEpoch}.pdf';
    showDialog(
      context: context,
      barrierColor: Colors.black54,
      builder:
          (ctx) => Dialog(
            backgroundColor: const Color(0xFF1A1A1A),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            child: SizedBox(
              width: 420,
              height: 560,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        const Text(
                          'COMPRA ANULADA',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.share, color: Colors.blue),
                          onPressed:
                              () => Printing.sharePdf(
                                bytes: bytes,
                                filename: fileName,
                              ),
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.print,
                            color: Color(0xFFFB8C00),
                          ),
                          onPressed:
                              () => Printing.layoutPdf(
                                onLayout: (_) async => bytes,
                                name: fileName,
                              ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white54),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: PdfPreview(
                      padding: const EdgeInsets.all(12),
                      build: (_) => Future.value(bytes),
                      allowSharing: false,
                      allowPrinting: false,
                      initialPageFormat: const PdfPageFormat(
                        80 * PdfPageFormat.mm,
                        200 * PdfPageFormat.mm,
                      ),
                      pageFormats: const {},
                    ),
                  ),
                ],
              ),
            ),
          ),
    );
  }

  Future<Uint8List?> _loadLogoBytes() => loadBusinessLogo(PreferencesService());

  @override
  Widget build(BuildContext context) {
    if (history.isEmpty) {
      return const EmptyState(
        message: 'Sin historial de compras',
        icon: Icons.history,
      );
    }
    return ListView.builder(
      itemCount: history.length,
      itemBuilder: (_, i) {
        final h = history[i];
        final date = DateTime.tryParse(h['date'] ?? '') ?? DateTime.now();
        final cashSource = (h['cash_source'] ?? 'caja').toString();
        return ListTile(
          leading: Icon(
            h['payment_condition'] == 'credito'
                ? Icons.schedule
                : _cashSourceIcon(cashSource),
            color:
                h['payment_condition'] == 'credito'
                    ? Colors.amber
                    : _cashSourceColor(cashSource),
          ),
          title: Text(
            h['provider_name'] ?? 'Sin proveedor',
            style: const TextStyle(color: Colors.white),
          ),
          subtitle: Text(
            '${date.day}/${date.month}/${date.year} | ${h['reference'] ?? ''}',
            style: const TextStyle(color: Colors.white38, fontSize: 12),
          ),
          trailing: Text(
            '\$${(h['total'] as num).toStringAsFixed(2)}',
            style: const TextStyle(
              color: Colors.greenAccent,
              fontWeight: FontWeight.bold,
            ),
          ),
          onTap: canInspect ? () => _showDetail(context, h) : null,
        );
      },
    );
  }
}

String _purchasePaymentDescription(Map<String, dynamic> purchase) {
  if (purchase['payment_condition'] == 'credito') {
    final balance = purchase['balance_due'] as num?;
    final due = purchase['due_date'] as String?;
    return 'Crédito | Vence: ${due ?? 'sin fecha registrada'} | '
        'Saldo: ${balance == null ? 'no disponible' : '\$${balance.toStringAsFixed(2)}'}';
  }
  if (purchase['payment_condition'] == 'contado') {
    final method = purchase['payment_method'] as String?;
    return method == null
        ? 'Forma de pago no disponible'
        : 'Pago: ${PurchasePaymentOption.label(method)}';
  }
  return 'Origen: ${CashSource.label((purchase['cash_source'] ?? 'caja').toString())}';
}

/// Icono/color según el origen del dinero, para distinguir a simple vista
/// en la lista del historial sin necesidad de abrir el detalle.
IconData _cashSourceIcon(String cashSource) {
  switch (cashSource) {
    case CashSource.cajero:
      return Icons.person;
    case CashSource.transferencia:
      return Icons.swap_horiz;
    case CashSource.tarjeta:
      return Icons.credit_card;
    case CashSource.caja:
    default:
      return Icons.point_of_sale;
  }
}

Color _cashSourceColor(String cashSource) {
  switch (cashSource) {
    case CashSource.cajero:
      return Colors.blueAccent;
    case CashSource.transferencia:
      return Colors.purpleAccent;
    case CashSource.tarjeta:
      return Colors.tealAccent;
    case CashSource.caja:
    default:
      return const Color(0xFFFB8C00);
  }
}
