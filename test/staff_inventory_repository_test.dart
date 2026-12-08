import 'dart:convert';

import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:app_integral_complete/features/inventory/data/repositories/staff_inventory_repository.dart';
import 'package:app_integral_complete/features/inventory/domain/entities/staff_inventory_product.dart';
import 'package:app_integral_complete/features/inventory/domain/entities/product_entity.dart';
import 'package:app_integral_complete/features/auth/domain/staff_access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const actor = '00000000-0000-0000-0000-000000000001';
  late MockClient transport;
  late SupabaseClient client;
  late SyncSession session;
  late StaffInventoryRepository repository;
  late Map<String, Object?> membership;
  late Map<String, Object?> product;
  late Map<int, Object?> pages;
  var productCalls = 0;
  var membershipCalls = 0;
  var generation = 1;
  var changeScopeAt = '';
  var revokeDuringRead = false;
  var rejectProducts = false;
  Map<String, dynamic>? rpcPayload;

  setUp(() async {
    membership = {
      'billar_id': 'A',
      'role': 'manager',
      'is_active': true,
      'must_change_password': false,
      'username': 'caja',
      'allowed_modules': ['inventory'],
    };
    product = {
      'id': 1,
      'billar_id': 'A',
      'name': 'Producto',
      'barcode': 'COD-1',
      'category': 'Bebidas',
      'presentation': null,
      'price': 12,
      'cost': 7,
      'stock': 3.5,
      'stock_revision': 4,
      'is_active': true,
      'is_promo': 0,
      'parent_id': null,
    };
    pages = {
      0: [product],
    };
    productCalls = 0;
    membershipCalls = 0;
    generation = 1;
    changeScopeAt = '';
    revokeDuringRead = false;
    rejectProducts = false;
    rpcPayload = null;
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
          '/rest/v1/rpc/apply_staff_inventory_operation') {
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Bearer ${session.token}');
        rpcPayload = jsonDecode(request.body) as Map<String, dynamic>;
        data = {
          'request_id': rpcPayload!['p_request_id'],
          'product_id': rpcPayload!['p_product_id'],
          'operation': rpcPayload!['p_operation'],
          'previous_value': rpcPayload!['p_expected_value'],
          'new_value': rpcPayload!['p_new_value'],
          'revision':
              rpcPayload!['p_expected_revision'] == null
                  ? 4
                  : (rpcPayload!['p_expected_revision'] as int) + 1,
        };
      } else if (request.url.path ==
          '/rest/v1/rpc/read_staff_product_catalog') {
        expect(request.method, 'POST');
        expect(request.headers['authorization'], 'Bearer ${session.token}');
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload['p_billar_id'], 'A');
        expect(payload['p_purpose'], 'inventory');
        expect(payload['p_include_inactive'], isFalse);
        productCalls++;
        if (changeScopeAt == 'products') generation++;
        if (revokeDuringRead) membership['allowed_modules'] = ['quick_sale'];
        if (rejectProducts) {
          status = 403;
          data = {'code': '42501', 'message': 'Sin permiso de inventario'};
        } else {
          data = pages[payload['p_after_id']] ?? [];
        }
      } else {
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer ${session.token}');
        if (request.url.path == '/rest/v1/business_memberships') {
          membershipCalls++;
          expect(request.url.queryParameters['user_id'], 'eq.$actor');
          expect(request.url.queryParameters['billar_id'], 'eq.A');
          if (changeScopeAt == 'membership' ||
              changeScopeAt == 'confirmation' && membershipCalls == 2) {
            generation++;
          }
          data = membership;
        } else if (request.url.path == '/rest/v1/products') {
          productCalls++;
          expect(request.url.queryParameters['billar_id'], 'eq.A');
          expect(
            request.url.queryParameters['is_active'],
            anyOf(isNull, 'eq.true'),
          );
          expect(request.url.queryParameters['order'], startsWith('id.asc'));
          expect(request.url.queryParameters['limit'], '500');
          expect(
            request.url.queryParameters['select']!.split(','),
            contains('cost'),
          );
          expect(request.url.queryParameters['select'], isNot(contains('*')));
          if (changeScopeAt == 'products') generation++;
          if (revokeDuringRead) membership['allowed_modules'] = ['quick_sale'];
          if (rejectProducts) {
            status = 403;
            data = {'code': '42501', 'message': 'Sin permiso de inventario'};
          } else {
            final cursor = int.parse(
              request.url.queryParameters['id']!.substring(3),
            );
            data = pages[cursor] ?? [];
          }
        } else {
          throw StateError(
            'Unexpected inventory request: ${request.method} ${request.url}',
          );
        }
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
      email: 'a@example.test',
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
    repository = StaffInventoryRepository(client, (expected) {
      if (generation != expected.scopeGeneration ||
          expected.actorId != client.auth.currentUser?.id ||
          !identical(client.auth.currentSession, expected.authSession)) {
        throw StateError('La sesión o el billar cambió.');
      }
    });
  });

  tearDown(() async {
    await client.dispose();
    transport.close();
  });

  test(
    'reads costs without writes, follows short keyset pages and verifies final access',
    () async {
      pages[1] = [
        {...product, 'id': 9, 'cost': 0, 'stock': -1},
      ];
      final products = await repository.load(session);
      expect(products.map((product) => product.id), [1, 9]);
      expect(products.first.cost, 7);
      expect(products.first.stock, 3.5);
      expect(products.last.cost, 0);
      expect(products.last.stock, -1);
      expect(productCalls, 3);
      expect(membershipCalls, 2);
    },
  );

  test('preserves an unavailable cost without treating it as zero', () async {
    pages = {
      0: [
        {...product, 'cost': null},
      ],
    };
    final staffProduct = (await repository.load(session)).single;
    expect(staffProduct.cost, isNull);
    final displayProduct = ProductEntity(
      id: staffProduct.id,
      name: staffProduct.name,
      price: staffProduct.price,
      cost: staffProduct.cost,
      stock: staffProduct.stock,
    );
    expect(displayProduct.costOrNull, isNull);
    expect(displayProduct.copyWith(name: 'Otro').costOrNull, isNull);
    expect(() => displayProduct.cost, throwsStateError);
    expect(() => displayProduct.toMap(), throwsStateError);
    final missing = Map<String, Object?>.from(product)..remove('cost');
    expect(
      () => StaffInventoryProduct.fromMap(missing, billarId: 'A'),
      throwsFormatException,
    );
  });

  test(
    'protected inventory catalog pages safely and checks session and access',
    () async {
      repository = StaffInventoryRepository(
        client,
        repository.requireSession,
        useProtectedCatalog: true,
      );
      pages = {
        0: [
          {...product, 'cost': null},
        ],
        1: [
          {...product, 'id': 9, 'cost': 5},
        ],
      };
      final results = await repository.load(session);
      expect(results.map((p) => p.id), [1, 9]);
      expect(results.first.cost, isNull);
      expect(results.last.cost, 5);
      expect(productCalls, 3);

      changeScopeAt = 'products';
      await expectLater(repository.load(session), throwsStateError);
      generation = 1;
      changeScopeAt = '';
      revokeDuringRead = true;
      await expectLater(repository.load(session), throwsStateError);
      revokeDuringRead = false;
      membership['allowed_modules'] = ['inventory'];
      rejectProducts = true;
      await expectLater(
        repository.load(session),
        throwsA(isA<PostgrestException>()),
      );
    },
  );

  test('loads inactive products only with the activation permission', () async {
    membership['allowed_modules'] = ['inventory', 'inventory_toggle_products'];
    pages = {
      0: [
        product,
        {...product, 'id': 2, 'is_active': false},
      ],
    };
    final products = await repository.load(session, includeInactive: true);
    expect(products.map((product) => product.isActive), [true, false]);

    membership['allowed_modules'] = ['inventory'];
    await expectLater(
      repository.load(session, includeInactive: true),
      throwsStateError,
    );
  });

  test(
    'refuses other modules, revoked accounts and pending passwords before fetching costs',
    () async {
      for (final change in [
        {
          'allowed_modules': ['quick_sale'],
        },
        {'is_active': false},
        {'must_change_password': true},
        {'billar_id': 'B'},
      ]) {
        final valid = Map<String, Object?>.from(membership);
        membership.addAll(change);
        await expectLater(repository.load(session), throwsStateError);
        membership = valid;
      }
      expect(productCalls, 0);
    },
  );

  test(
    'rejects foreign, inactive, invalid and repeated inventory rows rather than defaulting costs',
    () async {
      for (final change in [
        {'billar_id': 'B'},
        {'id': 0},
        {'name': ''},
        {'cost': -1},
        {'cost': '7'},
        {'stock_revision': -1},
        {'is_active': 1},
        {'is_active': false},
        {'price': -1},
        {'stock': 'Infinity'},
        {'barcode': 3},
        {'category': 3},
        {'is_promo': 2},
        {'parent_id': 1},
      ]) {
        pages = {
          0: [
            {...product, ...change},
          ],
        };
        await expectLater(
          repository.load(session),
          throwsA(isA<FormatException>()),
        );
      }
      pages = {
        0: [product, product],
      };
      await expectLater(
        repository.load(session),
        throwsA(isA<FormatException>()),
      );
      pages = {
        0: [product],
        1: [product],
      };
      await expectLater(
        repository.load(session),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'cannot publish data after scope changes, post-read revocation or denied reads',
    () async {
      for (final stage in ['membership', 'products', 'confirmation']) {
        changeScopeAt = stage;
        generation = 1;
        membershipCalls = 0;
        await expectLater(repository.load(session), throwsStateError);
      }
      changeScopeAt = '';
      generation = 1;
      revokeDuringRead = true;
      await expectLater(repository.load(session), throwsStateError);
      revokeDuringRead = false;
      membership['allowed_modules'] = ['inventory'];
      await repository.load(session);
      rejectProducts = true;
      await expectLater(
        repository.load(session),
        throwsA(isA<PostgrestException>()),
      );
    },
  );

  test(
    'uses the specific permission and revision for stock adjustments',
    () async {
      membership['allowed_modules'] = ['inventory', 'inventory_adjust_stock'];
      final staffProduct = StaffInventoryProduct.fromMap(
        product,
        billarId: 'A',
      );
      await repository.applyOperation(
        session,
        product: staffProduct,
        permission: StaffModule.inventoryAdjustStock,
        operation: 'adjust_stock',
        newValue: 5,
      );
      expect(rpcPayload!['p_operation'], 'adjust_stock');
      expect(rpcPayload!['p_expected_value'], 3.5);
      expect(rpcPayload!['p_new_value'], 5.0);
      expect(rpcPayload!['p_expected_revision'], 4);

      membership['allowed_modules'] = ['inventory'];
      rpcPayload = null;
      await expectLater(
        repository.applyOperation(
          session,
          product: staffProduct,
          permission: StaffModule.inventoryAdjustStock,
          operation: 'adjust_stock',
          newValue: 6,
        ),
        throwsStateError,
      );
      expect(rpcPayload, isNull);
    },
  );
}
