import 'dart:convert';
import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/services/sync_service.dart';
import 'package:app_integral_complete/core/storage/preferences_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PST04 keeps owner sale and suppresses automatic retry', () async {
    final directory = await Directory.systemTemp.createTemp(
      'owner_sale_stock_rejection_',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    const connectivityChannel = MethodChannel(
      'dev.fluttercommunity.plus/connectivity',
    );
    const connectivityEvents = MethodChannel(
      'dev.fluttercommunity.plus/connectivity_status',
    );
    messenger.setMockMethodCallHandler(
      pathChannel,
      (_) async => directory.path,
    );
    messenger.setMockMethodCallHandler(
      connectivityChannel,
      (_) async => ['wifi'],
    );
    messenger.setMockMethodCallHandler(connectivityEvents, (_) async => null);
    SharedPreferences.setMockInitialValues({'billar_id': 'A'});
    await PreferencesService().init();

    var rpcAttempts = 0;
    const userId = '00000000-0000-0000-0000-000000000001';
    final expiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    final client = MockClient((request) async {
      if (request.url.path == '/auth/v1/token') {
        final payload = base64Url
            .encode(utf8.encode(jsonEncode({'sub': userId, 'exp': expiresAt})))
            .replaceAll('=', '');
        return http.Response(
          jsonEncode({
            'access_token': 'eyJhbGciOiJub25lIn0.$payload.signature',
            'token_type': 'bearer',
            'expires_in': 3600,
            'refresh_token': 'refresh-$userId',
            'user': {
              'id': userId,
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
      if (request.url.path == '/rest/v1/rpc/sync_owner_sale' &&
          request.method == 'POST') {
        rpcAttempts++;
        return http.Response(
          jsonEncode({
            'code': 'PST04',
            'message': 'Existencia insuficiente para la operación.',
          }),
          400,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      throw StateError('Unexpected request: ${request.method} ${request.url}');
    });

    Database? db;
    try {
      await Supabase.initialize(
        url: 'http://localhost:54321',
        publishableKey: 'test-key',
        httpClient: client,
        authOptions: const FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
        ),
      );
      await Supabase.instance.client.auth.signInWithPassword(
        email: 'owner@example.com',
        password: 'test',
      );
      db = await DatabaseHelper.instance.database;
      final localSaleId = await db.insert('sales_history', {
        'billar_id': 'A',
        'total': 12.0,
        'paid': 12.0,
        'date': '2026-01-05',
        'type': 'Venta Rápida',
        'payment_method': 'Efectivo',
        'synced': 0,
      });
      await db.insert('sale_details', {
        'sale_id': localSaleId,
        'product_name': 'Producto',
        'quantity': 1,
        'price_at_sale': 12,
      });

      final token = Supabase.instance.client.auth.currentSession!.accessToken;
      expect(
        await SyncService().pushSaleToCloud(
          localSaleId: localSaleId,
          billarId: 'A',
          accessToken: token,
        ),
        isNull,
      );
      final sale =
          (await db.query(
            'sales_history',
            where: 'id = ?',
            whereArgs: [localSaleId],
          )).single;
      expect(sale['synced'], 0);
      expect(sale['cloud_id'], isNull);
      final review =
          (await db.query(
            'pending_owner_transactions',
            where: 'kind = ? AND local_id = ?',
            whereArgs: ['sale', localSaleId],
          )).single;
      expect(review['manual_review'], 1);
      expect(review['review_code'], 'PST04');
      expect(review['review_message'], contains('Existencia insuficiente'));

      expect(
        await SyncService().pushSaleToCloud(
          localSaleId: localSaleId,
          billarId: 'A',
          accessToken: token,
        ),
        isNull,
      );
      expect(rpcAttempts, 1);
    } finally {
      SyncService().dispose();
      await Supabase.instance.dispose();
      await db?.close();
      client.close();
      messenger.setMockMethodCallHandler(pathChannel, null);
      messenger.setMockMethodCallHandler(connectivityChannel, null);
      messenger.setMockMethodCallHandler(connectivityEvents, null);
      await directory.delete(recursive: true);
    }
  });
}
