import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/sync_session.dart';
import '../../../../core/storage/preferences_service.dart';
import '../../domain/entities/player_stats.dart';

typedef PlayerRegistrationResult =
    ({PlayerEntity player, String temporaryPassword});

typedef ManagerRegistrationResult =
    ({Map<String, dynamic> manager, String temporaryPassword});

class PlayerRepository {
  final _db = DatabaseHelper.instance;
  final _prefs = PreferencesService();
  SupabaseClient get _sup => Supabase.instance.client;

  Future<List<PlayerEntity>> getAll() async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final db = await _db.database;
    guard.require(session);

    try {
      try {
        await _invoke(
          'expire_players',
          {'billar_id': session.billarId},
          session: session,
        );
      } catch (e, st) {
        guard.require(session);
        debugPrint(
          '[PlayerRepository] Could not update expired enrollments: $e',
        );
        debugPrint('$st');
      }
      guard.require(session);
      final remoteRows = await _sup
          .from('players')
          .setHeader('Authorization', 'Bearer ${session.token}')
          .select()
          .eq('billar_id', session.billarId)
          .order('registered_at', ascending: false);

      guard.require(session);
      for (final remote in remoteRows) {
        await _cacheCloudPlayer(
          Map<String, dynamic>.from(remote),
          session: session,
        );
        guard.require(session);
      }
    } catch (e, st) {
      guard.require(session);
      debugPrint(
        '[PlayerRepository] Cloud refresh failed; showing local cache: $e',
      );
      debugPrint('$st');
    }

