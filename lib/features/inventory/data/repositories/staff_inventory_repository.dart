import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/sync_session.dart';
import '../../../../core/utils/uuid_v4.dart';
import '../../../auth/data/staff_module_access_guard.dart';
import '../../../auth/domain/staff_access.dart';
import '../../domain/entities/staff_inventory_product.dart';

class StaffInventoryRepository {
  const StaffInventoryRepository(
    this.client,
    this.requireSession, {
    this.useProtectedCatalog = const bool.fromEnvironment(
      'STAFF_PROTECTED_PRODUCT_CATALOG',
    ),
  });

  final SupabaseClient client;
  final void Function(SyncSession) requireSession;
  final bool useProtectedCatalog;

  Future<List<StaffInventoryProduct>> load(
    SyncSession session, {
    bool includeInactive = false,
  }) async {
    Future<void> authorize() => requireStaffModuleAccess(
      client: client,
      session: session,
      requireSession: requireSession,
      module: StaffModule.inventory,
    );
    await authorize();
    if (includeInactive) {
      await requireStaffModuleAccess(
        client: client,
        session: session,
        requireSession: requireSession,
        module: StaffModule.inventoryToggleProducts,
      );
    }
    final products = <StaffInventoryProduct>[];
    var lastId = 0;
    while (true) {
      requireSession(session);
      final Object rows;
      if (useProtectedCatalog) {
        rows = await client
            .rpc(
              'read_staff_product_catalog',
              params: {
                'p_billar_id': session.billarId,
                'p_purpose': 'inventory',
                'p_after_id': lastId,
                'p_include_inactive': includeInactive,
              },
            )
            .setHeader('Authorization', 'Bearer ${session.token}');
      } else {
        var query = client
            .from('products')
            .setHeader('Authorization', 'Bearer ${session.token}')
            .select(
              'id,billar_id,name,barcode,category,presentation,price,cost,stock,stock_revision,is_active,is_promo,parent_id',
            )
            .eq('billar_id', session.billarId)
            .gt('id', lastId);
        if (!includeInactive) query = query.eq('is_active', true);
        rows = await query.order('id', ascending: true).limit(500);
      }
      requireSession(session);
      if (rows is! List || rows.length > 500) {
        throw const FormatException(
          'La respuesta del inventario no es válida.',
        );
      }
      if (rows.isEmpty) break;
      for (final row in rows) {
        if (row is! Map<String, dynamic>) {
          throw const FormatException(
            'La respuesta del inventario no es válida.',
          );
        }
        final product = StaffInventoryProduct.fromMap(
          row,
          billarId: session.billarId,
        );
        if (product.id <= lastId || (!includeInactive && !product.isActive)) {
          throw const FormatException(
            'El inventario contiene productos repetidos o desordenados.',
          );
        }
        lastId = product.id;
        products.add(product);
      }
    }
    await authorize();
    return List.unmodifiable(products);
  }

  Future<void> applyOperation(
    SyncSession session, {
    required StaffInventoryProduct product,
    required StaffModule permission,
    required String operation,
    required double newValue,
  }) async {
    final expectedValue = switch (operation) {
      'adjust_stock' => product.stock,
      'change_price' => product.price,
      'set_active' => product.isActive ? 1.0 : 0.0,
      _ => throw ArgumentError.value(operation, 'operation'),
    };
    if (!newValue.isFinite ||
        newValue < 0 ||
        operation == 'set_active' && newValue != 0 && newValue != 1) {
      throw ArgumentError.value(newValue, 'newValue');
    }
    requireSession(session);
    await requireStaffModuleAccess(
      client: client,
      session: session,
      requireSession: requireSession,
      module: permission,
    );
    if (expectedValue == newValue) return;
    final requestId = newUuidV4();
    final Object? response = await client
        .rpc(
          'apply_staff_inventory_operation',
          params: {
            'p_request_id': requestId,
            'p_billar_id': session.billarId,
            'p_product_id': product.id,
            'p_operation': operation,
            'p_expected_value': expectedValue,
            'p_new_value': newValue,
            'p_expected_revision':
                operation == 'adjust_stock' ? product.stockRevision : null,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! Map ||
        response['request_id'] != requestId ||
        response['product_id'] != product.id ||
        response['operation'] != operation ||
        response['previous_value'] is! num ||
        (response['previous_value'] as num).toDouble() != expectedValue ||
        response['new_value'] is! num ||
        (response['new_value'] as num).toDouble() != newValue ||
        operation == 'adjust_stock' &&
            (response['revision'] is! int ||
                response['revision'] != product.stockRevision + 1)) {
      throw const FormatException(
        'El servidor no confirmó el cambio de inventario.',
      );
    }
  }
}
