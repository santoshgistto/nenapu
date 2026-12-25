import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:nenapu_media/nenapu_media.dart' show LocalPermission;
import 'package:pocketbase/pocketbase.dart' show ClientException;
import 'package:share_plus/share_plus.dart';

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../backup/backup_controller.dart';
import '../backup/backup_screen.dart' show withThousands;
import '../indexing/index_controller.dart';
import '../indexing/scan_controller.dart';
import '../people/people_controller.dart';
import 'phone.dart';
import 'report_page.dart';
import 'report_runner.dart';
import 'test_report.dart';

/// Small pictures of the faces in a photo, cut off the main thread.
final facePicturesProvider =
    Provider<Future<List<Uint8List>> Function(Uint8List, List<Rect4>)>(
      (ref) =>
          (encoded, boxes) => compute(facePictures, (encoded, boxes)),
    );

final referencePortraitProvider =
    Provider<Future<ReferencePortrait> Function()>(
      (ref) =>
          () async => ReferencePortrait.fromAssets(
            (await rootBundle.load('assets/report/portrait.jpg')).buffer
                .asUint8List(),
            await rootBundle.loadString('assets/report/portrait.json'),
          ),
    );

/// Hands a web page to the phone's share sheet.
final sharePageProvider = Provider<Future<void> Function(String, String)>(
  (ref) => (name, page) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(utf8.encode(page), mimeType: 'text/html')],
        fileNameOverrides: [name],
      ),
    );
  },
);

sealed class ReportState {
  const ReportState();
}

class ReportIdle extends ReportState {
  const ReportIdle([this.problem]);

  /// Why the last try gave nothing.
  final String? problem;
}

/// Asks whether to go on although the phone is charging.
class ReportCharging extends ReportState {
  const ReportCharging({required this.long});

  final bool long;
}

/// Waiting for the scans to pause, and loading the models.
class ReportPreparing extends ReportState {
  const ReportPreparing();
}

class ReportRunning extends ReportState {
  const ReportRunning(this.done, this.total);

  final int done;
  final int total;
}

/// In the long test, reading the photos once more.
class ReportRepeating extends ReportState {
  const ReportRepeating(this.left);

  final Duration left;
}

/// Finishing the last photo, or waiting for the server's groups.
class ReportGrouping extends ReportState {
  const ReportGrouping();
}

class ReportReady extends ReportState {
  const ReportReady(this.report);

  final TestReport report;
}

/// Lives as long as the page is open: leaving it ends the test.
final reportControllerProvider =
    NotifierProvider.autoDispose<ReportController, ReportState>(
      ReportController.new,
    );

class ReportController extends Notifier<ReportState> {
  ReportRunner? _runner;

  @override
  ReportState build() {
    // Kept for after the page has closed, when ref is gone.
    ref.onDispose(() => _runner?.cancel());
    return const ReportIdle();
  }

  /// Starts the test. While the phone is charging it asks first, unless
  /// [charging] says that is fine: the battery cannot be measured then.
  Future<void> start({bool long = false, bool charging = false}) async {
    if (state is! ReportIdle && state is! ReportCharging) return;
    state = const ReportPreparing();
    final opened = await ref.read(phoneProvider).read();
    if (!ref.mounted) return;
    if ((opened.charging ?? false) && !charging) {
      state = ReportCharging(long: long);
      return;
    }
    final held = ref.read(scansHeldProvider.notifier);
    final phone = ref.read(phoneProvider);
    final index = ref.read(indexControllerProvider.notifier);
    final faces = ref.read(faceScanProvider.notifier);
    held.set(true);
    try {
      await phone.keepAwake(true);
      // Both have finished their photo and given their memory back.
      await index.evaluate();
      await faces.evaluate();
      if (!ref.mounted) return;
      final next = await _make(phone, opened, long: long);
      if (ref.mounted) state = next;
    } on Object catch (e) {
      // Shown as it is: on a phone there is no log to look at.
      if (ref.mounted) state = ReportIdle('The test stopped: $e');
    } finally {
      _runner = null;
      await phone.keepAwake(false);
      if (held.ref.mounted) held.set(false);
    }
  }

  Future<ReportState> _make(
    Phone phone,
    PhoneReading opened, {
    required bool long,
  }) async {
    final library = ref.read(localLibraryProvider);
    final models = ref.read(faceModelSourceProvider);
    final scan = ref.read(faceScanProvider);
    if (await library.permission() == LocalPermission.denied) {
      return const ReportIdle('Nenapu may not look at your photos.');
    }
    if (!await models.downloaded()) {
      return const ReportIdle(
        'The models are not on this phone yet. Leave "Group people" on until '
        'they have been downloaded.',
      );
    }
    if (!ref.mounted) return const ReportIdle();
    final runner = _runner = ReportRunner(
      library: library,
      load: models.load,
      phone: phone,
      opened: opened,
      atLeast: long ? longTest : null,
      portrait: ref.read(referencePortraitProvider),
      group: _group,
      cut: ref.read(facePicturesProvider),
      scan:
          '${withThousands(scan.indexed)} of ${withThousands(scan.total)} '
          'photos, ${withThousands(scan.skipped)} left out',
    );
    final report = await runner.run(
      onProgress: (done, total) {
        if (ref.mounted && state is! ReportGrouping) {
          state = ReportRunning(done, total);
        }
      },
      onRepeating: (left) {
        if (ref.mounted && state is! ReportGrouping) {
          state = ReportRepeating(left);
        }
      },
      onGrouping: () {
        if (ref.mounted) state = const ReportGrouping();
      },
    );
    if (report == null) return const ReportIdle();
    if (report.photos.isEmpty) {
      return const ReportIdle('There are no photos on this phone to test.');
    }
    return ReportReady(report);
  }

  /// Makes the report from the photos so far.
  void finish() {
    if (state is! ReportRunning && state is! ReportRepeating) return;
    _runner?.finish();
    state = const ReportGrouping();
  }

  Future<List<TriedLevel>?> _group(List<List<FoundFace>> photos) async {
    final client = ref.read(nenapuClientProvider);
    if (client == null) throw const Unauthorized();
    try {
      final body = await client.guard(
        () => client.pb.send<dynamic>(
          '/api/nenapu/faces/try',
          method: 'POST',
          body: {
            'model_id': ModelCatalog.faceModelId,
            'photos': [
              for (final photo in photos)
                [
                  for (final face in photo)
                    {
                      'pixels': face.pixels,
                      'score': face.score,
                      'vector': encodeVector(
                        face.vector,
                        length: faceVectorLength,
                      ),
                    },
                ],
            ],
          },
        ),
      );
      if (body is! Map<String, dynamic>) return null;
      return [
        for (final level in body['levels'] as List)
          TriedLevel.fromJson(level as Map<String, dynamic>),
      ];
    } on ClientException catch (e) {
      if (e.statusCode == 404 || e.statusCode == 405) return null;
      rethrow;
    }
  }

  /// Opens the share sheet with the report as a web page. False when that
  /// did not work.
  Future<bool> share(TestReport report, {required bool faces}) async {
    try {
      await ref.read(sharePageProvider)(
        faces ? 'nenapu-test-report.html' : 'nenapu-test-numbers.html',
        reportPage(report, faces: faces),
      );
      return true;
    } on Object {
      return false;
    }
  }
}
