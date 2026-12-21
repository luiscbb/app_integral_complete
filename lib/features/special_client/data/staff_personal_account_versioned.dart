import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/services/sync_session.dart';
import '../../../core/utils/uuid_v4.dart';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);
final _uuidAny = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

bool _sameJson(Object? left, Object? right) {
  if (left is List && right is List) {
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      if (!_sameJson(left[index], right[index])) return false;
    }
    return true;
  }
  if (left is Map && right is Map) {
    return left.length == right.length &&
        left.keys.every(
          (key) => right.containsKey(key) && _sameJson(left[key], right[key]),
        );
  }
  return left == right;
}

class StaffPersonalCheckpoint {
  const StaffPersonalCheckpoint({
    required this.snapshotId,
    required this.billarId,
    required this.clientKey,
    required this.revision,
    required this.clientName,
    required this.items,
  });

  final String snapshotId;
  final String billarId;
  final String clientKey;
  final int revision;
  final String? clientName;
  final List<Map<String, dynamic>> items;

  factory StaffPersonalCheckpoint.fromMap(
    Map<String, dynamic> map,
    SyncSession session,
    String clientKey,
  ) {
    final snapshotId = map['snapshot_id'];
    final revision = map['revision'];
    final rawItems = map['items'];
    if (snapshotId is! String ||
        !_uuid.hasMatch(snapshotId) ||
        map['billar_id'] != session.billarId ||
        map['client_key'] != clientKey ||
        revision is! int ||
        revision < 0 ||
        (map['client_name'] != null && map['client_name'] is! String) ||
        rawItems is! List ||
        rawItems.any((item) => item is! Map)) {
      throw const FormatException(
        'La instantánea de Cuenta personal no es válida.',
      );
    }
    return StaffPersonalCheckpoint(
      snapshotId: snapshotId,
      billarId: session.billarId,
      clientKey: clientKey,
      revision: revision,
      clientName: map['client_name'] as String?,
      items:
          rawItems
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList(),
    );
  }

  Map<String, Object?> toMap() => {
    'snapshot_id': snapshotId,
    'billar_id': billarId,
    'client_key': clientKey,
    'revision': revision,
    'client_name': clientName,
    'items': items,
  };
}

class StaffPersonalChange {
  const StaffPersonalChange({
    required this.requestId,
    required this.clientKey,
    required this.snapshotId,
    required this.payload,
    required this.status,
    required this.errorCode,
  });

  final String requestId;
  final String clientKey;
  final String snapshotId;
  final Map<String, dynamic> payload;
  final String status;
  final String? errorCode;
}

class StaffPersonalReview {
  const StaffPersonalReview({
    required this.ordinal,
    required this.requestId,
    required this.clientKey,
    required this.clientName,
    required this.actorId,
    required this.baseItems,
    required this.requestedItems,
    required this.createdAt,
  });

  final int ordinal;
  final String requestId;
  final String clientKey;
  final String clientName;
  final String actorId;
  final List<Map<String, dynamic>> baseItems;
  final List<Map<String, dynamic>> requestedItems;
  final DateTime createdAt;

  factory StaffPersonalReview.fromMap(Object? value) {
    if (value is! Map) {
      throw const FormatException('Una revisión remota no es válida.');
    }
    final map = Map<String, dynamic>.from(value);
    final ordinal = map['ordinal'];
    final requestId = map['request_id'];
    final clientKey = map['client_key'];
    final clientName = map['client_name'];
    final actorId = map['actor_id'];
    final baseItems = map['base_items'];
    final requestedItems = map['requested_items'];
    final createdAt = map['created_at'];
    if (ordinal is! int ||
        ordinal <= 0 ||
        requestId is! String ||
        !_uuid.hasMatch(requestId) ||
        clientKey is! String ||
        clientKey.isEmpty ||
        clientName is! String ||
        clientName.trim().isEmpty ||
        actorId is! String ||
        !_uuidAny.hasMatch(actorId) ||
        baseItems is! List ||
        requestedItems is! List ||
        baseItems.length > 200 ||
        requestedItems.length > 200 ||
        baseItems.any((item) => item is! Map) ||
        requestedItems.any((item) => item is! Map) ||
        createdAt is! String ||
        DateTime.tryParse(createdAt) == null) {
      throw const FormatException('Una revisión remota no es válida.');
    }
    return StaffPersonalReview(
      ordinal: ordinal,
      requestId: requestId,
      clientKey: clientKey,
      clientName: clientName,
      actorId: actorId,
      baseItems: baseItems
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(growable: false),
      requestedItems: requestedItems
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList(growable: false),
      createdAt: DateTime.parse(createdAt),
    );
  }
}

