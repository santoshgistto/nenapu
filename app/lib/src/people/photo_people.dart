import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../library/asset.dart';
import '../router.dart';
import 'face_picture.dart';
import 'people.dart';
import 'people_repository.dart';
import 'person.dart';
import 'person_dialogs.dart';

/// The faces in a photo.
final photoFacesProvider = FutureProvider.autoDispose
    .family<List<PhotoFace>, String>((ref, assetId) {
      ref.watch(peopleChangesProvider);
      return ref.watch(peopleRepositoryProvider).faces(assetId);
    }, retry: (_, _) => null);

/// Who is in a photo, for its details. Nothing when there is nobody, for
/// videos, and on servers that do not know about people.
class PhotoPeople extends ConsumerWidget {
  const PhotoPeople({super.key, required this.asset});

  final Asset asset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (asset.kind != AssetKind.photo || !ref.watch(peopleOfferedProvider)) {
      return const SizedBox.shrink();
    }
    final faces = ref.watch(photoFacesProvider(asset.id)).value ?? const [];
    if (faces.isEmpty) return const SizedBox.shrink();
    // Those with a name are who one looks for.
    final sorted = [
      ...faces.where((f) => f.name.isNotEmpty),
      ...faces.where((f) => f.name.isEmpty),
    ];
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('People', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, face) in sorted.indexed)
                _FaceButton(
                  key: ValueKey('face-${face.id}'),
                  asset: asset,
                  face: face,
                  number: i + 1,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _FaceAction { open, choose, not }

class _FaceButton extends ConsumerWidget {
  const _FaceButton({
    super.key,
    required this.asset,
    required this.face,
    required this.number,
  });

  final Asset asset;
  final PhotoFace face;

  /// Tells faces without a name apart when they are read out.
  final int number;

  Future<void> _tap(BuildContext context, WidgetRef ref) async {
    if (face.personId == null) return _choose(context, ref);
    final name = face.name;
    final action = await showModalBottomSheet<_FaceAction>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(
                name.isEmpty ? 'All their photos' : 'All photos of $name',
              ),
              onTap: () => Navigator.of(context).pop(_FaceAction.open),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(name.isEmpty ? 'Add name' : 'Somebody else…'),
              onTap: () => Navigator.of(context).pop(_FaceAction.choose),
            ),
            ListTile(
              leading: const Icon(Icons.person_remove_outlined),
              title: Text(name.isEmpty ? 'Not this person' : 'Not $name'),
              onTap: () => Navigator.of(context).pop(_FaceAction.not),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _FaceAction.open:
        context.go(Routes.person(face.personId!));
      case _FaceAction.choose when name.isEmpty:
        // A name for everybody in this group, not for one face.
        for (final person in ref.read(peopleProvider).value ?? <Person>[]) {
          if (person.id == face.personId) {
            await namePerson(context, ref, person);
            return;
          }
        }
      case _FaceAction.choose:
        await _choose(context, ref);
      case _FaceAction.not:
        await _save(context, ref, (people) => people.setPerson(face.id, null));
    }
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final choice = await choosePerson(
      context,
      title: 'Who is this?',
      except: face.personId,
      offerNew: true,
    );
    if (choice == null || !context.mounted) return;
    await _save(
      context,
      ref,
      (people) => switch (choice.person) {
        final person? => people.setPerson(face.id, person.id),
        null => people.setNewPerson(face.id, choice.name!),
      },
    );
  }

  Future<void> _save(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function(PeopleRepository people) change,
  ) async {
    final changes = ref.read(peopleChangesProvider.notifier);
    try {
      await change(ref.read(peopleRepositoryProvider));
      changes.changed();
    } on Object {
      if (context.mounted) {
        showNotice(context, "Couldn't save that. Try again.");
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final label = face.name.isEmpty ? 'Add name' : face.name;
    return Semantics(
      button: true,
      label: face.name.isEmpty ? 'Add name, face $number' : face.name,
      onTap: () => _tap(context, ref),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(NenapuCorners.field),
        onTap: () => _tap(context, ref),
        child: SizedBox(
          width: 80,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Column(
              children: [
                ClipOval(
                  child: SizedBox.square(
                    dimension: 60,
                    child: FacePicture(asset: asset, box: face.box),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: face.name.isEmpty ? theme.colorScheme.primary : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
