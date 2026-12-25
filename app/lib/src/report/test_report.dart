import 'dart:math' as math;
import 'dart:typed_data';

import 'phone.dart';

/// What became of one photo.
enum PhotoResult {
  /// Looked at.
  read,

  /// The gallery gave no copy of it, for example because it is only in
  /// the cloud.
  noCopy,

  /// The copy could not be decoded.
  notAPicture,

  /// The model failed on it.
  failed,
}

/// One photo of the test. Which photo it was is not kept.
class TestedPhoto {
  const TestedPhoto({
    required this.width,
    required this.height,
    required this.result,
    this.gallery = Duration.zero,
    this.prepare = Duration.zero,
    this.find = Duration.zero,
    this.read = Duration.zero,
    this.faces = 0,
    this.usable = 0,
    this.error,
  });

  /// Of the original.
  final int width;
  final int height;

  final PhotoResult result;

  /// Getting a copy from the gallery, then the three steps of the models.
  final Duration gallery;
  final Duration prepare;
  final Duration find;
  final Duration read;

  Duration get total => gallery + prepare + find + read;

  final int faces;

  /// How many of them are large and clear enough to be grouped.
  final int usable;

  final String? error;
}

/// How the faces would be grouped at one level of strictness, by the
/// numbers of the faces.
class TriedLevel {
  const TriedLevel({
    required this.join,
    required this.chosen,
    required this.people,
    required this.waiting,
    required this.unusable,
    required this.questions,
  });

  factory TriedLevel.fromJson(Map<String, dynamic> json) => TriedLevel(
    join: (json['join'] as num).toDouble(),
    chosen: json['chosen'] as bool,
    people: [
      for (final person in json['people'] as List) (person as List).cast<int>(),
    ],
    waiting: (json['waiting'] as List).cast<int>(),
    unusable: json['unusable'] as int,
    questions: [
      for (final question in (json['questions'] as List).cast<Map>())
        (
          a: question['a'] as int,
          b: question['b'] as int,
          likeness: (question['likeness'] as num).toDouble(),
        ),
    ],
  );

  final double join;

  /// Whether it is the one Nenapu uses.
  final bool chosen;

  /// Most faces first.
  final List<List<int>> people;
  final List<int> waiting;
  final int unusable;

  /// Two people, by their place in [people], who may be the same.
  final List<({int a, int b, double likeness})> questions;
}

class TestReport {
  TestReport({
    required this.made,
    required this.gallerySize,
    required this.load,
    required this.reference,
    required this.photos,
    required this.pictures,
    required this.readings,
    required this.took,
    this.levels,
    this.groupsProblem,
    this.stoppedBy,
    this.scan,
  });

  final DateTime made;

  /// Photos on the phone, of which [photos] were tested.
  final int gallerySize;

  /// Loading the models.
  final Duration load;

  /// How like the phone's reading of a known face is to the expected one,
  /// 0 to 1. Null when the face was not even found.
  final double? reference;

  /// In the order they were looked at.
  final List<TestedPhoto> photos;

  /// A small JPEG of every face, by its number.
  final List<Uint8List> pictures;

  /// The phone before, during and after.
  final List<PhoneReading> readings;

  /// Looking at the photos, all together.
  final Duration took;

  /// Null when the server could not group; [groupsProblem] says why.
  final List<TriedLevel>? levels;
  final String? groupsProblem;

  /// The error that ended the test early.
  final String? stoppedBy;

  /// How far the real scan of the library is, in words.
  final String? scan;

  List<TestedPhoto> get read => [
    for (final photo in photos)
      if (photo.result == PhotoResult.read) photo,
  ];

  int count(PhotoResult result) =>
      photos.where((photo) => photo.result == result).length;

  /// Times beyond any real work: the phone paused the app meanwhile,
  /// because the screen went off or another app was opened.
  late final Duration _pause = () {
    final tenfold = median([for (final photo in read) photo.total]) * 10;
    const least = Duration(seconds: 5);
    return tenfold > least ? tenfold : least;
  }();

  /// The photos whose times can be trusted.
  late final List<TestedPhoto> timed = [
    for (final photo in read)
      if (photo.total < _pause) photo,
  ];

  int get pauses => read.length - timed.length;

  /// How long the photos took during which the app was paused.
  Duration get paused => read
      .where((photo) => photo.total >= _pause)
      .fold(Duration.zero, (sum, photo) => sum + photo.total);

  /// The usual time for a photo.
  Duration get usual => median([for (final photo in timed) photo.total]);

  /// The usual time at the start and at the end, to see whether the phone
  /// gets slower as it warms up. Null with too few photos to tell.
  (Duration, Duration)? get startAndEnd {
    final all = [for (final photo in timed) photo.total];
    if (all.length < 40) return null;
    final part = all.length ~/ 5;
    return (
      median(all.sublist(0, part)),
      median(all.sublist(all.length - part)),
    );
  }

  /// Every photo on the phone at this speed.
  Duration get wholeGallery {
    if (timed.isEmpty) return Duration.zero;
    final sum = timed.fold(Duration.zero, (sum, photo) => sum + photo.total);
    return sum * (gallerySize / timed.length);
  }

  /// The reference portrait is read as it should be.
  bool get modelsRight => (reference ?? 0) >= 0.97;

  T? highest<T extends num>(T? Function(PhoneReading reading) value) {
    T? top;
    for (final reading in readings) {
      final v = value(reading);
      if (v != null) top = top == null ? v : math.max<T>(top, v);
    }
    return top;
  }
}

Duration median(List<Duration> times) {
  if (times.isEmpty) return Duration.zero;
  final sorted = [...times]..sort();
  return sorted[sorted.length ~/ 2];
}
