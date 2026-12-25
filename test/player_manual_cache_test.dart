import 'dart:async';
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
      Completer<void>? downloadStarted;
      Completer<void>? resumeDownload;
      var remoteWins = 0;
      var failDownload = false;
      final mock = MockClient((request) async {
        if (request.url.path == '/auth/v1/token') {
          final payload = base64Url.encode(utf8.encode(jsonEncode({
            'sub': 'owner',
            'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
          }))).replaceAll('=', '');
          return http.Response(
            jsonEncode({
              'access_token': 'eyJhbGciOiJub25lIn0.$payload.signature',
              'token_type': 'bearer',
              'expires_in': 3600,
              'refresh_token': 'refresh',
              'user': {
                'id': 'owner',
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
        if (request.url.path == '/functions/v1/player-admin') {
          return http.Response(
            '{}',
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path == '/rest/v1/players') {
          if (failDownload) throw http.ClientException('Sin conexión');
          if (downloadStarted != null) {
            downloadStarted.complete();
            await resumeDownload!.future;
          }
          return http.Response(
            jsonEncode([
              {
                'id': 'cloud-player',
                'name': 'Jugador',
                'billar_id': 'A',
                'is_active': true,
                'wins': remoteWins,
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
        final client = Supabase.instance.client;
        await client.auth.signInWithPassword(
          email: 'owner@example.test',
          password: 'test',
        );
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
        remoteWins = 9;
        downloadStarted = Completer<void>();
        resumeDownload = Completer<void>();
        final staleRead = expectLater(repository.getAll(), throwsStateError);
        await downloadStarted.future;
        try {
          await client.auth.signInWithPassword(
            email: 'owner@example.test',
            password: 'test',
          );
        } finally {
          resumeDownload.complete();
        }
        await staleRead;
        expect((await db.query('players')).single['wins'], 0);
        final cacheLocked = Completer<void>();
        final releaseCache = Completer<void>();
        final blocker = db.transaction((_) async {
          cacheLocked.complete();
          await releaseCache.future;
        });
        await cacheLocked.future;
        downloadStarted = Completer<void>();
        resumeDownload = Completer<void>();
        try {
          final staleCache = expectLater(repository.getAll(), throwsStateError);
          await downloadStarted.future;
          resumeDownload.complete();
          await Future<void>.delayed(Duration.zero);
          await client.auth.signInWithPassword(
            email: 'owner@example.test',
            password: 'test',
          );
          releaseCache.complete();
          await staleCache;
        } finally {
          if (!resumeDownload.isCompleted) resumeDownload.complete();
          if (!releaseCache.isCompleted) releaseCache.complete();
          await blocker;
        }
        expect((await db.query('players')).single['wins'], 0);
        failDownload = true;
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
