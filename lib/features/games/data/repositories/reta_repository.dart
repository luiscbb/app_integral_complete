import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../../../core/utils/uuid_v4.dart';

class RetaHistoryEntry {
  const RetaHistoryEntry({
    required this.gameType,
    required this.won,
    required this.method,
    required this.playerScore,
    required this.opponentScore,
    required this.date,
  });

  final String gameType;
  final bool won;
  final String method;
  final int playerScore;
  final int opponentScore;
  final DateTime date;

  factory RetaHistoryEntry.fromMap(Map<String, dynamic> map) {
    final date = DateTime.tryParse(map['match_date']?.toString() ?? '');
    if (map['game_type'] is! String ||
        map['won'] is! bool ||
        map['method'] is! String ||
        map['player_score'] is! int ||
        map['opponent_score'] is! int ||
        date == null) {
      throw const FormatException('El historial de retas no es válido.');
    }
    return RetaHistoryEntry(
      gameType: map['game_type'] as String,
      won: map['won'] as bool,
      method: map['method'] as String,
      playerScore: map['player_score'] as int,
      opponentScore: map['opponent_score'] as int,
      date: date.toLocal(),
    );
  }
}

class RetaRepository {
  RetaRepository({
    SupabaseClient? client,
    PreferencesService? preferences,
    Future<Database> Function()? openDatabase,
  }) : _client = client,
       _preferences = preferences ?? PreferencesService(),
       _openDatabase = openDatabase ?? (() => DatabaseHelper.instance.database);

  final SupabaseClient? _client;
  final PreferencesService _preferences;
  final Future<Database> Function() _openDatabase;
  SupabaseClient get _sup => _client ?? Supabase.instance.client;

  Future<List<RetaHistoryEntry>> listOwnResults() async {
    final guard = SyncSessionGuard(_sup, _preferences);
    final session = guard.capture();
    final response = await _sup
        .rpc('list_player_retas')
        .setHeader('Authorization', 'Bearer ${session.token}');
    guard.require(session);
    if (response is! List) {
      throw const FormatException(
        'El servidor no devolvió el historial de retas.',
      );
    }
    return response.map((item) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('El historial de retas no es válido.');
      }
      return RetaHistoryEntry.fromMap(item);
    }).toList();
  }

  Future<void> record({
    required String playerId,
    required String gameType,
    required bool won,
    required String method,
    required int playerScore,
    required int opponentScore,
    required double accuracy,
  }) async {
    final guard = SyncSessionGuard(_sup, _preferences);
    final session = guard.capture();
    final payload = <String, dynamic>{
      'p_game_type': gameType,
      'p_won': won,
      'p_method': method,
      'p_player_score': playerScore,
      'p_opponent_score': opponentScore,
      'p_accuracy': accuracy,
    };
    final db = await _openDatabase();
    guard.require(session);
    final pending = await db.transaction((txn) async {
      guard.require(session);
      final existing = await _readPending(txn, session);
      if (existing != null) {
        if (existing['player_id'] != playerId ||
            jsonEncode(existing['payload']) != jsonEncode(payload)) {
          throw StateError(
            'Hay una partida pendiente de confirmar. Reintenta esa partida antes de registrar otra.',
          );
        }
        return existing;
      }
      final pending = <String, dynamic>{
        'actor_id': session.actorId,
        'billar_id': session.billarId,
        'player_id': playerId,
        'request_id': newUuidV4(),
        'payload': payload,
      };
      await txn.insert('pending_player_retas', {
        ...pending,
        'payload': jsonEncode(payload),
      });
      guard.require(session);
      return pending;
    });
    await _send(db, pending, guard, session);
  }

  Future<bool> recoverPending() async {
    final guard = SyncSessionGuard(_sup, _preferences);
    final session = guard.capture();
    final db = await _openDatabase();
    guard.require(session);
    final pending = await _readPending(db, session);
    guard.require(session);
    if (pending == null) return false;
    await _send(db, pending, guard, session);
    return true;
  }

  Future<Map<String, dynamic>?> _readPending(
    DatabaseExecutor db,
    SyncSession session,
  ) async {
    final rows = await db.query(
      'pending_player_retas',
      where: 'actor_id = ? AND billar_id = ?',
      whereArgs: [session.actorId, session.billarId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final raw = row['payload'];
    if (raw is! String ||
        row['request_id'] is! String ||
        row['player_id'] is! String) {
      throw StateError('La partida pendiente no tiene un formato válido.');
    }
    final payload = jsonDecode(raw);
    if (payload is! Map<String, dynamic>) {
      throw StateError('La partida pendiente no tiene un formato válido.');
    }
    return {...row, 'payload': payload};
  }

  Future<void> _send(
    Database db,
    Map<String, dynamic> pending,
    SyncSessionGuard guard,
    SyncSession session,
  ) async {
    guard.require(session);
    final payload = pending['payload'] as Map<String, dynamic>;
    final response = await _sup
        .rpc(
          'record_player_reta',
          params: {'p_request_id': pending['request_id'], ...payload},
        )
        .setHeader('Authorization', 'Bearer ${session.token}');
    guard.require(session);
    if (response is! Map ||
        response['request_id'] != pending['request_id'] ||
        response['player_id'] != pending['player_id']) {
      throw StateError('El servidor no confirmó la partida del jugador.');
    }
    await db.transaction((txn) async {
      guard.require(session);
      final current = await _readPending(txn, session);
      if (current == null || current['request_id'] != pending['request_id']) {
        return;
      }
      if (current['player_id'] != pending['player_id'] ||
          jsonEncode(current['payload']) != jsonEncode(pending['payload'])) {
        throw StateError(
          'La partida pendiente cambió durante la confirmación.',
        );
      }
      await txn.delete(
        'pending_player_retas',
        where: 'request_id = ? AND actor_id = ? AND billar_id = ?',
        whereArgs: [pending['request_id'], session.actorId, session.billarId],
      );
      guard.require(session);
    });
  }
}
