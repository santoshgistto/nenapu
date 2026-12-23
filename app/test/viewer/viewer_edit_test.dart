import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/backup/uploader.dart';
import 'package:nenapu/src/library/timeline_controller.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/viewer/viewer_screen.dart';
import 'package:nenapu_media/nenapu_media.dart';

import '../backup/backup_fakes.dart';
import '../editing/pictures.dart';
import '../fake_server.dart';
import '../signed_in.dart';

/// Stands in for the editor: two buttons, and the last message shown.
class _FakeEditor extends StatefulWidget {
  const _FakeEditor({required this.photo, required this.onSave});

  final Uint8List photo;
  final SaveEditedPhoto onSave;

  @override
  State<_FakeEditor> createState() => _FakeEditorState();
}

class _FakeEditorState extends State<_FakeEditor> {
  String _message = 'editing ';

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        Text(_message),
        TextButton(
          onPressed: () async {
            final problem = await widget.onSave(jpeg(30, 20));
            if (!context.mounted) return;
            if (problem == null) return Navigator.of(context).pop(true);
            setState(() => _message = problem);
          },
          child: const Text('fake save'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('fake close'),
        ),
      ],
    ),
  );
}

void main() {
  late FakeServer server;
  late FakeUploader uploader;
  late FakeLibrary library;
  late MemoryBackupStore store;

  setUp(() {
    server = FakeServer()
      ..fileBytes = jpeg(40, 30)
      ..assets.addAll([
        FakeServer.assetJson('a1', takenAt: '2024-03-03 10:00:00.000Z'),
        FakeServer.assetJson(
          'v2',
          kind: 'video',
          takenAt: '2024-03-02 10:00:00.000Z',
        ),
      ]);
    library = FakeLibrary();
    store = MemoryBackupStore();
    // Stores what it is sent, as the real server would.
    uploader = FakeUploader()
      ..answer = (job) {
        final count = uploader.jobs.length;
        final id = count == 1 ? 'edited' : 'edited$count';
        server.assets.insert(
          0,
          FakeServer.assetJson(
            id,
            takenAt: job.takenAt!.toIso8601String(),
            created: '2026-12-23 08:00:0$count.000Z',
          )..['sha256'] = job.sha256,
        );
        return UploadCreated(id);
      };
  });

  Future<ProviderContainer> open(
    WidgetTester t,
    String id, {
    bool supported = true,
  }) async {
    final container = await pumpSignedInApp(
      t,
      server,
      overrides: [
        ...backupOverrides(
          library: library,
          uploader: uploader,
          store: store,
          supported: supported,
        ),
        photoEditorBuilderProvider.overrideWithValue(
          (context, photo, onSave) => _FakeEditor(photo: photo, onSave: onSave),
        ),
      ],
    );
    container.read(routerProvider).push(Routes.asset(id));
    await t.pumpAndSettle();
    return container;
  }

  /// Real files and decoding need real time between frames.
  Future<void> tapAndWait(WidgetTester t, Finder finder, Finder until) async {
    await t.tap(finder);
    for (var i = 0; i < 100 && until.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  final edit = find.byTooltip('Edit');
  Finder page(String id) => find.byKey(ValueKey('viewer-page-$id'));

  testWidgets('photos can be edited, videos cannot', (t) async {
    await open(t, 'a1');
    expect(edit, findsOneWidget);
    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(page('v2'), findsOneWidget);
    expect(edit, findsNothing);
  });

  testWidgets('there is no editing where there is no backup', (t) async {
    await open(t, 'a1', supported: false);
    expect(edit, findsNothing);
  });

  testWidgets('a saved edit is shown, with the original one swipe on', (
    t,
  ) async {
    final container = await open(t, 'a1');
    await tapAndWait(t, edit, find.text('fake save'));
    await tapAndWait(t, find.text('fake save'), page('edited'));

    expect(find.text('Saved to Nenapu.'), findsOneWidget);
    expect(page('edited'), findsOneWidget);
    expect(library.saved, isEmpty, reason: 'the original is not on the phone');
    expect(
      container
          .read(timelineControllerProvider)
          .requireValue
          .assets
          .map((a) => a.id),
      ['edited', 'a1', 'v2'],
    );

    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await t.pumpAndSettle();
    expect(page('a1'), findsOneWidget);
  });

  testWidgets('editing an edit saves to the phone again', (t) async {
    final photo = jpeg(40, 30);
    final sha = sha256.convert(photo).toString();
    server.assets.first['sha256'] = sha;
    library
      ..add('local1')
      ..saved['local1'] = photo;
    await store.addPending(['local1']);
    await store.update(
      BackupItem(localId: 'local1', sha256: sha, state: BackupState.done),
    );
    const both = 'Saved to Nenapu and this phone.';

    await open(t, 'a1');
    await tapAndWait(t, edit, find.text('fake save'));
    await tapAndWait(t, find.text('fake save'), page('edited'));
    expect(find.text(both), findsOneWidget);

    await tapAndWait(t, edit, find.text('fake save'));
    await tapAndWait(t, find.text('fake save'), page('edited2'));
    expect(find.text(both), findsOneWidget);
    expect(library.saved, hasLength(3));
  });

  testWidgets('a failed save keeps the editor open; closing changes nothing', (
    t,
  ) async {
    uploader.answer = (_) => const UploadRetryable('x');
    await open(t, 'a1');
    await tapAndWait(t, edit, find.text('fake save'));
    const problem =
        "Couldn't save to Nenapu. Your edits are still here. Try again.";
    await tapAndWait(t, find.text('fake save'), find.text(problem));
    expect(find.text(problem), findsOneWidget);

    await t.tap(find.text('fake close'));
    await t.pumpAndSettle();
    expect(page('a1'), findsOneWidget);
    expect(find.textContaining('Saved'), findsNothing);
  });

  testWidgets('a photo this phone cannot open says so', (t) async {
    server.fileBytes = [1, 2, 3];
    await open(t, 'a1');
    const problem = "This photo can't be edited here.";
    await tapAndWait(t, edit, find.text(problem));
    expect(find.text(problem), findsOneWidget);
    expect(find.text('fake save'), findsNothing);
  });

  testWidgets('a photo that cannot be fetched says so', (t) async {
    await open(t, 'a1');
    server.reachable = false;
    const problem = "Couldn't open this photo. Try again.";
    await tapAndWait(t, edit, find.text(problem));
    expect(find.text(problem), findsOneWidget);
    expect(edit, findsOneWidget, reason: 'it can be tried again');
  });

  testWidgets('leaving while the photo loads opens nothing', (t) async {
    await open(t, 'a1');
    await t.tap(edit);
    await t.pump();
    await t.tap(find.byTooltip('Back'));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await t.pumpAndSettle();
    expect(find.text('fake save'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('swiping on while the photo loads opens nothing', (t) async {
    await open(t, 'a1');
    await t.tap(edit);
    await t.pump();
    await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    // The swipe finishes before the photo arrives.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 20; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(page('v2'), findsOneWidget);
    expect(find.text('fake save'), findsNothing);
  });

  test('says where an edit was saved', () {
    expect(
      savedMessage(toPhone: true, phoneCopyFailed: false),
      'Saved to Nenapu and this phone.',
    );
    expect(
      savedMessage(toPhone: true, phoneCopyFailed: true),
      "Saved to Nenapu. Couldn't save a copy to this phone.",
    );
    expect(
      savedMessage(toPhone: false, phoneCopyFailed: false),
      'Saved to Nenapu.',
    );
  });
}
