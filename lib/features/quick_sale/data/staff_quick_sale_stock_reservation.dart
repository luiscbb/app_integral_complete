import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/sync_session.dart';

class StaffQuickSaleStockResource {
  const StaffQuickSaleStockResource({
    required this.productId,
    required this.physicalStock,
    required this.reservedQuantity,
  });

  final int productId;
  final double physicalStock;
  final double reservedQuantity;

  double get availableQuantity => physicalStock - reservedQuantity;
}

class StaffQuickSaleStockReservation {
  const StaffQuickSaleStockReservation(this.client, this.requireSession);

  final SupabaseClient client;
  final void Function(SyncSession) requireSession;

  Future<void> replace({
    required SyncSession session,
    required String reservationId,
    required List<Map<String, Object>> items,
  }) async {
    if (!_isUuid(reservationId) ||
        items.length > 200 ||
        items.any(
          (item) =>
              item['product_id'] is! int ||
              (item['product_id'] as int) <= 0 ||
              item['quantity'] is! num ||
              !(item['quantity'] as num).isFinite ||
              (item['quantity'] as num) <= 0,
        )) {
      throw ArgumentError('La reserva de venta rápida no es válida.');
    }
    requireSession(session);
    final response = await client
        .rpc(
          'staff_quick_sale_stock_reserve',
          params: {
            'requested_reservation_id': reservationId,
            'requested_billar_id': session.billarId,
            'requested_items': items,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! Map<String, dynamic> ||
        response['reservation_id'] != reservationId ||
        (items.isEmpty
            ? response['expires_at'] != null
            : response['expires_at'] is! String)) {
      throw const FormatException(
        'La confirmación de reserva de venta rápida no es válida.',
      );
    }
  }

  Future<Map<int, StaffQuickSaleStockResource>> snapshot({
    required SyncSession session,
    required String reservationId,
  }) async {
    if (!_isUuid(reservationId)) {
      throw ArgumentError.value(reservationId, 'reservationId');
    }
    return snapshotForContext(
      session: session,
      context: 'quick_sale',
      contextId: reservationId,
    );
  }

  Future<Map<int, StaffQuickSaleStockResource>> snapshotForContext({
    required SyncSession session,
    required String context,
    required String? contextId,
    bool allowOverdrawn = false,
  }) async {
    if ((context == 'all' && contextId != null) ||
        (context != 'all' &&
            (context != 'quick_sale' && context != 'table_service' ||
                contextId == null ||
                !_isUuid(contextId)))) {
      throw ArgumentError('El contexto de existencias no es válido.');
    }
    requireSession(session);
    final response = await client
        .rpc(
          'staff_stock_context_snapshot',
          params: {
            'requested_billar_id': session.billarId,
            'requested_context': context,
            'requested_context_id': contextId,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    return parseSnapshot(response, allowOverdrawn: allowOverdrawn);
  }

  static Map<int, StaffQuickSaleStockResource> parseSnapshot(
    Object? response, {
    bool allowOverdrawn = false,
  }) {
    if (response is! List) {
      throw const FormatException(
        'La instantánea global de existencias no es válida.',
      );
    }
    final resources = <int, StaffQuickSaleStockResource>{};
    for (final row in response) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException(
          'La instantánea global de existencias no es válida.',
        );
      }
      final productId = row['product_id'];
      final physicalStock = row['physical_stock'];
      final reservedQuantity = row['reserved_quantity'];
      if (productId is! int ||
          productId <= 0 ||
          physicalStock is! num ||
          !physicalStock.isFinite ||
          (!allowOverdrawn && physicalStock < 0) ||
          reservedQuantity is! num ||
          !reservedQuantity.isFinite ||
          reservedQuantity < 0 ||
          (!allowOverdrawn && reservedQuantity > physicalStock) ||
          resources.containsKey(productId)) {
        throw const FormatException(
          'La instantánea global de existencias no es válida.',
        );
      }
      resources[productId] = StaffQuickSaleStockResource(
        productId: productId,
        physicalStock: physicalStock.toDouble(),
        reservedQuantity: reservedQuantity.toDouble(),
      );
    }
    return Map.unmodifiable(resources);
  }

  bool _isUuid(String value) => RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  ).hasMatch(value);
}
