// What backup needs from the device it runs on. A browser has no
// gallery and no local database, so it gets the stub.
export 'backup_platform_stub.dart'
    if (dart.library.io) 'backup_platform_io.dart';
