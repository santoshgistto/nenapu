// A browser has no photo gallery, so it gets the stub, and the gallery
// plugin stays out of the web build.
export 'gallery_platform_stub.dart'
    if (dart.library.io) 'gallery_platform_io.dart';
