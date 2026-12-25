import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import 'face_picture.dart';
import 'person.dart';
import 'questions.dart';

/// "Same person?": one question at a time, or nothing.
class QuestionCard extends ConsumerWidget {
  const QuestionCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final question = ref.watch(questionsProvider).value?.firstOrNull;
    if (question == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final person = question.person, other = question.other;

    Future<void> answer(bool same) async {
      final saved = await ref
          .read(questionsProvider.notifier)
          .answer(question, same: same);
      if (saved || !context.mounted) return;
      showNotice(context, "Couldn't save the answer. Try again.");
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        photoMargin,
        photoMargin,
        photoMargin,
        0,
      ),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Material(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(NenapuCorners.card),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.hasName && other == null
                        ? 'Is this ${person.name}?'
                        : 'Same person?',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _Face(place: person.cover, name: person.name),
                      _Face(
                        place: question.face ?? other?.cover,
                        name: other?.name ?? '',
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          FilledButton.tonal(
                            onPressed: () => answer(false),
                            child: const Text('No'),
                          ),
                          FilledButton(
                            onPressed: () => answer(true),
                            child: const Text('Yes'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Face extends StatelessWidget {
  const _Face({required this.place, required this.name});

  final FacePlace? place;
  final String name;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: name.isEmpty ? 'No name' : name,
    excludeSemantics: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: 80,
            child: FacePicture(asset: place?.asset, box: place?.box),
          ),
        ),
        if (name.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 96),
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
    ),
  );
}
