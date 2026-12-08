import 'dart:convert';

import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/players/data/repositories/player_repository.dart';
import 'package:app_integral_complete/features/players/domain/entities/player_stats.dart';
import 'package:app_integral_complete/features/players/presentation/pages/add_player_page.dart';
import 'package:app_integral_complete/features/players/presentation/pages/player_access_pages.dart';
import 'package:app_integral_complete/features/players/presentation/pages/player_detail_page.dart';
import 'package:app_integral_complete/features/players/presentation/providers/players_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _RegistrationProvider extends PlayersProvider {
  _RegistrationProvider() : super(createOnly: true);

  @override
  Future<PlayerRegistrationResult> add({
    required String name,
    required String email,
    required String phone,
    required String nickname,
    required int handicap,
    String avatarPath = '',
  }) async => (
    player: PlayerEntity(
      name: name,
      nickname: nickname,
      email: email,
      phone: phone,
      handicap: handicap,
      playerCode: 'J123',
    ),
    temporaryPassword: 'temporal123',
  );
}

void main() {
  testWidgets('player portal opens statistics in read-only mode', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PlayerPortalPage(player: PlayerEntity(name: 'Jugador')),
      ),
    );

    expect(find.text('RETAS / TRAINING'), findsOneWidget);
    expect(find.text('MIS ESTADÍSTICAS'), findsOneWidget);

    await tester.tap(find.text('MIS ESTADÍSTICAS'));
    await tester.pumpAndSettle();

    final detail = tester.widget<PlayerDetailPage>(
      find.byType(PlayerDetailPage),
    );
    expect(detail.readOnly, isTrue);
  });

  testWidgets('registration shares access and hides it after sign-out', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'billar_id': 'A'});
    await PreferencesService().init();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
    String? shared;
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      shared = (call.arguments as Map)['text'] as String?;
      return '';
    });
    final transport = MockClient((request) async {
      if (request.url.path == '/auth/v1/logout') return http.Response('', 204);
      final payload = base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'sub': '00000000-0000-4000-8000-000000000001',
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
          'refresh_token': 'test',
          'user': {
            'id': '00000000-0000-4000-8000-000000000001',
            'aud': 'authenticated',
            'created_at': '2025-01-01T00:00:00Z',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
          },
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final provider = _RegistrationProvider();
    try {
      await tester.runAsync(
        () => Supabase.initialize(
          url: 'https://example.supabase.co',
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
          email: 'admin@example.test',
          password: 'test',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: AddPlayerPage(playersProvider: provider)),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre completo'),
        'Ana',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Correo del jugador'),
        'ana@example.test',
      );
      await tester.ensureVisible(
        find.widgetWithText(TextFormField, 'Teléfono'),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Teléfono'),
        '5512345678',
      );
      await tester.ensureVisible(find.text('REGISTRAR JUGADOR'));
      await tester.tap(find.text('REGISTRAR JUGADOR'));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('ACCESO PROVISIONAL'), findsOneWidget);
      await tester.tap(find.text('COMPARTIR'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shared, contains('Correo para iniciar sesión: ana@example.test'));
      expect(shared, contains('Código de jugador: J123'));
      expect(shared, contains('Contraseña temporal: temporal123'));
      await tester.runAsync(() => Supabase.instance.client.auth.signOut());
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.textContaining('El acceso temporal ya no está disponible.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'COMPARTIR'))
            .onPressed,
        isNull,
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Supabase.instance.dispose());
      provider.dispose();
      transport.close();
      messenger.setMockMethodCallHandler(shareChannel, null);
    }
  });
}
