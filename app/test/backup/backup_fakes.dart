import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:nenapu/src/backup/background_scheduler.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/backup/repair_server.dart';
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
      takenFrom: TakenFrom.camera,
      width: 4000,
      height: 3000,
      duration: Duration.zero,
      lat: 0,
      lon: 0,
      modifiedAt: DateTime.utc(2026, 12, 20, 10),
    );
  }

  /// What the originals hold; something else by default.
  final held = <String, String>{};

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
  Future<bool> isGone(String localId) async =>
      !entries.containsKey(localId) && access == LocalPermission.granted;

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
    final content = held[localId];
    if (content != null) {
      final file = File('${Directory.systemTemp.path}/nenapu-held-$localId');
      return file..writeAsStringSync(content);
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

/// What the server has, by the fingerprint it was backed up with.
class FakeRepairServer implements RepairServer {
  final photos = <String, ExistsResult>{};
  final corrections = <String, List<Object?>>{};
  final previews = <String, List<int>>{};
  final sent = <String, String>{};

  /// An older server says nothing about dates and places.
  bool knowsDetails = true;

  /// Ids whose stored file differs in more than what was blanked.
  final refuses = <String>{};

  /// Called before each request with what it is; may throw.
  void Function(String request)? before;

  Future<void> Function()? whileSending;

  Future<T> _answer<T>(String request, T Function() answer) async {
    before?.call(request);
    await null;
    return answer();
  }

  @override
  Future<ExistsResult> look(String sha256) => _answer(
    'look $sha256',
    () =>
        photos[sha256] ??
        ExistsResult(exists: false, id: '', knowsDetails: knowsDetails),
  );

  @override
  Future<void> correct(
    String id, {
    DateTime? takenAt,
    TakenFrom? takenFrom,
    ({double lat, double lon})? place,
  }) => _answer('correct $id', () {
    corrections[id] = [takenAt, takenFrom, place];
  });

  @override
  Future<void> addPreview(String id, List<int> jpeg) =>
      _answer('preview $id', () => previews[id] = jpeg);

  @override
  Future<bool> complete(String id, String sha256, File original) async {
    await whileSending?.call();
    return _answer('complete $id', () {
      if (refuses.contains(id)) return false;
      sent[id] = original.readAsStringSync();
      return true;
    });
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
  RepairServer? repairServer,
}) => [
  if (repairServer != null)
    repairServerFactoryProvider.overrideWithValue((client) => repairServer),
  backgroundSchedulerProvider.overrideWithValue(scheduler ?? FakeScheduler()),
  backupSupportedProvider.overrideWithValue(supported),
  localLibraryProvider.overrideWithValue(library),
  uploaderFactoryProvider.overrideWithValue((client) => uploader),
  editUploaderFactoryProvider.overrideWithValue((client) => uploader),
  backupStoreProvider.overrideWith((ref) async => store),
  networkControllerProvider.overrideWith(() => FakeNetwork(onWifi)),
];
