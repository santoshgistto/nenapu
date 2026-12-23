// What indexing needs from the device it runs on. A browser runs no
// models, so it gets the stub.
export 'index_platform_stub.dart' if (dart.library.io) 'index_platform_io.dart';
