import 'dart:convert';
import 'dart:typed_data';

import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import 'phone.dart';
import 'test_report.dart';

/// How many photos are tested, and how many faces are enough: the server
/// groups 3,000 for a report at most.
const testedPhotos = 300;
const _maxFaces = 2900; // and up to 100 more in the last photo

/// How long the long test reads photos.
const longTest = Duration(minutes: 15);

/// A face is grouped from this width and score on, as on the server.
bool usableFace(FoundFace face) => face.pixels >= 35 && face.score >= 0.8;

/// Which photos to test: half are the newest ones, where the same people
/// are together often, and half are spread evenly over all the others.
/// Newest first.
List<LocalItem> pickPhotos(
  Iterable<LocalItem> items, {
  int count = testedPhotos,
}) {
  DateTime when(LocalItem item) => item.takenAt ?? item.modifiedAt;
  final photos = [
    for (final item in items)
      if (item.kind == AssetKind.photo) item,
  ]..sort((a, b) => when(b).compareTo(when(a)));
  if (photos.length <= count) return photos;
  final newest = count - count ~/ 2;
  final others = photos.length - newest;
  final spread = count - newest;
  return [
    ...photos.take(newest),
    for (var i = 0; i < spread; i++) photos[newest + i * others ~/ spread],
  ];
}

/// A picture whose face vector is known.
class ReferencePortrait {
  const ReferencePortrait(this.picture, this.vector);

  factory ReferencePortrait.fromAssets(Uint8List picture, String vector) =>
      ReferencePortrait(
        picture,
        Float32List.fromList([
          for (final v in jsonDecode(vector) as List) (v as num).toDouble(),
        ]),
      );

  final Uint8List picture;
  final Float32List vector;
}

/// Reads faces in photos on this phone as Group people does, and measures
/// it. Nothing is stored anywhere.
class ReportRunner {
  ReportRunner({
    required this.library,
    required this.load,
    required this.phone,
    required this.portrait,
    required this.group,
    required this.cut,
    this.opened,
    this.atLeast,
    this.scan,
  });

  final LocalLibrary library;
  final Future<FaceReader> Function() load;
  final Phone phone;
  final Future<ReferencePortrait> Function() portrait;

  /// Asks the server how it would group the faces of each photo. Null
  /// when it is too old to answer.
  final Future<List<TriedLevel>?> Function(List<List<FoundFace>> photos) group;

  /// Small pictures of the faces in a photo.
  final Future<List<Uint8List>> Function(Uint8List encoded, List<Rect4> boxes)
  cut;

  /// The phone before anything was done for the test.
  final PhoneReading? opened;

  /// Goes round the photos again until they have been read for this long.
  final Duration? atLeast;

  /// How far the real scan is, in words.
  final String? scan;

  bool _finish = false;
  bool _cancelled = false;

  /// Makes the report from the photos so far.
  void finish() => _finish = true;

  /// Ends without a report.
  void cancel() => _cancelled = true;

