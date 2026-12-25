import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../albums/add_to_album.dart';
import '../auth/auth_controller.dart';
import '../favorites/favorite_button.dart';
import '../library/asset.dart';
import '../library/asset_picture.dart';
import '../library/asset_tile.dart';
import '../library/selection.dart';
import '../library/tile_size.dart';
import '../router.dart';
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

enum _Action { rename, join, cover, hide }

class _PersonScreenState extends ConsumerState<PersonScreen> {
  Person? _person;
  List<Asset>? _assets;
  bool _failed = false;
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
      final assets = await reading.$2;
      if (!mounted) return;
      setState(() {
        _person = person;
        _assets = assets;
        _failed = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      if (error is ClientException && error.statusCode == 404) return _gone();
      if (_assets != null) {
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
      case _Action.cover:
        await _changeCover(person);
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

  /// Takes them out of the chosen photos, on screen at once.
  Future<void> _notHere() async {
    final before = _assets ?? const <Asset>[];
    final wrong = _selection.idsIn(before).toSet();
    _selection.clear();
    setState(
      () => _assets = [
        for (final asset in before)
          if (!wrong.contains(asset.id)) asset,
      ],
    );
    try {
      await _repo.notIn(widget.personId, [...wrong]);
      ref.read(peopleChangesProvider.notifier).changed();
    } on Object {
      if (!mounted) return;
      setState(() => _assets = before);
      showNotice(context, "Couldn't save that. Try again.");
    }
  }

  Future<void> _changeCover(Person person) async {
    final asset = await Navigator.of(context).push<Asset>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => _CoverPicker(assets: _assets ?? const []),
      ),
    );
    if (asset == null) return;
    await _change(() async {
      final faces = await _repo.faces(asset.id);
      final theirs = faces.firstWhere((f) => f.personId == person.id);
      return _repo.setCover(person.id, theirs.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(peopleChangesProvider, (_, _) => _load());
    return ListenableBuilder(
      listenable: _selection,
      builder: (context, _) =>
          SelectionScope(selection: _selection, child: _screen(context)),
    );
  }

  Widget _screen(BuildContext context) {
    final person = _person;
    final assets = _assets;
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
                      if (assets != null)
                        const PopupMenuItem(
                          value: _Action.cover,
                          child: Text('Change cover'),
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
          : GridView.builder(
              padding: photoPadding(context),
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
    );
  }
}

/// Lets the user tap the photo whose face stands for the person.
class _CoverPicker extends ConsumerWidget {
  const _CoverPicker({required this.assets});

  final List<Asset> assets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final client = ref.watch(nenapuClientProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Choose a cover')),
      body: client == null
          ? null
          : GridView.builder(
              padding: photoPadding(context),
              gridDelegate: photoGrid(context, small: false),
              itemCount: assets.length,
              itemBuilder: (context, index) => PhotoTile(
                key: ValueKey('cover-${assets[index].id}'),
                picture: AssetPicture(client: client, asset: assets[index]),
                onTap: () => Navigator.of(context).pop(assets[index]),
              ),
            ),
    );
  }
}
