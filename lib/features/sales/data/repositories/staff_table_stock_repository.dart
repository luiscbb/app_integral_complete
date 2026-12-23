import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../../core/services/sync_session.dart';
import '../../../quick_sale/data/staff_quick_sale_stock_reservation.dart';

class StaffTableStockSnapshot {
  const StaffTableStockSnapshot(this.resources, this.fetchedAt);

  final Map<int, StaffQuickSaleStockResource> resources;
  final DateTime fetchedAt;
}

class StaffTableStockRepository {
  const StaffTableStockRepository(
    this.database,
    this.remote,
    this.requireSession,
  );

  final Database database;
  final StaffQuickSaleStockReservation remote;
  final void Function(SyncSession) requireSession;

  Future<StaffTableStockSnapshot> read({
    required SyncSession session,
    required String context,
    required String? contextId,
  }) async {
    final resources = await remote
        .snapshotForContext(
          session: session,
          context: context,
          contextId: contextId,
          allowOverdrawn: true,
        )
        .timeout(const Duration(seconds: 8));
    final fetchedAt = DateTime.now().toUtc();
    final payload = jsonEncode([
      for (final resource in resources.values)
        {
          'product_id': resource.productId,
          'physical_stock': resource.physicalStock,
          'reserved_quantity': resource.reservedQuantity,
        },
    ]);
    await database.transaction((txn) async {
      requireSession(session);
      await txn.insert('staff_table_stock_cache', {
        'actor_id': session.actorId,
        'billar_id': session.billarId,
        'context': context,
        'context_id': contextId ?? '',
        'payload': payload,
        'fetched_at': fetchedAt.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      requireSession(session);
    });
    return StaffTableStockSnapshot(resources, fetchedAt);
  }

  Future<StaffTableStockSnapshot?> readCached({
    required SyncSession session,
    required String context,
    required String? contextId,
  }) async {
    requireSession(session);
    final rows = await database.query(
      'staff_table_stock_cache',
      where:
          'actor_id = ? AND billar_id = ? AND context = ? AND context_id = ?',
      whereArgs: [session.actorId, session.billarId, context, contextId ?? ''],
      limit: 1,
    );
    requireSession(session);
    if (rows.isEmpty) return null;
    final payload = rows.single['payload'];
    final fetchedAt = rows.single['fetched_at'];
    if (payload is! String || fetchedAt is! String) {
      throw const FormatException('La caché de existencias no es válida.');
    }
    final time = DateTime.tryParse(fetchedAt);
    if (time == null) {
      throw const FormatException('La fecha de existencias no es válida.');
    }
    return StaffTableStockSnapshot(
      StaffQuickSaleStockReservation.parseSnapshot(
        jsonDecode(payload),
        allowOverdrawn: true,
      ),
      time.toUtc(),
    );
  }
}
