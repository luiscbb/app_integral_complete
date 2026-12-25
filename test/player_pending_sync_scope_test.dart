import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/services/sync_service.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'pending player acknowledgment stays with its original session',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'player_pending_',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const path = MethodChannel('plugins.flutter.io/path_provider');
      const connectivity = MethodChannel(
        'dev.fluttercommunity.plus/connectivity',
      );
      const events = MethodChannel(
        'dev.fluttercommunity.plus/connectivity_status',
      );
      messenger.setMockMethodCallHandler(path, (_) async => directory.path);
      messenger.setMockMethodCallHandler(connectivity, (_) async => ['wifi']);
      messenger.setMockMethodCallHandler(events, (_) async => null);
      SharedPreferences.setMockInitialValues({'billar_id': 'A'});
      await PreferencesService().init();

      final pushStarted = Completer<void>();
      final releasePush = Completer<void>();
      var pausePush = true;
      final tokens = <String?>[];
      final mock = MockClient((request) async {
        Object data = [];
        if (request.url.path == '/auth/v1/token') {
          final email = (jsonDecode(request.body) as Map)['email'];
          final actor = email == 'b@example.test' ? 'actor-b' : 'actor-a';
          final payload = base64Url
              .encode(
                utf8.encode(
                  jsonEncode({
                    'sub': actor,
                    'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
                  }),
                ),
              )
              .replaceAll('=', '');
          data = {
            'access_token': 'eyJhbGciOiJub25lIn0.$payload.signature',
            'token_type': 'bearer',
            'expires_in': 3600,
            'refresh_token': 'refresh-$actor',
            'user': {
              'id': actor,
              'aud': 'authenticated',
              'app_metadata': <String, dynamic>{},
              'user_metadata': <String, dynamic>{},
              'created_at': '2025-01-01T00:00:00Z',
            },
          };
        } else if (request.url.path == '/rest/v1/players' &&
            request.method == 'POST') {
          tokens.add(request.headers['authorization']);
          if (pausePush) {
            pushStarted.complete();
            await releasePush.future;
          }
          data = {'id': 'remote-player'};
        } else if (request.method != 'GET' ||
            !request.url.path.startsWith('/rest/v1/')) {
          throw StateError('Solicitud inesperada: ${request.url.path}');
        }
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      });

      await Supabase.initialize(
        url: 'http://localhost:54321',
        publishableKey: 'test-key',
        httpClient: mock,
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
        ),
      );
      final client = Supabase.instance.client;
      final db = await DatabaseHelper.instance.database;
      final oldDebugPrint = debugPrint;
      final pushed = Completer<void>();
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message?.startsWith('[SyncService] Player pushed OK') == true &&
            !pushed.isCompleted) {
          pushed.complete();
        }
        oldDebugPrint(message, wrapWidth: wrapWidth);
      };
      try {
        await client.auth.signInWithPassword(
          email: 'a@example.test',
          password: 'test',
        );
        final token = client.auth.currentSession!.accessToken;
        final playerId = await db.insert('players', {
          'name': 'Pendiente',
          'billar_id': 'A',
          'client_id': 'pending-player',
          'synced': 0,
        });
        final sync = SyncService().syncAllPending();
        await pushStarted.future.timeout(const Duration(seconds: 5));
        final locked = Completer<void>();
        final releaseLock = Completer<void>();
        final blocker = db.transaction((_) async {
          locked.complete();
          await releaseLock.future;
        });
        await locked.future;
        try {
          releasePush.complete();
          await pushed.future.timeout(const Duration(seconds: 5));
          await Future<void>.delayed(Duration.zero);
          await client.auth.signInWithPassword(
            email: 'b@example.test',
            password: 'test',
          );
          releaseLock.complete();
          await sync;
        } finally {
          if (!releaseLock.isCompleted) releaseLock.complete();
          await blocker;
        }
        final pending =
            (await db.query(
              'players',
              where: 'id = ?',
              whereArgs: [playerId],
            )).single;
        expect(tokens, ['Bearer $token']);
        expect(pending['synced'], 0);
        expect(pending['cloud_id'], isNull);

        pausePush = false;
        await client.auth.signInWithPassword(
          email: 'a@example.test',
          password: 'test',
        );
        await SyncService().syncAllPending();
        final synced =
            (await db.query(
              'players',
              where: 'id = ?',
              whereArgs: [playerId],
            )).single;
        expect(synced['synced'], 1);
        expect(synced['cloud_id'], 'remote-player');
      } finally {
        if (!releasePush.isCompleted) releasePush.complete();
        debugPrint = oldDebugPrint;
        SyncService().dispose();
        await db.close();
        await Supabase.instance.dispose();
        mock.close();
        messenger.setMockMethodCallHandler(path, null);
        messenger.setMockMethodCallHandler(connectivity, null);
        messenger.setMockMethodCallHandler(events, null);
        await directory.delete(recursive: true);
      }
    },
  );
}
