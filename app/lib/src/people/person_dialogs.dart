import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'face_picture.dart';
import 'people.dart';
import 'people_repository.dart';
import 'person.dart';

/// Asks what somebody is called. Returns null if cancelled.
Future<String?> askPersonName(BuildContext context, {String initial = ''}) =>
    showDialog<String>(
      context: context,
      builder: (context) => _NameDialog(initial: initial),
    );

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.initial)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void submit() {
      final name = _name.text.trim();
      if (name.isNotEmpty) Navigator.of(context).pop(name);
    }

    return AlertDialog(
      title: Text(widget.initial.isEmpty ? 'Who is this?' : 'Rename'),
      scrollable: true,
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 100,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Name'),
        onSubmitted: (_) => submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Asks for a name and gives it to [person]. When somebody already has it,
/// offers to make them one.
///
/// Returns the person as they are now, who can be the other one, or null
/// when nothing changed.
Future<Person?> namePerson(
  BuildContext context,
  WidgetRef ref,
  Person person,
) async {
  final name = await askPersonName(context, initial: person.name);
  if (name == null || name == person.name || !context.mounted) return null;

  Person? twin;
  for (final other in ref.read(peopleProvider).value ?? const <Person>[]) {
    if (other.id != person.id &&
        other.name.toLowerCase() == name.toLowerCase()) {
      twin = other;
    }
  }
  var join = false;
  if (twin != null) {
    final same = await _askSame(context, twin.name);
    if (same == null || !context.mounted) return null;
    join = same;
  }
  final people = ref.read(peopleRepositoryProvider);
  final changes = ref.read(peopleChangesProvider.notifier);
  try {
    final now = join
        ? await people.join(from: person.id, into: twin!.id)
        : await people.rename(person.id, name);
    changes.changed();
    return now;
  } on Object {
    if (context.mounted) {
      showNotice(context, "Couldn't save the name. Try again.");
    }
    return null;
  }
}

/// True for the same person, false for somebody else of that name.
Future<bool?> _askSame(BuildContext context, String name) => showDialog<bool>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text('Is this the same $name?'),
    scrollable: true,
    content: Text(
      'There is already somebody called $name. If they are the same person, '
      'all their photos come together.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Somebody else'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(true),
        child: const Text('Same person'),
      ),
    ],
  ),
);

/// What was chosen in [choosePerson]: somebody known, or a new name.
typedef PersonChoice = ({Person? person, String? name});

/// Lets the user pick somebody. With [offerNew], also a new name. Returns
/// null if cancelled.
Future<PersonChoice?> choosePerson(
  BuildContext context, {
  required String title,
  String? except,
  bool offerNew = false,
}) async {
  final choice = await showModalBottomSheet<PersonChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) =>
        _PersonPicker(title: title, except: except, offerNew: offerNew),
  );
  if (choice == null || choice.person != null || !context.mounted) {
    return choice;
  }
  final name = await askPersonName(context);
  return name == null ? null : (person: null, name: name);
}

class _PersonPicker extends ConsumerWidget {
  const _PersonPicker({
    required this.title,
    required this.except,
    required this.offerNew,
  });

  final String title;
  final String? except;
  final bool offerNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = [
      for (final person in ref.watch(peopleProvider).value ?? const <Person>[])
        if (person.id != except && !person.hidden) person,
    ];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          ),
          if (offerNew)
            ListTile(
              leading: const CircleAvatar(
                radius: 24,
                child: Icon(Icons.person_add_alt),
              ),
              title: const Text('New name'),
              onTap: () =>
                  Navigator.of(context).pop((person: null, name: null)),
            ),
          if (people.isEmpty && !offerNew)
            const ListTile(title: Text('There is nobody else yet.')),
          for (final person in people)
            ListTile(
              leading: ClipOval(
                child: SizedBox.square(
                  dimension: 48,
                  child: FacePicture(
                    asset: person.cover?.asset,
                    box: person.cover?.box,
                  ),
                ),
              ),
              title: Text(person.hasName ? person.name : 'No name'),
              subtitle: Text(person.detail),
              onTap: () =>
                  Navigator.of(context).pop((person: person, name: null)),
            ),
        ],
      ),
    );
  }
}
