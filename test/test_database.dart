import 'package:dalana_app/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

var _ffiInitialized = false;

Future<void> initTestDatabase() async {
  if (!_ffiInitialized) {
    sqfliteFfiInit();
    _ffiInitialized = true;
  }

  await DatabaseService.instance.resetForTesting();
  await DatabaseService.instance.init(
    factory: databaseFactoryFfi,
    path: inMemoryDatabasePath,
  );
}
