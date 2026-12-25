import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/players/data/repositories/manual_match_sync.dart';
import 'package:app_integral_complete/features/players/data/repositories/match_repository.dart';
import 'package:app_integral_complete/features/players/domain/entities/match_result.dart';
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
    'offline manual match survives a lost response and syncs once',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = PreferencesService();
      await preferences.init();
      final scoped = preferences.forScope(
        actorId: 'owner',
        billarId: 'A',
        isCurrentScope: () => true,
      );
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp('manual_match_');
      final file = path.join(directory.path, 'test.db');
      var db = await databaseFactoryFfi.openDatabase(file);
      await db.execute('''
      CREATE TABLE players (
        id INTEGER PRIMARY KEY, billar_id TEXT NOT NULL, cloud_id TEXT,
        wins INTEGER NOT NULL DEFAULT 0, losses INTEGER NOT NULL DEFAULT 0,
        draws INTEGER NOT NULL DEFAULT 0, total_matches INTEGER NOT NULL DEFAULT 0,
        golden_breaks INTEGER NOT NULL DEFAULT 0, break_and_run INTEGER NOT NULL DEFAULT 0,
        opponent_8_ball_foul INTEGER NOT NULL DEFAULT 0,
        current_streak INTEGER NOT NULL DEFAULT 0, best_streak INTEGER NOT NULL DEFAULT 0
      )
    ''');
      await db.execute('''
      CREATE TABLE match_results (
        id INTEGER PRIMARY KEY, game_type TEXT, player1_id INTEGER,
        player2_id INTEGER, winner_id INTEGER, is_draw INTEGER,
        golden_break INTEGER, break_and_run INTEGER,
        opponent_8_ball_foul INTEGER, notes TEXT, date TEXT, synced INTEGER
      )
    ''');
      await db.execute('''
      CREATE TABLE pending_manual_matches (
        request_id TEXT PRIMARY KEY, actor_id TEXT NOT NULL, billar_id TEXT NOT NULL,
        match_id INTEGER NOT NULL UNIQUE, player1_id INTEGER NOT NULL,
        player2_id INTEGER NOT NULL, payload TEXT NOT NULL, remote_payload TEXT,
        created_at TEXT NOT NULL
      )
    ''');
      await db.insert('players', {'id': 1, 'billar_id': 'A', 'cloud_id': 'p1'});
      await db.insert('players', {'id': 2, 'billar_id': 'A', 'cloud_id': 'p2'});
      final requests = <Map<String, dynamic>>[];
      var loseResponse = true;
      var badReceipt = false;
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
                      'sub': 'owner',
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
          expect(request.url.path, '/rest/v1/rpc/record_manual_player_match');
          final body = Map<String, dynamic>.from(
            jsonDecode(request.body) as Map,
          );
          requests.add(body);
          if (loseResponse) throw http.ClientException('response lost');
          return http.Response(
            jsonEncode({
              'request_id': badReceipt ? 'wrong' : body['p_request_id'],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }),
      );
      try {
        await client.auth.signInWithPassword(
          email: 'a@b.test',
          password: 'test',
        );
        var scheduled = false;
        final repository = MatchRepository(
          client: client,
          preferences: scoped,
          openDatabase: () async => db,
          scheduleSync: () => scheduled = true,
        );
        await repository.recordHeadToHead(
          MatchResult(
            player1Id: 1,
            player2Id: 2,
            winnerId: 1,
            goldenBreak: true,
            notes: 'offline',
          ),
        );
        expect(scheduled, isTrue);
        expect(requests, isEmpty);
        final localPlayers = await db.query('players', orderBy: 'id');
        expect(localPlayers[0]['wins'], 1);
        expect(localPlayers[0]['golden_breaks'], 1);
        expect(localPlayers[1]['losses'], 1);
        expect(await db.query('pending_manual_matches'), hasLength(1));
        expect(await repository.getMatchesForPlayer(1), hasLength(1));
        final opening = Completer<void>();
        final resume = Completer<void>();
        final delayedRepository = MatchRepository(
          client: client,
          preferences: scoped,
          openDatabase: () async {
            opening.complete();
            await resume.future;
            return db;
          },
        );
        final oldRead = expectLater(
          delayedRepository.getMatchesForPlayer(1),
          throwsStateError,
        );
        await opening.future;
        try {
          await client.auth.signInWithPassword(
            email: 'a@b.test',
            password: 'test',
          );
        } finally {
          resume.complete();
        }
        await oldRead;
        final readLocked = Completer<void>();
        final releaseRead = Completer<void>();
        final blocker = db.transaction((_) async {
          readLocked.complete();
          await releaseRead.future;
        });
        await readLocked.future;
        try {
          final staleResult = expectLater(
            repository.getMatchesForPlayer(1),
            throwsStateError,
          );
          await Future<void>.delayed(Duration.zero);
          await client.auth.signInWithPassword(
            email: 'a@b.test',
            password: 'test',
          );
          releaseRead.complete();
          await staleResult;
        } finally {
          if (!releaseRead.isCompleted) releaseRead.complete();
          await blocker;
        }
        final session = SyncSessionGuard(client, scoped).capture();
        final sync = ManualMatchSync(client, scoped);
        await db.update(
          'players',
          {'cloud_id': null},
          where: 'id = ?',
          whereArgs: [2],
        );
        await expectLater(sync.sync(db, session), throwsStateError);
        expect(requests, isEmpty);
        expect(
          (await db.query('pending_manual_matches')).single['remote_payload'],
          isNull,
        );
        await db.update(
          'players',
          {'cloud_id': 'p2'},
          where: 'id = ?',
          whereArgs: [2],
        );
        await expectLater(
          sync.sync(db, session),
          throwsA(isA<http.ClientException>()),
        );
        final frozen =
            (await db.query('pending_manual_matches')).single['remote_payload'];
        expect(frozen, isNotNull);
        await db.close();
        db = await databaseFactoryFfi.openDatabase(file);
        loseResponse = false;
        badReceipt = true;
        await expectLater(sync.sync(db, session), throwsStateError);
        expect(await db.query('pending_manual_matches'), hasLength(1));
        badReceipt = false;
        await sync.sync(db, session);
        expect(requests, hasLength(3));
        expect(requests[0], requests[1]);
        expect(requests[1], requests[2]);
        expect(
          requests[0]['p_match_date'],
          (await db.query('match_results')).single['date'],
        );
        expect(await db.query('pending_manual_matches'), isEmpty);
        expect((await db.query('match_results')).single['synced'], 1);
        await sync.sync(db, session);
        expect(requests, hasLength(3));
        await expectLater(
          repository.recordHeadToHead(
            MatchResult(player1Id: 1, player2Id: 1, winnerId: 1),
          ),
          throwsStateError,
        );
        expect(await db.query('match_results'), hasLength(1));
        await db.execute('''
        CREATE TRIGGER reject_outbox BEFORE INSERT ON pending_manual_matches
        BEGIN SELECT RAISE(ABORT, 'outbox failed'); END
      ''');
        await expectLater(
          repository.recordHeadToHead(
            MatchResult(player1Id: 1, player2Id: 2, winnerId: 2),
          ),
          throwsA(isA<DatabaseException>()),
        );
        expect(await db.query('match_results'), hasLength(1));
        expect((await db.query('players', where: 'id = 2')).single['wins'], 0);
      } finally {
        await db.close();
        await directory.delete(recursive: true);
        await client.dispose();
      }
    },
  );
}
