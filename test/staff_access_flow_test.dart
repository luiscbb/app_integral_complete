import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/routes/app_router.dart';
import 'package:app_integral_complete/core/routes/app_routes.dart';
import 'package:app_integral_complete/core/storage/account_storage.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:app_integral_complete/core/theme/theme_provider.dart';
import 'package:app_integral_complete/features/auth/domain/staff_access.dart';
import 'package:app_integral_complete/features/auth/presentation/pages/login_page.dart';
import 'package:app_integral_complete/features/home/presentation/pages/staff_home_page.dart';
import 'package:app_integral_complete/features/home/presentation/widgets/home_header.dart';
import 'package:app_integral_complete/core/widgets/module_card.dart';
import 'package:app_integral_complete/features/inventory/presentation/pages/inventory_page.dart';
import 'package:app_integral_complete/features/inventory/presentation/widgets/product_sale_card.dart';
import 'package:app_integral_complete/features/quick_sale/presentation/pages/quick_sale_page.dart';
import 'package:app_integral_complete/features/purchases/presentation/pages/purchases_page.dart';
import 'package:app_integral_complete/features/reports/presentation/pages/reports_page.dart';
import 'package:app_integral_complete/features/sales/data/repositories/staff_table_admin_adapter.dart';
import 'package:app_integral_complete/features/sales/data/repositories/staff_table_checkout_outbox.dart';
import 'package:app_integral_complete/features/sales/presentation/pages/billiard_tables_page.dart';
import 'package:app_integral_complete/features/sales/presentation/widgets/table_status_card.dart';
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
  testWidgets(
    'staff integration enforces password, portal permissions and default route gates',
    (tester) async {
      const actor = '00000000-0000-4000-8000-000000000001';
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const printingChannel = MethodChannel('net.nfet.printing');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(printingChannel, (call) async {
        if (call.method == 'printingInfo') {
          return <String, bool>{'canRaster': true};
        }
        if (call.method == 'rasterPdf') return null;
        throw MissingPluginException(
          'Unexpected printing method: ${call.method}',
        );
      });
      messenger.setMockStreamHandler(
        const EventChannel('dev.fluttercommunity.plus/connectivity_status'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
      final directory =
          (await tester.runAsync(
            () => Directory.systemTemp.createTemp('staff_access_flow_'),
          ))!;
      messenger.setMockMethodCallHandler(
        pathChannel,
        (_) async => directory.path,
      );
      SharedPreferences.setMockInitialValues({
        'billar_id': 'ORIGINAL',
        'business_name': 'NEGOCIO ORIGINAL',
      });
      final preferences = PreferencesService();
      await tester.runAsync(preferences.init);
      final rawPreferences =
          (await tester.runAsync(SharedPreferences.getInstance))!;
      var pending = true;
      var modules = ['quick_sale', 'reports'];
      var enableIntegration = true;
      var edgeCalls = 0;
      var catalogCalls = 0;
      var stockSnapshotCalls = 0;
      var stockOffline = false;
      var stockReserved = 4;
      final stockSnapshotContexts = <String>[];
      var catalogRejected = false;
      var catalogProducts = <Map<String, dynamic>>[];
      var membershipCalls = 0;
      var purchaseReads = 0;
      var personalAccountReads = 0;
      var personalAccountSaves = 0;
      var rejectPersonalAccountSave = false;
      var personalAccounts = <Map<String, dynamic>>[];
      var personalClients = <Map<String, dynamic>>[
        {
          'client_id': '00000000-0000-4000-8000-000000000033',
          'name': 'CLIENTE PRUEBA',
          'is_active': true,
        },
      ];
      var denyInventory = false;
      var invalidInventoryResponse = false;
      var missingPurchaseCost = false;
      var brandingBillar = 'A';
      var reportCalls = 0;
      var serviceOpenCalls = 0;
      var serviceConsumptionCalls = 0;
      Completer<void>? holdTableConsumption;
      final checkoutRequestIds = <String>[];
      var failCheckoutResponse = false;
      var rejectTableConsumption = false;
      var cancellationResponse = 'confirmed';
      var conflictListCalls = 0;
      var conflictConsumptionCalls = 0;
      var openingReviewCalls = 0;
      var activeServiceId = '';
      var activeServiceActor = actor;
      var activeServiceOpenedAt = '';
      var serviceItems = <Map<String, dynamic>>[];
      final cancellationRequests = <Map<String, dynamic>>[];
      final navigator = GlobalKey<NavigatorState>();
      Database? database;
      final transport = MockClient((request) async {
        Object? data;
        if (request.url.path == '/auth/v1/token') {
          expectSync(
            jsonDecode(request.body)['email'],
            '63616a61@staff.baumar.invalid',
          );
          expectSync(jsonDecode(request.body)['password'], '  temporal123  ');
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
              'user_metadata': {'full_name': 'Personal'},
              'created_at': '2025-01-01T00:00:00Z',
            },
          };
        } else if (request.url.path == '/auth/v1/logout') {
          return http.Response('', 204, request: request);
        } else if (request.url.path == '/rest/v1/business_memberships') {
          membershipCalls++;
          expectSync(request.url.queryParameters['user_id'], 'eq.$actor');
          expectSync(request.url.queryParameters['billar_id'], 'eq.A');
          data = {
            'billar_id': 'A',
            'role': 'manager',
            'is_active': true,
            'username': 'caja',
            'must_change_password': pending,
            'allowed_modules': modules,
          };
        } else if (request.url.path == '/functions/v1/player-admin') {
          edgeCalls++;
          expectSync(jsonDecode(request.body), {
            'action': 'finish_password_change',
            'password': '  nueva1234  ',
          });
          expectSync(
            request.headers['authorization'],
            'Bearer ${Supabase.instance.client.auth.currentSession!.accessToken}',
          );
          pending = false;
          data = {'ok': true};
        } else if (request.url.path == '/rest/v1/rpc/staff_business_profile') {
          expectSync(pending, isFalse);
          expectSync(jsonDecode(request.body), {'requested_billar_id': 'A'});
          data = {
            'billar_id': brandingBillar,
            'business_name': 'BILLAR DEL PERSONAL',
            'logo_url': '',
            'primary_color': 0x1565C0,
            'hourly_rate': 60.0,
          };
        } else if (request.url.path == '/rest/v1/rpc/staff_purchase_report') {
          reportCalls++;
          data = {
            'billar_id': 'A',
            'count': 0,
            'total': 0,
            'paid': 0,
            'balance': 0,
            'items': [],
            'has_more': false,
          };
        } else if (request.url.path == '/rest/v1/rpc/staff_read_report') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expectSync(body['requested_report'], 'reports_kardex');
          final date =
              DateTime.parse(body['start_at'] as String).toIso8601String();
          data = {
            'billar_id': 'A',
            'report': 'reports_kardex',
            'count': 2,
            'metrics': <String, num>{},
            'items': [
              {
                'id': 2,
                'billar_id': 'A',
                'date': date,
                'label': 'Coca',
                'details': 'adjustment',
                'amount': -2,
              },
              {
                'id': 1,
                'billar_id': 'A',
                'date': date,
                'label': 'Adobadas',
                'details': 'purchase',
                'amount': 5,
              },
            ],
            'has_more': false,
            'incomplete_expenses': false,
          };
        } else if (request.url.path == '/rest/v1/rpc/staff_sale_products') {
          catalogCalls++;
          if (catalogRejected) {
            return http.Response(
              jsonEncode({'code': '42501', 'message': 'Catálogo denegado'}),
              403,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          data = catalogProducts;
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_stock_context_snapshot') {
          if (stockOffline) throw const SocketException('sin conexión');
          stockSnapshotCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expectSync(body['requested_billar_id'], 'A');
          stockSnapshotContexts.add(body['requested_context'] as String);
          data = [
            for (final product in catalogProducts)
              if (product['parent_id'] == null && product['is_promo'] == 0)
                {
                  'product_id': product['id'],
                  'physical_stock': product['inventory_stock'],
                  'reserved_quantity': product['id'] == 42 ? stockReserved : 0,
                },
          ];
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_checkout_snapshot') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          data = {
            'billar_id': 'A',
            'table_type': 'Billar',
            'service_id': body['requested_service_id'],
            'table_id': 17,
            'actor_id': actor,
            'opened_at': activeServiceOpenedAt,
            'revision': 0,
            'item_count': 0,
            'quoted_at': DateTime.now().toUtc().toIso8601String(),
            'time_cost': 10.0,
            'total': 10.0,
            'items': [],
            'has_more': false,
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_checkout_reserved') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          checkoutRequestIds.add(body['requested_request_id'] as String);
          if (failCheckoutResponse) {
            failCheckoutResponse = false;
            activeServiceId = '';
            activeServiceOpenedAt = '';
            throw http.ClientException('Respuesta perdida');
          }
          data = {
            'request_id': body['requested_request_id'],
            'billar_id': 'A',
            'service_id': body['requested_service_id'],
            'table_id': 17,
            'table_type': 'Billar',
            'sale_id': 12345,
            'date': DateTime.now().toUtc().toIso8601String(),
            'payment_method': body['payment_method'],
            'total': 10.0,
            'paid': body['paid'],
            'sale_type': 'Mesa de personal',
            'items': [
              {
                'product_id': null,
                'product_name': 'Tiempo de juego',
                'quantity': 1.0,
                'price_at_sale': 10.0,
                'cost_at_sale': 0.0,
              },
            ],
            'movements': [],
            'stock': [],
          };
          activeServiceId = '';
          activeServiceOpenedAt = '';
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_visible_tables') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expectSync(body['requested_billar_id'], 'A');
          final type = body['requested_table_type'] as String;
          data = {
            'billar_id': 'A',
            'table_type': type,
            'items': [
              {
                'id': type == 'Billar' ? 17 : 18,
                'billar_id': 'A',
                'name': type == 'Billar' ? 'Mesa de personal' : 'Comanda libre',
                'table_type': type,
                'is_occupied':
                    type == 'Comanda' || activeServiceId.isEmpty ? 0 : 1,
                'start_time':
                    type == 'Comanda' || activeServiceId.isEmpty
                        ? null
                        : activeServiceOpenedAt,
                'orders': jsonEncode(type == 'Comanda' ? [] : serviceItems),
                'is_deleted': 0,
                'service_id':
                    type == 'Comanda' || activeServiceId.isEmpty
                        ? null
                        : activeServiceId,
                'service_actor_id':
                    type == 'Comanda' || activeServiceId.isEmpty
                        ? null
                        : activeServiceActor,
                'service_state':
                    type == 'Comanda' || activeServiceId.isEmpty
                        ? null
                        : 'active',
                'service_items': type == 'Comanda' ? [] : serviceItems,
              },
            ],
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_personal_account_read') {
          personalAccountReads++;
          data = {
            'billar_id': 'A',
            'products': [
              {
                'id': 901,
                'cloud_id': '901',
                'name': 'PROMO PRUEBA',
                'price': 55,
                'stock': 10,
                'is_promo': 1,
                'is_active': true,
              },
              {
                'id': 902,
                'cloud_id': '902',
                'name': 'PRODUCTO PRUEBA',
                'price': 35,
                'stock': 10,
                'is_promo': 0,
                'is_active': true,
              },
            ],
            'clients': personalClients,
            'accounts': personalAccounts,
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_personal_save_account') {
          personalAccountSaves++;
          if (rejectPersonalAccountSave) {
            return http.Response(
              jsonEncode({'code': 'PCA01', 'message': 'Producto actualizado'}),
              400,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final key = body['requested_client_key'];
          final items = body['requested_items'] as List;
          personalAccounts = [
            ...personalAccounts.where(
              (account) => account['client_key'] != key,
            ),
            if (items.isNotEmpty)
              {
                'client_key': key,
                'client_name': body['requested_client_name'],
                'items': items,
              },
          ];
          data = {'client_key': key, 'items': items};
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_personal_save_client') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          personalClients = [
            ...personalClients,
            {
              'client_id': '00000000-0000-4000-8000-000000000034',
              'name': body['requested_name'],
              'is_active': true,
            },
          ];
          data = personalClients.last;
        } else if (request.url.path == '/rest/v1/rpc/staff_table_open') {
          serviceOpenCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          activeServiceId = body['requested_service_id'] as String;
          activeServiceOpenedAt = body['requested_opened_at'] as String;
          data = {
            'service_id': activeServiceId,
            'actor_id': actor,
            'billar_id': 'A',
            'table_id': 17,
            'table_type': 'Billar',
            'opened_at': activeServiceOpenedAt,
            'state': 'active',
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_add_consumption') {
          serviceConsumptionCalls++;
          if (holdTableConsumption case final hold?) await hold.future;
          if (rejectTableConsumption) {
            return http.Response(
              jsonEncode({'code': 'PST04', 'message': 'Stock insuficiente'}),
              409,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final item = {
            'request_id': body['requested_request_id'],
            'productId': body['requested_product_id'],
            'productName': body['requested_product_name'],
            'price': body['requested_price'],
            'quantity': body['requested_quantity'],
            'recorded_at': body['requested_recorded_at'],
          };
          serviceItems = [...serviceItems, item];
          data = {
            'request_id': item['request_id'],
            'service_id': activeServiceId,
            'billar_id': 'A',
            'actor_id': actor,
            'product_id': item['productId'],
            'product_name': item['productName'],
            'quantity': item['quantity'],
            'price': item['price'],
            'recorded_at': item['recorded_at'],
            'service_state': 'active',
            'late': false,
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_cancel_unconfirmed_consumption') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          cancellationRequests.add(body);
          if (cancellationResponse == 'offline') {
            throw http.ClientException('Sin conexión');
          }
          data = {
            'request_id': body['requested_request_id'],
            'service_id': body['requested_service_id'],
            'billar_id': 'A',
            'actor_id': actor,
            'status': cancellationResponse,
          };
        } else if (request.url.path == '/rest/v1/rpc/staff_table_conflicts') {
          conflictListCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expectSync(body['requested_billar_id'], 'A');
          expectSync(body['requested_table_type'], 'Billar');
          data = {
            'billar_id': 'A',
            'table_type': 'Billar',
            'has_more': false,
            'items': [
              {
                'ordinal': 2,
                'service_id': activeServiceId,
                'actor_id': actor,
                'table_id': 17,
                'table_type': 'Billar',
                'billar_id': 'A',
                'opened_at': activeServiceOpenedAt,
                'reason': 'late_consumption',
              },
              {
                'ordinal': 1,
                'service_id': '00000000-0000-4000-8000-000000000022',
                'actor_id': actor,
                'table_id': 19,
                'table_type': 'Billar',
                'billar_id': 'A',
                'opened_at': activeServiceOpenedAt,
                'reason': 'opening',
              },
            ],
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_conflict_consumptions') {
          conflictConsumptionCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final serviceId = body['requested_service_id'] as String;
          data = {
            'billar_id': 'A',
            'table_type': 'Billar',
            'service_id': serviceId,
            'has_more': false,
            'items':
                serviceId == activeServiceId
                    ? [
                      {
                        'ordinal': 3,
                        'request_id': serviceItems.single['request_id'],
                        'product_id': 12,
                        'product_name': 'Agua',
                        'quantity': 2,
                        'price': 12,
                        'recorded_at': serviceItems.single['recorded_at'],
                      },
                    ]
                    : [],
          };
        } else if (request.url.path ==
            '/rest/v1/rpc/staff_table_review_opening_conflict') {
          openingReviewCalls++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          data = {
            'service_id': body['requested_service_id'],
            'billar_id': 'A',
            'table_type': 'Billar',
            'state': 'conflict',
            'reviewed_at': '2026-11-19T20:00:00Z',
            'reviewed_by': actor,
          };
        } else if (request.url.path == '/rest/v1/rpc/record_staff_purchase') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final item = (body['p_items'] as List).single as Map<String, dynamic>;
          final payment = body['p_payment'] as Map<String, dynamic>;
          final quantity = (item['quantity'] as num).toDouble();
          final cost = (item['cost_per_unit'] as num).toDouble();
          final total = quantity * cost;
          data = {
            'request_id': body['p_request_id'],
            'actor_id': actor,
            'billar_id': 'A',
            'purchase': {
              'id': 42,
              'billar_id': 'A',
              'provider_id': body['p_provider_id'],
              'reference': body['p_reference'],
              'cash_source': body['p_cash_source'],
              'date': '2026-12-04T20:00:00Z',
              'created_by': 'caja',
              'total': total,
              'cancelled': false,
              'payment_condition': 'contado',
              'payment_method': payment['option'],
              'credit_days': null,
              'due_date': null,
              'paid_amount': total,
              'balance_due': 0,
            },
            'items': [
              {
                ...item,
                'product_name': 'Agua',
                'stock_product_id': item['product_id'],
                'stock_quantity': quantity,
                'cost_per_piece': cost,
              },
            ],
            'stock_before': [
              {
                'product_id': item['product_id'],
                'stock': 8,
                'cost': 7,
                'stock_revision': 2,
              },
            ],
            'stock_after': [
              {
                'product_id': item['product_id'],
                'stock': 8 + quantity,
                'cost': cost,
                'stock_revision': 3,
              },
            ],
          };
        } else if (request.url.path == '/rest/v1/products') {
          expectSync(request.method, 'GET');
          expectSync(request.url.queryParameters['billar_id'], 'eq.A');
          if (denyInventory) {
            return http.Response(
              jsonEncode({
                'code': '42501',
                'message': 'Sin permiso de inventario',
              }),
              403,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          data =
              invalidInventoryResponse
                  ? [null]
                  : request.url.queryParameters['id'] == 'gt.0'
                  ? [
                    {
                      'id': 1,
                      'billar_id': 'A',
                      'name': 'Agua',
                      'barcode': 'H2O-001',
                      'category': 'Bebidas',
                      'presentation': null,
                      'price': 12,
                      'cost': missingPurchaseCost ? null : 7,
                      'stock': 8,
                      'stock_revision': 2,
                      'is_active': true,
                      'is_promo': 0,
                      'parent_id': null,
                      'pieces_per_unit': 1,
                    },
                    {
                      'id': 2,
                      'billar_id': 'A',
                      'name': 'Pan',
                      'barcode': 'PAN-001',
                      'category': 'Comida',
                      'presentation': null,
                      'price': 10,
                      'cost': 5,
                      'stock': 3.5,
                      'stock_revision': 1,
                      'is_active': true,
                      'is_promo': 0,
                      'parent_id': null,
                      'pieces_per_unit': 1,
                    },
                  ]
                  : [];
        } else if ([
          '/rest/v1/providers',
          '/rest/v1/purchases',
        ].contains(request.url.path)) {
          expectSync(request.method, 'GET');
          expectSync(request.url.queryParameters['billar_id'], 'eq.A');
          expectSync(
            request.url.queryParameters['select'],
            isNot(contains('*')),
          );
          purchaseReads++;
          data = [];
        } else {
          throw StateError(
            'Unexpected staff request: ${request.method} ${request.url}',
          );
        }
        return http.Response(
          jsonEncode(data),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      });
      Future<void> waitFor(bool Function() condition) async {
        for (var attempt = 0; attempt < 300; attempt++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
          if (condition()) {
            await tester.pump(const Duration(milliseconds: 300));
            await tester.pump();
            return;
          }
        }
        final visible = tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .whereType<String>()
            .join(' | ');
        fail(
          'La navegación de personal no alcanzó el estado esperado: $visible',
        );
      }

      try {
        await tester.runAsync(
          () => Supabase.initialize(
            url: 'https://example.supabase.co',
            publishableKey: 'test-key',
            httpClient: transport,
            authOptions: const FlutterAuthClientOptions(
              autoRefreshToken: false,
              detectSessionInUri: false,
            ),
          ),
        );
        AccountStorage.initialize(Supabase.instance.client);
        final theme = ThemeProvider()..init();
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: theme,
            child: MaterialApp(
              navigatorKey: navigator,
              home: const LoginPage(enableStaffForIntegration: true),
              onGenerateRoute:
                  (settings) =>
                      enableIntegration
                          ? staffPilotEnabled
                              ? AppRouter.onGenerateRoute(settings)
                              : AppRouter.generateRoute(
                                settings,
                                enableStaffForIntegration: true,
                              )
                          : AppRouter.generateRoute(settings),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField).at(0), ' CAJA ');
        await tester.enterText(find.byType(TextField).at(1), '  temporal123  ');
        await tester.ensureVisible(find.text('INICIAR SESIÓN'));
        await tester.tap(find.text('INICIAR SESIÓN'));
        await waitFor(
          () => find.text('CAMBIAR CONTRASEÑA').evaluate().isNotEmpty,
        );
        expect(AccountStorage.instance.isActive, isTrue);
        expect(preferences.billarId, 'A');
        expect(rawPreferences.getString('billar_id'), 'ORIGINAL');
        expect(rawPreferences.getString('business_name'), 'NEGOCIO ORIGINAL');
        expect(preferences.businessName, isNot('NEGOCIO ORIGINAL'));
        database = await tester.runAsync(
          () => DatabaseHelper.instance.database,
        );
        await tester.runAsync(
          () => database!.insert('products', {
            'id': 12,
            'billar_id': 'A',
            'name': 'Agua',
            'price': 12.0,
            'cost': 5.0,
            'stock': 10.0,
          }),
        );

        navigator.currentState!.pushNamed(AppRoutes.home);
        await waitFor(
          () => find.text('CAMBIAR CONTRASEÑA').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        expect(catalogCalls, 0);
        await tester.enterText(
          find.byType(TextFormField).at(0),
          '  nueva1234  ',
        );
        await tester.enterText(
          find.byType(TextFormField).at(1),
          '  nueva1234  ',
        );
        await tester.ensureVisible(find.text('GUARDAR Y CONTINUAR'));
        await tester.tap(find.text('GUARDAR Y CONTINUAR'));
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        expect(edgeCalls, 1);
        expect(pending, isFalse);
        expect(find.text('BILLAR DEL PERSONAL'), findsOneWidget);
        expect(find.text('caja'), findsOneWidget);
        expect(
          tester.widget<HomeHeader>(find.byType(HomeHeader)).primaryColor,
          const Color(0xFF1565C0),
        );
        expect(
          find.widgetWithText(ModuleCard, 'VENTA\nRÁPIDA'),
          findsOneWidget,
        );
        expect(find.byType(ModuleCard), findsOneWidget);
        expect(find.text('INFORMES'), findsNothing);
        expect(find.text('CONFIGURACIÓN'), findsNothing);
        expect(find.text('INVENTARIO'), findsNothing);

        brandingBillar = 'B';
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('REINTENTAR').evaluate().isNotEmpty);
        expect(find.byType(StaffHomePage), findsNothing);
        expect(find.text('BILLAR DEL PERSONAL'), findsNothing);
        brandingBillar = 'A';
        modules = ['quick_sale', 'inventory', 'purchases'];
        await tester.tap(find.text('REINTENTAR'));
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        expect(
          tester
              .widgetList<ModuleCard>(find.byType(ModuleCard))
              .map((c) => c.label),
          ['VENTA\nRÁPIDA', 'INVENTARIO', 'COMPRAS'],
        );
        modules = ['quick_sale', 'reports'];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.byType(ModuleCard).evaluate().length == 1);
        catalogProducts = [
          {
            'id': 42,
            'billar_id': 'A',
            'name': 'Agua catálogo',
            'barcode': null,
            'description': null,
            'price': 10,
            'stock': 8,
            'inventory_stock': 8,
            'stock_revision': 1,
            'image_path': null,
            'is_promo': 0,
            'parent_id': null,
            'pieces_per_unit': 1,
            'category': 'Bebidas',
            'presentation': null,
            'components': [],
          },
          {
            'id': 43,
            'billar_id': 'A',
            'name': 'Caja agua',
            'barcode': null,
            'description': null,
            'price': 35,
            'stock': 2,
            'inventory_stock': 99,
            'stock_revision': 1,
            'image_path': null,
            'is_promo': 0,
            'parent_id': 42,
            'pieces_per_unit': 4,
            'category': 'Bebidas',
            'presentation': 'Caja',
            'components': [],
          },
        ];
        modules = [
          'billiard_tables',
          'billiard_tables_open',
          'billiard_tables_consume',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        await tester.tap(find.text('MESAS\nBILLAR'));
        await waitFor(
          () => find.byType(BilliardTablesPage).evaluate().isNotEmpty,
        );
        await waitFor(
          () => find.text('Mesa de personal').evaluate().isNotEmpty,
        );
        expect(find.text('MESAS DE BILLAR'), findsOneWidget);
        expect(find.byType(BilliardTablesPage), findsOneWidget);
        expect(find.byType(TableStatusCard), findsOneWidget);
        expect(find.byType(GridView), findsOneWidget);
        expect(serviceOpenCalls, 0);
        expect(serviceConsumptionCalls, 0);
        await tester.tap(find.text('Mesa de personal'));
        await waitFor(() => find.text('INICIAR TIEMPO').evaluate().isNotEmpty);
        await waitFor(() => find.text('AGUA CATÁLOGO').evaluate().isNotEmpty);
        const globalTableStock = bool.fromEnvironment(
          'STAFF_TABLE_GLOBAL_STOCK',
        );
        expect(
          find.text(globalTableStock ? '4 DISP.' : '8 DISP.'),
          findsOneWidget,
        );
        expect(
          find.text(globalTableStock ? '1 DISP.' : '2 DISP.'),
          findsOneWidget,
        );
        final productGrid = tester.widget<GridView>(
          find.ancestor(
            of: find.text('AGUA CATÁLOGO'),
            matching: find.byType(GridView),
          ),
        );
        final productGridDelegate =
            productGrid.gridDelegate
                as SliverGridDelegateWithMaxCrossAxisExtent;
        expect(productGridDelegate.maxCrossAxisExtent, 190);
        expect(productGridDelegate.childAspectRatio, 0.9);
        if (globalTableStock) expect(stockSnapshotCalls, greaterThan(0));
        await tester.tap(find.text('CANCELAR'));
        await tester.pumpAndSettle();
        await waitFor(
          () => find.text('Mesa de personal').evaluate().isNotEmpty,
        );
        final tableAdapter = StaffTableAdminAdapter(
          tableType: 'Billar',
          allowedModules: {
            StaffModule.billiardTablesOpen,
            StaffModule.billiardTablesConsume,
          },
        );
        rejectTableConsumption = true;
        await tester.runAsync(() async {
          final table = (await tableAdapter.load()).single;
          if (globalTableStock) {
            final online = await tableAdapter.stockForTable(table);
            expect(online.reservedOthers[42], 4);
            stockOffline = true;
            final cached = await tableAdapter.stockForTable(table);
            expect(cached.stockKnown, isTrue);
            expect(cached.reservedOthers[42], 4);
            expect(
              tableAdapter.tableStockMessage,
              contains('puede haber cambiado'),
            );
            final unknown = await tableAdapter.stockForTable({
              ...table,
              'service_id': '10000000-0000-4000-8000-000000000099',
              'service_state': 'active',
            });
            expect(unknown.stockKnown, isFalse);
            expect(
              tableAdapter.tableStockMessage,
              contains('sin disponibilidad'),
            );
            stockOffline = false;
            final beforePending = stockSnapshotCalls;
            final pending = await tableAdapter.stockForTable({
              ...table,
              'service_id': '10000000-0000-4000-8000-000000000099',
              'service_state': 'pending',
            });
            expect(pending.stockKnown, isFalse);
            expect(stockSnapshotCalls, beforePending);
            expect(
              tableAdapter.tableStockMessage,
              contains('Apertura pendiente'),
            );
          }
          final result = await tableAdapter.addConsumption(
            table,
            tableAdapter.products.first,
          );
          expect(result['_has_pending_consumption'], isTrue);
          expect(tableAdapter.catalogMessage, contains('PST04'));
          final localDb = await DatabaseHelper.instance.database;
          var saved = await localDb.query('staff_table_service_consumptions');
          expect(saved.single['confirmed'], 0);
          expect(saved.single['stock_rejected'], 1);

          final callsBeforeRefresh = serviceConsumptionCalls;
          final pendingTable = (await tableAdapter.load()).single;
          expect(pendingTable['_has_pending_consumption'], isTrue);
          expect(tableAdapter.catalogMessage, contains('PST04'));
          saved = await localDb.query('staff_table_service_consumptions');
          expect(saved.single['confirmed'], 0);
          expect(serviceConsumptionCalls, callsBeforeRefresh);
          final reopenedAdapter = StaffTableAdminAdapter(
            tableType: 'Billar',
            allowedModules: {
              StaffModule.billiardTablesOpen,
              StaffModule.billiardTablesConsume,
            },
          );
          await reopenedAdapter.load();
          expect(reopenedAdapter.catalogMessage, contains('PST04'));
          expect(serviceConsumptionCalls, callsBeforeRefresh);

          rejectTableConsumption = false;
          final requestId = saved.single['request_id'] as String;
          cancellationResponse = 'offline';
          await expectLater(
            tableAdapter.removeRejectedConsumption(pendingTable, requestId),
            throwsA(isA<http.ClientException>()),
          );
          cancellationResponse = 'confirmed';
          await expectLater(
            tableAdapter.removeRejectedConsumption(pendingTable, requestId),
            throwsA(isA<StateError>()),
          );
          cancellationResponse = 'invalid';
          await expectLater(
            tableAdapter.removeRejectedConsumption(pendingTable, requestId),
            throwsA(isA<FormatException>()),
          );
          saved = await localDb.query('staff_table_service_consumptions');
          expect(saved.single['stock_rejected'], 1);
          cancellationResponse = 'cancelled';
          final confirmedTable = await tableAdapter.removeRejectedConsumption(
            pendingTable,
            requestId,
          );
          expect(confirmedTable['_has_pending_consumption'], isFalse);
          expect(tableAdapter.catalogMessage, isNull);
          expect(
            await localDb.query('staff_table_service_consumptions'),
            isEmpty,
          );
          final added = await tableAdapter.addConsumption(
            confirmedTable,
            tableAdapter.products.first,
          );
          expect(added['_has_pending_consumption'], isFalse);

          await localDb.delete('staff_table_service_consumptions');
          await localDb.delete('staff_table_service_drafts');
        });
        const draftId = '10000000-0000-4000-8000-000000000051';
        const remoteId = '10000000-0000-4000-8000-000000000052';
        const otherActor = '00000000-0000-4000-8000-000000000002';
        const rejectedId = '20000000-0000-4000-8000-000000000051';
        const remoteItemId = '20000000-0000-4000-8000-000000000052';
        activeServiceActor = otherActor;
        activeServiceOpenedAt = DateTime.now().toUtc().toIso8601String();
        serviceItems = [
          {
            'request_id': remoteItemId,
            'productId': 42,
            'productName': 'Consumo remoto',
            'price': 10.0,
            'quantity': 1.0,
            'recorded_at': activeServiceOpenedAt,
          },
        ];
        for (final visibleId in [remoteId, draftId]) {
          activeServiceId = visibleId;
          await tester.runAsync(() async {
            final db = await DatabaseHelper.instance.database;
            await db.insert('staff_table_service_drafts', {
              'service_id': draftId,
              'actor_id': actor,
              'billar_id': 'A',
              'table_id': 17,
              'table_type': 'Billar',
              'opened_at': activeServiceOpenedAt,
              'state': 'conflict',
            });
            await db.insert('staff_table_service_consumptions', {
              'request_id': rejectedId,
              'service_id': draftId,
              'actor_id': actor,
              'billar_id': 'A',
              'product_id': 43,
              'product_name': 'Consumo local',
              'quantity': 1,
              'price': 35,
              'recorded_at': activeServiceOpenedAt,
              'stock_rejected': 1,
            });
            final tables = await tableAdapter.load();
            expect(tables, hasLength(2));
            final remote = tables.singleWhere(
              (table) => table['service_actor_id'] == otherActor,
            );
            final local = tables.singleWhere(
              (table) => table['service_actor_id'] == actor,
            );
            expect(remote['service_id'], visibleId);
            expect(
              (remote['service_items'] as List).single['request_id'],
              remoteItemId,
            );
            expect(remote['_has_pending_consumption'], isNull);
            expect(remote['_pending_service_id'], isNull);
            expect(local['service_id'], draftId);
            expect(local['service_state'], 'conflict');
            expect(
              (local['service_items'] as List).single['request_id'],
              rejectedId,
            );
            expect(local['_has_pending_consumption'], isTrue);
            const checkout = PendingStaffTableCheckout(
              requestId: '30000000-0000-4000-8000-000000000051',
              serviceId: draftId,
              serviceActorId: actor,
              tableId: 17,
              payload: {},
              receipt: null,
              localSaleId: null,
            );
            expect(
              StaffTableAdminAdapter.checkoutMatchesTable(checkout, local),
              isTrue,
            );
            expect(
              StaffTableAdminAdapter.checkoutMatchesTable(checkout, remote),
              isFalse,
            );
            expect(
              StaffTableAdminAdapter.checkoutMatchesTable(checkout, {
                ...local,
                'id': 18,
              }),
              isFalse,
            );
            final before = cancellationRequests.length;
            await expectLater(
              tableAdapter.removeRejectedConsumption(remote, rejectedId),
              throwsA(isA<StateError>()),
            );
            await expectLater(
              tableAdapter.removeRejectedConsumption({
                ...local,
                '_pending_service_id': remoteId,
              }, rejectedId),
              throwsA(isA<StateError>()),
            );
            await expectLater(
              tableAdapter.addConsumption(remote, tableAdapter.products.first),
              throwsA(isA<StateError>()),
            );
            expect(cancellationRequests, hasLength(before));
            cancellationResponse = 'cancelled';
            final reviewed = await tableAdapter.removeRejectedConsumption(
              local,
              rejectedId,
            );
            expect(reviewed['service_items'], isEmpty);
            expect(cancellationRequests.last['requested_service_id'], draftId);
            expect(
              cancellationRequests.last['requested_request_id'],
              rejectedId,
            );
            final reloaded = await tableAdapter.load();
            expect(
              (reloaded.singleWhere(
                        (table) => table['service_actor_id'] == otherActor,
                      )['service_items']
                      as List)
                  .single['request_id'],
              remoteItemId,
            );
            await db.delete('staff_table_service_consumptions');
            await db.delete('staff_table_service_drafts');
          });
        }
        activeServiceActor = actor;
        activeServiceId = '';
        activeServiceOpenedAt = '';
        serviceItems = [];
        if (globalTableStock) {
          activeServiceId = '10000000-0000-4000-8000-000000000017';
          activeServiceOpenedAt = DateTime.now().toUtc().toIso8601String();
          serviceItems = [
            {
              'request_id': '20000000-0000-4000-8000-000000000017',
              'productId': 42,
              'productName': 'AGUA CATÁLOGO',
              'price': 10.0,
              'quantity': 1.0,
              'recorded_at': '2026-11-22T12:01:00.000Z',
            },
            {
              'request_id': '20000000-0000-4000-8000-000000000018',
              'productId': 42,
              'productName': 'AGUA CATÁLOGO',
              'price': 10.0,
              'quantity': 1.0,
              'recorded_at': '2026-11-22T12:01:00.000Z',
            },
          ];
          await waitFor(() {
            final refresh = find.ancestor(
              of: find.byIcon(Icons.refresh),
              matching: find.byType(IconButton),
            );
            return refresh.evaluate().length == 1 &&
                tester.widget<IconButton>(refresh).onPressed != null;
          });
          final callsBefore = catalogCalls;
          await tester.tap(find.byIcon(Icons.refresh));
          await waitFor(() => catalogCalls > callsBefore);
          await waitFor(() {
            final cards = find.byType(TableStatusCard);
            return cards.evaluate().isNotEmpty &&
                tester.widget<TableStatusCard>(cards).isOccupied &&
                tester.widget<TableStatusCard>(cards).consumption == 20;
          });
          await tester.tap(find.text('Mesa de personal'));
          await waitFor(() => find.text('AGUA CATÁLOGO').evaluate().isNotEmpty);
          expect(stockSnapshotContexts.last, 'table_service');
          final card = find.ancestor(
            of: find.text('AGUA CATÁLOGO'),
            matching: find.byType(ProductSaleCard),
          );
          expect(tester.widget<ProductSaleCard>(card).quantity, 2);
          expect(tester.widget<ProductSaleCard>(card).product.stock, 2);
          expect(find.text('2 DISP.'), findsOneWidget);
          stockReserved = 5;
          await tester.tap(find.byTooltip('Actualizar existencias'));
          await waitFor(
            () => tester.widget<ProductSaleCard>(card).product.stock == 1,
          );
          expect(find.text('1 DISP.'), findsOneWidget);
          stockReserved = 4;
          activeServiceId = '';
          activeServiceOpenedAt = '';
          serviceItems = [];
          navigator.currentState!.pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          await waitFor(() {
            final refresh = find.ancestor(
              of: find.byIcon(Icons.refresh),
              matching: find.byType(IconButton),
            );
            return refresh.evaluate().length == 1 &&
                tester.widget<IconButton>(refresh).onPressed != null;
          });
          await tester.runAsync(() async {
            final localDb = await DatabaseHelper.instance.database;
            await localDb.delete('staff_table_service_consumptions');
            await localDb.delete('staff_table_service_drafts');
          });
          await tester.tap(find.byIcon(Icons.refresh));
          await waitFor(() {
            final cards = find.byType(TableStatusCard);
            final refresh = find.ancestor(
              of: find.byIcon(Icons.refresh),
              matching: find.byType(IconButton),
            );
            return cards.evaluate().isNotEmpty &&
                !tester.widget<TableStatusCard>(cards).isOccupied &&
                refresh.evaluate().length == 1 &&
                tester.widget<IconButton>(refresh).onPressed != null;
          });
        }
        rejectTableConsumption = true;
        await waitFor(() {
          final refresh = find.ancestor(
            of: find.byIcon(Icons.refresh),
            matching: find.byType(IconButton),
          );
          return refresh.evaluate().length == 1 &&
              tester.widget<IconButton>(refresh).onPressed != null;
        });
        final refreshCount = catalogCalls;
        await tester.tap(find.byIcon(Icons.refresh));
        await waitFor(() => catalogCalls > refreshCount);
        await waitFor(() {
          final refresh = find.ancestor(
            of: find.byIcon(Icons.refresh),
            matching: find.byType(IconButton),
          );
          return find.text('Mesa de personal').evaluate().isNotEmpty &&
              refresh.evaluate().length == 1 &&
              tester.widget<IconButton>(refresh).onPressed != null;
        });
        await tester.tap(find.text('Mesa de personal'));
        await waitFor(() => find.text('INICIAR TIEMPO').evaluate().isNotEmpty);
        final opensBeforeTimer = serviceOpenCalls;
        await tester.tap(find.text('INICIAR TIEMPO'));
        await waitFor(() => find.text('INICIAR TIEMPO').evaluate().isEmpty);
        await waitFor(() => serviceOpenCalls > opensBeforeTimer);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump();
        await waitFor(() => find.text('AGUA CATÁLOGO').evaluate().isNotEmpty);
        final waterCard = find.ancestor(
          of: find.text('AGUA CATÁLOGO'),
          matching: find.byType(ProductSaleCard),
        );
        if (globalTableStock) holdTableConsumption = Completer<void>();
        final consumptionCallsBeforeTap = serviceConsumptionCalls;
        await tester.tap(
          find.descendant(
            of: waterCard,
            matching: find.byIcon(Icons.add_circle),
          ),
        );
        if (globalTableStock) {
          await waitFor(
            () => serviceConsumptionCalls > consumptionCallsBeforeTap,
          );
          final refresh = find.ancestor(
            of: find.byTooltip('Actualizar existencias'),
            matching: find.byType(IconButton),
          );
          expect(tester.widget<IconButton>(refresh).onPressed, isNull);
          holdTableConsumption!.complete();
          holdTableConsumption = null;
        }
        await waitFor(() => find.textContaining('PST04').evaluate().isNotEmpty);
        expect(tester.takeException(), isNull);
        cancellationResponse = 'cancelled';
        await tester.tap(
          find.descendant(
            of: waterCard,
            matching: find.byIcon(Icons.remove_circle),
          ),
        );
        await waitFor(
          () => find.text('VERIFICAR Y RETIRAR').evaluate().isNotEmpty,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('VERIFICAR Y RETIRAR'));
        await waitFor(
          () =>
              find
                  .textContaining('Consumo rechazado retirado')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.textContaining('PST04'), findsNothing);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final localDb = await DatabaseHelper.instance.database;
          expect(
            await localDb.query('staff_table_service_consumptions'),
            isEmpty,
          );
          await localDb.delete('staff_table_service_drafts');
        });
        activeServiceId = '';
        activeServiceOpenedAt = '';
        serviceItems = [];
        rejectTableConsumption = false;
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        modules = ['dine_in', 'dine_in_open', 'dine_in_consume'];
        catalogRejected = true;
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('COMANDAS').evaluate().isNotEmpty);
        await tester.tap(find.text('COMANDAS'));
        await waitFor(() => find.text('Comanda libre').evaluate().isNotEmpty);
        expect(
          find.textContaining('No se pudo cargar el catálogo'),
          findsOneWidget,
        );
        expect(find.textContaining('(código 42501)'), findsOneWidget);
        catalogRejected = false;
        final catalogCallsBeforeRetry = catalogCalls;
        await tester.tap(find.text('ACTUALIZAR').last);
        await waitFor(
          () =>
              find
                  .textContaining('No se pudo cargar el catálogo')
                  .evaluate()
                  .isEmpty,
        );
        expect(catalogCalls, catalogCallsBeforeRetry + 1);
        await tester.tap(find.text('Comanda libre'));
        await waitFor(() => find.text('AGUA CATÁLOGO').evaluate().isNotEmpty);
        expect(
          find.text(globalTableStock ? '4 DISP.' : '8 DISP.'),
          findsOneWidget,
        );
        expect(
          find.text(globalTableStock ? '1 DISP.' : '2 DISP.'),
          findsOneWidget,
        );
        expect(find.text('COBRAR'), findsNothing);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await waitFor(() => find.text('Comanda libre').evaluate().isNotEmpty);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        modules = [
          'quick_sale',
          'billiard_tables',
          'billiard_tables_charge',
          'billiard_tables_view_all',
          'dine_in',
          'dine_in_charge',
          'dine_in_view_all',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        for (final entry in [
          ('MESAS\nBILLAR', 'Mesa de personal'),
          ('COMANDAS', 'Comanda libre'),
        ]) {
          await tester.tap(find.text(entry.$1));
          await waitFor(() => find.text(entry.$2).evaluate().isNotEmpty);
          await tester.tap(find.text(entry.$2));
          await waitFor(() => find.text('AGUA CATÁLOGO').evaluate().isNotEmpty);
          expect(find.text('INICIAR TIEMPO'), findsNothing);
          final card = find.ancestor(
            of: find.text('AGUA CATÁLOGO'),
            matching: find.byType(ProductSaleCard),
          );
          expect(
            tester.widget<ProductSaleCard>(card).quantityControlsEnabled,
            isFalse,
          );
          for (final icon in [Icons.add_circle, Icons.remove_circle]) {
            final button = find.ancestor(
              of: find.descendant(of: card, matching: find.byIcon(icon)),
              matching: find.byType(IconButton),
            );
            expect(tester.widget<IconButton>(button).onPressed, isNull);
          }
          expect(
            find.text(globalTableStock ? '4 DISP.' : '8 DISP.'),
            findsOneWidget,
          );
          final beforeConsumption = serviceConsumptionCalls;
          await tester.tap(find.text('AGUA CATÁLOGO'));
          await tester.pump();
          expect(serviceConsumptionCalls, beforeConsumption);
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
          await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        }
        modules = [
          'quick_sale',
          'billiard_tables',
          'billiard_tables_view_all',
          'dine_in',
          'dine_in_view_all',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        for (final entry in [
          ('MESAS\nBILLAR', 'Mesa de personal'),
          ('COMANDAS', 'Comanda libre'),
        ]) {
          final catalogBefore = catalogCalls;
          await tester.tap(find.text(entry.$1));
          await waitFor(() => find.text(entry.$2).evaluate().isNotEmpty);
          expect(catalogCalls, greaterThan(catalogBefore));
          await tester.tap(find.text(entry.$2));
          await waitFor(() => find.text('AGUA CATÁLOGO').evaluate().isNotEmpty);
          final card = find.ancestor(
            of: find.text('AGUA CATÁLOGO'),
            matching: find.byType(ProductSaleCard),
          );
          expect(
            tester.widget<ProductSaleCard>(card).quantityControlsEnabled,
            isFalse,
          );
          expect(find.text('COBRAR'), findsNothing);
          expect(find.text('COBRAR / CERRAR COMANDA'), findsNothing);
          final beforeConsumption = serviceConsumptionCalls;
          await tester.tap(find.text('AGUA CATÁLOGO'));
          await tester.pump();
          expect(serviceConsumptionCalls, beforeConsumption);
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
          await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        }
        modules = [
          'quick_sale',
          'billiard_tables',
          'billiard_tables_charge',
          'billiard_tables_view_all',
          'dine_in',
          'dine_in_charge',
          'dine_in_view_all',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        if (const bool.fromEnvironment('STAFF_TABLE_RESERVED_CHECKOUT')) {
          activeServiceId = '10000000-0000-4000-8000-000000000098';
          activeServiceOpenedAt =
              DateTime.now()
                  .toUtc()
                  .subtract(const Duration(minutes: 5))
                  .toIso8601String();
          serviceItems = [];
          failCheckoutResponse = true;
          await tester.tap(find.text('MESAS\nBILLAR'));
          await waitFor(
            () => find.text('Mesa de personal').evaluate().isNotEmpty,
          );
          await tester.tap(find.text('Mesa de personal'));
          await waitFor(() {
            final button = find.ancestor(
              of: find.text('COBRAR'),
              matching: find.byType(ElevatedButton),
            );
            return button.evaluate().length == 1 &&
                tester.widget<ElevatedButton>(button).onPressed != null;
          });
          await tester.tap(find.text('COBRAR'));
          await waitFor(() => find.text('CONFIRMAR').evaluate().isNotEmpty);
          await tester.enterText(find.byType(TextField).last, '9');
          await tester.tap(find.text('CONFIRMAR'));
          await tester.pump();
          expect(find.text('El monto debe cubrir el total.'), findsOneWidget);
          expect(checkoutRequestIds, isEmpty);
          await tester.enterText(find.byType(TextField).last, '10');
          await tester.tap(find.text('CONFIRMAR'));
          await waitFor(
            () => find.text('RECUPERAR COBRO').evaluate().isNotEmpty,
          );
          expect(checkoutRequestIds, hasLength(1));
          navigator.currentState!.pop();
          await tester.pump(const Duration(milliseconds: 350));
          await waitFor(() {
            final button = find.ancestor(
              of: find.descendant(
                of: find.byType(MaterialBanner),
                matching: find.text('RECUPERAR COBRO'),
              ),
              matching: find.byType(TextButton),
            );
            return button.evaluate().length == 1 &&
                tester.widget<TextButton>(button).onPressed != null;
          });
          await tester.tap(
            find.descendant(
              of: find.byType(MaterialBanner),
              matching: find.text('RECUPERAR COBRO'),
            ),
          );
          await waitFor(
            () =>
                find.text('Cobro recuperado y aplicado.').evaluate().isNotEmpty,
          );
          expect(checkoutRequestIds, hasLength(2));
          expect(checkoutRequestIds[1], checkoutRequestIds[0]);
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
          await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        }
        modules = [
          'billiard_tables',
          'billiard_tables_open',
          'billiard_tables_consume',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        await tester.tap(find.text('MESAS\nBILLAR'));
        await waitFor(
          () => find.text('Mesa de personal').evaluate().isNotEmpty,
        );
        activeServiceId = '10000000-0000-4000-8000-000000000017';
        activeServiceOpenedAt = DateTime.now().toUtc().toIso8601String();
        serviceItems = [
          {
            'request_id': '20000000-0000-4000-8000-000000000017',
            'productId': 12,
            'productName': 'Agua',
            'price': 10.0,
            'quantity': 2.0,
            'recorded_at': '2026-11-22T12:01:00.000Z',
          },
        ];
        expect(find.byTooltip('Revisar conflictos'), findsNothing);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        catalogProducts = [];
        await tester.runAsync(
          () => database!.delete('products', where: 'id = ?', whereArgs: [12]),
        );
        modules = [
          'billiard_tables',
          'billiard_tables_open',
          'billiard_tables_consume',
          'billiard_tables_view_all',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await tester.pump(const Duration(milliseconds: 300));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        await tester.tap(find.text('MESAS\nBILLAR'));
        await waitFor(
          () => find.byType(BilliardTablesPage).evaluate().isNotEmpty,
        );
        await waitFor(
          () => find.text('Mesa de personal').evaluate().isNotEmpty,
        );
        expect(find.text('MESAS DE BILLAR'), findsOneWidget);
        expect(find.byType(GridView), findsOneWidget);
        expect(conflictListCalls, 0);
        expect(conflictConsumptionCalls, 0);
        expect(openingReviewCalls, 0);
        navigator.currentState!.pop();
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        modules = ['billiard_tables', 'billiard_tables_charge'];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('MESAS\nBILLAR').evaluate().isNotEmpty);
        await tester.tap(find.text('MESAS\nBILLAR'));
        await waitFor(
          () => find.byType(BilliardTablesPage).evaluate().isNotEmpty,
        );
        await waitFor(
          () => find.text('Mesa de personal').evaluate().isNotEmpty,
        );
        expect(find.byTooltip('Revisar conflictos'), findsNothing);
        expect(find.byType(TableStatusCard), findsOneWidget);
        navigator.currentState!.pop();
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        modules = [
          'personal_account',
          'personal_account_open',
          'personal_account_consume',
        ];
        personalAccounts = [
          {
            'client_key': 'client:00000000-0000-4000-8000-000000000033',
            'client_name': 'CLIENTE PRUEBA',
            'items': [
              {
                'product_id': 901,
                'product_cloud_id': '901',
                'product_name': 'PROMO PRUEBA',
                'price': 55,
                'quantity': 1,
              },
            ],
          },
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(
          () => find.text('CUENTA\nPERSONAL').evaluate().isNotEmpty,
        );
        await tester.tap(find.text('CUENTA\nPERSONAL'));
        await waitFor(
          () => find.byType(SpecialClientPage).evaluate().isNotEmpty,
        );
        await waitFor(() => personalAccountReads == 1);
        await waitFor(() => find.byType(OutlinedButton).evaluate().isNotEmpty);
        expect(find.text('COBRAR'), findsNothing);
        expect(
          find.textContaining('SELECCIONAR JUGADOR O CLIENTE'),
          findsOneWidget,
        );
        await tester.tap(find.text('SELECCIONAR JUGADOR O CLIENTE'));
        await tester.pumpAndSettle();
        expect(find.text('CLIENTE PRUEBA'), findsOneWidget);
        await tester.tap(find.text('CLIENTE PRUEBA'));
        await tester.pumpAndSettle();
        expect(find.text('PROMO PRUEBA'), findsOneWidget);
        expect(find.textContaining('\$55.00'), findsWidgets);
        await tester.tap(find.text('PROMO PRUEBA'));
        await waitFor(() => personalAccountSaves == 1);
        expect(
          (personalAccounts.single['items'] as List).single['quantity'],
          2,
        );
        expect(find.textContaining('No se pudo guardar'), findsNothing);
        await tester.tap(find.byTooltip('Actualizar'));
        await waitFor(() => personalAccountReads >= 2);
        expect(find.text('CLIENTE PRUEBA'), findsOneWidget);
        expect(find.textContaining('\$110.00'), findsWidgets);
        rejectPersonalAccountSave = true;
        await tester.tap(find.text('PROMO PRUEBA'));
        await waitFor(() => personalAccountSaves == 2);
        await waitFor(
          () =>
              find.textContaining('No se pudo confirmar').evaluate().isNotEmpty,
        );
        expect(find.textContaining('\$165.00'), findsWidgets);
        expect(
          find.textContaining('BORRADOR LOCAL SIN CONFIRMAR'),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Actualizar'));
        await waitFor(() => personalAccountReads >= 3);
        expect(find.textContaining('\$165.00'), findsWidgets);
        expect(
          (personalAccounts.single['items'] as List).single['quantity'],
          2,
        );
        rejectPersonalAccountSave = false;
        await tester.tap(find.byTooltip('Administrar clientes'));
        await waitFor(
          () => find.text('CLIENTES FRECUENTES').evaluate().isNotEmpty,
        );
        expect(find.text('CLIENTE PRUEBA'), findsWidgets);
        await tester.tap(find.text('AGREGAR'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Nombre *'),
          'CLIENTE NUEVO',
        );
        await tester.tap(find.text('GUARDAR'));
        await waitFor(() => personalClients.length == 2);
        await waitFor(() => find.text('CLIENTE NUEVO').evaluate().isNotEmpty);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('CERRAR'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('CLIENTE PRUEBA'));
        await tester.pumpAndSettle();
        expect(find.text('CLIENTE NUEVO'), findsOneWidget);
        await tester.tap(find.text('CLIENTE NUEVO'));
        await tester.pumpAndSettle();
        expect(find.text('PROMO PRUEBA'), findsOneWidget);
        await tester.tap(find.text('PRODUCTO PRUEBA'));
        await waitFor(() => personalAccountSaves == 3);
        expect(
          (personalAccounts.last['items'] as List).single['product_id'],
          902,
        );
        await waitFor(
          () => find.textContaining('\$35.00').evaluate().isNotEmpty,
        );
        await tester.tap(find.text('CONSUMO (1)'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.remove_circle_outline));
        await waitFor(() => personalAccountSaves == 4);
        expect(personalAccounts.length, 1);
        expect(personalAccounts.single['client_name'], 'CLIENTE PRUEBA');
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        navigator.currentState!.pop();
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        modules = ['quick_sale', 'reports'];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.byType(ModuleCard).evaluate().length == 1);

        navigator.currentState!.pushNamed(AppRoutes.inventory);
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar inventario.')
                  .evaluate()
                  .isNotEmpty,
        );
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        modules = [
          'quick_sale',
          'reports',
          'inventory',
          'inventory_adjust_stock',
        ];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('INVENTARIO').evaluate().isNotEmpty);
        await tester.tap(find.text('INVENTARIO'));
        await waitFor(() => find.text('AGUA').evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.byType(InventoryPage), findsOneWidget);
        expect(find.text('PAN'), findsOneWidget);
        expect(find.text('INVENTARIO'), findsWidgets);
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(find.byTooltip('Acciones de inventario'), findsNWidgets(2));
        await tester.tap(find.byTooltip('Acciones de inventario').first);
        await tester.pumpAndSettle();
        expect(find.text('Ajustar existencia'), findsOneWidget);
        expect(find.text('Modificar precio'), findsNothing);
        await tester.tap(find.text('Ajustar existencia'));
        await tester.pumpAndSettle();
        expect(find.text('Nueva existencia'), findsOneWidget);
        await tester.tap(find.text('CANCELAR'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'agua');
        await tester.pump();
        expect(find.text('AGUA'), findsOneWidget);
        expect(find.text('PAN'), findsNothing);
        await tester.enterText(find.byType(TextField), 'h2o-001');
        await tester.pump();
        expect(find.text('AGUA'), findsOneWidget);
        expect(find.text('PAN'), findsNothing);
        await tester.enterText(find.byType(TextField), '');
        await tester.tap(find.text('Comida'));
        await tester.pumpAndSettle();
        expect(find.text('AGUA'), findsNothing);
        expect(find.text('PAN'), findsOneWidget);
        denyInventory = true;
        await tester.tap(find.byTooltip('Actualizar inventario'));
        await waitFor(
          () =>
              find
                  .textContaining('Sin permiso de inventario')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.text('AGUA'), findsNothing);
        expect(find.text('PAN'), findsNothing);
        denyInventory = false;
        await tester.tap(find.text('REINTENTAR'));
        await waitFor(() => find.text('PAN').evaluate().isNotEmpty);
        invalidInventoryResponse = true;
        await tester.tap(find.byTooltip('Actualizar inventario'));
        await waitFor(() => find.text('REINTENTAR').evaluate().isNotEmpty);
        expect(find.text('PAN'), findsNothing);
        expect(find.text('Sin productos para esta consulta.'), findsNothing);
        invalidInventoryResponse = false;
        await tester.tap(find.text('REINTENTAR'));
        await waitFor(() => find.text('PAN').evaluate().isNotEmpty);
        modules = ['quick_sale', 'reports'];
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar inventario.')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.byType(InventoryPage), findsNothing);
        expect(find.text('PAN'), findsNothing);
        expect(
          await tester.runAsync(
            () => database!.rawQuery('select count(*) as total from products'),
          ),
          [
            {'total': 0},
          ],
        );
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        final beforePurchases = purchaseReads;
        navigator.currentState!.pushNamed(AppRoutes.purchases);
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar compras.')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.byType(PurchasesPage), findsNothing);
        expect(purchaseReads, beforePurchases);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        modules = ['quick_sale', 'reports', 'purchases'];
        missingPurchaseCost = true;
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('COMPRAS').evaluate().isNotEmpty);
        await tester.tap(find.text('COMPRAS'));
        await waitFor(() => find.text('NUEVA COMPRA').evaluate().isNotEmpty);
        expect(find.byType(PurchasesPage), findsOneWidget);
        expect(find.text('COMPRAS'), findsWidgets);
        expect(find.text('ANULAR'), findsNothing);
        expect(purchaseReads, greaterThan(beforePurchases));
        await tester.binding.setSurfaceSize(const Size(320, 640));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.binding.setSurfaceSize(null);
        await tester.pumpAndSettle();
        await tester.tap(find.text('AGREGAR PRODUCTO'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Agregar').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('REGISTRAR COMPRA'));
        await tester.pump();
        expect(
          find.text('Ingresa un costo válido para cada producto.'),
          findsOneWidget,
        );
        expect(find.text('CONFIRMAR Y REGISTRAR'), findsNothing);
        ScaffoldMessenger.of(
          tester.element(find.byType(PurchasesPage)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('purchase-cost-1')),
          '-1',
        );
        await tester.tap(find.text('REGISTRAR COMPRA'));
        await tester.pump();
        expect(
          find.text('Ingresa un costo válido para cada producto.'),
          findsOneWidget,
        );
        ScaffoldMessenger.of(
          tester.element(find.byType(PurchasesPage)),
        ).hideCurrentSnackBar();
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('purchase-cost-1')),
          '0',
        );
        await tester.pump();
        expect(find.text('\$0.00'), findsWidgets);
        await tester.enterText(
          find.byKey(const ValueKey('purchase-cost-1')),
          '7',
        );
        await tester.pump();
        await tester.tap(find.text('REGISTRAR COMPRA'));
        await waitFor(
          () => find.text('CONFIRMAR Y REGISTRAR').evaluate().isNotEmpty,
        );
        await tester.tap(find.text('CONFIRMAR Y REGISTRAR'));
        await waitFor(() => find.text('COMPRA').evaluate().isNotEmpty);
        expect(find.text('COMPRA'), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close).last);
        await waitFor(() => find.text('NUEVA COMPRA').evaluate().isNotEmpty);
        expect(
          await tester.runAsync(
            () => database!.rawQuery('select count(*) as total from providers'),
          ),
          [
            {'total': 0},
          ],
        );
        modules = ['quick_sale', 'reports', 'inventory'];
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar compras.')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.byType(PurchasesPage), findsNothing);
        expect(find.text('PROVEEDORES'), findsNothing);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        for (final route in ['/ruta_desconocida', AppRoutes.cashOperations]) {
          navigator.currentState!.pushNamed(route);
          await waitFor(
            () =>
                find
                    .text('Esta ruta aún no está habilitada para personal.')
                    .evaluate()
                    .isNotEmpty,
          );
          expect(find.text('CAJA Y TURNOS'), findsNothing);
          navigator.currentState!.pop();
          await tester.pumpAndSettle();
        }
        modules = ['reports_purchases'];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('INFORMES').evaluate().isNotEmpty);
        expect(find.byType(ModuleCard), findsOneWidget);
        expect(find.text('COMPRAS'), findsNothing);
        expect(find.text('VENTA\nRÁPIDA'), findsNothing);
        final beforeReportPurchases = purchaseReads;
        navigator.currentState!.pushNamed(AppRoutes.purchases);
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar compras.')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.byType(PurchasesPage), findsNothing);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await tester.tap(find.text('INFORMES'));
        await waitFor(
          () => find.text('Sin compras registradas').evaluate().isNotEmpty,
        );
        expect(find.byType(ReportsPage), findsOneWidget);
        expect(find.text('INFORMES'), findsWidgets);
        expect(find.text('ANULAR'), findsNothing);
        expect(find.text('CAJA Y TURNOS'), findsNothing);
        expect(reportCalls, greaterThan(0));
        expect(purchaseReads, beforeReportPurchases);
        modules = ['quick_sale'];
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar informes.')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.byType(ReportsPage), findsNothing);
        expect(find.text('Sin compras registradas'), findsNothing);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        modules = ['reports_kardex'];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('INFORMES').evaluate().isNotEmpty);
        await tester.tap(find.text('INFORMES'));
        await waitFor(
          () => find.text('AJUSTE DE INVENTARIO').evaluate().isNotEmpty,
        );
        expect(find.text('ENTRADA POR COMPRA'), findsOneWidget);
        expect(find.textContaining('Coca'), findsOneWidget);
        expect(find.textContaining('Adobadas'), findsOneWidget);
        expect(find.text('-2.00'), findsOneWidget);
        expect(find.text('+5.00'), findsOneWidget);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        modules = ['quick_sale'];
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.text('VENTA\nRÁPIDA').evaluate().isNotEmpty);
        final beforeQuickSaleCatalog = catalogCalls;
        await tester.tap(find.text('VENTA\nRÁPIDA'));
        await waitFor(
          () => find.text('No hay productos').evaluate().isNotEmpty,
        );
        expect(
          tester
              .widget<QuickSalePage>(find.byType(QuickSalePage))
              .staffIntegration,
          isTrue,
        );
        expect(catalogCalls, beforeQuickSaleCatalog + 1);

        modules = ['reports'];
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await waitFor(
          () =>
              find
                  .textContaining('No tienes permiso para usar venta rápida')
                  .evaluate()
                  .isNotEmpty,
        );
        expect(find.byType(QuickSalePage), findsNothing);
        expect(catalogCalls, beforeQuickSaleCatalog + 1);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Actualizar permisos'));
        await waitFor(() => find.byType(StaffHomePage).evaluate().isNotEmpty);
        expect(find.byType(ModuleCard), findsNothing);

        enableIntegration = false;
        final checked = membershipCalls;
        navigator.currentState!.pushNamed(AppRoutes.home);
        await tester.pumpAndSettle();
        expect(
          find.text('El acceso de personal aún no está habilitado.'),
          findsOneWidget,
        );
        expect(membershipCalls, checked);
        navigator.currentState!.pop();
        await tester.pumpAndSettle();
        navigator.currentState!.pushNamed(AppRoutes.purchases);
        await tester.pumpAndSettle();
        expect(
          find.text('El acceso de personal aún no está habilitado.'),
          findsOneWidget,
        );
        expect(find.byType(PurchasesPage), findsNothing);
        expect(membershipCalls, checked);
        await tester.tap(find.text('CERRAR SESIÓN'));
        await waitFor(() => find.text('INICIAR SESIÓN').evaluate().isNotEmpty);
        expect(Supabase.instance.client.auth.currentUser, isNull);
        expect(AccountStorage.instance.requiresRestart, isTrue);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(() async {
          final opened =
              database ??
              (AccountStorage.instance.isActive
                  ? await DatabaseHelper.instance.database
                  : null);
          await opened?.close();
        });
        await tester.runAsync(AccountStorage.instance.dispose);
        await tester.runAsync(Supabase.instance.dispose);
        transport.close();
        messenger.setMockMethodCallHandler(pathChannel, null);
        messenger.setMockMethodCallHandler(printingChannel, null);
        await tester.runAsync(() => directory.delete(recursive: true));
      }
    },
  );
}
