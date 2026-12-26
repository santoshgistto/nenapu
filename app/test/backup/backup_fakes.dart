import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:nenapu/src/backup/background_scheduler.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu_media/nenapu_media.dart';

class FakeLibrary implements LocalLibrary {
  LocalPermission access = LocalPermission.granted;
  final entries = <String, LocalItem>{};
  int settingsOpened = 0;
  int permissionRequests = 0;

  void add(String id, {AssetKind kind = AssetKind.photo}) {
    entries[id] = LocalItem(
      localId: id,
      kind: kind,
      takenAt: DateTime.utc(2026, 12, 20, 10),
      width: 4000,
      height: 3000,
      duration: Duration.zero,
      lat: 0,
      lon: 0,
      modifiedAt: DateTime.utc(2026, 12, 20, 10),
    );
  }

  /// Files handed back.
  final released = <String>[];

  /// Whether the phone shows places, and what somebody says when asked.
  bool? location = true;
  bool allowsLocation = true;
  int locationRequests = 0;

  /// How long the answer takes; none when Android does not ask any more.
  Duration thinksFor = Duration.zero;

  @override
  Future<bool?> locationAllowed() async => location;

  @override
  Future<bool?> askForLocation() async {
    locationRequests++;
    await Future<void>.delayed(thinksFor);
    return location = allowsLocation;
  }

  @override
  bool isWhole(File original) => location ?? false;

  @override
  Future<void> release(File original) async => released.add(original.path);

  int copiesCleared = 0;

  @override
  Future<void> releaseAll() async => copiesCleared++;

  @override
  Future<LocalPermission> permission() async {
    permissionRequests++;
    return access;
  }

  @override
  Future<LocalPermission> currentPermission() async => access;

  @override
  Future<void> openSettings() async => settingsOpened++;

  /// When set, [rendition] returns null for every item.
  bool unreadable = false;

  /// Local ids whose rendition was asked for, in order.
  final renditionCalls = <String>[];

  @override
  Future<Uint8List?> rendition(String localId, {int longEdge = 448}) async {
    renditionCalls.add(localId);
    if (unreadable || !entries.containsKey(localId)) return null;
    return Uint8List.fromList(utf8.encode('local:$localId'));
  }

  @override
  Stream<LocalItem> items({DateTime? modifiedAfter}) =>
      Stream.fromIterable(entries.values.toList());

  @override
  Future<LocalItem?> item(String localId) async => entries[localId];

  /// Photos added with [savePhoto], by their new id.
  final saved = <String, Uint8List>{};

  /// When set, [savePhoto] fails.
  bool refusesPhotos = false;

  @override
  Future<String> savePhoto(
    Uint8List jpeg, {
    required String filename,
    DateTime? takenAt,
  }) async {
    if (refusesPhotos) throw const GallerySaveFailed();
    final id = 'saved-${saved.length + 1}';
    saved[id] = jpeg;
    add(id);
    return id;
  }

  @override
  Future<File> original(String localId) async {
    final photo = saved[localId];
    if (photo != null) {
      final dir = await Directory.systemTemp.createTemp('nenapu-fake');
      return File('${dir.path}/$localId.jpg')..writeAsBytesSync(photo);
    }
    if (!entries.containsKey(localId)) {
      throw const OriginalUnavailable('Not on this phone.');
    }
    final file = File('${Directory.systemTemp.path}/nenapu-fake-$localId');
    if (!file.existsSync()) file.writeAsStringSync('bytes of $localId');
    return file;
  }

  @override
  Future<List<int>> preview(
    String localId, {
    int longEdge = 1440,
    int quality = 80,
  }) async => const [1, 2, 3];
}

class FakeUploader implements Uploader {
  final uploaded = <String>[];
  final rejected = <String, String>{};

  /// Every job received, and the bytes of its original at that moment.
  final jobs = <UploadJob>[];
  final originals = <List<int>>[];

  /// When set, decides how each upload ends.
  UploadResult Function(UploadJob job)? answer;

  @override
  Future<UploadResult> upload(UploadJob job) async {
    jobs.add(job);
    originals.add(await job.original.readAsBytes());
    final custom = answer;
    if (custom != null) return custom(job);
    final reason = rejected[job.localId];
    if (reason != null) return UploadRejected(reason);
    uploaded.add(job.localId);
    return UploadCreated('remote-${job.localId}');
  }
}

class FakeScheduler implements BackgroundScheduler {
  /// Every call, as "schedule(unmetered)" / "schedule(any)" / "cancel".
  final calls = <String>[];

  @override
  Future<void> schedule({required bool unmeteredOnly}) async =>
      calls.add(unmeteredOnly ? 'schedule(unmetered)' : 'schedule(any)');

  @override
  Future<void> cancel() async => calls.add('cancel');
}

class FakeNetwork extends NetworkController {
  FakeNetwork(this.initial);

  final bool initial;

  @override
  bool build() => initial;

  void set(bool onWifi) => state = onWifi;
}

/// Overrides that replace everything backup needs from the phone.
List<Override> backupOverrides({
  required FakeLibrary library,
  required FakeUploader uploader,
  required BackupStore store,
  bool onWifi = true,
  bool supported = true,
  FakeScheduler? scheduler,
}) => [
  backgroundSchedulerProvider.overrideWithValue(scheduler ?? FakeScheduler()),
  backupSupportedProvider.overrideWithValue(supported),
  localLibraryProvider.overrideWithValue(library),
  uploaderFactoryProvider.overrideWithValue((client) => uploader),
  editUploaderFactoryProvider.overrideWithValue((client) => uploader),
  backupStoreProvider.overrideWith((ref) async => store),
  networkControllerProvider.overrideWith(() => FakeNetwork(onWifi)),
];
