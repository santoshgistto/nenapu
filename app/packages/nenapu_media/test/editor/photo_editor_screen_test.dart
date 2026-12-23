import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_media/nenapu_media.dart' show photoForEditing;
import 'package:nenapu_media/src/editor/photo_editor_screen.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

import 'pictures.dart';

/// The editor opened from a page, as the app opens it.
class _Opened {
  final editorKey = GlobalKey<ProImageEditorState>();
  final saved = <Uint8List>[];

  /// What saving answers: null when it worked, or a message.
  String? answer;

  bool closed = false;
  bool? result;

  ProImageEditorState get editor => editorKey.currentState!;

  void edit() => editor.addLayer(TextLayer(text: 'hi'));
}

/// Lets real work (decoding, drawing, encoding) and frames both happen
/// until [done], or gives up after a while.
Future<void> _settle(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 150 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
  }
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await t.pump(const Duration(milliseconds: 150));
  }
}

Future<_Opened> _open(WidgetTester t, Uint8List photo) async {
  final opened = _Opened();
  await t.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            opened.result = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                builder: (_) => PhotoEditorScreen(
                  photo: photo,
                  editorKey: opened.editorKey,
                  onSave: (jpeg) async {
                    opened.saved.add(jpeg);
                    return opened.answer;
                  },
                ),
              ),
            );
            opened.closed = true;
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await _settle(t, () => opened.editorKey.currentState != null);
  return opened;
}

/// Runs [body] where real time passes, which drawing a picture needs.
void _testEditor(String name, Future<void> Function(WidgetTester t) body) {
  testWidgets(name, (t) async {
    await t.runAsync(() => body(t));
    await t.pumpWidget(const SizedBox());
  });
}

void main() {
  _testEditor('offers crop, light, filters, drawing and text only', (t) async {
    final opened = await _open(t, jpeg(400, 300));
    expect(opened.editor.configs.mainEditor.tools, [
      SubEditorMode.cropRotate,
      SubEditorMode.tune,
      SubEditorMode.filter,
      SubEditorMode.paint,
      SubEditorMode.text,
    ]);
  });

  _testEditor('an edited photo keeps its full size', (t) async {
    final opened = await _open(t, jpeg(4000, 3000));
    opened.edit();
    opened.editor.doneEditing();
    await _settle(t, () => opened.closed);

    expect(opened.saved, hasLength(1));
    final out = img.decodeJpg(opened.saved.single)!;
    expect((out.width, out.height), (4000, 3000));
    expect(opened.result, isTrue);
  });

  _testEditor('a tall photo is not enlarged on a phone screen', (t) async {
    t.view
      ..physicalSize = const Size(1080, 2340)
      ..devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final photo = (await photoForEditing(jpeg(1000, 9000)))!;
    final opened = await _open(t, photo);
    opened.edit();
    opened.editor.doneEditing();
    await _settle(t, () => opened.closed);

    final out = img.decodeJpg(opened.saved.single)!;
    expect(out.height, inInclusiveRange(8190, 8193));
    expect(out.width, inInclusiveRange(909, 911));
  });

  _testEditor('done with no edits closes and saves nothing', (t) async {
    final opened = await _open(t, jpeg(400, 300));
    opened.editor.doneEditing();
    await _settle(t, () => opened.closed);

    expect(opened.result, isFalse);
    expect(opened.saved, isEmpty);
  });

  _testEditor('a failed save shows why and keeps the edits', (t) async {
    final opened = await _open(t, jpeg(400, 300));
    opened.answer = "Couldn't save to Nenapu.";
    opened.edit();
    opened.editor.doneEditing();
    await _settle(t, () => opened.saved.isNotEmpty);

    expect(find.text("Couldn't save to Nenapu."), findsOneWidget);
    await t.tap(find.text('OK'));
    await _settle(t, () => true);
    expect(opened.closed, isFalse);
    expect(opened.editor.activeLayers, hasLength(1));

    // The same edits can be saved once the cause is gone.
    opened.answer = null;
    opened.editor.doneEditing();
    await _settle(t, () => opened.closed);
    expect(opened.result, isTrue);
    expect(opened.saved, hasLength(2));
    expect(opened.saved.first, opened.saved.last, reason: 'the same file');
  });

  _testEditor('closing after a failed save does not count as saved', (t) async {
    final opened = await _open(t, jpeg(400, 300));
    opened.answer = 'No.';
    opened.edit();
    opened.editor.doneEditing();
    await _settle(t, () => opened.saved.isNotEmpty);
    await t.tap(find.text('OK'));
    await _settle(t, () => true);

    opened.editor.closeEditor();
    await _settle(t, () => true);
    // The editor asks before dropping edits.
    await t.tap(find.text('OK'));
    await _settle(t, () => opened.closed);
    expect(opened.closed, isTrue);
    expect(opened.result, isFalse);
  });

  testWidgets('a picture that could not be drawn is not saved', (t) async {
    var saves = 0;
    final message = await saveEditedPhoto(Uint8List(0), (jpeg) async {
      saves++;
      return null;
    });
    expect(saves, 0);
    expect(message, "Couldn't save this edit. Try again.");
  });

  testWidgets('an error while saving becomes a message', (t) async {
    final message = await saveEditedPhoto(
      jpeg(4, 3),
      (jpeg) => throw StateError('disk full'),
    );
    expect(message, "Couldn't save this edit. Try again.");
  });
}
