import 'dart:convert';
import 'dart:math' as math;

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../auth/data/staff_module_access_guard.dart';
import '../../auth/domain/staff_access.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/services/sync_session.dart';
import '../../../core/utils/uuid_v4.dart';

class PendingStaffPersonalAccountCheckout {
  const PendingStaffPersonalAccountCheckout({
    required this.requestId,
    required this.clientKey,
    required this.payload,
    required this.remoteSaleId,
  });

  final String requestId;
  final String clientKey;
  final Map<String, dynamic> payload;
  final int? remoteSaleId;
}

class StaffPersonalAccountCheckout {
  StaffPersonalAccountCheckout({
    required this.client,
    required this.requireSession,
    Database? database,
  }) : _database = database;

  final SupabaseClient client;
  final void Function(SyncSession) requireSession;
  final Database? _database;

  Future<Database> get _db async =>
      _database ?? DatabaseHelper.instance.database;

  Future<void> _requireAccess(SyncSession session) => requireStaffModuleAccess(
    client: client,
    session: session,
    requireSession: requireSession,
    module: StaffModule.personalAccountCharge,
  );

  PendingStaffPersonalAccountCheckout _read(Map<String, Object?> row) {
    final decoded = jsonDecode(row['payload'] as String);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('El cobro pendiente de Cuenta personal no es válido.');
    }
    return PendingStaffPersonalAccountCheckout(
      requestId: row['request_id'] as String,
      clientKey: row['client_key'] as String,
      payload: decoded,
      remoteSaleId: row['remote_sale_id'] as int?,
    );
  }

  Future<PendingStaffPersonalAccountCheckout?> pending(
    SyncSession session,
  ) async {
    requireSession(session);
    final rows = await (await _db).query(
      'staff_personal_account_checkout_outbox',
      where: 'actor_id = ? AND billar_id = ?',
      whereArgs: [session.actorId, session.billarId],
      limit: 1,
    );
    requireSession(session);
    return rows.isEmpty ? null : _read(rows.single);
  }

  Future<int> checkout({
    required SyncSession session,
    required String clientKey,
    required String clientName,
    required List<Map<String, dynamic>> accountItems,
    required String paymentMethod,
    required double total,
    required double paid,
  }) async {
    await _requireAccess(session);
    final request = await _prepare(
      session: session,
      clientKey: clientKey,
      clientName: clientName,
      accountItems: accountItems,
      paymentMethod: paymentMethod,
      total: total,
      paid: paid,
    );
    return _complete(session, request);
  }

  Future<int?> recover(SyncSession session) async {
    await _requireAccess(session);
    final request = await pending(session);
    if (request == null) return null;
    return _complete(session, request);
  }

  Future<PendingStaffPersonalAccountCheckout> _prepare({
    required SyncSession session,
    required String clientKey,
    required String clientName,
    required List<Map<String, dynamic>> accountItems,
    required String paymentMethod,
    required double total,
    required double paid,
  }) async {
    final items = <Map<String, Object>>[];
    for (final item in accountItems) {
      final id = item['product_id'];
      final name = item['product_name'];
      final quantity = item['quantity'];
      final price = item['price'];
      if (id is! int ||
          id <= 0 ||
          name is! String ||
          name.trim().isEmpty ||
          quantity is! num ||
          !quantity.isFinite ||
          quantity <= 0 ||
          price is! num ||
          !price.isFinite ||
          price < 0) {
        throw ArgumentError('Un consumo de Cuenta personal no es válido.');
      }
      items.add({
        'product_id': id,
        'product_name': name,
        'quantity': quantity,
        'price_at_sale': price,
      });
    }
    if (session.actorId.isEmpty ||
        session.billarId.isEmpty ||
        !RegExp(
          r'^client:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(clientKey) ||
        clientName.trim().isEmpty ||
        items.isEmpty ||
        !{'Efectivo', 'Tarjeta', 'Transferencia'}.contains(paymentMethod) ||
        !total.isFinite ||
        total < 0 ||
        !paid.isFinite ||
        paid + 0.000000001 < total) {
      throw ArgumentError(
        'Los datos de cobro de la cuenta personal no son válidos.',
      );
    }
    final calculatedTotal = items.fold<double>(
      0,
      (sum, item) =>
          sum +
          (item['quantity']! as num).toDouble() *
              (item['price_at_sale']! as num).toDouble(),
    );
    if (!calculatedTotal.isFinite ||
        (calculatedTotal - total).abs() >
            math.max(0.000001, calculatedTotal.abs() * 0.0000000001)) {
      throw ArgumentError(
        'El total no coincide con los consumos de la cuenta.',
      );
    }
    final payload = <String, Object?>{
      'p_billar_id': session.billarId,
      'p_source_module': 'personal_account',
      'p_sale_type': 'Cuenta personal · ${clientName.trim()}',
      'p_sale_date': DateTime.now().toUtc().toIso8601String(),
      'p_payment_method': paymentMethod,
      'p_total': total,
      'p_paid': paid,
      'p_customer_key': clientKey,
      'p_items': items,
    };
    final encoded = jsonEncode(payload);
    final db = await _db;
    return db.transaction((txn) async {
      requireSession(session);
      final pendingRows = await txn.query(
        'staff_personal_account_checkout_outbox',
        where: 'actor_id = ? AND billar_id = ?',
        whereArgs: [session.actorId, session.billarId],
        limit: 1,
      );
      if (pendingRows.isNotEmpty) {
        throw StateError(
          'Hay un cobro de Cuenta personal pendiente; recupéralo antes de cobrar otro.',
        );
      }
      final quickSaleRows = await txn.query(
        'pending_staff_sales',
        where: 'actor_id = ? AND billar_id = ?',
        whereArgs: [session.actorId, session.billarId],
        limit: 1,
      );
      if (quickSaleRows.isNotEmpty) {
        throw StateError(
          'Hay una venta rápida pendiente; recupérala antes de cobrar la cuenta.',
        );
      }
      final requestId = newUuidV4();
      await txn.insert('staff_personal_account_checkout_outbox', {
        'actor_id': session.actorId,
        'billar_id': session.billarId,
        'request_id': requestId,
        'client_key': clientKey,
        'payload': encoded,
      });
      requireSession(session);
      return PendingStaffPersonalAccountCheckout(
        requestId: requestId,
        clientKey: clientKey,
        payload: Map<String, dynamic>.from(payload),
        remoteSaleId: null,
      );
    });
  }

  Future<int> _send(
    SyncSession session,
    PendingStaffPersonalAccountCheckout request,
  ) async {
    final queued = await pending(session);
    if (queued == null ||
        queued.requestId != request.requestId ||
        queued.clientKey != request.clientKey ||
        jsonEncode(queued.payload) != jsonEncode(request.payload)) {
      throw StateError('El cobro pendiente cambió durante la operación.');
    }
    if (queued.remoteSaleId != null) return queued.remoteSaleId!;
    final response = await client
        .rpc(
          'record_staff_sale',
          params: {...request.payload, 'p_request_id': request.requestId},
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! num ||
        !response.isFinite ||
        response <= 0 ||
        response != response.truncate()) {
      throw StateError('El servidor no confirmó el cobro de Cuenta personal.');
    }
    final remoteSaleId = response.toInt();
    final db = await _db;
    await db.transaction((txn) async {
      requireSession(session);
      final rows = await txn.query(
        'staff_personal_account_checkout_outbox',
        where: 'actor_id = ? AND billar_id = ? AND request_id = ?',
        whereArgs: [session.actorId, session.billarId, request.requestId],
        limit: 1,
      );
      if (rows.length != 1 ||
          rows.single['client_key'] != request.clientKey ||
          rows.single['payload'] != jsonEncode(request.payload) ||
          (rows.single['remote_sale_id'] != null &&
              rows.single['remote_sale_id'] != remoteSaleId)) {
        throw StateError('El cobro pendiente cambió durante la confirmación.');
      }
      await txn.update(
        'staff_personal_account_checkout_outbox',
        {'remote_sale_id': remoteSaleId},
        where: 'actor_id = ? AND billar_id = ? AND request_id = ?',
        whereArgs: [session.actorId, session.billarId, request.requestId],
      );
      requireSession(session);
    });
    return remoteSaleId;
  }

  Future<int> _complete(
    SyncSession session,
    PendingStaffPersonalAccountCheckout request,
  ) async {
    final remoteSaleId = await _send(session, request);
    final response = await client
        .rpc(
          'get_staff_sale_reconciliation',
          params: {
            'p_request_id': request.requestId,
            'p_billar_id': session.billarId,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! Map<String, dynamic>) {
      throw StateError('El comprobante de Cuenta personal no es válido.');
    }
    final receipt = _validateReceipt(response, session, request, remoteSaleId);
    final db = await _db;
    return db.transaction((txn) async {
      requireSession(session);
      final completedRows = await txn.query(
        'reconciled_staff_sales',
        where: 'actor_id = ? AND billar_id = ? AND request_id = ?',
        whereArgs: [session.actorId, session.billarId, request.requestId],
        limit: 1,
      );
      if (completedRows.isNotEmpty) {
        if (completedRows.single['payload'] != jsonEncode(request.payload) ||
            completedRows.single['remote_sale_id'] != remoteSaleId) {
          throw StateError('La cuenta ya se concilió con otro comprobante.');
        }
        return completedRows.single['local_sale_id'] as int;
      }
      final pendingRows = await txn.query(
        'staff_personal_account_checkout_outbox',
        where: 'actor_id = ? AND billar_id = ? AND request_id = ?',
        whereArgs: [session.actorId, session.billarId, request.requestId],
        limit: 1,
      );
      if (pendingRows.length != 1 ||
          pendingRows.single['payload'] != jsonEncode(request.payload) ||
          pendingRows.single['remote_sale_id'] != remoteSaleId) {
        throw StateError('El cobro pendiente cambió durante la conciliación.');
      }

      final localProductIds = <int, int>{};
      for (final stock in receipt.stock) {
        final rows = await _localProductRows(txn, session, stock.id);
        if (rows.length != 1 ||
            rows.single['synced'] != 1 ||
            rows.single['stock_conflict'] != 0) {
          throw StateError(
            'El inventario local requiere revisión antes de conciliar.',
          );
        }
        final row = rows.single;
        final localId = row['id'] as int;
        localProductIds[stock.id] = localId;
        final revision = row['stock_revision'] as int?;
        final currentStock = (row['stock'] as num?)?.toDouble();
        if (revision == null || currentStock == null) {
          throw StateError('La revisión de inventario local no es válida.');
        }
        if (revision == stock.revision && currentStock != stock.stock) {
          throw StateError(
            'La revisión de inventario tiene valores diferentes.',
          );
        }
        if (revision < stock.revision) {
          await txn.update(
            'products',
            {'stock': stock.stock, 'stock_revision': stock.revision},
            where: 'id = ? AND billar_id = ?',
            whereArgs: [localId, session.billarId],
          );
        }
      }
      for (final item in receipt.items) {
        localProductIds[item.id] ??= await _localProductId(
          txn,
          session,
          item.id,
        );
      }

      final saleRows = await txn.query(
        'sales_history',
        where: 'cloud_id = ?',
        whereArgs: [remoteSaleId.toString()],
        limit: 2,
      );
      if (saleRows.length > 1) {
        throw StateError('La venta remota está duplicada en el dispositivo.');
      }
      final int localSaleId;
      if (saleRows.isEmpty) {
        localSaleId = await txn.insert('sales_history', {
          'billar_id': session.billarId,
          'total': receipt.total,
          'paid': receipt.paid,
          'date': receipt.date,
          'type': receipt.type,
          'source_module': 'personal_account',
          'payment_method': receipt.paymentMethod,
          'customer_key': receipt.customerKey,
          'cancelled': 0,
          'synced': 1,
          'cloud_id': remoteSaleId.toString(),
        });
      } else {
        final row = saleRows.single;
        if (row['billar_id'] != session.billarId ||
            row['type'] != receipt.type ||
            row['source_module'] != 'personal_account' ||
            row['customer_key'] != receipt.customerKey ||
            row['total'] != receipt.total ||
            row['paid'] != receipt.paid ||
            row['date'] != receipt.date ||
            row['payment_method'] != receipt.paymentMethod) {
          throw StateError('La venta local no coincide con el comprobante.');
        }
        localSaleId = row['id'] as int;
      }

      final details = await txn.query(
        'sale_details',
        where: 'sale_id = ?',
        whereArgs: [localSaleId],
        orderBy: 'id',
      );
      if (details.isNotEmpty && details.length != receipt.items.length) {
        throw StateError('Los detalles locales no coinciden con la venta.');
      }
      for (var index = 0; index < receipt.items.length; index++) {
        final item = receipt.items[index];
        final localProductId = localProductIds[item.id];
        if (localProductId == null) {
          throw StateError(
            'Falta el producto local para conciliar el comprobante.',
          );
        }
        if (details.isEmpty) {
          await txn.insert('sale_details', {
            'sale_id': localSaleId,
            'product_id': localProductId,
            'product_name': item.name,
            'quantity': item.quantity,
            'price_at_sale': item.price,
            if (item.cost != null) 'cost_at_sale': item.cost,
            'cost_available': item.cost == null ? 0 : 1,
            'cancelled': 0,
          });
        } else {
          final detail = details[index];
          if (detail['product_id'] != localProductId ||
              detail['product_name'] != item.name ||
              detail['quantity'] != item.quantity ||
              detail['price_at_sale'] != item.price ||
              (item.cost != null &&
                  detail['cost_available'] == 1 &&
                  detail['cost_at_sale'] != item.cost)) {
            throw StateError('Los detalles locales no coinciden con la venta.');
          }
        }
      }
      await txn.insert('reconciled_staff_sales', {
        'actor_id': session.actorId,
        'billar_id': session.billarId,
        'request_id': request.requestId,
        'payload': jsonEncode(request.payload),
        'remote_sale_id': remoteSaleId,
        'local_sale_id': localSaleId,
      });
      await txn.update(
        'personal_customer_accounts',
        {'items_json': '[]', 'updated_at': receipt.date, 'synced': 1},
        where: 'client_key = ? AND billar_id = ? AND synced = 1',
        whereArgs: [request.clientKey, session.billarId],
      );
      await txn.delete(
        'temp_reservations',
        where:
            "source = ? AND source_key = ? AND product_id IN "
            "(SELECT id FROM products WHERE billar_id = ?)",
        whereArgs: ['customer', request.clientKey, session.billarId],
      );
      final deleted = await txn.delete(
        'staff_personal_account_checkout_outbox',
        where: 'actor_id = ? AND billar_id = ? AND request_id = ?',
        whereArgs: [session.actorId, session.billarId, request.requestId],
      );
      if (deleted != 1) {
        throw StateError('El cobro pendiente ya no existe.');
      }
      requireSession(session);
      return localSaleId;
    });
  }

  Future<List<Map<String, Object?>>> _localProductRows(
    DatabaseExecutor txn,
    SyncSession session,
    int cloudProductId,
  ) async {
    final byCloudId = await txn.query(
      'products',
      columns: [
        'id',
        'billar_id',
        'stock',
        'stock_revision',
        'synced',
        'stock_conflict',
      ],
      where: 'cloud_id = ? AND billar_id = ?',
      whereArgs: [cloudProductId.toString(), session.billarId],
      limit: 2,
    );
    if (byCloudId.isNotEmpty) return byCloudId;
    return txn.query(
      'products',
      columns: [
        'id',
        'billar_id',
        'stock',
        'stock_revision',
        'synced',
        'stock_conflict',
      ],
      where: 'id = ? AND billar_id = ?',
      whereArgs: [cloudProductId, session.billarId],
      limit: 2,
    );
  }

  Future<int> _localProductId(
    DatabaseExecutor txn,
    SyncSession session,
    int cloudProductId,
  ) async {
    final rows = await _localProductRows(txn, session, cloudProductId);
    if (rows.length != 1 || rows.single['billar_id'] != session.billarId) {
      throw StateError(
        'Falta el producto local para conciliar el comprobante.',
      );
    }
    return rows.single['id'] as int;
  }
}

_PersonalAccountReceipt _validateReceipt(
  Map<String, dynamic> response,
  SyncSession session,
  PendingStaffPersonalAccountCheckout request,
  int remoteSaleId,
) {
  final payload = request.payload;
  final rawItems = response['items'];
  final rawStock = response['stock'];
  final requestedItems = payload['p_items'];
  if (response['request_id'] != request.requestId ||
      response['billar_id'] != session.billarId ||
      response['sale_id'] != remoteSaleId ||
      response['source_module'] != 'personal_account' ||
      response['type'] != payload['p_sale_type'] ||
      response['customer_key'] != request.clientKey ||
      response['date'] != payload['p_sale_date'] ||
      response['payment_method'] != payload['p_payment_method'] ||
      response['total'] != payload['p_total'] ||
      response['paid'] != payload['p_paid'] ||
      response['cancelled'] != false ||
      rawItems is! List ||
      requestedItems is! List ||
      rawItems.length != requestedItems.length ||
      rawStock is! List ||
      rawStock.isEmpty) {
    throw StateError('El comprobante no corresponde al cobro pendiente.');
  }
  final items = <_PersonalSaleItem>[];
  for (var index = 0; index < rawItems.length; index++) {
    final raw = rawItems[index];
    final requested = requestedItems[index];
    if (raw is! Map ||
        requested is! Map ||
        raw['product_id'] != requested['product_id'] ||
        raw['quantity'] != requested['quantity'] ||
        raw['price_at_sale'] != requested['price_at_sale'] ||
        raw['cancelled'] != false ||
        raw['product_id'] is! int ||
        raw['product_name'] is! String ||
        raw['quantity'] is! num ||
        raw['price_at_sale'] is! num ||
        (raw.containsKey('cost_at_sale') &&
            (raw['cost_at_sale'] is! num ||
                !(raw['cost_at_sale'] as num).isFinite ||
                (raw['cost_at_sale'] as num) < 0))) {
      throw StateError('Un detalle del comprobante no es válido.');
    }
    items.add((
      id: raw['product_id'] as int,
      name: raw['product_name'] as String,
      quantity: (raw['quantity'] as num).toDouble(),
      price: (raw['price_at_sale'] as num).toDouble(),
      cost: (raw['cost_at_sale'] as num?)?.toDouble(),
    ));
  }
  final stockIds = <int>{};
  final stock = <_PersonalSaleStock>[];
  for (final raw in rawStock) {
    if (raw is! Map ||
        raw['product_id'] is! int ||
        (raw['product_id'] as int) <= 0 ||
        !stockIds.add(raw['product_id'] as int) ||
        raw['stock'] is! num ||
        !(raw['stock'] as num).isFinite ||
        raw['stock_revision'] is! int ||
        (raw['stock_revision'] as int) < 0) {
      throw StateError('El inventario del comprobante no es válido.');
    }
    stock.add((
      id: raw['product_id'] as int,
      stock: (raw['stock'] as num).toDouble(),
      revision: raw['stock_revision'] as int,
    ));
  }
  return (
    type: response['type'] as String,
    date: response['date'] as String,
    paymentMethod: response['payment_method'] as String,
    customerKey: response['customer_key'] as String,
    total: (response['total'] as num).toDouble(),
    paid: (response['paid'] as num).toDouble(),
    items: items,
    stock: stock,
  );
}

typedef _PersonalSaleItem =
    ({int id, String name, double quantity, double price, double? cost});
typedef _PersonalSaleStock = ({int id, double stock, int revision});
typedef _PersonalAccountReceipt =
    ({
      String type,
      String date,
      String paymentMethod,
      String customerKey,
      double total,
      double paid,
      List<_PersonalSaleItem> items,
      List<_PersonalSaleStock> stock,
    });
