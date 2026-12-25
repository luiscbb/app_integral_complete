import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/services/sync_service.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'scheduled and queued syncs do not migrate to another session',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'sync_timer_scope_',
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
      messenger.setMockMethodCallHandler(events, (_) async => null);
      var checks = 0;
      Completer<void>? checkStarted;
      Completer<void>? releaseCheck;
      messenger.setMockMethodCallHandler(connectivity, (_) async {
        checks++;
        if (checkStarted != null && !checkStarted.isCompleted) {
          checkStarted.complete();
        }
        if (releaseCheck != null) await releaseCheck.future;
        return ['none'];
      });
      SharedPreferences.setMockInitialValues({'billar_id': 'A'});
      await PreferencesService().init();
      final mock = MockClient((request) async {
        if (request.url.path != '/auth/v1/token') {
          throw StateError('Solicitud inesperada: ${request.url.path}');
        }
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
        return http.Response(
          jsonEncode({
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
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      });
      final sync = SyncService();
      expect(sync.schedulePendingSync, returnsNormally);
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
      Future<void> login(String actor) async {
        await client.auth.signInWithPassword(
          email: '$actor@example.test',
          password: 'test',
        );
      }

      try {
        await login('a');
        sync.schedulePendingSync();
        await login('b');
        await login('a');
        await Future<void>.delayed(const Duration(milliseconds: 3200));
        expect(checks, 0);

        sync.schedulePendingSync();
        await login('a');
        await Future<void>.delayed(const Duration(milliseconds: 3200));
        expect(checks, 0);

        await login('a');
        checkStarted = Completer<void>();
        releaseCheck = Completer<void>();
        final first = sync.syncAllPending();
        await checkStarted.future.timeout(const Duration(seconds: 5));
        final queued = expectLater(sync.syncAllPending(), throwsStateError);
        sync.schedulePendingSync();
        await Future<void>.delayed(const Duration(milliseconds: 3200));
        await login('b');
        releaseCheck.complete();
        await Future.wait([first, queued]);
        releaseCheck = null;
        await Future<void>.delayed(const Duration(milliseconds: 3200));
        expect(checks, 1);

        await login('a');
        checkStarted = Completer<void>();
        releaseCheck = Completer<void>();
        final previousSession = sync.syncAllPending();
        await checkStarted.future.timeout(const Duration(seconds: 5));
        await login('b');
        final newSession = sync.syncAllPending();
        var newSessionCompleted = false;
        newSession.then((_) => newSessionCompleted = true);
        checkStarted = Completer<void>();
        final previousRelease = releaseCheck;
        releaseCheck = Completer<void>();
        previousRelease.complete();
        await previousSession;
        await checkStarted.future.timeout(const Duration(seconds: 5));
        expect(checks, 3);
        expect(newSessionCompleted, isFalse);
        releaseCheck.complete();
        await newSession;
        expect(newSessionCompleted, isTrue);
        releaseCheck = null;

        checkStarted = Completer<void>();
        sync.schedulePendingSync();
        await checkStarted.future.timeout(const Duration(seconds: 5));
        expect(checks, 4);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      } finally {
        if (releaseCheck != null && !releaseCheck.isCompleted) {
          releaseCheck.complete();
        }
        sync.dispose();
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
