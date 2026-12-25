import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/services/product_realtime_service.dart';
import 'package:app_integral_complete/core/storage/account_storage.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeChannel extends Fake implements RealtimeChannel {
  late void Function(PostgresChangePayload) onChange;

  @override
  RealtimeChannel onPostgresChanges({
    required PostgresChangeEvent event,
    String? schema,
    String? table,
    PostgresChangeFilter? filter,
    List<PostgresChangeFilter>? filters,
    List<String>? select,
    required void Function(PostgresChangePayload) callback,
  }) {
    onChange = callback;
    return this;
  }

  @override
  RealtimeChannel subscribe([
    void Function(RealtimeSubscribeStatus, Object?)? callback,
    Duration? timeout,
  ]) => this;

  @override
  Future<String> unsubscribe([Duration? timeout]) async => 'ok';

  void emit() => onChange(
    PostgresChangePayload(
      schema: 'public',
      table: 'products',
      commitTimestamp: DateTime.utc(2026),
      eventType: PostgresChangeEvent.insert,
      newRecord: {'billar_id': 'COMUN'},
      oldRecord: const {},
      errors: null,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('closing drains old work before opening another account', () async {
    final directory = await Directory.systemTemp.createTemp('account_cycle_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const path = MethodChannel('plugins.flutter.io/path_provider');
    const preferences = MethodChannel('plugins.flutter.io/shared_preferences');
    final pathStarted = Completer<void>();
    final releasePath = Completer<void>();
    var blockPath = false;
    messenger.setMockMethodCallHandler(path, (_) async {
      if (blockPath) {
        blockPath = false;
        pathStarted.complete();
        await releasePath.future;
      }
      return directory.path;
    });
    final savedPreferences = <String, Object>{};
    var writeStarted = Completer<void>();
    var releaseWrite = Completer<void>();
    var blockWrite = false;
    var failWrite = false;
    messenger.setMockMethodCallHandler(preferences, (call) async {
      if (call.method == 'getAll' || call.method == 'getAllWithParameters') {
        return savedPreferences;
      }
      if (call.method == 'remove') {
        final arguments = Map<String, Object>.from(call.arguments as Map);
        savedPreferences.remove(arguments['key']);
        return true;
      }
      if (call.method.startsWith('set')) {
        final arguments = Map<String, Object>.from(call.arguments as Map);
        final key = arguments['key'] as String;
        if (blockWrite && key.endsWith('.business_name')) {
          writeStarted.complete();
          await releaseWrite.future;
          if (failWrite) return false;
        }
        savedPreferences[key] = arguments['value']!;
        return true;
      }
      throw StateError('Operación de preferencias inesperada: ${call.method}');
    });
    final prefs = PreferencesService();
    await prefs.init();
    final logoutStarted = Completer<void>();
    final releaseLogout = Completer<void>();
    final transport = MockClient((request) async {
      if (request.url.path == '/auth/v1/logout') {
        logoutStarted.complete();
        await releaseLogout.future;
        return http.Response('', 204, request: request);
      }
      if (request.url.path != '/auth/v1/token') {
        throw StateError('Solicitud inesperada: ${request.url.path}');
      }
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
    });
    await Supabase.initialize(
      url: 'http://localhost:54321',
      publishableKey: 'test-key',
      httpClient: transport,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
    final client = Supabase.instance.client;
    final helper = DatabaseHelper.instance;
    helper.requireAccountScope();
    final storage = AccountStorage(
      client: client,
      database: helper,
      preferences: prefs,
      allowReactivationForTesting: true,
    );
    final transactionStarted = Completer<void>();
    final releaseTransaction = Completer<void>();
    final continueOldTask = Completer<void>();
    final channels = <_FakeChannel>[];
    final realtime = ProductRealtimeService.forTesting((_) {
      final channel = _FakeChannel();
      channels.add(channel);
      return channel;
    });
    var productEvents = 0;
    final productChanges = realtime.changes.listen((_) => productEvents++);
    Future<void> login(String actor) async {
      await client.auth.signInWithPassword(
        email: '$actor@example.test',
        password: 'test',
      );
    }

    try {
      await login('a');
      await storage.activate(billarId: 'COMUN', migrateLegacyOwner: false);
      final firstPreferences = prefs.captureActiveScope();
      final staleTask = expectLater(() async {
        await continueOldTask.future;
        await firstPreferences.setBusinessName('TAREA ANTERIOR');
      }(), throwsStateError);
      final firstDatabase = await helper.database;
      final firstOwner = realtime.start();
      final firstChannel = channels.last;
      firstChannel.emit();
      await Future<void>.delayed(Duration.zero);
      expect(productEvents, 1);
      await firstDatabase.insert('categories', {
        'billar_id': 'COMUN',
        'name': 'SOLO A',
      });

      blockWrite = true;
      final staleWrite = expectLater(
        prefs.setBusinessName('ESCRITURA A'),
        throwsStateError,
      );
      await writeStarted.future.timeout(const Duration(seconds: 5));
      final transaction = firstDatabase.transaction((txn) async {
        await txn.insert('categories', {
          'billar_id': 'COMUN',
          'name': 'NO CONFIRMAR',
        });
        transactionStarted.complete();
        await releaseTransaction.future;
      });
      final staleTransaction = expectLater(transaction, throwsStateError);
      await transactionStarted.future.timeout(const Duration(seconds: 5));

      final closing = storage.deactivate();
      expect(identical(closing, storage.deactivate()), isTrue);
      var closed = false;
      closing.then((_) => closed = true);
      await expectLater(helper.database, throwsStateError);
      await expectLater(
        storage.activate(billarId: 'COMUN', migrateLegacyOwner: false),
        throwsStateError,
      );
      releaseWrite.complete();
      await staleWrite;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(closed, isFalse);
      releaseTransaction.complete();
      await staleTransaction;
      await closing;
      expect(() => prefs.businessName, throwsStateError);
      expect(storage.requiresRestart, isFalse);
      blockWrite = false;

      await login('b');
      await storage.activate(billarId: 'COMUN', migrateLegacyOwner: false);
      final secondDatabase = await helper.database;
      expect(await secondDatabase.query('categories'), isEmpty);
      expect(prefs.businessName, 'MI BILLAR');
      continueOldTask.complete();
      await staleTask;
      expect(prefs.businessName, 'MI BILLAR');
      firstChannel.emit();
      await Future<void>.delayed(Duration.zero);
      expect(productEvents, 1);
      final secondOwner = realtime.start();
      final secondChannel = channels.last;
      realtime.stop(owner: firstOwner);
      secondChannel.emit();
      await Future<void>.delayed(Duration.zero);
      expect(productEvents, 2);
      expect(() => firstPreferences.businessName, throwsStateError);
      await expectLater(
        firstPreferences.setBusinessName('ANTERIOR'),
        throwsStateError,
      );
      await secondDatabase.insert('categories', {
        'billar_id': 'COMUN',
        'name': 'SOLO B',
      });
      await prefs.setBusinessName('NEGOCIO B');
      await expectLater(firstDatabase.query('categories'), throwsStateError);

      await storage.deactivate();
      secondChannel.emit();
      await Future<void>.delayed(Duration.zero);
      expect(productEvents, 2);
      realtime.stop(owner: secondOwner);
      await login('a');
      await storage.activate(billarId: 'COMUN', migrateLegacyOwner: false);
      final reopened = await helper.database;
      expect((await reopened.query('categories')).single['name'], 'SOLO A');
      expect(prefs.businessName, 'ESCRITURA A');
      expect(() => firstPreferences.businessName, throwsStateError);
      await expectLater(firstDatabase.query('categories'), throwsStateError);
      await expectLater(secondDatabase.query('categories'), throwsStateError);
      final signOut = storage.signOut();
      expect(identical(signOut, storage.signOut()), isTrue);
      await logoutStarted.future.timeout(const Duration(seconds: 5));
      final waitingForSignOut = storage.deactivate();
      var signOutClosed = false;
      waitingForSignOut.then((_) => signOutClosed = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(signOutClosed, isFalse);
      expect(storage.requiresRestart, isTrue);
      await expectLater(
        storage.activate(billarId: 'COMUN', migrateLegacyOwner: false),
        throwsStateError,
      );
      releaseLogout.complete();
      await signOut.timeout(const Duration(seconds: 5));
      await waitingForSignOut.timeout(const Duration(seconds: 5));

      await login('a');
      blockPath = true;
      final interruptedActivation = expectLater(
        storage.activate(billarId: 'COMUN', migrateLegacyOwner: false),
        throwsStateError,
      );
      await pathStarted.future.timeout(const Duration(seconds: 5));
      final closingActivation = storage.deactivate();
      var activationClosed = false;
      closingActivation.then((_) => activationClosed = true);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(activationClosed, isFalse);
      releasePath.complete();
      await interruptedActivation;
      await closingActivation;
      await login('b');
      await storage.activate(billarId: 'COMUN', migrateLegacyOwner: false);
      expect(
        (await (await helper.database).query('categories')).single['name'],
        'SOLO B',
      );
      blockWrite = true;
      failWrite = true;
      writeStarted = Completer<void>();
      releaseWrite = Completer<void>();
      final failedWrite = expectLater(
        prefs.setBusinessName('NO GUARDADO'),
        throwsStateError,
      );
      await writeStarted.future.timeout(const Duration(seconds: 5));
      final failedClose = expectLater(storage.deactivate(), throwsStateError);
      releaseWrite.complete();
      await Future.wait([failedWrite, failedClose]);
      expect(storage.requiresRestart, isTrue);
      await expectLater(helper.database, throwsStateError);
      await expectLater(
        storage.deactivate().timeout(const Duration(seconds: 5)),
        throwsStateError,
      );
      await helper.deactivateAccountDatabase().timeout(
        const Duration(seconds: 5),
      );
    } finally {
      if (!releaseWrite.isCompleted) releaseWrite.complete();
      if (!releaseTransaction.isCompleted) releaseTransaction.complete();
      if (!continueOldTask.isCompleted) continueOldTask.complete();
      if (!releasePath.isCompleted) releasePath.complete();
      if (!releaseLogout.isCompleted) releaseLogout.complete();
      realtime.stop();
      await productChanges.cancel();
      storage.retire();
      await helper.deactivateAccountDatabase();
      await storage.dispose();
      await Supabase.instance.dispose();
      transport.close();
      messenger.setMockMethodCallHandler(path, null);
      messenger.setMockMethodCallHandler(preferences, null);
      await directory.delete(recursive: true);
    }
  });
}
