import 'package:app_integral_complete/core/database/database_helper.dart';
import 'package:app_integral_complete/core/database/scoped_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

class _FailingCloseDatabase extends Fake implements Database {
  bool open = true;
  bool failClose = true;

  @override
  bool get isOpen => open;

  @override
  Future<void> close() async {
    if (failClose) throw StateError('Fallo simulado de cierre');
    open = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a failed close blocks another database until a successful retry',
    () async {
      final helper = DatabaseHelper.instance;
      helper.requireAccountScope();
      var active = true;
      final raw = _FailingCloseDatabase();
      final first = ScopedDatabase(database: raw, isCurrentScope: () => active);
      helper.activateAccountDatabase(first);
      active = false;

      await expectLater(helper.deactivateAccountDatabase(), throwsStateError);
      await expectLater(helper.database, throwsStateError);
      var replacementActive = true;
      final replacement = ScopedDatabase(
        database: _FailingCloseDatabase()..failClose = false,
        isCurrentScope: () => replacementActive,
      );
      expect(
        () => helper.activateAccountDatabase(replacement),
        throwsStateError,
      );

      raw.failClose = false;
      await helper.deactivateAccountDatabase();
      helper.activateAccountDatabase(replacement);
      expect(await helper.database, same(replacement));
      replacementActive = false;
      await helper.deactivateAccountDatabase();
    },
  );
}
