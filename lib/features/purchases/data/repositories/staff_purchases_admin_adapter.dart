import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/account_storage.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../auth/domain/staff_access.dart';
import '../../../inventory/domain/entities/product_entity.dart';
import '../../domain/entities/provider_entity.dart';
import '../../domain/entities/purchase_entity.dart';
import '../../domain/entities/staff_provider_operation.dart';
import '../../domain/entities/staff_purchase.dart';
import 'staff_provider_outbox.dart';
import 'staff_providers_repository.dart';
import 'staff_purchase_outbox.dart';
import 'staff_purchases_repository.dart';

class StaffPurchasesAdminData {
  const StaffPurchasesAdminData({
    required this.providers,
    required this.products,
    required this.history,
  });

  final List<ProviderEntity> providers;
  final List<ProductEntity> products;
  final List<Map<String, dynamic>> history;
}

class StaffPurchasesAdminAdapter {
  SyncSession Function()? _capture;
  StaffPurchasesRepository? _purchases;
  StaffProvidersRepository? _providers;
  final Map<int, ({int? parentId, int piecesPerUnit})> _productMeta = {};

  Future<void> _initialize() async {
    if (_purchases != null) return;
    if (!AccountStorage.instance.isActive) {
      throw StateError('La cuenta ya no está activa.');
    }
    final client = Supabase.instance.client;
    final guard = SyncSessionGuard(client, PreferencesService());
    final session = guard.capture();
    final database = await DatabaseHelper.instance.database;
    guard.require(session);
    final purchaseOutbox = StaffPurchaseOutbox(database, guard.require);
    _capture = guard.capture;
    _purchases = StaffPurchasesRepository(client, purchaseOutbox);
    _providers = StaffProvidersRepository(
      client,
      StaffProviderOutbox(database, guard.require),
    );
  }

  SyncSession get _session {
    final session = _capture!();
    _purchases!.outbox.requireSession(session);
    return session;
  }

  Future<StaffPurchasesAdminData> load({Set<StaffModule>? staffModules}) async {
    await _initialize();
    final session = _session;
    final legacyAccess =
        staffModules == null || staffModules.contains(StaffModule.purchases);
    bool granted(StaffModule module) =>
        legacyAccess || staffModules.contains(module);
    final canRecord = granted(StaffModule.purchasesRecord);
    final canHistory = granted(StaffModule.purchasesHistory);
    final canManageProviders = granted(StaffModule.purchasesManageProviders);
    final canArchiveProviders = granted(StaffModule.purchasesArchiveProviders);
    final data = await _purchases!.load(
      session,
      loadProducts: canRecord || canManageProviders,
      loadProviders:
          canRecord || canHistory || canManageProviders || canArchiveProviders,
      loadHistory: canHistory,
    );
    _productMeta
      ..clear()
      ..addEntries(
        data.products.map(
          (product) => MapEntry(product.id, (
            parentId: product.parentId,
            piecesPerUnit: product.piecesPerUnit,
          )),
        ),
      );
    final names = {
      for (final provider in data.providers) provider.id: provider.name,
    };
    final products = data.products
        .map(
          (product) => ProductEntity(
            id: product.id,
            name: product.name,
            price: 0,
            cost: product.cost,
            stock: 0,
            parentId: product.parentId,
            piecesPerUnit: product.piecesPerUnit,
          ),
        )
        .toList(growable: false);
    final history = data.history
        .map(
          (purchase) => <String, dynamic>{
            'id': purchase.id,
            'provider_id': purchase.providerId,
            'provider_name': names[purchase.providerId] ?? 'Sin proveedor',
            'reference': purchase.reference,
            'date': purchase.date.toIso8601String(),
            'total': purchase.total,
            'cancelled': purchase.cancelled,
            'payment_condition':
                purchase.payment?.isCredit == true
                    ? 'credito'
                    : purchase.payment == null
                    ? null
                    : 'contado',
            'payment_method': purchase.payment?.option,
            'cash_source': purchase.cashSource,
            'credit_days': purchase.payment?.creditDays,
          },
        )
        .toList(growable: false);
    return StaffPurchasesAdminData(
      providers: data.providers,
      products: products,
      history: history,
    );
  }

  Future<StaffPurchaseReceipt> record(PurchaseEntity purchase) async {
    await _initialize();
    final payment = purchase.paymentTerms;
    if (payment == null) {
      throw StateError('Selecciona la forma de pago de la compra.');
    }
    return _purchases!.record(
      _session,
      StaffPurchaseDraft(
        providerId: purchase.providerId,
        reference: purchase.reference,
        cashSource: payment.legacyCashSource,
        payment: payment,
        items:
            purchase.items.map((item) {
              final meta = _productMeta[item.productId];
              if (meta == null) {
                throw StateError(
                  'El producto de compra ya no está disponible.',
                );
              }
              return StaffPurchaseItem(
                productId: item.productId,
                quantity: item.quantity,
                costPerUnit: item.costPerUnit,
                parentId: meta.parentId,
                piecesPerUnit: meta.piecesPerUnit,
              );
            }).toList(),
      ),
    );
  }

  Future<List<int>> providerProductIds(int providerId) async {
    await _initialize();
    return providerId <= 0
        ? const []
        : _providers!.productIds(_session, providerId);
  }

  Future<void> saveProvider(
    ProviderEntity provider,
    List<int> productIds, {
    required bool includePaymentTerms,
  }) async {
    await _initialize();
    await _providers!.apply(
      _session,
      StaffProviderDraft.save(
        provider: provider,
        productIds: productIds,
        includePaymentTerms: includePaymentTerms,
      ),
    );
  }

  Future<void> archiveProvider(int providerId) async {
    await _initialize();
    await _providers!.apply(_session, StaffProviderDraft.archive(providerId));
  }
}
