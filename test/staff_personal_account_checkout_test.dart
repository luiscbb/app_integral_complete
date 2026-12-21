import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:app_integral_complete/features/special_client/data/staff_personal_account_checkout.dart';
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
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory directory;
  late Database database;
  late SupabaseClient client;
  late MockClient transport;
  late SyncSession session;
  late void Function(SyncSession) requireSession;
  late StaffPersonalAccountCheckout checkout;
  late Map<String, Object?> membership;
  late List<Map<String, dynamic>> submissions;
  late List<String> checkoutRpcPaths;
  var loseSaleResponse = false;
  var currentBillar = 'A';

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp(
      'staff_personal_checkout_',
    );
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    database = await DatabaseHelper.instance.database;
  });

  tearDownAll(() async {
    await database.close();
    messenger.setMockMethodCallHandler(channel, null);
    await directory.delete(recursive: true);
  });

  setUp(() async {
    membership = {
      'billar_id': 'A',
      'role': 'manager',
      'is_active': true,
      'must_change_password': false,
      'username': 'caja',
      'allowed_modules': ['personal_account', 'personal_account_charge'],
    };
    submissions = [];
    checkoutRpcPaths = [];
    loseSaleResponse = false;
    currentBillar = 'A';
    transport = MockClient((request) async {
      Object? data;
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
      } else if (request.url.path == '/rest/v1/business_memberships') {
        expect(request.url.queryParameters['user_id'], 'eq.$actor');
        expect(request.url.queryParameters['billar_id'], 'eq.A');
        data = membership;
      } else if (request.url.path == '/rest/v1/rpc/record_staff_sale' ||
          request.url.path ==
              '/rest/v1/rpc/staff_personal_checkout_versioned') {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        checkoutRpcPaths.add(request.url.path);
        submissions.add(payload);
        if (loseSaleResponse) {
          throw http.ClientException('Respuesta perdida');
        }
        data = 12;
      } else if (request.url.path ==
          '/rest/v1/rpc/get_staff_sale_reconciliation') {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final sale = submissions.last;
        data = {
          'request_id': payload['p_request_id'],
          'billar_id': 'A',
          'sale_id': 12,
          'source_module': 'personal_account',
          'type': sale['p_sale_type'],
          'date': sale['p_sale_date'],
          'payment_method': sale['p_payment_method'],
          'total': sale['p_total'],
          'paid': sale['p_paid'],
          'customer_key': clientKey,
          'cancelled': false,
          'items': [
            {
              'product_id': 1,
              'product_name': 'Agua',
              'quantity': 1,
              'price_at_sale': 10,
              'cancelled': false,
            },
          ],
          'stock': [
            {'product_id': 1, 'stock': 9, 'stock_revision': 2},
          ],
        };
      } else {
        throw StateError('Unexpected request: ${request.url.path}');
      }
      if (request.url.path != '/auth/v1/token') {
        expect(request.headers['authorization'], 'Bearer ${session.token}');
      }
      return http.Response(
        jsonEncode(data),
        200,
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
    requireSession = (SyncSession expected) {
      if (expected.billarId != currentBillar ||
          expected.actorId != client.auth.currentUser?.id ||
          !identical(expected.authSession, client.auth.currentSession)) {
        throw StateError('La sesión o el billar cambió.');
      }
    };

    checkout = StaffPersonalAccountCheckout(
      client: client,
      requireSession: requireSession,
      database: database,
    );
    await database.insert('products', {
      'id': 1,
      'billar_id': 'A',
      'cloud_id': '1',
      'name': 'Agua',
      'stock': 10,
      'stock_revision': 1,
      'synced': 1,
      'stock_conflict': 0,
    });
    await database.insert('personal_customer_accounts', {
      'client_key': clientKey,
      'billar_id': 'A',
      'client_name': 'Cliente Uno',
      'items_json': jsonEncode([
        {'product_id': 1, 'product_name': 'Agua', 'quantity': 1, 'price': 10},
      ]),
      'updated_at': '2026-01-01T00:00:00Z',
      'synced': 1,
    });
    await database.insert('temp_reservations', {
      'source': 'customer',
      'source_id': 0,
      'source_key': clientKey,
      'product_id': 1,
      'quantity': 1,
      'created_at': '2026-01-01T00:00:00Z',
    });
  });

  tearDown(() async {
    await client.dispose();
    transport.close();
    for (final table in [
      'sale_details',
      'reconciled_staff_sales',
      'staff_personal_account_checkout_outbox',
      'sales_history',
      'temp_reservations',
      'personal_customer_accounts',
      'products',
    ]) {
      await database.delete(table);
    }
  });

  Future<int> charge() => checkout.checkout(
    session: session,
    clientKey: clientKey,
    clientName: 'Cliente Uno',
    accountItems: [
      {'product_id': 1, 'product_name': 'Agua', 'quantity': 1, 'price': 10},
    ],
    paymentMethod: 'Efectivo',
    total: 10,
    paid: 20,
  );

  test('checkout reconciles stock and clears the local account once', () async {
    final localSaleId = await charge();
    expect(submissions, hasLength(1));
    expect(submissions.single['p_source_module'], 'personal_account');
    expect(submissions.single['p_customer_key'], clientKey);
    final sale = (await database.query('sales_history')).single;
    expect(sale['id'], localSaleId);
    expect(sale['cloud_id'], '12');
    expect(sale['source_module'], 'personal_account');
    expect(sale['customer_key'], clientKey);
    expect((await database.query('sale_details')).single['product_id'], 1);
    final product = (await database.query('products')).single;
    expect(product['stock'], 9);
    expect(product['stock_revision'], 2);
    expect(
      (await database.query('personal_customer_accounts')).single['items_json'],
      '[]',
    );
    expect(await database.query('temp_reservations'), isEmpty);
    expect(
      await database.query('staff_personal_account_checkout_outbox'),
      isEmpty,
    );
    expect(await database.query('reconciled_staff_sales'), hasLength(1));
  });

  test(
    'checkout retries the same request after an uncertain response',
    () async {
      loseSaleResponse = true;
      await expectLater(charge(), throwsA(isA<http.ClientException>()));
      final pending =
          (await database.query(
            'staff_personal_account_checkout_outbox',
          )).single;
      final originalRequest = pending['request_id'];
      expect(await database.query('sales_history'), isEmpty);

      loseSaleResponse = false;
      final localSaleId = await checkout.recover(session);
      expect(submissions, hasLength(2));
      expect(submissions.first['p_request_id'], originalRequest);
      expect(submissions.last, submissions.first);
      expect((await database.query('sales_history')).single['id'], localSaleId);
      expect(
        await database.query('staff_personal_account_checkout_outbox'),
        isEmpty,
      );
      expect(await database.query('personal_customer_accounts'), hasLength(1));
      expect(
        (await database.query(
          'personal_customer_accounts',
        )).single['items_json'],
        '[]',
      );
    },
  );

  test(
    'versioned checkout recovers through the versioned RPC with the same snapshot',
    () async {
      loseSaleResponse = true;
      await expectLater(
        checkout.checkoutVersioned(
          session: session,
          snapshotId: '20000000-0000-4000-8000-000000000001',
          clientKey: clientKey,
          clientName: 'Cliente Uno',
          accountItems: [
            {
              'product_id': 1,
              'product_name': 'Agua',
              'quantity': 1,
              'price': 10,
            },
          ],
          paymentMethod: 'Efectivo',
          total: 10,
          paid: 20,
        ),
        throwsA(isA<http.ClientException>()),
      );
      final requestId =
          (await database.query(
            'staff_personal_account_checkout_outbox',
          )).single['request_id'];

      loseSaleResponse = false;
      final databasePath = database.path;
      await database.close();
      database = await openDatabase(databasePath);
      checkout = StaffPersonalAccountCheckout(
        client: client,
        requireSession: requireSession,
        database: database,
      );
      await checkout.recover(session);

      expect(checkoutRpcPaths, [
        '/rest/v1/rpc/staff_personal_checkout_versioned',
        '/rest/v1/rpc/staff_personal_checkout_versioned',
      ]);
      expect(submissions.first['p_request_id'], requestId);
      expect(submissions.last, submissions.first);
      expect(
        submissions.first['p_snapshot_id'],
        '20000000-0000-4000-8000-000000000001',
      );
      expect(submissions.first.containsKey('p_source_module'), isFalse);
      expect(await database.query('sales_history'), hasLength(1));
      expect(
        await database.query('staff_personal_account_checkout_outbox'),
        isEmpty,
      );
    },
  );

  test(
    'checkout works when the staff screen has no local account cache',
    () async {
      await database.delete('personal_customer_accounts');
      await database.delete('temp_reservations');

      final localSaleId = await charge();

      expect(await database.query('sales_history'), hasLength(1));
      expect((await database.query('sales_history')).single['id'], localSaleId);
      expect(await database.query('personal_customer_accounts'), isEmpty);
    },
  );

  test(
    'recovery does not clear an account reopened after the checkout request',
    () async {
      loseSaleResponse = true;
      await expectLater(charge(), throwsA(isA<http.ClientException>()));

      final reopenedItems = [
        {'product_id': 1, 'product_name': 'Agua', 'quantity': 1, 'price': 10},
      ];
      await database.update(
        'personal_customer_accounts',
        {
          'client_name': 'Cliente Uno',
          'items_json': jsonEncode(reopenedItems),
          'updated_at': '2026-02-01T00:00:00Z',
          'synced': 1,
        },
        where: 'client_key = ? AND billar_id = ?',
        whereArgs: [clientKey, 'A'],
      );
      await database.update(
        'temp_reservations',
        {'quantity': 1},
        where: 'source = ? AND source_key = ?',
        whereArgs: ['customer', clientKey],
      );

      loseSaleResponse = false;
      await checkout.recover(session);

      final account =
          (await database.query('personal_customer_accounts')).single;
      expect(account['client_name'], 'Cliente Uno');
      expect(account['items_json'], jsonEncode(reopenedItems));
      expect(account['updated_at'], '2026-02-01T00:00:00Z');
      expect((await database.query('temp_reservations')).single['quantity'], 1);
      expect(await database.query('sales_history'), hasLength(1));
      expect(
        await database.query('staff_personal_account_checkout_outbox'),
        isEmpty,
      );
    },
  );

  test(
    'legacy pending checkout recovery does not clear the local account',
    () async {
      loseSaleResponse = true;
      await expectLater(charge(), throwsA(isA<http.ClientException>()));
      await database.update('staff_personal_account_checkout_outbox', {
        'account_snapshot_json': null,
        'account_updated_at': null,
      });

      loseSaleResponse = false;
      await checkout.recover(session);

      expect(
        (await database.query(
          'personal_customer_accounts',
        )).single['items_json'],
        jsonEncode([
          {'product_id': 1, 'product_name': 'Agua', 'quantity': 1, 'price': 10},
        ]),
      );
      expect(await database.query('temp_reservations'), hasLength(1));
      expect(await database.query('sales_history'), hasLength(1));
    },
  );

  test(
    'checkout requires the charge permission before creating an outbox',
    () async {
      membership['allowed_modules'] = ['personal_account'];
      await expectLater(charge(), throwsStateError);
      expect(
        await database.query('staff_personal_account_checkout_outbox'),
        isEmpty,
      );
      expect(submissions, isEmpty);
    },
  );
}
