import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/players/data/repositories/player_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'refresh preserves local manual stats until the outbox is confirmed',
    () async {
      final directory = await Directory.systemTemp.createTemp('player_cache_');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      SharedPreferences.setMockInitialValues({});
      final preferences = PreferencesService();
      await preferences.init();
      await preferences.setBillarId('A');
      final mock = MockClient((request) async {
        if (request.url.path == '/functions/v1/player-admin') {
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path == '/rest/v1/players') {
          return http.Response(
            jsonEncode([
              {
                'id': 'cloud-player',
                'name': 'Jugador',
                'billar_id': 'A',
                'is_active': true,
                'wins': 0,
                'losses': 0,
                'draws': 0,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return http.Response(
          '{}',
          404,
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
      final db = await DatabaseHelper.instance.database;
      try {
        final localId = await db.insert('players', {
          'name': 'Jugador',
          'billar_id': 'A',
          'cloud_id': 'cloud-player',
          'wins': 1,
          'total_matches': 1,
        });
        await db.insert('pending_manual_matches', {
          'request_id': 'pending',
          'actor_id': 'owner',
          'billar_id': 'A',
          'match_id': 1,
          'player1_id': localId,
          'player2_id': 2,
          'payload': '{}',
          'created_at': '2026-01-01',
        });
        final repository = PlayerRepository();
        expect((await repository.getAll()).single.stats.wins, 1);
        await db.delete('pending_manual_matches');
        expect((await repository.getAll()).single.stats.wins, 0);
      } finally {
        await db.close();
        await Supabase.instance.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      }
    },
  );
}
