import 'dart:convert';

import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:app_integral_complete/features/quick_sale/data/staff_quick_sale_stock_reservation.dart';
import 'package:app_integral_complete/features/sales/data/repositories/staff_table_stock_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('stock snapshot is cached per actor and service context', () async {
    ffi.sqfliteFfiInit();
    final database = await ffi.databaseFactoryFfi.openDatabase(
      ffi.inMemoryDatabasePath,
    );
    await database.execute('''
      CREATE TABLE staff_table_stock_cache (
        actor_id TEXT NOT NULL, billar_id TEXT NOT NULL,
        context TEXT NOT NULL, context_id TEXT NOT NULL,
        payload TEXT NOT NULL, fetched_at TEXT NOT NULL,
        PRIMARY KEY (actor_id, billar_id, context, context_id)
      )
    ''');
    final auth =
        Session.fromJson({
          'access_token': 'token',
          'token_type': 'bearer',
          'user': {
            'id': '00000000-0000-4000-8000-000000000001',
            'aud': 'authenticated',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
            'created_at': '2025-01-01T00:00:00Z',
          },
        })!;
    final SyncSession session = (
      actorId: auth.user.id,
      billarId: 'A',
      token: 'token',
      authSession: auth,
      scopeGeneration: 1,
    );
    const serviceId = '10000000-0000-4000-8000-000000000001';
    var invalid = false;
    final client = SupabaseClient(
      'https://example.supabase.co',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        expect(request.url.path, '/rest/v1/rpc/staff_stock_context_snapshot');
        expect(request.headers['authorization'], 'Bearer token');
        expect(jsonDecode(request.body), {
          'requested_billar_id': 'A',
          'requested_context': 'table_service',
          'requested_context_id': serviceId,
        });
        return http.Response(
          jsonEncode([
            {
              'product_id': 1,
              'physical_stock': 20,
              'reserved_quantity': invalid ? -1 : 4,
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }),
    );
    final repository = StaffTableStockRepository(
      database,
      StaffQuickSaleStockReservation(client, (_) {}),
      (_) {},
    );
    try {
      expect(
        await repository.readCached(
          session: session,
          context: 'table_service',
          contextId: serviceId,
        ),
        isNull,
      );
      final snapshot = await repository.read(
        session: session,
        context: 'table_service',
        contextId: serviceId,
      );
      expect(snapshot.resources[1]!.availableQuantity, 16);
      final cached = await repository.readCached(
        session: session,
        context: 'table_service',
        contextId: serviceId,
      );
      expect(cached!.resources[1]!.availableQuantity, 16);
      expect(cached.fetchedAt, snapshot.fetchedAt);
      expect(
        await repository.readCached(
          session: session,
          context: 'all',
          contextId: null,
        ),
        isNull,
      );
      final otherActor = (
        actorId: '00000000-0000-4000-8000-000000000002',
        billarId: session.billarId,
        token: session.token,
        authSession: session.authSession,
        scopeGeneration: session.scopeGeneration,
      );
      expect(
        await repository.readCached(
          session: otherActor,
          context: 'table_service',
          contextId: serviceId,
        ),
        isNull,
      );
      invalid = true;
      await expectLater(
        repository.read(
          session: session,
          context: 'table_service',
          contextId: serviceId,
        ),
        throwsFormatException,
      );
      expect(
        (await repository.readCached(
          session: session,
          context: 'table_service',
          contextId: serviceId,
        ))!.resources[1]!.availableQuantity,
        16,
      );
    } finally {
      await client.dispose();
      await database.close();
    }
  });
}
