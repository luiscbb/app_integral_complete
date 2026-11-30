import 'dart:convert';

import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/tournaments/data/tournament_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'loads private tournament results and rejects a changed session',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = PreferencesService();
      await preferences.init();
      var currentScope = true;
      final scoped = preferences.forScope(
        actorId: 'player-user',
        billarId: 'A',
        isCurrentScope: () => currentScope,
      );
      var invalidateScope = false;
      var invalidResponse = false;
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
          expect(request.url.path, '/rest/v1/rpc/list_own_tournament_history');
          expect(jsonDecode(request.body), isNull);
          if (invalidateScope) currentScope = false;
          if (invalidResponse) {
            return http.Response(
              jsonEncode([{'id': 'incomplete'}]),
              200,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          return http.Response(
            jsonEncode([
              {
                'id': 'tournament',
                'name': 'COPA',
                'tournament_format': 'single',
                'is_active': true,
                'entries': [
                  {'id': 'own', 'name': ''},
                ],
                'matches': [
                  {
                    'id': 'own_match',
                    'round': 1,
                    'match_number': 1,
                    'player1_id': 'own',
                    'player2_id': 'rival',
                    'winner_entry_id': 'own',
                    'points': [
                      {'entry_id': 'own', 'method': 'combination'},
                      {'entry_id': 'rival', 'method': 'rival'},
                    ],
                  },
                ],
              },
            ]),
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
        final repository = TournamentRepository(
          client: client,
          preferences: scoped,
        );
        final history = await repository.historyForCurrentPlayer();
        expect(history.single.gamesWon, 1);
        expect(history.single.gamesLost, 1);
        expect(history.single.combinations, 1);
        expect(history.single.placement, 'POSICIÓN NO DISPONIBLE');
        invalidResponse = true;
        await expectLater(
          repository.historyForCurrentPlayer(),
          throwsFormatException,
        );
        invalidResponse = false;
        invalidateScope = true;
        await expectLater(
          repository.historyForCurrentPlayer(),
          throwsStateError,
        );
      } finally {
        await client.dispose();
      }
    },
  );
}
