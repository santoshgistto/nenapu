import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../library/asset.dart';
import 'face_picture.dart';
import 'person.dart';

/// Shows somebody's face in each of their photos. An older server does
/// not say where that is; the whole photo is shown then.
class _FaceGrid extends StatelessWidget {
  const _FaceGrid({required this.photos, required this.onTap, this.chosen});

  final PersonPhotos photos;
  final ValueChanged<Asset> onTap;

  /// The ticked photos; null when a tap is the choice.
  final Set<String>? chosen;

  @override
  Widget build(BuildContext context) => GridView.builder(
    padding: photoPadding(context),
    gridDelegate: photoGrid(context, small: true),
    itemCount: photos.assets.length,
    itemBuilder: (context, index) {
      final asset = photos.assets[index];
      return PhotoTile(
        key: ValueKey('choose-${asset.id}'),
        picture: FacePicture(
          asset: asset,
          box: photos.faces[asset.id]?.box ?? wholePhoto,
        ),
        chosen: chosen?.contains(asset.id),
        onTap: () => onTap(asset),
      );
    },
  );
}

/// Asks which face stands for somebody. Null when nothing was chosen.
Future<Asset?> chooseCover(BuildContext context, PersonPhotos photos) =>
    Navigator.of(context).push<Asset>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Choose a cover')),
          body: _FaceGrid(
            photos: photos,
            onTap: (asset) => Navigator.of(context).pop(asset),
          ),
        ),
      ),
    );

/// Asks in which photos it is not them. Null when it was left.
Future<Set<String>?> chooseWrong(
  BuildContext context,
  Person person,
  PersonPhotos photos,
) => Navigator.of(context).push<Set<String>>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (context) => _WrongPhotos(person: person, photos: photos),
  ),
);

class _WrongPhotos extends StatefulWidget {
  const _WrongPhotos({required this.person, required this.photos});

  final Person person;
  final PersonPhotos photos;

  @override
  State<_WrongPhotos> createState() => _WrongPhotosState();
}

class _WrongPhotosState extends State<_WrongPhotos> {
  final _wrong = <String>{};

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Remove wrong photos')),
    body: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            'Tap every face that is not ${widget.person.called}. The photos '
            'stay in your library.',
          ),
        ),
        Expanded(
          child: _FaceGrid(
            photos: widget.photos,
            chosen: _wrong,
            onTap: (asset) => setState(() {
              if (!_wrong.remove(asset.id)) _wrong.add(asset.id);
            }),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: _wrong.isEmpty
                  ? null
                  : () => Navigator.of(context).pop(_wrong),
              child: Text(switch (_wrong.length) {
                0 => 'Remove',
                1 => 'Remove 1 photo',
                final n => 'Remove $n photos',
              }),
            ),
          ),
        ),
      ],
    ),
  );
}