    guard.require(session);
    final rows = await db.query(
      'players',
      where: 'billar_id = ?',
      whereArgs: [session.billarId],
      orderBy: 'created_at DESC',
    );
    guard.require(session);
    return rows.map(PlayerEntity.fromMap).toList();
  }

  Future<PlayerEntity?> getCurrentAuthenticatedPlayer() async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final row =
        await _sup
            .from('players')
            .setHeader('Authorization', 'Bearer ${session.token}')
            .select()
            .eq('auth_user_id', session.actorId)
            .eq('billar_id', session.billarId)
            .maybeSingle();
    guard.require(session);
    if (row == null) return null;
    return PlayerEntity.fromCloudMap(
      Map<String, dynamic>.from(row),
      localId: null,
    );
  }

  Future<PlayerRegistrationResult> createRegisteredPlayer({
    required String name,
    required String email,
    required String phone,
    required String nickname,
    required int handicap,
    String avatarPath = '',
  }) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final avatarUrl = await _uploadAvatar(avatarPath, session);
    guard.require(session);
    final response = await _invoke('create_player', {
      'billar_id': session.billarId,
      'name': name.trim().toUpperCase(),
      'email': email.trim().toLowerCase(),
      'phone': phone.trim(),
      'nickname': nickname.trim().toUpperCase(),
      'handicap': handicap,
      'avatar_url': avatarUrl,
    }, session: session);
    final cloudPlayer = _asMap(
      response['player'],
      'No se recibió el jugador creado.',
    );
    final player = await _cacheConfirmedPlayer(cloudPlayer, session);
    final temporaryPassword = response['temporary_password'] as String?;
    if (temporaryPassword == null || temporaryPassword.isEmpty) {
      throw StateError('El servidor no devolvió la contraseña provisional.');
    }
    return (player: player, temporaryPassword: temporaryPassword);
  }

  Future<String?> updateRegistration(
    PlayerEntity player, {
    String? newAvatarPath,
  }) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    if (player.billarId != session.billarId) {
      throw StateError('El jugador no pertenece al billar actual.');
    }
    final cloudId = player.cloudId;
    final avatarUrl =
        newAvatarPath == null
            ? player.avatar
            : await _uploadAvatar(newAvatarPath, session);
    guard.require(session);
    final response = await _invoke(
      cloudId == null || cloudId.isEmpty ? 'create_player' : 'update_player',
      {
        'billar_id': session.billarId,
        if (cloudId != null && cloudId.isNotEmpty) 'player_id': cloudId,
        'local_id': player.id,
        'name': player.name.trim().toUpperCase(),
        'email': player.email.trim().toLowerCase(),
        'phone': player.phone.trim(),
        'nickname': player.nickname.trim().toUpperCase(),
        'handicap': player.handicap,
        'avatar_url': avatarUrl,
      },
      session: session,
    );
    final cloudPlayer = _asMap(
      response['player'],
      'No se recibió el jugador actualizado.',
    );
    if (cloudId == null || cloudId.isEmpty) {
      final localId = player.id;
      if (localId == null) {
        throw StateError('No se pudo asociar el jugador local con su cuenta.');
      }
      final linked = PlayerEntity.fromCloudMap(
        cloudPlayer,
        localId: localId,
      ).copyWith(
        id: localId,
        clientId: player.clientId,
        stats: player.stats,
        totalSeconds: player.totalSeconds,
        createdAt: player.createdAt,
        synced: false,
      );
      if (linked.billarId != session.billarId) {
        throw StateError('El jugador recibido pertenece a otro billar.');
      }
      try {
        final db = await _db.database;
        guard.require(session);
        await db.transaction((txn) async {
          guard.require(session);
          final changed = await txn.update(
            'players',
            linked.toMap()..['synced'] = 0,
            where: 'id = ? AND billar_id = ?',
            whereArgs: [localId, session.billarId],
          );
          if (changed != 1) {
            throw StateError(
              'El jugador quedó registrado en el servidor, pero ya no existe '
              'localmente. Verifica su estado antes de repetir la operación.',
            );
          }
          guard.require(session);
        });
        _requireRemoteSession(guard, session);
      } catch (_) {
        _requireRemoteSession(guard, session);
        rethrow;
      }
      unawaited(_syncPlayer(localId, linked, session));
    } else {
      await _cacheConfirmedPlayer(cloudPlayer, session);
    }
    return response['temporary_password'] as String?;
  }

  Future<void> archivePlayer(PlayerEntity player) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    if (player.billarId != session.billarId) {
      throw StateError('El jugador no pertenece al billar actual.');
    }
    final cloudId = player.cloudId;
    if (cloudId == null || cloudId.isEmpty) {
      final db = await _db.database;
      guard.require(session);
      await db.transaction((txn) async {
        guard.require(session);
        await txn.update(
          'players',
          {'is_active': 0, 'archived_at': DateTime.now().toIso8601String()},
          where: 'id = ? AND billar_id = ?',
          whereArgs: [player.id, session.billarId],
        );
        guard.require(session);
      });
      _requireLocalCommitSession(guard, session);
      return;
    }
    final response = await _invoke('archive_player', {
      'billar_id': session.billarId,
      'player_id': cloudId,
    }, session: session);
    await _cacheConfirmedPlayer(
      _asMap(response['player'], 'No se recibió el jugador archivado.'),
      session,
    );
  }

  Future<PlayerEntity> renewPlayer(PlayerEntity player) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    if (player.billarId != session.billarId) {
      throw StateError('El jugador no pertenece al billar actual.');
    }
    final cloudId = player.cloudId;
    if (cloudId == null || cloudId.isEmpty) {
      throw StateError('Este registro local aún no tiene cuenta en la nube.');
    }
    final response = await _invoke('renew_player', {
      'billar_id': session.billarId,
      'player_id': cloudId,
    }, session: session);
    return _cacheConfirmedPlayer(
      _asMap(response['player'], 'No se recibió el jugador renovado.'),
      session,
    );
  }

  Future<String> resetPlayerPassword(PlayerEntity player) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    if (player.billarId != session.billarId) {
      throw StateError('El jugador no pertenece al billar actual.');
    }
    final response = await _invoke('reset_player_password', {
      'billar_id': session.billarId,
      'player_id': player.cloudId,
    }, session: session);
    final password = response['temporary_password'] as String?;
    if (password == null || password.isEmpty) {
      throw StateError('El servidor no devolvió la contraseña provisional.');
    }
    return password;
  }

  Future<bool> isCurrentUserAdmin() async {
    if (_sup.auth.currentUser == null) return false;
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    try {
      final row =
          await _sup
              .from('business_memberships')
              .setHeader('Authorization', 'Bearer ${session.token}')
              .select('role')
              .eq('user_id', session.actorId)
              .eq('billar_id', session.billarId)
              .eq('is_active', true)
              .maybeSingle();
      guard.require(session);
      return row?['role'] == 'admin';
    } catch (e, st) {
      guard.require(session);
      debugPrint('[PlayerRepository] Could not resolve business role: $e');
      debugPrint('$st');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getManagers() async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final rows = await _sup
        .from('business_memberships')
        .setHeader('Authorization', 'Bearer ${session.token}')
        .select(
          'user_id, billar_id, email, role, is_active, must_change_password',
        )
        .eq('billar_id', session.billarId)
        .eq('role', 'manager')
        .isFilter('username', null)
        .order('created_at');
    guard.require(session);
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<ManagerRegistrationResult> createManager({
    required String name,
    required String email,
  }) async {
    final session = SyncSessionGuard(_sup, _prefs).capture();
    final response = await _invoke('create_manager', {
      'billar_id': session.billarId,
      'name': name.trim().toUpperCase(),
      'email': email.trim().toLowerCase(),
    }, session: session);
    final manager = _asMap(
      response['manager'],
      'No se recibió el encargado creado.',
    );
    final password = response['temporary_password'] as String?;
    if (password == null || password.isEmpty) {
      throw StateError('El servidor no devolvió la contraseña provisional.');
    }
    return (manager: manager, temporaryPassword: password);
  }

  Future<String> resetManagerPassword(String userId) async {
    final session = SyncSessionGuard(_sup, _prefs).capture();
    final response = await _invoke('reset_manager_password', {
      'billar_id': session.billarId,
      'user_id': userId,
    }, session: session);
    final password = response['temporary_password'] as String?;
    if (password == null || password.isEmpty) {
      throw StateError('El servidor no devolvió la contraseña provisional.');
    }
    return password;
  }

  Future<void> setManagerActive(String userId, bool isActive) async {
    final session = SyncSessionGuard(_sup, _prefs).capture();
    await _invoke('set_manager_active', {
      'billar_id': session.billarId,
      'user_id': userId,
      'is_active': isActive,
    }, session: session);
  }

  Future<int> insert(PlayerEntity player) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final db = await _db.database;
    guard.require(session);
    final now = DateTime.now();
    final localPlayer = player.copyWith(
      clientId: player.clientId.isEmpty ? _newClientId() : player.clientId,
      billarId: session.billarId,
      registeredAt:
          player.registeredAt.isEmpty
              ? now.toIso8601String()
              : player.registeredAt,
      expiresAt:
          player.expiresAt.isEmpty
              ? DateTime(now.year + 1, now.month, now.day).toIso8601String()
              : player.expiresAt,
    );
    final id = await db.transaction((txn) async {
      guard.require(session);
      final id = await txn.insert('players', localPlayer.toMap());
      guard.require(session);
      return id;
    });
    _requireLocalCommitSession(guard, session);
    unawaited(_syncPlayer(id, localPlayer.copyWith(id: id), session));
    return id;
  }

  Future<int> update(PlayerEntity player) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    if (player.billarId != session.billarId) {
      throw StateError('El jugador no pertenece al billar actual.');
    }
    final db = await _db.database;
    guard.require(session);
    final map = player.toMap()..['synced'] = 0;
    final changed = await db.transaction((txn) async {
      guard.require(session);
      final changed = await txn.update(
        'players',
        map,
        where: 'id = ? AND billar_id = ?',
        whereArgs: [player.id, session.billarId],
      );
      guard.require(session);
      return changed;
    });
    _requireLocalCommitSession(guard, session);
    if (changed > 0) {
      unawaited(_syncPlayer(player.id!, player.copyWith(synced: false), session));
    }
    return changed;
  }

  Future<int> delete(int id) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    final session = guard.capture();
    final db = await _db.database;
    guard.require(session);
    final changed = await db.transaction((txn) async {
      guard.require(session);
      final changed = await txn.update(
        'players',
        {'is_active': 0, 'archived_at': DateTime.now().toIso8601String()},
        where: 'id = ? AND billar_id = ?',
        whereArgs: [id, session.billarId],
      );
      guard.require(session);
      return changed;
    });
    _requireLocalCommitSession(guard, session);
    return changed;
  }

  void _requireLocalCommitSession(SyncSessionGuard guard, SyncSession session) {
    try {
      guard.require(session);
    } on StateError {
      throw StateError(
        'El cambio del jugador quedó guardado en la cuenta anterior. '
        'Verifica su estado antes de repetirlo.',
      );
    }
  }

  Future<void> _syncPlayer(
    int localId,
    PlayerEntity player,
    SyncSession session,
  ) async {
    try {
      final guard = SyncSessionGuard(_sup, _prefs);
      guard.require(session);
      final cloudId = await SyncService().pushPlayerToCloud(player);
      guard.require(session);
      if (cloudId != null) {
        final db = await _db.database;
        guard.require(session);
        await db.transaction((txn) async {
          guard.require(session);
          await txn.update(
            'players',
            {'synced': 1, 'cloud_id': cloudId},
            where: 'id = ? AND billar_id = ?',
            whereArgs: [localId, session.billarId],
          );
          guard.require(session);
        });
      }
    } catch (e, st) {
      debugPrint('[PlayerRepository] Sync failed for player $localId: $e');
      debugPrint('$st');
    }
  }

  void _requireRemoteSession(SyncSessionGuard guard, SyncSession session) {
    try {
      guard.require(session);
    } on StateError {
      throw StateError(
        'La operación pudo completarse en la cuenta anterior. '
        'Verifica su estado antes de repetirla.',
      );
    }
  }

  Future<PlayerEntity> _cacheConfirmedPlayer(
    Map<String, dynamic> row,
    SyncSession session,
  ) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    try {
      final player = await _cacheCloudPlayer(row, session: session);
      _requireRemoteSession(guard, session);
      return player;
    } catch (_) {
      _requireRemoteSession(guard, session);
      rethrow;
    }
  }

  Future<PlayerEntity> _cacheCloudPlayer(
    Map<String, dynamic> row, {
    required SyncSession session,
  }) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    guard.require(session);
    if (row['billar_id'] != session.billarId) {
      throw StateError('El jugador recibido pertenece a otro billar.');
    }
    final db = await _db.database;
    guard.require(session);
    final player = await db.transaction((txn) async {
      guard.require(session);
      final cloudId = row['id']?.toString();
      final existing =
          cloudId == null
              ? <Map<String, Object?>>[]
              : await txn.query(
                'players',
                where: 'cloud_id = ?',
                whereArgs: [cloudId],
                limit: 1,
              );
      final localId =
          existing.isEmpty ? null : (existing.first['id'] as num).toInt();
      var player = PlayerEntity.fromCloudMap(row, localId: localId);
      if (localId != null) {
        final pending = await txn.query(
          'pending_manual_matches',
          columns: ['request_id'],
          where: 'billar_id = ? AND (player1_id = ? OR player2_id = ?)',
          whereArgs: [player.billarId, localId, localId],
          limit: 1,
        );
        if (pending.isNotEmpty) {
          player = player.copyWith(
            stats: PlayerEntity.fromMap(existing.first).stats,
          );
        }
      }
      if (player.clientId.isEmpty) {
        final savedClientId =
            existing.isEmpty ? null : existing.first['client_id']?.toString();
        player = player.copyWith(
          clientId:
              savedClientId?.isNotEmpty == true
                  ? savedClientId
                  : _newClientId(),
        );
      }
      final values = player.toMap()..['synced'] = 1;
      if (localId == null) {
        final insertedId = await txn.insert('players', values);
        player = player.copyWith(id: insertedId);
      } else {
        await txn.update(
          'players',
          values,
          where: 'id = ?',
          whereArgs: [localId],
        );
      }
      guard.require(session);
      return player;
    });
    guard.require(session);
    return player;
  }

  Future<String> _uploadAvatar(String pathOrUrl, SyncSession session) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    guard.require(session);
    if (pathOrUrl.isEmpty || pathOrUrl.startsWith('http')) return pathOrUrl;
    final file = File(pathOrUrl);
    if (!await file.exists()) {
      throw FileSystemException(
        'No se encontró el archivo de la foto.',
        pathOrUrl,
      );
    }
    final extension = pathOrUrl.split('.').last.toLowerCase();
    final contentType = switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final storagePath =
        '${session.billarId}/${DateTime.now().microsecondsSinceEpoch}_${_newClientId()}.$extension';
    guard.require(session);
    await _sup.storage
        .from('player_avatars')
        .setHeader('Authorization', 'Bearer ${session.token}')
        .upload(
          storagePath,
          file,
          fileOptions: FileOptions(contentType: contentType),
        );
    guard.require(session);
    return _sup.storage.from('player_avatars').getPublicUrl(storagePath);
  }

  Future<Map<String, dynamic>> _invoke(
    String action,
    Map<String, dynamic> parameters, {
    required SyncSession session,
  }) async {
    final guard = SyncSessionGuard(_sup, _prefs);
    guard.require(session);
    final response = await _sup.functions.invoke(
      'player-admin',
      headers: {'Authorization': 'Bearer ${session.token}'},
      body: {'action': action, ...parameters},
    );
    _requireRemoteSession(guard, session);
    final data = response.data;
    if (response.status < 200 || response.status >= 300) {
      final message = data is Map ? data['error']?.toString() : null;
      throw StateError(
        message ?? 'No se pudo completar la operación ($action).',
      );
    }
    if (data is! Map) {
      throw StateError('Respuesta inválida del servidor ($action).');
    }
    return Map<String, dynamic>.from(data);
  }

  static Map<String, dynamic> _asMap(dynamic value, String error) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw StateError(error);
  }

  static String _newClientId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex =
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
