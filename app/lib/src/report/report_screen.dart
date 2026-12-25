import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../backup/backup_screen.dart' show withThousands;
import '../indexing/index_controller.dart';
import 'report_controller.dart';
import 'report_page.dart';
import 'report_runner.dart';
import 'test_report.dart';

/// Tests Group people on this phone and makes a page to share.
class ReportScreen extends ConsumerWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Test report')),
    body: ref.watch(indexSupportedProvider)
        ? PageColumn(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _Body(state: ref.watch(reportControllerProvider)),
              ),
            ],
          )
        : const Center(child: Text('Runs from the Nenapu app on your phone')),
  );
}

class _Body extends ConsumerWidget {
  const _Body({required this.state});

  final ReportState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(reportControllerProvider.notifier);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const gap = SizedBox(height: 16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: switch (state) {
        ReportIdle(:final problem) => [
          Text(
            'Looks for faces in up to $testedPhotos of the photos on this '
            'phone, and shows how fast that is, what goes wrong, and how the '
            'faces would be grouped. It also measures memory, battery and '
            'heat.',
            style: theme.textTheme.bodyLarge,
          ),
          gap,
          Text(
            'Unplug the phone first, or the battery cannot be measured. The '
            'photos stay on the phone, and nothing is stored on your '
            'server.',
            style: quiet,
          ),
          if (problem != null) ...[
            gap,
            Text(problem, style: TextStyle(color: theme.colorScheme.error)),
          ],
          gap,
          FilledButton(
            onPressed: () => controller.start(),
            child: const Text('Start test'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => controller.start(long: true),
            child: Text('Start ${longTest.inMinutes}-minute test'),
          ),
          const SizedBox(height: 8),
          Text(
            'The first takes a few minutes. The longer one reads the photos '
            'again and again, which tells more about battery and heat.',
            style: quiet,
          ),
        ],
        ReportCharging(:final long) => [
          Text('The phone is charging', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Unplug it to measure the battery. Charging also warms the phone.',
          ),
          gap,
          FilledButton(
            onPressed: () => controller.start(long: long),
            child: const Text('Unplugged, start'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => controller.start(long: long, charging: true),
            child: const Text('Start without the battery'),
          ),
        ],
        ReportPreparing() => _working('Getting ready…', null, quiet),
        ReportRunning(:final done, :final total) => [
          ..._working(
            '${withThousands(done)} of ${withThousands(total)} photos',
            total == 0 ? null : done / total,
            quiet,
          ),
          gap,
          if (done > 0)
            OutlinedButton(
              onPressed: controller.finish,
              child: const Text('Finish now'),
            ),
        ],
        ReportRepeating(:final left) => [
          ..._working(
            'Battery and heat: '
            '${left.inMinutes == 0 ? 'less than a minute' : '${left.inMinutes + 1} minutes'} '
            'left',
            1 - left.inMilliseconds / longTest.inMilliseconds,
            quiet,
          ),
          gap,
          OutlinedButton(
            onPressed: controller.finish,
            child: const Text('Finish now'),
          ),
        ],
        ReportGrouping() => _working('Grouping the faces…', null, quiet),
        ReportReady(:final report) => [
          _Result(report: report),
          gap,
          FilledButton.icon(
            onPressed: () => _share(context, controller, report, faces: true),
            icon: const Icon(Icons.share_outlined),
            label: const Text('Share with faces'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _share(context, controller, report, faces: false),
            child: const Text('Share numbers only'),
          ),
          gap,
          Text(
            'The page with faces has pictures of the people in your photos. '
            'Send it only to somebody who may see them, and delete it '
            'afterwards.',
            style: quiet,
          ),
        ],
      },
    );
  }

  List<Widget> _working(String text, double? progress, TextStyle? quiet) => [
    Text(text),
    const SizedBox(height: 12),
    LinearProgressIndicator(value: progress),
    const SizedBox(height: 12),
    Text(
      'Keep this page open and the screen on. Leaving the page ends the test; '
      'another app pauses it.',
      style: quiet,
    ),
  ];

  Future<void> _share(
    BuildContext context,
    ReportController controller,
    TestReport report, {
    required bool faces,
  }) async {
    final shared = await controller.share(report, faces: faces);
    if (!shared && context.mounted) {
      showNotice(context, "The page couldn't be shared.");
    }
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.report});

  final TestReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final faces = report.read.fold(0, (sum, photo) => sum + photo.faces);
    final unread = report.photos.length - report.read.length;
    final chosen = report.levels?.where((level) => level.chosen).firstOrNull;
    final people = chosen?.people.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${duration(report.usual)} a photo',
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        for (final line in [
          '${withThousands(report.photos.length)} photos, ${facesIn(faces)}',
          'All ${withThousands(report.gallerySize)} photos on this phone: '
              'about ${duration(report.wholeGallery)}',
          if (report.highest((r) => r.memoryUsed) case final top?)
            'Memory: $top MB at most',
          'Battery: ${batteryUse(report)}',
          if (people != null)
            people == 1 ? '1 person' : '$people people'
          else
            'No groups: ${report.groupsProblem}',
          if (unread > 0) '$unread could not be read',
          if (!report.modelsRight)
            'The models do not read faces as they should on this phone.',
          if (report.stoppedBy != null) 'Stopped early: ${report.stoppedBy}',
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(line),
          ),
      ],
    );
  }
}
