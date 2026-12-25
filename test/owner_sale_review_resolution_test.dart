import 'dart:convert';

import 'package:app_integral_complete/core/services/owner_transaction_outbox.dart';
import 'package:app_integral_complete/core/services/sync_session.dart';
import 'package:app_integral_complete/features/sales/presentation/pages/owner_sale_reviews_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  final auth =
      Session.fromJson({
        'access_token': 'token',
        'token_type': 'bearer',
        'user': {
          'id': 'actor',
          'aud': 'authenticated',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2025-01-01T00:00:00Z',
        },
      })!;
  final SyncSession session = (
    actorId: 'actor',
    billarId: 'A',
    token: 'token',
    authSession: auth,
    scopeGeneration: 1,
  );
  late Database db;
  late OwnerTransactionOutbox outbox;
  late OwnerTransactionRequest request;
  var active = true;

  setUp(() async {
    active = true;
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('''
      CREATE TABLE sales_history (
        id INTEGER PRIMARY KEY, billar_id TEXT, cloud_id TEXT, synced INTEGER,
        total REAL, paid REAL, date TEXT, type TEXT, source_module TEXT,
        payment_method TEXT, cancelled INTEGER, customer_key TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE sale_details (
        id INTEGER PRIMARY KEY, sale_id INTEGER, product_id INTEGER,
        product_name TEXT, quantity REAL, price_at_sale REAL, cost_at_sale REAL
      )
    ''');
    await db.execute('''
      CREATE TABLE pending_owner_transactions (
        kind TEXT, local_id INTEGER, actor_id TEXT, billar_id TEXT,
        request_id TEXT UNIQUE, payload TEXT, manual_review INTEGER DEFAULT 0,
        review_code TEXT, review_message TEXT, PRIMARY KEY (kind, local_id)
      )
    ''');
    await db.insert('sales_history', {
      'id': 1,
      'billar_id': 'A',
      'synced': 0,
      'total': 12.0,
      'paid': 12.0,
      'date': '2026-01-01',
      'type': 'Venta Rápida',
      'source_module': 'quick_sale',
      'payment_method': 'Efectivo',
      'cancelled': 0,
    });
    await db.insert('sale_details', {
      'sale_id': 1,
      'product_id': 7,
      'product_name': 'Agua',
      'quantity': 2.0,
      'price_at_sale': 6.0,
      'cost_at_sale': 2.0,
    });
    outbox = OwnerTransactionOutbox(db, (expected) {
      if (!active || expected != session) throw StateError('Sesión cambiada');
    });
    request = await outbox.prepare(session: session, kind: 'sale', localId: 1);
    await outbox.markManualReview(
      session: session,
      kind: 'sale',
      localId: 1,
      request: request,
      code: 'PST04',
      message: 'Existencias insuficientes',
    );
  });

  tearDown(() async => db.close());

  test(
    'review requeues unchanged original payload with a new request ID',
    () async {
      final reviews = await outbox.saleReviews(session);
      expect(reviews, hasLength(1));
      expect(reviews.single.message, 'Existencias insuficientes');
      await outbox.requeueReviewedSale(
        session: session,
        localId: 1,
        requestId: request.requestId,
      );
      expect(await outbox.saleReviews(session), isEmpty);
      final next = await outbox.prepare(
        session: session,
        kind: 'sale',
        localId: 1,
      );
      expect(next.requestId, isNot(request.requestId));
      expect(jsonEncode(next.payload), jsonEncode(request.payload));
      final sale = (await db.query('sales_history')).single;
      expect(sale['synced'], 0);
      expect(sale['cloud_id'], isNull);
      expect(await db.query('sale_details'), hasLength(1));
      await expectLater(
        outbox.requeueReviewedSale(
          session: session,
          localId: 1,
          requestId: request.requestId,
        ),
        throwsStateError,
      );
    },
  );

  test('modified sale or stale session cannot be requeued', () async {
    await db.update('sales_history', {'total': 20.0}, where: 'id = 1');
    await expectLater(
      outbox.requeueReviewedSale(
        session: session,
        localId: 1,
        requestId: request.requestId,
      ),
      throwsStateError,
    );
    expect(
      (await outbox.saleReviews(session)).single.requestId,
      request.requestId,
    );
    active = false;
    await expectLater(outbox.saleReviews(session), throwsStateError);
    await expectLater(
      outbox.requeueReviewedSale(
        session: session,
        localId: 1,
        requestId: request.requestId,
      ),
      throwsStateError,
    );
    expect(
      (await db.query('pending_owner_transactions')).single['manual_review'],
      1,
    );
  });

  test(
    'review is actor and business scoped and rolls back on session change',
    () async {
      final otherSession = (
        actorId: 'other',
        billarId: 'B',
        token: 'token',
        authSession: auth,
        scopeGeneration: 1,
      );
      final permissive = OwnerTransactionOutbox(db, (_) {});
      expect(await permissive.saleReviews(otherSession), isEmpty);
      await expectLater(
        permissive.requeueReviewedSale(
          session: otherSession,
          localId: 1,
          requestId: request.requestId,
        ),
        throwsStateError,
      );
      var checks = 0;
      final changingSession = OwnerTransactionOutbox(db, (_) {
        if (++checks > 1) throw StateError('Sesión cambiada');
      });
      await expectLater(
        changingSession.requeueReviewedSale(
          session: session,
          localId: 1,
          requestId: request.requestId,
        ),
        throwsStateError,
      );
      final stored = (await db.query('pending_owner_transactions')).single;
      expect(stored['request_id'], request.requestId);
      expect(stored['manual_review'], 1);
      expect(stored['review_code'], 'PST04');
    },
  );

  testWidgets('review displays details and requires explicit confirmation', (
    tester,
  ) async {
    final OwnerSaleReview review = (
      localId: 1,
      requestId: request.requestId,
      code: 'PST04',
      message: 'Existencias insuficientes',
      payload: request.payload,
    );
    var requeued = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              OwnerSaleReviewTile(
                review: review,
                busy: false,
                onRequeue: () async {
                  requeued++;
                },
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.textContaining('Venta local #1'));
    await tester.pumpAndSettle();
    expect(find.text('Agua'), findsOneWidget);
    expect(find.textContaining('Existencias insuficientes'), findsOneWidget);
    await tester.tap(find.text('Revisé el inventario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(requeued, 0);
    await tester.tap(find.text('Revisé el inventario'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reencolar').last);
    await tester.pumpAndSettle();
    expect(requeued, 1);
  });
}