class StaffPersonalReviewPage {
  const StaffPersonalReviewPage({required this.items, required this.hasMore});

  final List<StaffPersonalReview> items;
  final bool hasMore;

  int? get beforeOrdinal => items.isEmpty ? null : items.last.ordinal;
}

class StaffPersonalSaveResult {
  const StaffPersonalSaveResult({required this.status, this.checkpoint});

  final String status;
  final StaffPersonalCheckpoint? checkpoint;
}

class StaffPersonalAccountVersioned {
  StaffPersonalAccountVersioned({
    required this.client,
    required this.database,
    required this.requireSession,
  });

  final SupabaseClient client;
  final Database database;
  final void Function(SyncSession) requireSession;
  final Map<
    (String, String, int, String, Session, String),
    Future<StaffPersonalSaveResult>
  >
  _recoveries = {};

  StaffPersonalChange _readChange(Map<String, Object?> row) {
    final payload = jsonDecode(row['payload'] as String);
    if (payload is! Map<String, dynamic>) {
      throw const FormatException('El cambio pendiente no es válido.');
    }
    return StaffPersonalChange(
      requestId: row['request_id'] as String,
      clientKey: row['client_key'] as String,
      snapshotId: row['snapshot_id'] as String,
      payload: payload,
      status: row['status'] as String,
      errorCode: row['error_code'] as String?,
    );
  }

  Future<List<StaffPersonalChange>> changes(SyncSession session) async {
    requireSession(session);
    final rows = await database.query(
      'staff_personal_account_change_outbox',
      where: 'actor_id = ? AND billar_id = ?',
      whereArgs: [session.actorId, session.billarId],
      orderBy: 'created_at, request_id',
    );
    requireSession(session);
    return rows.map(_readChange).toList(growable: false);
  }

  Future<StaffPersonalReviewPage> reviewPending(
    SyncSession session, {
    int? beforeOrdinal,
  }) async {
    requireSession(session);
    if (beforeOrdinal != null && beforeOrdinal <= 0) {
      throw ArgumentError.value(beforeOrdinal, 'beforeOrdinal');
    }
    final response = await client
        .rpc(
          'staff_personal_review_pending',
          params: {
            'requested_billar_id': session.billarId,
            'before_ordinal': beforeOrdinal,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! Map ||
        response['items'] is! List ||
        response['has_more'] is! bool) {
      throw const FormatException('La bandeja remota no es válida.');
    }
    final rawItems = response['items'] as List;
    final hasMore = response['has_more'] as bool;
    if (rawItems.length > 50 || (hasMore && rawItems.length != 50)) {
      throw const FormatException('La página de revisiones no es válida.');
    }
    final items = rawItems
        .map(StaffPersonalReview.fromMap)
        .toList(growable: false);
    var previousOrdinal = beforeOrdinal;
    final requestIds = <String>{};
    for (final item in items) {
      if ((previousOrdinal != null && item.ordinal >= previousOrdinal) ||
          !requestIds.add(item.requestId)) {
        throw const FormatException('El cursor de revisiones no es válido.');
      }
      previousOrdinal = item.ordinal;
    }
    return StaffPersonalReviewPage(items: items, hasMore: hasMore);
  }

  Future<StaffPersonalCheckpoint?> cachedCheckpoint(
    SyncSession session,
    String clientKey,
  ) async {
    requireSession(session);
    final rows = await database.query(
      'staff_personal_account_checkpoints',
      where: 'actor_id = ? AND billar_id = ? AND client_key = ?',
      whereArgs: [session.actorId, session.billarId, clientKey],
      limit: 1,
    );
    requireSession(session);
    if (rows.isEmpty) return null;
    final decoded = jsonDecode(rows.single['checkpoint_json'] as String);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('La instantánea local no es válida.');
    }
    final checkpoint = StaffPersonalCheckpoint.fromMap(
      decoded,
      session,
      clientKey,
    );
    if (rows.single['snapshot_id'] != checkpoint.snapshotId) {
      throw StateError(
        'La instantánea local no coincide con su identificador.',
      );
    }
    return checkpoint;
  }

