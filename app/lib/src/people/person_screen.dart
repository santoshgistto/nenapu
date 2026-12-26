import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../albums/add_to_album.dart';
import '../auth/auth_controller.dart';
import '../favorites/favorite_button.dart';
import '../library/asset.dart';
import '../library/asset_tile.dart';
import '../library/selection.dart';
import '../library/tile_size.dart';
import '../router.dart';
import '../trash/delete_button.dart';
import '../trash/trash.dart';
import 'face_chooser.dart';
import 'face_picture.dart';
import 'people.dart';
import 'people_repository.dart';
import 'person.dart';
import 'person_dialogs.dart';

/// Everything somebody is in.
class PersonScreen extends ConsumerStatefulWidget {
  const PersonScreen({super.key, required this.personId});

  final String personId;

  @override
  ConsumerState<PersonScreen> createState() => _PersonScreenState();
}

enum _Action { rename, join, hide }

class _PersonScreenState extends ConsumerState<PersonScreen> {
  Person? _person;
  PersonPhotos? _photos;
  bool _failed = false;

  /// Whether this page is on its way out.
  bool _leaving = false;
  final _selection = Selection();

  PeopleRepository get _repo => ref.read(peopleRepositoryProvider);

  @override
  void initState() {
    super.initState();
    // What is already known is shown while the server is asked.
    for (final person in ref.read(peopleProvider).value ?? const <Person>[]) {
      if (person.id == widget.personId) _person = person;
    }
    _load();
  }

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final reading = (
        _repo.get(widget.personId),
        _repo.photos(widget.personId),
      );
      await Future.wait([reading.$1, reading.$2]);
      final person = await reading.$1;
      final photos = await reading.$2;
      if (!mounted) return;
      setState(() {
        _person = person;
        _photos = photos;
        _failed = false;
      });
    } on Object catch (error) {
      if (!mounted || _leaving) return;
      if (error is ClientException && error.statusCode == 404) return _gone();
      if (_photos != null) {
        showNotice(context, "Couldn't refresh the photos.");
      } else {
        setState(() => _failed = true);
      }
    }
  }

  /// The last photo went, or they were joined with somebody elsewhere.
  void _gone() {
    showNotice(
      context,
      '${_person?.name.isEmpty ?? true ? 'This person' : _person!.name} is not here any more.',
    );
    ref.read(peopleProvider.notifier).refresh().ignore();
    context.go(Routes.people);
  }

  Future<void> _act(_Action action) async {
    final person = _person;
    if (person == null) return;
    switch (action) {
      case _Action.rename:
        final now = await namePerson(context, ref, person);
        if (now == null || !mounted) return;
        if (now.id != person.id) {
          // They are the other one now.
          context.go(Routes.person(now.id));
        } else {
          setState(() => _person = now);
        }
      case _Action.join:
        await _join(person);
      case _Action.hide:
        await _change(() => _repo.setHidden(person.id, !person.hidden));
    }
  }

  /// Saves a change that answers with the person as they are now.
  Future<bool> _change(Future<Person> Function() change) async {
    try {
      final now = await change();
      ref.read(peopleChangesProvider.notifier).changed();
      if (mounted) setState(() => _person = now);
      return true;
    } on Object {
      if (mounted) showNotice(context, "Couldn't save that. Try again.");
      return false;
    }
  }

  Future<void> _join(Person person) async {
    final choice = await choosePerson(
      context,
      title: 'Join with…',
      except: person.id,
    );
    final other = choice?.person;
    if (other == null || !mounted) return;
    final name = person.hasName ? person.name : other.name;
    final confirmed = await askToConfirm(
      context,
      title: 'The same person?',
      message:
          'The photos of ${other.hasName ? other.name : 'the other person'} '
          'and of ${person.called} come together'
          '${name.isEmpty ? '' : ' as $name'}. They cannot be separated '
          'again in one go.',
      confirm: 'Join',
    );
    if (confirmed) {
      await _change(() => _repo.join(from: other.id, into: person.id));
    }
  }

  /// Takes them out of the ticked photos.
  Future<void> _notHere() async {
    final wrong = _selection.idsIn(_photos?.assets ?? const <Asset>[]).toSet();
    _selection.clear();
    await _takeOut(wrong);
  }

  Future<void> _removeWrong(Person person) async {
    final photos = _photos;
    if (photos == null) return;
    final wrong = await chooseWrong(context, person, photos);
    if (wrong != null && mounted) await _takeOut(wrong);
  }

  /// Says that they are not in these photos, on screen at once.
  Future<void> _takeOut(Set<String> wrong) async {
    final before = _photos;
    if (before == null) return;
    setState(() => _photos = before.without(wrong));
    try {
      await _repo.notIn(widget.personId, [...wrong]);
      ref.read(peopleChangesProvider.notifier).changed();
    } on Object {
      if (!mounted) return;
      setState(() => _photos = before);
      showNotice(context, "Couldn't save that. Try again.");
    }
  }

  Future<void> _changeCover(Person person) async {
    final photos = _photos;
    if (photos == null) return;
    final asset = await chooseCover(context, photos);
    if (asset == null) return;
    await _change(() async {
      // An older server does not send the face along.
      final face =
          photos.faces[asset.id]?.id ??
          (await _repo.faces(asset.id))
              .firstWhere((f) => f.personId == person.id)
              .id;
      return _repo.setCover(person.id, face);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..listen(peopleChangesProvider, (_, _) {
        if (!_leaving) _load();
      })
      ..listen(deletedPhotosProvider, (_, deleted) {
        final photos = _photos;
        if (photos == null || _leaving) return;
        final left = photos.without(deleted);
        if (left.assets.isNotEmpty) {
          setState(() => _photos = left);
          return;
        }
        // Nobody to show any more. The notice with Undo stays.
        _leaving = true;
        context.go(Routes.people);
      });
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) =>
          SelectionScope(selection: _selection, child: _screen(context)),
    );
  }

  Widget _screen(BuildContext context) {
    final person = _person;
    final assets = _photos?.assets;
    final client = ref.watch(nenapuClientProvider);
    final small = ref.watch(smallTilesProvider).value ?? false;
    _selection.keepOnly(assets ?? const []);

    return Scaffold(
      appBar: _selection.isActive
          ? SelectionBar(
              selection: _selection,
              actions: [
                FavoriteButton(
                  selection: _selection,
                  assets: assets ?? const [],
                ),
                AddToAlbumButton(
                  selection: _selection,
                  assets: assets ?? const [],
                ),
                IconButton(
                  tooltip: 'Not ${person?.called ?? 'this person'}',
                  icon: const Icon(Icons.person_remove_outlined),
                  onPressed: _notHere,
                ),
                DeleteButton(selection: _selection, assets: assets ?? const []),
              ],
            )
          : AppBar(
              title: person == null
                  ? null
                  : person.hasName
                  ? Text(person.name)
                  : TextButton.icon(
                      onPressed: () => _act(_Action.rename),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Add name'),
                    ),
              actions: [
                if (assets != null) const TileSizeButton(),
                if (person != null)
                  PopupMenuButton<_Action>(
                    tooltip: 'Person options',
                    onSelected: _act,
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: _Action.rename,
                        child: Text(person.hasName ? 'Rename' : 'Add name'),
                      ),
                      const PopupMenuItem(
                        value: _Action.join,
                        child: Text('Join with…'),
                      ),
                      PopupMenuItem(
                        value: _Action.hide,
                        child: Text(person.hidden ? 'Stop hiding' : 'Hide'),
                      ),
                    ],
                  ),
              ],
            ),
      body: _failed
          ? MessagePage(
              message: Message(
                icon: Icons.cloud_off_outlined,
                title: "Couldn't load the photos",
                body: 'Check your connection and that your server is on.',
                action: FilledButton(
                  onPressed: _load,
                  child: const Text('Try again'),
                ),
              ),
            )
          : assets == null || client == null
          ? const NapiLoading()
          : CustomScrollView(
              slivers: [
                if (person != null)
                  SliverToBoxAdapter(
                    child: _Header(
                      person: person,
                      // While photos are ticked, their bar has the actions.
                      enabled: !_selection.isActive,
                      onCover: () => _changeCover(person),
                      onWrong: () => _removeWrong(person),
                    ),
                  ),
                SliverPadding(
                  padding: photoPadding(context) ?? EdgeInsets.zero,
                  sliver: SliverGrid.builder(
                    gridDelegate: photoGrid(context, small: small),
                    itemCount: assets.length,
                    itemBuilder: (context, index) => AssetTile(
                      asset: assets[index],
                      client: client,
                      source: AssetSource(
                        name: 'person ${widget.personId}',
                        assets: assets,
                      ),
                      selection: _selection,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Who it is, and what can be put right.
class _Header extends StatelessWidget {
  const _Header({
    required this.person,
    required this.enabled,
    required this.onCover,
    required this.onWrong,
  });

  final Person person;
  final bool enabled;
  final VoidCallback onCover;
  final VoidCallback onWrong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Row(
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: 96,
              child: FacePicture(
                asset: person.cover?.asset,
                box: person.cover?.box,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(person.detail, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: enabled ? onCover : null,
                      child: const Text('Change cover'),
                    ),
                    OutlinedButton(
                      onPressed: enabled ? onWrong : null,
                      child: const Text('Remove wrong photos'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
