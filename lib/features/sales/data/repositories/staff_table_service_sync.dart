import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/sync_session.dart';
import 'staff_table_service_outbox.dart';

class StaffTableServiceSync {
  const StaffTableServiceSync(this.client, this.outbox);

  final SupabaseClient client;
  final StaffTableServiceOutbox outbox;

  Future<Map<dynamic, dynamic>> _invoke(
    SyncSession session,
    String function,
    Map<String, Object> params,
  ) async {
    outbox.requireSession(session);
    final response = await client
        .rpc(function, params: params)
        .setHeader('Authorization', 'Bearer ${session.token}');
    outbox.requireSession(session);
    if (response is! Map) {
      throw const FormatException('La respuesta del servicio no es válida.');
    }
    return response;
  }

  Future<StaffTableServiceDraft> synchronize(
    SyncSession session,
    String serviceId,
  ) async {
    final drafts = await outbox.drafts(session);
    final matches = drafts.where((draft) => draft.id == serviceId).toList();
    if (matches.length != 1) {
      throw StateError('El servicio local no está disponible.');
    }
    var draft = matches.single;
    if (draft.state == 'pending') {
      final receipt = await _invoke(session, 'staff_table_open', {
        'requested_service_id': draft.id,
        'requested_billar_id': session.billarId,
        'requested_table_id': draft.tableId,
        'requested_table_type': draft.tableType,
        'requested_opened_at': draft.openedAt.toUtc().toIso8601String(),
      });
      draft = await outbox.confirmOpen(
        session: session,
        draft: draft,
        receipt: receipt,
      );
    }
    if (draft.state == 'closed') return draft;
    if (draft.state != 'active' && draft.state != 'conflict') {
      throw StateError('El servicio no puede sincronizarse.');
    }
    final items = await outbox.consumptions(session, draft.id);
    for (final item in items.where(
      (item) => !item.confirmed && !item.stockRejected,
    )) {
      draft = await synchronizeConsumption(session, item, draft.tableType);
    }
    return draft;
  }

  Future<StaffTableServiceDraft> synchronizeConsumption(
    SyncSession session,
    StaffTableConsumption consumption,
    String tableType,
  ) async {
    if (tableType != 'Billar' && tableType != 'Comanda') {
      throw ArgumentError('El tipo de servicio no es válido.');
    }
    if (consumption.stockRejected) {
      throw StateError('El consumo requiere revisión manual.');
    }
    Map<dynamic, dynamic> receipt;
    try {
      receipt = await _invoke(session, 'staff_table_add_consumption', {
        'requested_request_id': consumption.requestId,
        'requested_billar_id': session.billarId,
        'requested_service_id': consumption.serviceId,
        'requested_table_type': tableType,
        'requested_product_id': consumption.productId,
        'requested_product_name': consumption.productName,
        'requested_quantity': consumption.quantity,
        'requested_price': consumption.price,
        'requested_recorded_at':
            consumption.recordedAt.toUtc().toIso8601String(),
      });
    } on PostgrestException catch (error) {
      if (error.code == 'PST04') {
        await outbox.markStockRejected(session, consumption);
      }
      rethrow;
    }
    return outbox.confirmConsumption(
      session: session,
      consumption: consumption,
      receipt: receipt,
    );
  }

  Future<bool> cancelRejectedConsumption(
    SyncSession session,
    StaffTableConsumption consumption,
    String tableType,
  ) async {
    if (!consumption.stockRejected || consumption.confirmed ||
        (tableType != 'Billar' && tableType != 'Comanda')) {
      throw StateError('El consumo no está disponible para esta revisión.');
    }
    final receipt = await _invoke(
      session,
      'staff_table_cancel_unconfirmed_consumption',
      {
        'requested_request_id': consumption.requestId,
        'requested_billar_id': session.billarId,
        'requested_service_id': consumption.serviceId,
        'requested_table_type': tableType,
        'requested_product_id': consumption.productId,
        'requested_product_name': consumption.productName,
        'requested_quantity': consumption.quantity,
        'requested_price': consumption.price,
        'requested_recorded_at': consumption.recordedAt.toUtc().toIso8601String(),
      },
    );
    if (receipt['request_id'] != consumption.requestId ||
        receipt['service_id'] != consumption.serviceId ||
        receipt['billar_id'] != session.billarId ||
        receipt['actor_id'] != session.actorId ||
        !const {'confirmed', 'cancelled'}.contains(receipt['status'])) {
      throw const FormatException('La respuesta de revisión no es válida.');
    }
    if (receipt['status'] == 'confirmed') return false;
    await outbox.removeRejected(session, consumption);
    return true;
  }
}