  Future<StaffPersonalCheckpoint> checkpoint(
    SyncSession session,
    String clientKey,
  ) async {
    requireSession(session);
    final response = await client
        .rpc(
          'staff_personal_account_checkpoint',
          params: {
            'requested_billar_id': session.billarId,
            'requested_client_key': clientKey,
          },
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    requireSession(session);
    if (response is! Map) {
      throw const FormatException('La instantánea remota no es válida.');
    }
    final result = StaffPersonalCheckpoint.fromMap(
      Map<String, dynamic>.from(response),
      session,
      clientKey,
    );
    await database.transaction((txn) async {
      requireSession(session);
      final pending = await txn.query(
        'staff_personal_account_change_outbox',
        columns: ['request_id'],
        where:
            'actor_id = ? AND billar_id = ? AND client_key = ? AND status = ?',
        whereArgs: [session.actorId, session.billarId, clientKey, 'pending'],
        limit: 1,
      );
      if (pending.isNotEmpty) {
        throw StateError(
          'Recupera el cambio pendiente antes de actualizar la cuenta.',
        );
      }
      final existing = await txn.query(
        'staff_personal_account_checkpoints',
        where: 'actor_id = ? AND billar_id = ? AND client_key = ?',
        whereArgs: [session.actorId, session.billarId, clientKey],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final raw = jsonDecode(existing.single['checkpoint_json'] as String);
        if (raw is! Map<String, dynamic>) {
          throw const FormatException('La instantánea local no es válida.');
        }
        final previous = StaffPersonalCheckpoint.fromMap(
          raw,
          session,
          clientKey,
        );
        if (existing.single['snapshot_id'] != previous.snapshotId ||
            result.revision < previous.revision ||
            (result.revision == previous.revision &&
                (result.clientName != previous.clientName ||
                    !_sameJson(result.items, previous.items)))) {
          throw StateError(
            'La instantánea recibida entra en conflicto con la cuenta local.',
          );
        }
      }
      await _writeCheckpoint(txn, session, result);
      requireSession(session);
    });
    return result;
  }

  Future<void> _writeCheckpoint(
    DatabaseExecutor txn,
    SyncSession session,
    StaffPersonalCheckpoint checkpoint,
  ) async {
    await txn.insert('staff_personal_account_checkpoints', {
      'actor_id': session.actorId,
      'billar_id': session.billarId,
      'client_key': checkpoint.clientKey,
      'snapshot_id': checkpoint.snapshotId,
      'checkpoint_json': jsonEncode(checkpoint.toMap()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<StaffPersonalSaveResult> save({
    required SyncSession session,
    required StaffPersonalCheckpoint checkpoint,
    required String clientName,
    required List<Map<String, dynamic>> items,
  }) async {
    requireSession(session);
    if (session.actorId.trim().isEmpty ||
        session.billarId.trim().isEmpty ||
        checkpoint.billarId != session.billarId ||
        checkpoint.clientKey.isEmpty ||
        !_uuid.hasMatch(checkpoint.snapshotId) ||
        clientName.trim().isEmpty ||
        clientName.trim().length > 120 ||
        items.length > 200 ||
        items.any((item) {
          final id = item['product_id'];
          final quantity = item['quantity'];
          final price = item['price'];
          return id is! int ||
              id <= 0 ||
              quantity is! num ||
              !quantity.isFinite ||
              quantity <= 0 ||
              price is! num ||
              !price.isFinite ||
              price < 0;
        })) {
      throw ArgumentError('Los consumos de la cuenta no son válidos.');
    }
    final requestId = newUuidV4();
    final payload = <String, dynamic>{
      'requested_request_id': requestId,
      'requested_billar_id': session.billarId,
      'requested_client_key': checkpoint.clientKey,
      'requested_snapshot_id': checkpoint.snapshotId,
      'requested_client_name': clientName,
      'requested_items': items,
    };
    final encoded = jsonEncode(payload);
    await database.transaction((txn) async {
      requireSession(session);
      final saved = await txn.query(
        'staff_personal_account_checkpoints',
        columns: ['snapshot_id'],
        where: 'actor_id = ? AND billar_id = ? AND client_key = ?',
        whereArgs: [session.actorId, session.billarId, checkpoint.clientKey],
        limit: 1,
      );
      if (saved.length != 1 ||
          saved.single['snapshot_id'] != checkpoint.snapshotId) {
        throw StateError('La instantánea local de la cuenta cambió.');
      }
      final blocked = await txn.query(
        'staff_personal_account_change_outbox',
        columns: ['request_id'],
        where:
            'actor_id = ? AND billar_id = ? AND client_key = ? '
            "AND status IN ('pending', 'stock_rejected', 'rejected')",
        whereArgs: [session.actorId, session.billarId, checkpoint.clientKey],
        limit: 1,
      );
      if (blocked.isNotEmpty) {
        throw StateError(
          'La cuenta tiene un cambio pendiente de revisión o recuperación.',
        );
      }
      await txn.insert('staff_personal_account_change_outbox', {
        'request_id': requestId,
        'actor_id': session.actorId,
        'billar_id': session.billarId,
        'client_key': checkpoint.clientKey,
        'snapshot_id': checkpoint.snapshotId,
        'payload': encoded,
        'status': 'pending',
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      requireSession(session);
    });
    return recover(session, requestId);
  }

  Future<StaffPersonalSaveResult> recover(
    SyncSession session,
    String requestId,
  ) {
    requireSession(session);
    final key = (
      session.actorId,
      session.billarId,
      session.scopeGeneration,
      session.token,
      session.authSession,
      requestId,
    );
    final existing = _recoveries[key];
    if (existing != null) return existing;
    late final Future<StaffPersonalSaveResult> recovery;
    recovery = _recover(session, requestId).whenComplete(() {
      if (identical(_recoveries[key], recovery)) _recoveries.remove(key);
    });
    _recoveries[key] = recovery;
    return recovery;
  }

  Future<StaffPersonalSaveResult> _recover(
    SyncSession session,
    String requestId,
  ) async {
    requireSession(session);
    final rows = await database.query(
      'staff_personal_account_change_outbox',
      where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
      whereArgs: [requestId, session.actorId, session.billarId],
      limit: 1,
    );
    requireSession(session);
    if (rows.length != 1 || rows.single['status'] != 'pending') {
      throw StateError('El cambio no está pendiente de recuperación.');
    }
    final change = _readChange(rows.single);
    if (change.payload['requested_request_id'] != requestId ||
        change.payload['requested_billar_id'] != session.billarId ||
        change.payload['requested_client_key'] != change.clientKey ||
        change.payload['requested_snapshot_id'] != change.snapshotId) {
      throw const FormatException(
        'El cambio pendiente no corresponde a esta cuenta.',
      );
    }
    dynamic response;
    try {
      response = await client
          .rpc('staff_personal_save_versioned', params: change.payload)
          .setHeader('Authorization', 'Bearer ${session.token}');
    } on PostgrestException catch (error) {
      if ({
        'PST04',
        'PST01',
        'PST02',
        'PCA01',
        'PCA02',
        '22023',
        '42501',
        '23505',
        '55000',
      }.contains(error.code)) {
        await database.transaction((txn) async {
          requireSession(session);
          final updated = await txn.update(
            'staff_personal_account_change_outbox',
            {
              'status': error.code == 'PST04' ? 'stock_rejected' : 'rejected',
              'error_code': error.code,
            },
            where:
                'request_id = ? AND actor_id = ? AND billar_id = ? AND status = ?',
            whereArgs: [
              requestId,
              session.actorId,
              session.billarId,
              'pending',
            ],
          );
          if (updated != 1) {
            final rows = await txn.query(
              'staff_personal_account_change_outbox',
              where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
              whereArgs: [requestId, session.actorId, session.billarId],
              limit: 1,
            );
            if (rows.length != 1 ||
                rows.single['payload'] != jsonEncode(change.payload) ||
                rows.single['status'] !=
                    (error.code == 'PST04' ? 'stock_rejected' : 'rejected') ||
                rows.single['error_code'] != error.code) {
              throw StateError(
                'El cambio pendiente se modificó durante el rechazo.',
              );
            }
          }
          requireSession(session);
        });
      }
      rethrow;
    }
    requireSession(session);
    if (response is! Map ||
        response['request_id'] != requestId ||
        !{'applied', 'review_required'}.contains(response['status'])) {
      throw const FormatException(
        'El servidor no confirmó el cambio de cuenta.',
      );
    }
    final status = response['status'] as String;
    StaffPersonalCheckpoint? next;
    if (status == 'applied') {
      final raw = response['checkpoint'];
      if (raw is! Map) {
        throw const FormatException('La instantánea confirmada no es válida.');
      }
      next = StaffPersonalCheckpoint.fromMap(
        Map<String, dynamic>.from(raw),
        session,
        change.clientKey,
      );
      if (!_sameJson(next.items, change.payload['requested_items'])) {
        throw const FormatException(
          'Los consumos confirmados no coinciden con el cambio.',
        );
      }
      final requestedName = change.payload['requested_client_name'];
      if (requestedName is! String ||
          (next.items.isNotEmpty && next.clientName != requestedName.trim()) ||
          (next.items.isEmpty && next.clientName != null)) {
        throw const FormatException(
          'El nombre confirmado no coincide con el cambio.',
        );
      }
    }
    await database.transaction((txn) async {
      requireSession(session);
      final saved = await txn.query(
        'staff_personal_account_change_outbox',
        where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
        whereArgs: [requestId, session.actorId, session.billarId],
        limit: 1,
      );
      final confirmed = next;
      if (saved.isEmpty && confirmed != null) {
        final current = await txn.query(
          'staff_personal_account_checkpoints',
          where: 'actor_id = ? AND billar_id = ? AND client_key = ?',
          whereArgs: [session.actorId, session.billarId, change.clientKey],
          limit: 1,
        );
        if (current.length == 1 &&
            _sameJson(
              jsonDecode(current.single['checkpoint_json'] as String),
              confirmed.toMap(),
            )) {
          requireSession(session);
          return;
        }
      }
      if (saved.length == 1 &&
          status == 'review_required' &&
          saved.single['payload'] == jsonEncode(change.payload) &&
          saved.single['status'] == 'review_required') {
        requireSession(session);
        return;
      }
      if (saved.length != 1 ||
          saved.single['payload'] != jsonEncode(change.payload) ||
          saved.single['status'] != 'pending') {
        throw StateError(
          'El cambio pendiente se modificó durante la confirmación.',
        );
      }
      if (confirmed != null) {
        final current = await txn.query(
          'staff_personal_account_checkpoints',
          where: 'actor_id = ? AND billar_id = ? AND client_key = ?',
          whereArgs: [session.actorId, session.billarId, change.clientKey],
          limit: 1,
        );
        if (current.length != 1 ||
            current.single['snapshot_id'] != change.snapshotId) {
          throw StateError(
            'La instantánea local cambió durante la confirmación.',
          );
        }
        final rawCurrent = jsonDecode(
          current.single['checkpoint_json'] as String,
        );
        if (rawCurrent is! Map<String, dynamic>) {
          throw const FormatException('La instantánea local no es válida.');
        }
        final currentCheckpoint = StaffPersonalCheckpoint.fromMap(
          rawCurrent,
          session,
          change.clientKey,
        );
        if (confirmed.snapshotId == currentCheckpoint.snapshotId ||
            confirmed.revision != currentCheckpoint.revision + 1) {
          throw const FormatException('La revisión confirmada no es válida.');
        }
        await _writeCheckpoint(txn, session, confirmed);
        final removed = await txn.delete(
          'staff_personal_account_change_outbox',
          where:
              'request_id = ? AND actor_id = ? AND billar_id = ? AND status = ?',
          whereArgs: [requestId, session.actorId, session.billarId, 'pending'],
        );
        if (removed != 1) {
          throw StateError('El cambio confirmado ya no está disponible.');
        }
      } else {
        final updated = await txn.update(
          'staff_personal_account_change_outbox',
          {'status': 'review_required'},
          where:
              'request_id = ? AND actor_id = ? AND billar_id = ? AND status = ?',
          whereArgs: [requestId, session.actorId, session.billarId, 'pending'],
        );
        if (updated != 1) {
          throw StateError('No se pudo conservar el cambio para revisión.');
        }
      }
      requireSession(session);
    });
    return StaffPersonalSaveResult(status: status, checkpoint: next);
  }
}
