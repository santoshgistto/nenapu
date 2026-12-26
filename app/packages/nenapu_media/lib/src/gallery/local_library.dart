import 'dart:io';
import 'dart:typed_data';

import '../asset_kind.dart';
import 'taken.dart';

/// What the phone lets the app see of its photo gallery.
enum LocalPermission {
  /// Everything.
  granted,

  /// Only the photos the user picked (iOS "Selected Photos").
  limited,

  /// Nothing.
  denied,
}

/// A photo or video in the phone's gallery.
class LocalItem {
  const LocalItem({
    required this.localId,
    required this.kind,
    required this.takenAt,
    required this.width,
    required this.height,
    required this.duration,
    required this.lat,
    required this.lon,
    required this.modifiedAt,
    this.takenFrom,
    this.addedAt,
  });

  final String localId;
  final AssetKind kind;
  final DateTime? takenAt;

  /// Where [takenAt] comes from. Only [LocalLibrary.item] finds out; null
  /// when that is not known.
  final TakenFrom? takenFrom;

  /// When it reached the phone. Only for items without a date of their
  /// own, whose date this was taken for at first.
  final DateTime? addedAt;
  final int width;
  final int height;

  /// Zero for photos.
  final Duration duration;

  /// 0, 0 when the item has no location.
  final double lat;
  final double lon;

  final DateTime modifiedAt;
}

/// The original file could not be read, for example because it lives
/// in iCloud and could not be downloaded.
class OriginalUnavailable implements Exception {
  const OriginalUnavailable(this.reason);

  /// Written for the user.
  final String reason;

  @override
  String toString() => 'OriginalUnavailable: $reason';
}

/// A photo could not be added to the phone's gallery.
class GallerySaveFailed implements Exception {
  const GallerySaveFailed();

  @override
  String toString() => 'GallerySaveFailed';
}

/// The phone's photo gallery, as far as Nenapu needs it.
abstract class LocalLibrary {
  /// Asks the phone for access if it has not been decided yet, and
  /// reports what the app may see.
  Future<LocalPermission> permission();

  /// Reports what the app may see without ever asking. For background
  /// work, which must not put a prompt on the screen.
  Future<LocalPermission> currentPermission();

  /// Whether the phone lets the app see where photos were taken. While it
  /// does not, it blanks the place in every file it hands out. Null when
  /// that cannot be found out.
  Future<bool?> locationAllowed();

  /// Asks for it, and reports the same.
  Future<bool?> askForLocation();

  /// Opens the phone's settings page for this app, where photo access
  /// can be changed.
  Future<void> openSettings();

  /// Every item, or only those changed after [modifiedAfter].
  Stream<LocalItem> items({DateTime? modifiedAfter});

  /// One item, or null if it is no longer on the phone.
  Future<LocalItem?> item(String localId);

  /// A small JPEG of the whole picture for the search index, at most
  /// [longEdge] on its longer side. Null when the item cannot be read:
  /// deleted, access withdrawn, or kept only in iCloud while offline.
  Future<Uint8List?> rendition(String localId, {int longEdge = 448});

  /// The file exactly as the camera wrote it, or with the place blanked:
  /// see [locationAllowed]. Hand it to [release] when done with it.
  ///
  /// Throws [OriginalUnavailable] if it cannot be read.
  Future<File> original(String localId);

  /// Whether an item is known to have left the phone. False when that
  /// cannot be found out, or the user chose which photos the app may see.
  Future<bool> isGone(String localId);

  /// Deletes a file from [original] when it is only a copy made for the
  /// app. The photo itself is never touched.
  Future<void> release(File original);

  /// Deletes all such copies that were left behind.
  Future<void> releaseAll();

  /// A JPEG preview of the item.
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  });

  /// Adds a photo to the gallery, dated [takenAt], and returns its id.
  /// Nothing that is already there is changed.
  ///
  /// Throws [GallerySaveFailed] if the phone does not take it.
  Future<String> savePhoto(
    Uint8List jpeg, {
    required String filename,
    DateTime? takenAt,
  });
}
