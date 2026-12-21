import 'dart:io';

import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SQLite 61 upgrades the personal account checkout outbox with snapshots',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'staff_checkout_migration_',
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      final dbPath = path.join(
        directory.path,
        'BaumarSolutions',
        'database',
        'integral_pos_v1.db',
      );
      await Directory(path.dirname(dbPath)).create(recursive: true);
      ffi.sqfliteFfiInit();
      final version61 = await ffi.databaseFactoryFfi.openDatabase(
        dbPath,
        options: ffi.OpenDatabaseOptions(
          version: 61,
          onCreate: (db, _) async {
            await db.execute('CREATE TABLE preserved (value TEXT NOT NULL)');
            await db.insert('preserved', {'value': 'kept'});
          },
        ),
      );
      await version61.close();

      final database = await DatabaseHelper.instance.database;
      try {
        expect(
          (await database.rawQuery(
            'PRAGMA user_version',
          )).single['user_version'],
          68,
        );
        expect((await database.query('preserved')).single['value'], 'kept');
        final columns = await database.rawQuery(
          'PRAGMA table_info(staff_personal_account_checkout_outbox)',
        );
        expect(
          columns.map((column) => column['name']),
          containsAll([
            'actor_id',
            'billar_id',
            'request_id',
            'client_key',
            'payload',
            'remote_sale_id',
            'account_snapshot_json',
            'account_updated_at',
          ]),
        );
      } finally {
        await database.close();
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      }
    },
  );
}
