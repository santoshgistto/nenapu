import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../backup/backup_screen.dart' show withThousands;
import '../indexing/index_controller.dart';
import '../router.dart';
import '../tab_taps.dart';
import 'face_picture.dart';
import 'people.dart';
import 'people_controller.dart';
import 'person.dart';
import 'person_dialogs.dart';
import 'question_card.dart';

/// The People section: everybody in the photos.
class PeopleScreen extends ConsumerStatefulWidget {
  const PeopleScreen({super.key});

  /// Its place among the sections.
  static const tab = 3;

  @override
  ConsumerState<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends ConsumerState<PeopleScreen> {
  bool _showHidden = false;

  Future<void> _refresh() async {
    final done = await ref.read(peopleProvider.notifier).refresh();
    if (done || !mounted) return;
    showNotice(context, "Couldn't refresh the people.");
  }

  @override
  Widget build(BuildContext context) {
    scrollToTopOnTabTap(context, ref, PeopleScreen.tab);
    final people = ref.watch(peopleProvider);
    final all = people.value ?? const <Person>[];
    final anyHidden = all.any((p) => p.hidden);
    final shown = [
      for (final person in all)
        if (_showHidden || !person.hidden) person,
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('People'),
        actions: [
          if (anyHidden)
            PopupMenuButton<void>(
              tooltip: 'People options',
              itemBuilder: (context) => [
                CheckedPopupMenuItem(
                  checked: _showHidden,
                  onTap: () => setState(() => _showHidden = !_showHidden),
                  child: const Text('Show hidden'),
                ),
              ],
            ),
        ],
      ),
      body: switch (people) {
        AsyncData() =>
          shown.isEmpty
              ? const _Nobody()
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: CustomScrollView(
                    primary: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      const SliverToBoxAdapter(child: QuestionCard()),
                      SliverPadding(
                        padding: const EdgeInsets.all(photoMargin),
                        sliver: SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 140,
                                mainAxisExtent: PersonTile.heightOf(context),
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: shown.length,
                          itemBuilder: (context, index) => _tile(shown[index]),
                        ),
                      ),
                    ],
                  ),
                ),
        AsyncError() => MessagePage(
          message: Message(
            icon: Icons.cloud_off_outlined,
            title: "Couldn't load the people",
            body: 'Check your connection and that your server is on.',
            action: FilledButton(
              onPressed: () => ref.invalidate(peopleProvider),
              child: const Text('Try again'),
            ),
          ),
        ),
        _ => const NapiLoading(),
      },
    );
  }

  Widget _tile(Person person) => PersonTile(
    key: ValueKey('person-${person.id}'),
    name: person.name,
    detail: person.detail,
    faded: person.hidden,
    picture: FacePicture(asset: person.cover?.asset, box: person.cover?.box),
    onTap: () => context.push(Routes.person(person.id)),
    onAddName: () => namePerson(context, ref, person),
  );
}

/// Nobody to show: still looking, or nobody found.
class _Nobody extends ConsumerWidget {
  const _Nobody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scan = ref.watch(faceScanProvider);
    final looking = switch (scan.phase) {
      IndexPhase.downloading ||
      IndexPhase.preparing ||
      IndexPhase.running ||
      IndexPhase.waitingForTurn ||
      IndexPhase.waitingForWifi => true,
      _ => false,
    };
    return MessagePage(
      message: looking
          ? Message(
              art: const Napi(NapiPose.search),
              title: 'Looking for people',
              body:
                  '${withThousands(scan.indexed)} of '
                  '${withThousands(scan.total)} photos so far. Somebody '
                  'appears here once they are in three photos.',
            )
          : const Message(
              art: Napi(NapiPose.search),
              title: 'No people yet',
              body: 'Somebody appears here once they are in three photos.',
            ),
    );
  }
}
