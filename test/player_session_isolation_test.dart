import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/features/players/data/repositories/player_repository.dart';
import 'package:app_integral_complete/features/players/domain/entities/player_stats.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('player writes remain bound to their original session', () async {
    final directory = await Directory.systemTemp.createTemp('player_session_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const path = MethodChannel('plugins.flutter.io/path_provider');
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    const events = MethodChannel(
      'dev.fluttercommunity.plus/connectivity_status',
    );
    messenger.setMockMethodCallHandler(path, (_) async => directory.path);
    var online = false;
    messenger.setMockMethodCallHandler(
      connectivity,
      (_) async => [online ? 'wifi' : 'none'],
    );
    messenger.setMockMethodCallHandler(events, (_) async => null);
    SharedPreferences.setMockInitialValues({'billar_id': 'A'});
    await PreferencesService().init();
    Completer<void>? requestStarted;
    Completer<void>? releaseRequest;
    Completer<void>? readStarted;
    Completer<void>? releaseRead;
    Completer<void>? pushStarted;
    Completer<void>? releasePush;
    final authorizations = <String?>[];
    final mock = MockClient((request) async {
      if (request.url.path == '/auth/v1/token') {
        final email = (jsonDecode(request.body) as Map)['email'];
        final actor = email == 'b@example.test' ? 'actor-b' : 'actor-a';
        final payload = base64Url
            .encode(
              utf8.encode(
                jsonEncode({
                  'sub': actor,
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
            'refresh_token': 'refresh-$actor',
            'user': {
              'id': actor,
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
        authorizations.add(request.headers['authorization']);
        if (requestStarted != null) {
          requestStarted!.complete();
          await releaseRequest!.future;
        }
        return http.Response(
          jsonEncode({
            'player': {
              'id': 'remote-player',
              'billar_id': 'A',
              'name': 'Remoto',
              'is_active': true,
            },
            'temporary_password': 'temporary',
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      if (request.url.path == '/rest/v1/business_memberships') {
        authorizations.add(request.headers['authorization']);
        if (readStarted != null) {
          readStarted!.complete();
          await releaseRead!.future;
        }
        return http.Response(
          jsonEncode(
            request.url.queryParameters.containsKey('user_id')
                ? {'role': 'admin'}
                : [
                  {'user_id': 'manager', 'role': 'manager'},
                ],
          ),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      if (request.url.path == '/rest/v1/players' && request.method == 'POST') {
        pushStarted!.complete();
        await releasePush!.future;
        return http.Response(
          jsonEncode({'id': 'synced-player'}),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      if (request.url.path == '/rest/v1/players' && request.method == 'GET') {
        authorizations.add(request.headers['authorization']);
        if (readStarted != null) {
          readStarted!.complete();
          await releaseRead!.future;
        }
        return http.Response(
          jsonEncode({
            'id': 'remote-player',
            'billar_id': 'A',
            'name': 'Remoto',
            'is_active': true,
          }),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      throw StateError('Solicitud inesperada: ${request.url.path}');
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
    final client = Supabase.instance.client;
    final db = await DatabaseHelper.instance.database;
    Future<void> signIn(String email) => client.auth
        .signInWithPassword(email: email, password: 'test')
        .then((_) {});
    try {
      await signIn('a@example.test');
      final id = await db.insert('players', {
        'name': 'Original',
        'billar_id': 'A',
        'synced': 0,
      });
      final original = PlayerEntity.fromMap(
        (await db.query('players', where: 'id = ?', whereArgs: [id])).single,
      );
      final repository = PlayerRepository();
      final locked = Completer<void>();
      final release = Completer<void>();
      final blocker = db.transaction((_) async {
        locked.complete();
        await release.future;
      });
      await locked.future;
      try {
        final staleWrites = [
          expectLater(
            repository.insert(const PlayerEntity(name: 'Nuevo')),
            throwsStateError,
          ),
          expectLater(
            repository.update(original.copyWith(name: 'Cambiado')),
            throwsStateError,
          ),
          expectLater(repository.delete(id), throwsStateError),
          expectLater(repository.archivePlayer(original), throwsStateError),
        ];
        await Future<void>.delayed(Duration.zero);
        await signIn('b@example.test');
        release.complete();
        await Future.wait(staleWrites);
      } finally {
        if (!release.isCompleted) release.complete();
        await blocker;
      }
      final unchanged = await db.query('players');
      expect(unchanged, hasLength(1));
      expect(unchanged.single['name'], 'Original');
      expect(unchanged.single['is_active'], 1);

      Future<void> rejectRemote(Future<Object?> Function() operation) async {
        requestStarted = Completer<void>();
        releaseRequest = Completer<void>();
        final token = client.auth.currentSession!.accessToken;
        final rejected = expectLater(
          operation(),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('pudo completarse'),
            ),
          ),
        );
        await requestStarted!.future.timeout(const Duration(seconds: 5));
        try {
          expect(authorizations.last, 'Bearer $token');
          await signIn(
            client.auth.currentUser!.id == 'actor-a'
                ? 'b@example.test'
                : 'a@example.test',
          );
        } finally {
          releaseRequest!.complete();
        }
        await rejected;
        requestStarted = null;
        releaseRequest = null;
      }

      await rejectRemote(
        () => repository.createRegisteredPlayer(
          name: 'Nuevo',
          email: 'player@example.test',
          phone: '',
          nickname: '',
          handicap: 1,
        ),
      );
      final remotePlayer = original.copyWith(cloudId: 'remote-player');
      await rejectRemote(() => repository.updateRegistration(remotePlayer));
      await rejectRemote(() => repository.archivePlayer(remotePlayer));
      await rejectRemote(() => repository.renewPlayer(remotePlayer));
      await rejectRemote(() => repository.resetPlayerPassword(remotePlayer));
      await rejectRemote(
        () => repository.createManager(
          name: 'Encargado',
          email: 'manager@example.test',
        ),
      );
      await rejectRemote(() => repository.resetManagerPassword('manager'));
      await rejectRemote(() => repository.setManagerActive('manager', false));
      expect(await db.query('players'), unchanged);
      await expectLater(
        repository.update(original.copyWith(billarId: 'B')),
        throwsStateError,
      );
      await expectLater(
        repository.updateRegistration(original.copyWith(id: 999)),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('registrado en el servidor'),
          ),
        ),
      );
      expect(await db.query('players'), unchanged);

      Future<void> rejectRead(Future<Object?> Function() operation) async {
        readStarted = Completer<void>();
        releaseRead = Completer<void>();
        final token = client.auth.currentSession!.accessToken;
        final rejected = expectLater(operation(), throwsStateError);
        await readStarted!.future.timeout(const Duration(seconds: 5));
        try {
          expect(authorizations.last, 'Bearer $token');
          await signIn(
            client.auth.currentUser!.id == 'actor-a'
                ? 'b@example.test'
                : 'a@example.test',
          );
        } finally {
          releaseRead!.complete();
        }
        await rejected;
        readStarted = null;
        releaseRead = null;
      }

      await rejectRead(repository.getManagers);
      await rejectRead(repository.isCurrentUserAdmin);
      await rejectRead(repository.getCurrentAuthenticatedPlayer);
      expect((await repository.getManagers()).single['user_id'], 'manager');
      expect(await repository.isCurrentUserAdmin(), isTrue);
      expect(
        (await repository.getCurrentAuthenticatedPlayer())!.cloudId,
        'remote-player',
      );

      final created = await repository.createRegisteredPlayer(
        name: 'Nuevo',
        email: 'player@example.test',
        phone: '',
        nickname: '',
        handicap: 1,
      );
      expect(created.temporaryPassword, 'temporary');
      expect(created.player.billarId, 'A');
      expect(await db.query('players'), hasLength(2));
      final previousDebugPrint = debugPrint;
      final pushed = Completer<void>();
      final rejectedSync = Completer<void>();
      debugPrint = (String? message, {int? wrapWidth}) {
        if (message?.startsWith('[SyncService] Player pushed OK') == true &&
            !pushed.isCompleted) {
          pushed.complete();
        }
        if (message?.startsWith('[PlayerRepository] Sync failed') == true &&
            !rejectedSync.isCompleted) {
          rejectedSync.complete();
        }
        previousDebugPrint(message, wrapWidth: wrapWidth);
      };
      online = true;
      pushStarted = Completer<void>();
      releasePush = Completer<void>();
      try {
        final pendingId = await repository.insert(
          const PlayerEntity(name: 'Pendiente'),
        );
        await pushStarted.future.timeout(const Duration(seconds: 5));
        final syncLocked = Completer<void>();
        final releaseSync = Completer<void>();
        final syncBlocker = db.transaction((_) async {
          syncLocked.complete();
          await releaseSync.future;
        });
        await syncLocked.future;
        try {
          releasePush.complete();
          await pushed.future.timeout(const Duration(seconds: 5));
          await Future<void>.delayed(Duration.zero);
          await signIn(
            client.auth.currentUser!.id == 'actor-a'
                ? 'b@example.test'
                : 'a@example.test',
          );
          releaseSync.complete();
          await rejectedSync.future.timeout(const Duration(seconds: 5));
        } finally {
          if (!releaseSync.isCompleted) releaseSync.complete();
          await syncBlocker;
        }
        final pending =
            (await db.query(
              'players',
              where: 'id = ?',
              whereArgs: [pendingId],
            )).single;
        expect(pending['synced'], 0);
        expect(pending['cloud_id'], isNull);
      } finally {
        online = false;
        if (!releasePush.isCompleted) releasePush.complete();
        debugPrint = previousDebugPrint;
      }
      final localId = await repository.insert(
        const PlayerEntity(name: 'Local'),
      );
      final localPlayer = PlayerEntity.fromMap(
        (await db.query(
          'players',
          where: 'id = ?',
          whereArgs: [localId],
        )).single,
      );
      expect(await repository.update(localPlayer.copyWith(name: 'Editado')), 1);
      expect(await repository.delete(localId), 1);
      final archived =
          (await db.query(
            'players',
            where: 'id = ?',
            whereArgs: [localId],
          )).single;
      expect(archived['name'], 'Editado');
      expect(archived['is_active'], 0);
    } finally {
      await db.close();
      await Supabase.instance.dispose();
      mock.close();
      messenger.setMockMethodCallHandler(path, null);
      messenger.setMockMethodCallHandler(connectivity, null);
      messenger.setMockMethodCallHandler(events, null);
      await directory.delete(recursive: true);
    }
  });
}
