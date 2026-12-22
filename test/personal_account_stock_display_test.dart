import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/core/theme/theme_provider.dart';
import 'package:app_integral_complete/features/inventory/presentation/widgets/product_sale_card.dart';
import 'package:app_integral_complete/features/sales/presentation/pages/billiard_tables_page.dart';
import 'package:app_integral_complete/features/special_client/presentation/pages/special_client_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('personal stock display and safe table retry', (tester) async {
    const atomicByDefault = bool.fromEnvironment('OWNER_ATOMIC_PROMO_SYNC');
    final directory =
        (await tester.runAsync(
          () => Directory.systemTemp.createTemp('personal_stock_display_'),
        ))!;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    const connectivity = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    messenger.setMockMethodCallHandler(connectivity, (_) async => ['wifi']);
    messenger.setMockStreamHandler(
      const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    SharedPreferences.setMockInitialValues({'billar_id': 'A'});
    await tester.runAsync(PreferencesService().init);
    const actor = '00000000-0000-0000-0000-000000000001';
    final serverProducts =
        [
              {'id': 1, 'name': 'COCA', 'stock': 18.0},
              {'id': 2, 'name': 'ADOBADAS', 'stock': 20.0},
              {'id': 3, 'name': 'PROMO', 'stock': 0.0, 'is_promo': 1},
              {
                'id': 4,
                'name': 'CAJA',
                'stock': 0.0,
                'parent_id': 1,
                'pieces_per_unit': 6,
              },
            ]
            .map(
              (product) => {
                'billar_id': 'A',
                'price': 10,
                'cost': 0,
                'is_active': true,
                'is_promo': 0,
                'parent_id': null,
                'pieces_per_unit': 1,
                'stock_revision': 1,
                ...product,
              },
            )
            .toList();
    final jwt = base64Url
        .encode(
          utf8.encode(
            jsonEncode({
              'sub': actor,
              'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600,
            }),
          ),
        )
        .replaceAll('=', '');
    final transport = MockClient((request) async {
      Object data = [];
      if (request.url.path == '/auth/v1/token') {
        data = {
          'access_token': 'eyJhbGciOiJub25lIn0.$jwt.signature',
          'token_type': 'bearer',
          'expires_in': 3600,
          'refresh_token': 'test',
          'user': {
            'id': actor,
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2025-01-01T00:00:00Z',
          },
        };
      } else if (request.url.path == '/functions/v1/player-admin') {
        data = <String, dynamic>{};
      } else if (request.url.path == '/rest/v1/products' &&
          request.url.queryParameters['select']?.contains('promo_items') ==
              true) {
        data = {
          ...serverProducts.singleWhere((product) => product['id'] == 3),
          'promo_items': [
            {'child_id': 1, 'quantity': 1},
            {'child_id': 2, 'quantity': 1},
          ],
        };
      } else if (atomicByDefault && request.url.path == '/rest/v1/products') {
        data = serverProducts;
      } else if (atomicByDefault &&
          request.url.path == '/rest/v1/rpc/read_owner_promo_snapshot') {
        data = {
          'product': serverProducts.singleWhere(
            (product) => product['id'] == 3,
          ),
          'components': [
            {'child_id': 1, 'quantity': 1},
            {'child_id': 2, 'quantity': 1},
          ],
        };
      }
      return http.Response(
        jsonEncode(data),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    });

    late Database db;
    await tester.runAsync(() async {
      await Supabase.initialize(
        url: 'http://localhost:54321',
        publishableKey: 'key',
        httpClient: transport,
        realtimeClientOptions: RealtimeClientOptions(
          transport:
              (_, _) => throw const SocketException('Realtime de prueba'),
        ),
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
        ),
      );
      await Supabase.instance.client.auth.signInWithPassword(
        email: 'a@example.com',
        password: 'test',
      );
      db = await DatabaseHelper.instance.database;
      for (final product in serverProducts) {
        await db.insert('products', {
          ...product,
          'is_active': 1,
          'synced': atomicByDefault ? 1 : 0,
        });
      }
      if (!atomicByDefault) {
        await db.insert('promo_items', {
          'parent_id': 3,
          'child_id': 1,
          'quantity': 1,
        });
        await db.insert('promo_items', {
          'parent_id': 3,
          'child_id': 2,
          'quantity': 1,
        });
      }
      await db.insert('billiard_tables', {
        'id': 1,
        'billar_id': 'A',
        'name': 'Mesa',
        'is_occupied': 1,
        'orders': jsonEncode([
          {'productId': 1, 'quantity': 4},
        ]),
      });
      await db.insert('personal_clients', {
        'client_id': 'client-1',
        'billar_id': 'A',
        'name': 'CLIENTE',
        'created_at': '2026-01-01',
        'updated_at': '2026-01-01',
      });
    });
    addTearDown(() async {
      await db.close();
      await Supabase.instance.dispose();
      transport.close();
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(connectivity, null);
      messenger.setMockStreamHandler(
        const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
        null,
      );
      await directory.delete(recursive: true);
    });

    Future<void> waitFor(Finder finder) async {
      for (var attempt = 0; attempt < 300; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (finder.evaluate().isNotEmpty) return;
      }
      fail('No se encontró $finder');
    }

    await tester.pumpWidget(const MaterialApp(home: SpecialClientPage()));
    await waitFor(find.text('SELECCIONAR JUGADOR O CLIENTE'));
    if (atomicByDefault) {
      expect(
        await tester.runAsync(() => db.query('promo_items')),
        hasLength(2),
      );
    }
    await tester.tap(find.text('SELECCIONAR JUGADOR O CLIENTE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CLIENTE'));
    await tester.pumpAndSettle();
    final promo = find.byWidgetPredicate(
      (widget) => widget is ProductSaleCard && widget.product.name == 'PROMO',
    );
    final package = find.byWidgetPredicate(
      (widget) => widget is ProductSaleCard && widget.product.name == 'CAJA',
    );
    expect(tester.widget<ProductSaleCard>(promo).showButtons, isTrue);
    expect(
      tester.widget<ProductSaleCard>(promo).quantityControlsEnabled,
      isTrue,
    );
    expect(tester.widget<ProductSaleCard>(package).showButtons, isTrue);
    expect(
      find.descendant(of: promo, matching: find.byIcon(Icons.add_circle)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: promo, matching: find.byIcon(Icons.remove_circle)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: promo, matching: find.text('14 PZ')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: package, matching: find.text('2 DISP.')),
      findsOneWidget,
    );
    await tester.runAsync(
      () => db.update(
        'billiard_tables',
        {'orders': '[]'},
        where: 'id = ?',
        whereArgs: [1],
      ),
    );
    await tester.tap(find.byTooltip('Actualizar'));
    await waitFor(find.descendant(of: promo, matching: find.text('18 PZ')));
    expect(
      find.descendant(of: package, matching: find.text('3 DISP.')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    if (!atomicByDefault) {
      final orders = jsonEncode([
        {'productId': 3, 'productName': 'PROMO', 'price': 10, 'quantity': 1},
      ]);
      await tester.runAsync(() async {
        await db.update(
          'billiard_tables',
          {'orders': orders},
          where: 'id = ?',
          whereArgs: [1],
        );
        await db.insert('billiard_tables', {
          'id': 2,
          'billar_id': 'A',
          'name': 'Otra mesa',
          'is_occupied': 1,
          'orders': jsonEncode([
            {'productId': 1, 'productName': 'COCA', 'price': 10, 'quantity': 1},
          ]),
        });
        await db.delete('promo_items', where: 'parent_id = ?', whereArgs: [3]);
        await db.update(
          'products',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [3],
        );
      });
      await tester.binding.setSurfaceSize(const Size(1200, 900));
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(),
          child: MaterialApp(
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(0.8)),
                  child: child!,
                ),
            home: const BilliardTablesPage(),
          ),
        ),
      );
      await waitFor(find.text('Mesa'));
      await tester.tap(find.text('Mesa'));
      await waitFor(find.textContaining('No se pudo cargar la mesa:'));
      expect(find.text('REINTENTAR'), findsOneWidget);
      final checkout = find.ancestor(
        of: find.textContaining('COBRAR'),
        matching: find.byType(ElevatedButton),
      );
      expect(tester.widget<ElevatedButton>(checkout).onPressed, isNull);
      expect(
        (await tester.runAsync(
          () => db.query('billiard_tables', where: 'id = ?', whereArgs: [1]),
        ))!.single['orders'],
        orders,
      );
      await tester.tap(find.text('REVISAR PROMOCIONES SIN COMPONENTES'));
      await waitFor(find.text('Selecciona la promoción a revisar'));
      await tester.tap(find.text('PROMO').last);
      await waitFor(find.text('1 x COCA'));
      expect(find.text('1 x ADOBADAS'), findsOneWidget);
      await tester.tap(find.text('RESTAURAR EN ESTE TELÉFONO'));
      await waitFor(find.text('COCA'));
      expect(find.textContaining('No se pudo cargar la mesa:'), findsNothing);
      expect(tester.widget<ElevatedButton>(checkout).onPressed, isNotNull);
      expect(
        (await tester.runAsync(
          () => db.query('billiard_tables', where: 'id = ?', whereArgs: [1]),
        ))!.single['orders'],
        orders,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.binding.setSurfaceSize(null);
    }
  });
}
