import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/preferences_service.dart';

class ManualMatchSync {
  ManualMatchSync(this._client, this._preferences);

  final SupabaseClient _client;
  final PreferencesService _preferences;

  Future<void> sync(Database db, SyncSession session) async {
    final guard = SyncSessionGuard(_client, _preferences);
    guard.require(session);
    final rows = await db.query(
      'pending_manual_matches',
      where: 'actor_id = ? AND billar_id = ?',
      whereArgs: [session.actorId, session.billarId],
      orderBy: 'created_at, rowid',
    );
    for (final row in rows) {
      guard.require(session);
      final requestId = row['request_id'];
      if (requestId is! String || row['match_id'] is! int) {
        throw StateError('La partida manual pendiente no es válida.');
      }
      final payload = await db.transaction((txn) async {
        guard.require(session);
        final current = await txn.query(
          'pending_manual_matches',
          where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
          whereArgs: [requestId, session.actorId, session.billarId],
        );
        if (current.length != 1) {
          throw StateError('La partida manual pendiente cambió.');
        }
        final pending = current.single;
        final frozen = pending['remote_payload'];
        if (frozen is String) return _decode(frozen);
        final raw = pending['payload'];
        final player1 = pending['player1_id'];
        final player2 = pending['player2_id'];
        if (raw is! String || player1 is! int || player2 is! int) {
          throw StateError('La partida manual pendiente no es válida.');
        }
        final local = _decode(raw);
        final playerRows = await txn.query(
          'players',
          columns: ['id', 'cloud_id'],
          where: 'id IN (?, ?) AND billar_id = ?',
          whereArgs: [player1, player2, session.billarId],
        );
        final ids = <int, String>{};
        for (final player in playerRows) {
          final id = player['id'];
          final cloudId = player['cloud_id'];
          if (id is int && cloudId is String && cloudId.isNotEmpty) {
            ids[id] = cloudId;
          }
        }
        if (ids.length != 2) {
          throw StateError(
            'La partida espera a que ambos jugadores se sincronicen.',
          );
        }
        final winnerId = local['winner_id'];
        final date = local['date'];
        if (local['game_type'] is! String ||
            local['notes'] is! String ||
            date is! String ||
            DateTime.tryParse(date) == null ||
            local['golden_break'] is! int ||
            local['break_and_run'] is! int ||
            local['opponent_8_ball_foul'] is! int ||
            (winnerId != null && winnerId != player1 && winnerId != player2)) {
          throw StateError('La partida manual pendiente no es válida.');
        }
        final remote = <String, dynamic>{
          'p_request_id': requestId,
          'p_billar_id': session.billarId,
          'p_player1_id': ids[player1],
          'p_player2_id': ids[player2],
          'p_winner_id': winnerId == null ? null : ids[winnerId],
          'p_game_type': local['game_type'],
          'p_golden_break': local['golden_break'] == 1,
          'p_break_and_run': local['break_and_run'] == 1,
          'p_opponent_8_ball_foul': local['opponent_8_ball_foul'] == 1,
          'p_notes': local['notes'],
          'p_match_date': DateTime.parse(date).toUtc().toIso8601String(),
        };
        await txn.update(
          'pending_manual_matches',
          {'remote_payload': jsonEncode(remote)},
          where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
          whereArgs: [requestId, session.actorId, session.billarId],
        );
        guard.require(session);
        return remote;
      });
      guard.require(session);
      final response = await _client
          .rpc('record_manual_player_match', params: payload)
          .setHeader('Authorization', 'Bearer ${session.token}');
      guard.require(session);
      if (response is! Map || response['request_id'] != requestId) {
        throw StateError('El servidor no confirmó la partida manual.');
      }
      await db.transaction((txn) async {
        guard.require(session);
        final deleted = await txn.delete(
          'pending_manual_matches',
          where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
          whereArgs: [requestId, session.actorId, session.billarId],
        );
        if (deleted != 1) {
          throw StateError('La partida manual pendiente cambió.');
        }
        await txn.update(
          'match_results',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [row['match_id']],
        );
        guard.require(session);
      });
    }
  }

  Map<String, dynamic> _decode(String raw) {
    final value = jsonDecode(raw);
    if (value is! Map<String, dynamic>) {
      throw StateError(
        'La partida manual pendiente no tiene un formato válido.',
      );
    }
    return value;
  }
}