  /// The report, or null when cancelled.
  Future<TestReport?> run({
    void Function(int done, int total)? onProgress,
    void Function(Duration left)? onRepeating,
    void Function()? onGrouping,
  }) async {
    final all = [await for (final item in library.items()) item];
    final gallerySize = all.where((i) => i.kind == AssetKind.photo).length;
    final items = pickPhotos(all);
    final moments = [
      if (opened case final opened?) Moment(opened, step: 'Before the test'),
      Moment(await phone.read(), step: 'Scans stopped'),
    ];
    if (_cancelled) return null;

    final loading = Stopwatch()..start();
    final reader = await load();
    loading.stop();

    final photos = <TestedPhoto>[];
    final repeats = <TestedPhoto>[];
    final faces = <List<FoundFace>>[];
    final pictures = <Uint8List>[];
    final looking = Stopwatch();
    double? reference;
    String? stoppedBy;
    try {
      // Also gets the first, slow run of the models out of the way.
      reference = await _reference(reader);
      moments.add(Moment(await phone.read(), step: 'Models loaded'));
      onProgress?.call(0, items.length);
      looking.start();
      // Time at work, without what the phone spent on something else.
      var worked = Duration.zero;
      Future<void> look() async => moments.add(
        Moment(
          await phone.read(),
          at: looking.elapsed,
          photos: photos.length + repeats.length,
        ),
      );
      void add(List<TestedPhoto> to, TestedPhoto photo) {
        to.add(photo);
        const most = Duration(seconds: 5);
        worked += photo.total < most ? photo.total : most;
      }

      await look();
      var failures = 0;
      for (final item in items) {
        if (_cancelled) return null;
        if (_finish || pictures.length >= _maxFaces) break;
        final (photo, found, copy) = await _test(reader, item);
        add(photos, photo);
        if (found.isNotEmpty) {
          final cuts = await cut(copy!, [for (final f in found) f.box]);
          faces.add(found);
          pictures.addAll(cuts);
        }
        onProgress?.call(photos.length, items.length);
        if (photos.length % 10 == 0) await look();

        // When it keeps failing it is the model, not the photos.
        failures = photo.result == PhotoResult.failed ? failures + 1 : 0;
        if (failures == 10) {
          stoppedBy = photo.error;
          break;
        }
      }
      final again = [
        for (final (i, photo) in photos.indexed)
          if (photo.result == PhotoResult.read) items[i],
      ];
      if (atLeast case final atLeast? when stoppedBy == null) {
        for (
          var i = 0;
          worked < atLeast && again.isNotEmpty && !_finish;
          i = (i + 1) % again.length
        ) {
          if (_cancelled) return null;
          onRepeating?.call(atLeast - worked);
          // Lets the screen catch up, however fast the photos go.
          await Future<void>.delayed(Duration.zero);
          final (photo, _, _) = await _test(reader, again[i]);
          add(repeats, photo);
          if (photo.result != PhotoResult.read) break;
          if (repeats.length % 10 == 0) await look();
        }
      }
      looking.stop();
      await look();
    } finally {
      await reader.close();
    }
    moments.add(Moment(await phone.read(), step: 'Models freed'));
    if (_cancelled) return null;

    onGrouping?.call();
    List<TriedLevel>? levels;
    String? problem;
    try {
      levels = await group(faces);
      if (levels == null) problem = 'The server has to be updated for this.';
    } on ClientException catch (e) {
      problem = e.statusCode == 0
          ? 'The server could not be reached.'
          : 'The server answered with an error (${e.statusCode}).';
    } on Object catch (e) {
      problem = '$e';
    }
    if (_cancelled) return null;
    return TestReport(
      made: DateTime.now(),
      gallerySize: gallerySize,
      load: loading.elapsed,
      reference: reference,
      photos: photos,
      pictures: pictures,
      moments: moments,
      repeats: repeats,
      took: looking.elapsed,
      levels: levels,
      groupsProblem: problem,
      stoppedBy: stoppedBy,
      scan: scan,
    );
  }

  Future<double?> _reference(FaceReader reader) async {
    final known = await portrait();
    final found = await reader.read(known.picture);
    return found.isEmpty ? null : cosine(found.first.vector, known.vector);
  }

  Future<(TestedPhoto, List<FoundFace>, Uint8List?)> _test(
    FaceReader reader,
    LocalItem item,
  ) async {
    (TestedPhoto, List<FoundFace>, Uint8List?) without(
      PhotoResult result, [
      Object? error,
    ]) => (
      TestedPhoto(
        width: item.width,
        height: item.height,
        result: result,
        error: error?.toString(),
      ),
      const [],
      null,
    );

    final watch = Stopwatch()..start();
    final Uint8List? copy;
    try {
      copy = await library.rendition(item.localId, longEdge: readEdge);
    } on Object catch (e) {
      return without(PhotoResult.noCopy, e);
    }
    final gallery = watch.elapsed;
    if (copy == null) return without(PhotoResult.noCopy);

    final times = FaceTimes();
    final List<FoundFace> found;
    try {
      found = await reader.read(copy, times: times);
    } on NotAPicture {
      return without(PhotoResult.notAPicture);
    } on Object catch (e) {
      return without(PhotoResult.failed, e);
    }
    return (
      TestedPhoto(
        width: item.width,
        height: item.height,
        result: PhotoResult.read,
        gallery: gallery,
        prepare: times.prepare,
        find: times.find,
        read: times.read,
        faces: found.length,
        usable: found.where(usableFace).length,
      ),
      found,
      copy,
    );
  }
}
