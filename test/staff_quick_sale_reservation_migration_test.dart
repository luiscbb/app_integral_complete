import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('upgrading version 65 preserves the existing staff cart', () async {
    final directory = await Directory.systemTemp.createTemp(
      'staff_reservation_',
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    final file = path.join(
      directory.path,
      'BaumarSolutions',
      'database',
      'integral_pos_v1.db',
    );
    await Directory(path.dirname(file)).create(recursive: true);
    ffi.sqfliteFfiInit();
    final oldDatabase = await ffi.databaseFactoryFfi.openDatabase(
      file,
      options: ffi.OpenDatabaseOptions(
        version: 65,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE staff_sale_cart (
              id INTEGER PRIMARY KEY,
              actor_id TEXT NOT NULL,
              billar_id TEXT NOT NULL,
              product_id INTEGER NOT NULL,
              quantity INTEGER NOT NULL
            )
          ''');
          await db.insert('staff_sale_cart', {
            'id': 1,
            'actor_id': 'actor',
            'billar_id': 'billar',
            'product_id': 7,
            'quantity': 2,
          });
        },
      ),
    );
    await oldDatabase.close();
    final db = await DatabaseHelper.instance.database;
    try {
      expect(await db.getVersion(), 70);
      expect((await db.query('staff_sale_cart')).single['quantity'], 2);
      expect(await db.query('staff_quick_sale_reservation_identity'), isEmpty);
    } finally {
      await db.close();
      messenger.setMockMethodCallHandler(channel, null);
      await directory.delete(recursive: true);
    }
  });
}
