import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/games/data/repositories/reta_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'lost response retains the request and retry confirms it only once',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = PreferencesService();
      await preferences.init();
      var scopeValid = true;
      final scoped = preferences.forScope(
        actorId: 'player-user',
        billarId: 'A',
        isCurrentScope: () => scopeValid,
      );
      final requests = <Map<String, dynamic>>[];
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp('reta_outbox_');
      final databasePath = path.join(directory.path, 'reta.db');
      var database = await databaseFactoryFfi.openDatabase(
        databasePath,
      );
      await database.execute('''
        CREATE TABLE pending_player_retas (
          request_id TEXT PRIMARY KEY, actor_id TEXT NOT NULL,
          billar_id TEXT NOT NULL, player_id TEXT NOT NULL,
          payload TEXT NOT NULL, UNIQUE (actor_id, billar_id)
        )
      ''');
      var loseResponse = true;
      var badReceipt = false;
      var invalidateScopeOnResponse = false;
      Completer<void>? releaseResponses;
      final bothRequestsReceived = Completer<void>();
      final client = SupabaseClient(
        'http://localhost:54321',
        'test-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          if (request.url.path == '/auth/v1/token') {
            final payload = base64Url
                .encode(
                  utf8.encode(
                    jsonEncode({
                      'sub': 'player-user',
                      'exp':
                          DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
                    }),
                  ),
                )
                .replaceAll('=', '');
            return http.Response(
              jsonEncode({
                'access_token': 'eyJhbGciOiJub25lIn0.$payload.signature',
                'token_type': 'bearer',
                'expires_in': 3600,
                'refresh_token': 'refresh',
                'user': {
                  'id': 'player-user',
                  'aud': 'authenticated',
                  'app_metadata': <String, dynamic>{},
                  'user_metadata': <String, dynamic>{},
                  'created_at': '2025-01-01T00:00:00Z',
                },
              }),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          expect(request.url.path, '/rest/v1/rpc/record_player_reta');
          final body = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          requests.add(body);
          if (loseResponse) throw http.ClientException('response lost');
          if (releaseResponses != null) {
            if (requests.length == 5) bothRequestsReceived.complete();
            await releaseResponses.future;
          }
          if (invalidateScopeOnResponse) scopeValid = false;
          return http.Response(
            jsonEncode({
              'request_id': body['p_request_id'],
              'player_id': badReceipt ? 'other-player' : 'cloud-player',
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      try {
        await client.auth.signInWithPassword(
          email: 'player@example.com',
          password: 'test',
        );
        final repository = RetaRepository(
          client: client,
          preferences: scoped,
          openDatabase: () async => database,
        );
        await expectLater(
          repository.record(
            playerId: 'cloud-player',
            gameType: 'Bola 9',
            won: true,
            method: 'combination',
            playerScore: 1,
            opponentScore: 0,
            accuracy: 10,
          ),
          throwsA(isA<http.ClientException>()),
        );
        expect(await database.query('pending_player_retas'), hasLength(1));
        await expectLater(
          repository.record(
            playerId: 'cloud-player',
            gameType: 'Bola 9',
            won: false,
            method: 'normal',
            playerScore: 0,
            opponentScore: 1,
            accuracy: 10,
          ),
          throwsStateError,
        );
        expect(requests, hasLength(1));
        loseResponse = false;
        badReceipt = true;
        await expectLater(repository.recoverPending(), throwsStateError);
        expect(await database.query('pending_player_retas'), hasLength(1));
        await database.close();
        database = await databaseFactoryFfi.openDatabase(databasePath);
        badReceipt = false;
        invalidateScopeOnResponse = true;
        await expectLater(repository.recoverPending(), throwsStateError);
        scopeValid = true;
        invalidateScopeOnResponse = false;
        expect(await database.query('pending_player_retas'), hasLength(1));
        releaseResponses = Completer<void>();
        final firstRecovery = repository.recoverPending();
        final secondRecovery =
            RetaRepository(
              client: client,
              preferences: scoped,
              openDatabase: () async => database,
            ).recoverPending();
        await bothRequestsReceived.future;
        releaseResponses.complete();
        expect(await Future.wait([firstRecovery, secondRecovery]), [
          true,
          true,
        ]);
        expect(await database.query('pending_player_retas'), isEmpty);
        expect(
          requests.map((request) => request['p_request_id']).toSet(),
          hasLength(1),
        );
        expect(
          requests.every((request) => request['p_method'] == 'combination'),
          isTrue,
        );
        scopeValid = false;
        await expectLater(repository.recoverPending(), throwsStateError);
      } finally {
        await database.close();
        await directory.delete(recursive: true);
        await client.dispose();
      }
    },
  );
}
