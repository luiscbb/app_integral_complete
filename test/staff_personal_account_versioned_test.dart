import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:app_integral_complete/features/special_client/data/staff_personal_account_versioned.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const actor = '00000000-0000-0000-0000-000000000001';
  const clientKey = 'client:10000000-0000-4000-8000-000000000001';
  const firstSnapshot = '20000000-0000-4000-8000-000000000001';
  const nextSnapshot = '20000000-0000-4000-8000-000000000002';
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final items = [
    {'product_id': 1, 'product_name': 'Agua', 'quantity': 1, 'price': 10},
  ];
  late Directory directory;
  late Database database;
  late SupabaseClient client;
  late MockClient transport;
  late SyncSession session;
  late StaffPersonalAccountVersioned queue;
  late String currentBillar;
  late String mode;
  late List<Map<String, dynamic>> submissions;
  late List<Map<String, dynamic>> reviewRequests;
  Map<String, dynamic>? reviewResponse;
  Map<String, dynamic>? recordedResponse;
  Completer<void>? gate;
  Completer<void>? entered;
  var waitForCalls = 2;

  Map<String, dynamic> checkpoint(
    String snapshot,
    int revision,
    List<Map<String, dynamic>> accountItems,
  ) => {
    'snapshot_id': snapshot,
    'billar_id': 'A',
    'client_key': clientKey,
    'revision': revision,
    'client_name': accountItems.isEmpty ? null : 'Cliente',
    'items': accountItems,
  };

  void requireSession(SyncSession expected) {
    if (expected.billarId != currentBillar ||
        expected.actorId != client.auth.currentUser?.id ||
        !identical(expected.authSession, client.auth.currentSession)) {
      throw StateError('La sesión o el billar cambió.');
    }
  }

  StaffPersonalAccountVersioned newQueue() => StaffPersonalAccountVersioned(
    client: client,
    database: database,
    requireSession: requireSession,
  );

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('personal_versioned_');
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    database = await DatabaseHelper.instance.database;
  });

  tearDownAll(() async {
    await database.close();
    messenger.setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  setUp(() async {
    currentBillar = 'A';
    mode = 'applied';
    submissions = [];
    reviewRequests = [];
    reviewResponse = null;
    recordedResponse = null;
    gate = null;
    entered = null;
    waitForCalls = 2;
    await database.delete('staff_personal_account_change_outbox');
    await database.delete('staff_personal_account_checkpoints');
    transport = MockClient((request) async {
      Object? data;
      var status = 200;
      if (request.url.path == '/auth/v1/token') {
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
        data = {
          'access_token': 'eyJhbGciOiJub25lIn0.$payload.signature',
          'token_type': 'bearer',
          'expires_in': 3600,
          'refresh_token': 'test',
          'user': {
            'id': actor,
            'aud': 'authenticated',
            'app_metadata': {'account_type': 'staff', 'billar_id': 'A'},
            'user_metadata': <String, dynamic>{},
            'created_at': '2025-01-01T00:00:00Z',
          },
        };
      } else if (request.url.path ==
          '/rest/v1/rpc/staff_personal_account_checkpoint') {
        data =
            mode == 'conflicting_checkpoint'
                ? checkpoint(nextSnapshot, 0, items)
                : checkpoint(firstSnapshot, 0, []);
      } else if (request.url.path ==
          '/rest/v1/rpc/staff_personal_save_versioned') {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        submissions.add(payload);
        if (mode == 'offline') {
          throw http.ClientException('Sin conexión');
        } else if (mode == 'stock') {
          status = 400;
          data = {'code': 'PST04', 'message': 'Sin existencias'};
        } else if (mode == 'gateway') {
          status = 503;
          data = {'code': 'PGRST000', 'message': 'Sin conexión'};
        } else {
          recordedResponse ??= {
            'request_id': payload['requested_request_id'],
            'status': mode == 'review' ? 'review_required' : 'applied',
            if (mode != 'review')
              'checkpoint': checkpoint(nextSnapshot, 1, items),
          };
          if (mode == 'lost') {
            mode = 'applied';
            throw http.ClientException('Respuesta perdida');
          }
          if (mode == 'invalid') {
            data = {
              ...recordedResponse!,
              'checkpoint': checkpoint(nextSnapshot, 2, items),
            };
          } else if (mode == 'invalid_items') {
            data = {
              ...recordedResponse!,
              'checkpoint': checkpoint(nextSnapshot, 1, [
                {...items.single, 'quantity': 2},
              ]),
            };
          } else {
            data = recordedResponse;
          }
          if (mode == 'session') currentBillar = 'B';
        }
        if (gate != null) {
          if (submissions.length >= waitForCalls && !entered!.isCompleted) {
            entered!.complete();
          }
          await gate!.future;
        }
      } else if (request.url.path ==
          '/rest/v1/rpc/staff_personal_review_pending') {
        reviewRequests.add(jsonDecode(request.body) as Map<String, dynamic>);
        data = reviewResponse ?? {'items': [], 'has_more': false};
      } else {
        throw StateError('Unexpected request: ${request.url.path}');
      }
      return http.Response(
        jsonEncode(data),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });
    client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      httpClient: transport,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth.signInWithPassword(
      email: 'caja@example.test',
      password: 'test',
    );
    final auth = client.auth.currentSession!;
    session = (
      actorId: actor,
      billarId: 'A',
      token: auth.accessToken,
      authSession: auth,
      scopeGeneration: 1,
    );
    queue = newQueue();
  });

  tearDown(() async {
    await client.dispose();
    transport.close();
  });

  test(
    'recupera la misma solicitud tras perder respuesta y reabrir SQLite',
    () async {
      final initial = await queue.checkpoint(session, clientKey);
      mode = 'lost';
      await expectLater(
        queue.save(
          session: session,
          checkpoint: initial,
          clientName: 'Cliente',
          items: items,
        ),
        throwsA(isA<http.ClientException>()),
      );
      final requestId = (await queue.changes(session)).single.requestId;
      final path = database.path;
      await database.close();
      database = await openDatabase(path);
      queue = newQueue();
      final result = await queue.recover(session, requestId);
      expect(result.status, 'applied');
      expect(submissions, hasLength(2));
      expect(submissions[0], submissions[1]);
      expect(await queue.changes(session), isEmpty);
      expect((await queue.cachedCheckpoint(session, clientKey))!.revision, 1);
    },
  );

  test('conserva conflicto para revisión sin reenviarlo', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'review';
    final result = await queue.save(
      session: session,
      checkpoint: initial,
      clientName: 'Cliente',
      items: items,
    );
    expect(result.status, 'review_required');
    final change = (await queue.changes(session)).single;
    expect(change.status, 'review_required');
    await expectLater(
      queue.recover(session, change.requestId),
      throwsStateError,
    );
    expect(submissions, hasLength(1));
  });

  test('lee la bandeja remota con cursor y valida su página', () async {
    reviewResponse = {
      'items': List.generate(
        50,
        (index) => {
          'ordinal': 100 - index,
          'request_id':
              '30000000-0000-4000-8000-${(index + 1).toString().padLeft(12, '0')}',
          'client_key': clientKey,
          'client_name': 'Cliente',
          'actor_id': actor,
          'base_items': items,
          'requested_items': [
            {...items.single, 'quantity': 2},
          ],
          'created_at': '2025-01-01T00:00:00Z',
        },
      ),
      'has_more': true,
    };
    final firstPage = await queue.reviewPending(session);
    expect(firstPage.items, hasLength(50));
    expect(firstPage.items.first.ordinal, 100);
    expect(firstPage.items.first.baseItems, items);
    expect(firstPage.items.first.requestedItems.single['quantity'], 2);
    expect(firstPage.beforeOrdinal, 51);

    reviewResponse = {
      'items': [
        {
          'ordinal': 50,
          'request_id': '30000000-0000-4000-8000-000000000051',
          'client_key': clientKey,
          'client_name': 'Cliente',
          'actor_id': actor,
          'base_items': items,
          'requested_items': items,
          'created_at': '2025-01-01T00:00:00Z',
        },
      ],
      'has_more': false,
    };
    final secondPage = await queue.reviewPending(
      session,
      beforeOrdinal: firstPage.beforeOrdinal,
    );
    expect(secondPage.items.single.ordinal, 50);
    expect(reviewRequests.last['before_ordinal'], 51);

    reviewResponse = {
      'items': [
        {
          'ordinal': 51,
          'request_id': '30000000-0000-4000-8000-000000000052',
          'client_key': clientKey,
          'client_name': 'Cliente',
          'actor_id': actor,
          'base_items': items,
          'requested_items': items,
          'created_at': '2025-01-01T00:00:00Z',
        },
      ],
      'has_more': false,
    };
    await expectLater(
      queue.reviewPending(session, beforeOrdinal: 51),
      throwsFormatException,
    );
  });

  test('conserva PST04 sin reintentos ni sustitución automática', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'stock';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsA(isA<PostgrestException>()),
    );
    final change = (await queue.changes(session)).single;
    expect(change.status, 'stock_rejected');
    expect(change.errorCode, 'PST04');
    await expectLater(
      queue.recover(session, change.requestId),
      throwsStateError,
    );
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsStateError,
    );
    expect(submissions, hasLength(1));
  });

  test('una respuesta inválida no confirma ni borra el pendiente', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'invalid';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsFormatException,
    );
    expect((await queue.changes(session)).single.status, 'pending');
    expect(
      (await queue.cachedCheckpoint(session, clientKey))!.snapshotId,
      firstSnapshot,
    );
  });

  test('no acepta consumos confirmados distintos de los enviados', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'invalid_items';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsFormatException,
    );
    expect((await queue.changes(session)).single.status, 'pending');
    expect((await queue.cachedCheckpoint(session, clientKey))!.revision, 0);
  });

  test('un error de transporte PostgREST sigue pendiente', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'gateway';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsA(isA<PostgrestException>()),
    );
    expect((await queue.changes(session)).single.status, 'pending');
  });

  test('no sustituye una revisión confirmada por una anterior', () async {
    final initial = await queue.checkpoint(session, clientKey);
    await queue.save(
      session: session,
      checkpoint: initial,
      clientName: 'Cliente',
      items: items,
    );
    await expectLater(queue.checkpoint(session, clientKey), throwsStateError);
    expect((await queue.cachedCheckpoint(session, clientKey))!.revision, 1);
  });

  test('detecta contenido distinto con la misma revisión', () async {
    await queue.checkpoint(session, clientKey);
    mode = 'conflicting_checkpoint';
    await expectLater(queue.checkpoint(session, clientKey), throwsStateError);
    expect((await queue.cachedCheckpoint(session, clientKey))!.items, isEmpty);
  });

  test('no muestra cambios o instantáneas de otro actor o negocio', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'review';
    await queue.save(
      session: session,
      checkpoint: initial,
      clientName: 'Cliente',
      items: items,
    );
    final ownChange =
        (await database.query('staff_personal_account_change_outbox')).single;
    final ownCheckpoint =
        (await database.query('staff_personal_account_checkpoints')).single;
    await database.insert('staff_personal_account_change_outbox', {
      ...ownChange,
      'request_id': '30000000-0000-4000-8000-000000000001',
      'actor_id': 'otro-actor',
    });
    await database.insert('staff_personal_account_change_outbox', {
      ...ownChange,
      'request_id': '30000000-0000-4000-8000-000000000002',
      'billar_id': 'B',
    });
    await database.insert('staff_personal_account_checkpoints', {
      ...ownCheckpoint,
      'actor_id': 'otro-actor',
    });
    await database.insert('staff_personal_account_checkpoints', {
      ...ownCheckpoint,
      'billar_id': 'B',
    });
    expect(await queue.changes(session), hasLength(1));
    await expectLater(
      queue.recover(session, '30000000-0000-4000-8000-000000000001'),
      throwsStateError,
    );
    currentBillar = 'B';
    final otherBusiness = (
      actorId: session.actorId,
      billarId: 'B',
      token: session.token,
      authSession: session.authSession,
      scopeGeneration: session.scopeGeneration,
    );
    await database.delete(
      'staff_personal_account_checkpoints',
      where: 'actor_id = ? AND billar_id = ?',
      whereArgs: [actor, 'B'],
    );
    expect(await queue.cachedCheckpoint(otherBusiness, clientKey), isNull);
    expect(
      (await queue.changes(otherBusiness)).single.requestId,
      '30000000-0000-4000-8000-000000000002',
    );
  });

  test('un cambio de sesión no confirma una respuesta recibida', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'session';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsStateError,
    );
    currentBillar = 'A';
    expect((await queue.changes(session)).single.status, 'pending');
    expect((await queue.cachedCheckpoint(session, clientKey))!.revision, 0);
  });

  test('recuperaciones simultáneas comparten una sola llamada', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'lost';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsA(isA<http.ClientException>()),
    );
    final requestId = (await queue.changes(session)).single.requestId;
    gate = Completer<void>();
    entered = Completer<void>();
    final first = queue.recover(session, requestId);
    await entered!.future;
    final second = queue.recover(session, requestId);
    gate!.complete();
    final results = await Future.wait([first, second]);
    expect(results.map((result) => result.status), ['applied', 'applied']);
    expect(submissions, hasLength(2));
  });

  test(
    'dos instancias concilian la misma respuesta sin perder datos',
    () async {
      final initial = await queue.checkpoint(session, clientKey);
      mode = 'lost';
      await expectLater(
        queue.save(
          session: session,
          checkpoint: initial,
          clientName: 'Cliente',
          items: items,
        ),
        throwsA(isA<http.ClientException>()),
      );
      final requestId = (await queue.changes(session)).single.requestId;
      gate = Completer<void>();
      entered = Completer<void>();
      waitForCalls = 3;
      final first = queue.recover(session, requestId);
      final second = newQueue().recover(session, requestId);
      await entered!.future;
      gate!.complete();
      final results = await Future.wait([first, second]);
      expect(results.map((result) => result.status), ['applied', 'applied']);
      expect(await queue.changes(session), isEmpty);
      expect((await queue.cachedCheckpoint(session, clientKey))!.revision, 1);
    },
  );
  test('dos instancias conservan juntas un rechazo de stock', () async {
    final initial = await queue.checkpoint(session, clientKey);
    mode = 'offline';
    await expectLater(
      queue.save(
        session: session,
        checkpoint: initial,
        clientName: 'Cliente',
        items: items,
      ),
      throwsA(isA<http.ClientException>()),
    );
    final requestId = (await queue.changes(session)).single.requestId;
    mode = 'stock';
    gate = Completer<void>();
    entered = Completer<void>();
    waitForCalls = 3;
    final first = queue.recover(session, requestId);
    final second = newQueue().recover(session, requestId);
    final firstResult = expectLater(first, throwsA(isA<PostgrestException>()));
    final secondResult = expectLater(
      second,
      throwsA(isA<PostgrestException>()),
    );
    await entered!.future;
    gate!.complete();
    await Future.wait([firstResult, secondResult]);
    final change = (await queue.changes(session)).single;
    expect(change.status, 'stock_rejected');
    expect(change.errorCode, 'PST04');
  });
}
