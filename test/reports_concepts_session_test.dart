import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/reports/data/repositories/reports_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('concept operations remain bound to their original session', () async {
    final directory = await Directory.systemTemp.createTemp('concept_scope_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const path = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(path, (_) async => directory.path);
    SharedPreferences.setMockInitialValues({'billar_id': 'A'});
    final prefs = PreferencesService();
    await prefs.init();

    Session session(String token) =>
        Session.fromJson({
          'access_token': token,
          'token_type': 'bearer',
          'user': {
            'id': 'actor-a',
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2025-01-01T00:00:00Z',
          },
        })!;

    var auth = session('token-a');
    final requests = <http.Request>[];
    Completer<void>? started;
    Completer<void>? release;
    final transport = MockClient((request) async {
      requests.add(request);
      if (started != null) {
        started.complete();
        await release!.future;
      }
      return http.Response(
        request.method == 'GET'
            ? jsonEncode([
              {'name': 'REMOTO'},
            ])
            : '',
        request.method == 'GET' ? 200 : 201,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });
    final client = SupabaseClient(
      'https://example.test',
      'test-key',
      httpClient: transport,
    );
    final repo = ReportsRepository(currentSession: () => auth, client: client);
    final db = await DatabaseHelper.instance.database;
    final oldDebugPrint = debugPrint;
    try {
      await db.insert('cash_outflow_concepts', {
        'name': 'ORIGINAL',
        'billar_id': 'A',
      });
      await db.insert('cash_outflow_concepts', {
        'name': 'OTRO',
        'billar_id': 'B',
      });

      final locked = Completer<void>();
      final unlock = Completer<void>();
      final blocker = db.transaction((_) async {
        locked.complete();
        await unlock.future;
      });
      await locked.future;
      final operations = [
        expectLater(repo.getConcepts(), throwsStateError),
        expectLater(repo.addConcept('nuevo'), throwsStateError),
        expectLater(
          repo.renameConcept('original', 'renombrado'),
          throwsStateError,
        ),
        expectLater(repo.deleteConcept('original'), throwsStateError),
      ];
      await Future<void>.delayed(Duration.zero);
      await prefs.setBillarId('B');
      await prefs.setBillarId('A');
      unlock.complete();
      await Future.wait(operations);
      await blocker;
      expect(requests, isEmpty);
      expect(
        (await db.query(
          'cash_outflow_concepts',
          orderBy: 'name',
        )).map((row) => row['name']),
        ['ORIGINAL', 'OTRO'],
      );

      started = Completer<void>();
      release = Completer<void>();
      final backgroundStopped = Completer<void>();
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message?.contains('[Concepts] Background sync error:') == true) {
          backgroundStopped.complete();
        }
      };
      expect(await repo.getConcepts(), ['ORIGINAL']);
      await started.future;
      expect(requests.last.headers['authorization'], 'Bearer token-a');
      expect(requests.last.url.queryParameters['billar_id'], 'eq.A');
      auth = session('token-a');
      release.complete();
      await backgroundStopped.future;
      expect(
        await db.query(
          'cash_outflow_concepts',
          where: 'name = ?',
          whereArgs: ['REMOTO'],
        ),
        isEmpty,
      );

      started = Completer<void>();
      release = Completer<void>();
      final rename = expectLater(
        repo.renameConcept('original', 'renombrado'),
        throwsStateError,
      );
      await started.future;
      expect(requests.last.method, 'POST');
      expect(requests.last.headers['authorization'], 'Bearer token-a');
      auth = session('token-b');
      release.complete();
      await rename;
      expect(requests.where((request) => request.method == 'DELETE'), isEmpty);
      expect(
        (await db.query(
          'cash_outflow_concepts',
          where: 'billar_id = ?',
          whereArgs: ['A'],
        )).single['name'],
        'RENOMBRADO',
      );

      started = null;
      release = null;
      await repo.addConcept('nuevo');
      await repo.renameConcept('renombrado', 'final');
      await repo.deleteConcept('nuevo');
      expect(
        (await db.query(
          'cash_outflow_concepts',
          where: 'billar_id = ?',
          whereArgs: ['A'],
        )).single['name'],
        'FINAL',
      );
      expect(requests.last.headers['authorization'], 'Bearer token-b');
      expect(requests.last.method, 'DELETE');
      expect(await repo.getConcepts(), ['FINAL']);
      await Future.doWhile(() async {
        final rows = await db.query(
          'cash_outflow_concepts',
          where: 'name = ? AND billar_id = ?',
          whereArgs: ['REMOTO', 'A'],
        );
        if (rows.isNotEmpty) return false;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return true;
      }).timeout(const Duration(seconds: 3));
    } finally {
      debugPrint = oldDebugPrint;
      await db.close();
      client.dispose();
      transport.close();
      messenger.setMockMethodCallHandler(path, null);
      await directory.delete(recursive: true);
    }
  });
}
