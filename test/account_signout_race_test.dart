import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/storage/account_storage.dart';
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
    'a late sign out never unlocks storage for a replacement session',
    () async {
      final directory = await Directory.systemTemp.createTemp('signout_race_');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const path = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(path, (_) async => directory.path);
      SharedPreferences.setMockInitialValues({});
      final prefs = PreferencesService();
      await prefs.init();
      final logoutStarted = Completer<void>();
      final releaseLogout = Completer<void>();
      final transport = MockClient((request) async {
        if (request.url.path == '/auth/v1/logout') {
          logoutStarted.complete();
          await releaseLogout.future;
          return http.Response('', 204, request: request);
        }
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
      await Supabase.initialize(
        url: 'http://localhost:54321',
        publishableKey: 'test-key',
        httpClient: transport,
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
        ),
      );
      final client = Supabase.instance.client;
      final helper = DatabaseHelper.instance;
      helper.requireAccountScope();
      final storage = AccountStorage(
        client: client,
        database: helper,
        preferences: prefs,
        allowReactivationForTesting: true,
      );
      try {
        await client.auth.signInWithPassword(
          email: 'a@example.test',
          password: 'test',
        );
        await storage.activate(billarId: 'COMUN', migrateLegacyOwner: false);
        final signOut = expectLater(storage.signOut(), throwsStateError);
        await logoutStarted.future.timeout(const Duration(seconds: 5));
        final closing = expectLater(storage.deactivate(), throwsStateError);
        await client.auth.signInWithPassword(
          email: 'b@example.test',
          password: 'test',
        );
        releaseLogout.complete();
        await Future.wait([signOut, closing]);
        expect(client.auth.currentUser?.id, 'actor-b');
        expect(storage.requiresRestart, isTrue);
        await expectLater(helper.database, throwsStateError);
        await expectLater(
          storage.activate(billarId: 'COMUN', migrateLegacyOwner: false),
          throwsStateError,
        );
      } finally {
        if (!releaseLogout.isCompleted) releaseLogout.complete();
        storage.retire();
        await helper.deactivateAccountDatabase();
        await storage.dispose();
        await Supabase.instance.dispose();
        transport.close();
        messenger.setMockMethodCallHandler(path, null);
        await directory.delete(recursive: true);
      }
    },
  );
}
