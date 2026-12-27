import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../accounts/copy_text.dart';
import 'problem_log.dart';
import 'problem_text.dart';

/// Hands a text to another app. Overridden in tests.
final shareTextProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (text) async => SharePlus.instance.share(
        ShareParams(text: text, subject: 'A problem with Nenapu'),
      ),
);

/// Shows what a report of a problem would say, to share or not.
class ProblemScreen extends ConsumerWidget {
  const ProblemScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(problemTextProvider);
    final text = report.hasError
        ? withoutPrivate('No report: ${report.error}')
        : report.value;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Report a problem')),
      body: PageColumn(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Text(
              'This says which versions you use, how your backup is doing, '
              'and which errors there were. It has no photos, names, file '
              'names, searches or addresses. Nothing is sent by itself: read '
              'it, share it with whoever helps you, and add what you did and '
              'what happened.',
            ),
          ),
          if (text == null)
            const NapiLoading()
          else ...[
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(text, style: theme.textTheme.bodySmall),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => ref.read(shareTextProvider)(text).ignore(),
                    child: const Text('Share'),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final done = await copyText(text);
                      if (context.mounted) {
                        showNotice(context, done ? 'Copied' : "Couldn't copy");
                      }
                    },
                    child: const Text('Copy'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
