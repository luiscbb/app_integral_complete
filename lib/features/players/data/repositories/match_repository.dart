import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../../core/utils/uuid_v4.dart';
import '../../domain/entities/match_result.dart';

class MatchRepository {
  MatchRepository({
    SupabaseClient? client,
    PreferencesService? preferences,
    Future<Database> Function()? openDatabase,
    void Function()? scheduleSync,
  }) : _client = client,
       _prefs = preferences ?? PreferencesService(),
       _openDatabase = openDatabase ?? (() => DatabaseHelper.instance.database),
       _scheduleSync =
           scheduleSync ?? (() => SyncService().schedulePendingSync());

  final SupabaseClient? _client;
  final PreferencesService _prefs;
  final Future<Database> Function() _openDatabase;
  final void Function() _scheduleSync;
  SupabaseClient get _sup => _client ?? Supabase.instance.client;

  Future<List<Map<String, dynamic>>> getMatchesForPlayer(int playerId) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final db = await _openDatabase();
    guard.require(session);
    final rows = await db.query(
      'match_results',
      where: 'player1_id = ? OR player2_id = ?',
      whereArgs: [playerId, playerId],
      orderBy: 'date DESC',
    );
    guard.require(session);
    return rows;
  }

  Future<void> recordHeadToHead(MatchResult match) async {
    if (match.player1Id == match.player2Id ||
        (match.isDraw && match.winnerId != null) ||
        (!match.isDraw &&
            match.winnerId != match.player1Id &&
            match.winnerId != match.player2Id)) {
      throw StateError('Selecciona dos jugadores y un resultado válidos.');
    }
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final db = await _openDatabase();
    guard.require(session);
    await db.transaction((txn) async {
      guard.require(session);
      final players = await txn.query(
        'players',
        columns: ['id'],
        where: 'id IN (?, ?) AND billar_id = ?',
        whereArgs: [match.player1Id, match.player2Id, session.billarId],
      );
      if (players.length != 2) {
        throw StateError('Los jugadores no pertenecen al billar actual.');
      }
      final payload = match.toMap();
      final date = DateTime.tryParse(payload['date'] as String);
      if (date == null) {
        throw StateError('La fecha de la partida no es válida.');
      }
      payload['date'] = date.toUtc().toIso8601String();
      final matchId = await txn.insert('match_results', payload);
      for (final playerId in [match.player1Id, match.player2Id]) {
        final won = match.winnerId == playerId;
        await txn.rawUpdate(
          '''
          UPDATE players SET
            wins = wins + ?, losses = losses + ?, draws = draws + ?,
            total_matches = wins + losses + draws + 1,
            golden_breaks = golden_breaks + ?,
            break_and_run = break_and_run + ?,
            opponent_8_ball_foul = opponent_8_ball_foul + ?,
            best_streak = CASE WHEN ? = 1 THEN MAX(best_streak, current_streak + 1)
              ELSE best_streak END,
            current_streak = CASE WHEN ? = 1 THEN current_streak + 1 ELSE 0 END
          WHERE id = ? AND billar_id = ?
        ''',
          [
            won ? 1 : 0,
            !won && !match.isDraw ? 1 : 0,
            match.isDraw ? 1 : 0,
            won && match.goldenBreak ? 1 : 0,
            won && match.breakAndRun ? 1 : 0,
            won && match.opponent8BallFoul ? 1 : 0,
            won ? 1 : 0,
            won ? 1 : 0,
            playerId,
            session.billarId,
          ],
        );
      }
      await txn.insert('pending_manual_matches', {
        'request_id': newUuidV4(),
        'actor_id': session.actorId,
        'billar_id': session.billarId,
        'match_id': matchId,
        'player1_id': match.player1Id,
        'player2_id': match.player2Id,
        'payload': jsonEncode(payload),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      guard.require(session);
    });
    _scheduleSync();
  }
}
