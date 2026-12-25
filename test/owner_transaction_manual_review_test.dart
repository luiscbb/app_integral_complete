import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/services/owner_transaction_outbox.dart';
import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PST04 sale review survives migration and cannot be retried', () async {
    final directory = await Directory.systemTemp.createTemp(
      'owner_sale_review_',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    ffi.sqfliteFfiInit();

    final dbPath = path.join(
      directory.path,
      'BaumarSolutions',
      'database',
      'integral_pos_v1.db',
    );
    await Directory(path.dirname(dbPath)).create(recursive: true);
    final previous = await ffi.databaseFactoryFfi.openDatabase(
      dbPath,
      options: ffi.OpenDatabaseOptions(
        version: 69,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE pending_owner_transactions (
              kind TEXT NOT NULL CHECK (kind IN ('sale', 'purchase')),
              local_id INTEGER NOT NULL,
              actor_id TEXT NOT NULL,
              billar_id TEXT NOT NULL,
              request_id TEXT NOT NULL UNIQUE,
              payload TEXT NOT NULL,
              PRIMARY KEY (kind, local_id)
            )
          ''');
        },
      ),
    );
    final payload = {
      'p_cloud_id': null,
      'p_sale': {'total': 12.0},
      'p_details': <Map<String, dynamic>>[],
    };
    const requestId = '20000000-0000-4000-8000-000000000001';
    await previous.insert('pending_owner_transactions', {
      'kind': 'sale',
      'local_id': 17,
      'actor_id': 'actor-1',
      'billar_id': 'A',
      'request_id': requestId,
      'payload': jsonEncode(payload),
    });
    await previous.close();

    final authSession =
        Session.fromJson({
          'access_token': 'token',
          'token_type': 'bearer',
          'user': {
            'id': 'actor-1',
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2025-01-01T00:00:00Z',
          },
        })!;
    final session = (
      actorId: 'actor-1',
      billarId: 'A',
      token: 'token',
      authSession: authSession,
      scopeGeneration: 1,
    );
    void requireSession(SyncSession expected) {
      if (expected.actorId != session.actorId ||
          expected.billarId != session.billarId ||
          expected.scopeGeneration != session.scopeGeneration) {
        throw StateError('La sesión cambió.');
      }
    }

    var db = await DatabaseHelper.instance.database;
    try {
      expect(await db.getVersion(), 70);
      final outbox = OwnerTransactionOutbox(db, requireSession);
      final request = (requestId: requestId, payload: payload);
      await outbox.markManualReview(
        session: session,
        kind: 'sale',
        localId: 17,
        request: request,
        code: 'PST04',
        message: 'Existencia insuficiente.',
      );

      expect(
        await outbox.requiresManualReview(
          session: session,
          kind: 'sale',
          localId: 17,
        ),
        isTrue,
      );
      final stored = (await db.query('pending_owner_transactions')).single;
      expect(stored['request_id'], requestId);
      expect(stored['payload'], jsonEncode(payload));
      expect(stored['review_code'], 'PST04');
      expect(stored['review_message'], 'Existencia insuficiente.');
      await expectLater(
        outbox.prepare(session: session, kind: 'sale', localId: 17),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('no se reintentará'),
          ),
        ),
      );
    } finally {
      await db.close();
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    }
  });
}
