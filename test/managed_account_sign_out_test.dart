import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/routes/app_routes.dart';
import 'package:app_integral_complete/core/storage/account_storage.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/auth/presentation/pages/managed_account_sign_out.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('managed sign out closes account storage before navigating', (
    tester,
  ) async {
    final directory =
        (await tester.runAsync(
          () => Directory.systemTemp.createTemp('managed_logout_'),
        ))!;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const path = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(path, (_) async => directory.path);
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(PreferencesService().init);
    final transport = MockClient((request) async {
      if (request.url.path == '/auth/v1/logout') {
        return http.Response('', 204, request: request);
      }
      if (request.url.path != '/auth/v1/token') {
        throw StateError('Solicitud inesperada: ${request.url.path}');
      }
      final payload = base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'sub': 'actor-a',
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
          'refresh_token': 'refresh',
          'user': {
            'id': 'actor-a',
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

    try {
      await tester.runAsync(
        () => Supabase.initialize(
          url: 'http://localhost:54321',
          publishableKey: 'test-key',
          httpClient: transport,
          authOptions: const FlutterAuthClientOptions(
            autoRefreshToken: false,
            detectSessionInUri: false,
          ),
        ),
      );
      await tester.runAsync(
        () => Supabase.instance.client.auth.signInWithPassword(
          email: 'a@example.test',
          password: 'test',
        ),
      );
      AccountStorage.initialize(Supabase.instance.client);
      await tester.runAsync(
        () => AccountStorage.instance.activate(
          billarId: 'A',
          migrateLegacyOwner: false,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder:
                (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => signOutManagedAccount(context),
                    child: const Text('SALIR'),
                  ),
                ),
          ),
          routes: {AppRoutes.login: (_) => const Scaffold(body: Text('LOGIN'))},
        ),
      );
      await tester.tap(find.text('SALIR'));
      for (var i = 0; i < 100 && find.text('LOGIN').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('LOGIN'), findsOneWidget);
      expect(AccountStorage.instance.requiresRestart, isTrue);
      expect(() => PreferencesService().businessName, throwsStateError);
      await expectLater(DatabaseHelper.instance.database, throwsStateError);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(AccountStorage.instance.dispose);
      await tester.runAsync(Supabase.instance.dispose);
      transport.close();
      messenger.setMockMethodCallHandler(path, null);
      await tester.runAsync(() => directory.delete(recursive: true));
    }
  });
}
