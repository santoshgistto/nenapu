import 'package:nenapu_ai/nenapu_ai.dart' show Rect4;
import 'package:pocketbase/pocketbase.dart';

import '../backup/backup_screen.dart' show withThousands;
import '../library/asset.dart';

/// Where a face can be seen: a place in a photo.
class FacePlace {
  const FacePlace({required this.id, required this.box, required this.asset});

  factory FacePlace.fromJson(Map<String, dynamic> json, {String id = 'id'}) =>
      FacePlace(
        id: json[id] as String,
        box: boxFromJson(json['box'] as List),
        asset: Asset.fromRecord(
          RecordModel.fromJson(json['asset'] as Map<String, dynamic>),
        ),
      );

  final String id;
  final Rect4 box;
  final Asset asset;
}

Rect4 boxFromJson(List<dynamic> box) {
  final [left, top, width, height] = [
    for (final side in box) (side as num).toDouble(),
  ];
  return (left: left, top: top, width: width, height: height);
}

/// Somebody whose photos belong together.
class Person {
  const Person({
    required this.id,
    required this.name,
    required this.hidden,
    required this.photos,
    this.cover,
  });

  factory Person.fromJson(Map<String, dynamic> json) => Person(
    id: json['id'] as String,
    name: json['name'] as String,
    hidden: json['hidden'] as bool,
    photos: json['photos'] as int,
    cover: json['cover'] == null
        ? null
        : FacePlace.fromJson(json['cover'] as Map<String, dynamic>, id: 'face'),
  );

  final String id;

  /// Empty until somebody gives one.
  final String name;
  final bool hidden;
  final int photos;
  final FacePlace? cover;

  bool get hasName => name.isNotEmpty;

  /// How they are called in a sentence.
  String get called => hasName ? name : 'this person';

  String get detail =>
      photos == 1 ? '1 photo' : '${withThousands(photos)} photos';
}

/// A box around everything, for a photo whose face is not known.
const Rect4 wholePhoto = (left: 0, top: 0, width: 1, height: 1);

/// The photos somebody is in, newest first, and where in them they are.
class PersonPhotos {
  const PersonPhotos(this.assets, this.faces);

  final List<Asset> assets;

  /// By photo. Empty on an older server.
  final Map<String, ({String id, Rect4 box})> faces;

  PersonPhotos without(Set<String> wrong) => PersonPhotos([
    for (final asset in assets)
      if (!wrong.contains(asset.id)) asset,
  ], faces);
}

/// A face in one photo, and who it is if that is known.
class PhotoFace {
  const PhotoFace({
    required this.id,
    required this.box,
    this.personId,
    this.name = '',
  });

  factory PhotoFace.fromJson(Map<String, dynamic> json) {
    final person = json['person'] as Map<String, dynamic>?;
    return PhotoFace(
      id: json['id'] as String,
      box: boxFromJson(json['box'] as List),
      personId: person?['id'] as String?,
      name: person?['name'] as String? ?? '',
    );
  }

  final String id;
  final Rect4 box;
  final String? personId;
  final String name;
}

/// "Same person?": whether [face], or everybody in [other], is [person].
class PersonQuestion {
  const PersonQuestion({required this.person, this.face, this.other});

  factory PersonQuestion.fromJson(Map<String, dynamic> json) => PersonQuestion(
    person: Person.fromJson(json['person'] as Map<String, dynamic>),
    face: json['face'] == null
        ? null
        : FacePlace.fromJson(json['face'] as Map<String, dynamic>),
    other: json['other'] == null
        ? null
        : Person.fromJson(json['other'] as Map<String, dynamic>),
  );

  final Person person;
  final FacePlace? face;
  final Person? other;
}
