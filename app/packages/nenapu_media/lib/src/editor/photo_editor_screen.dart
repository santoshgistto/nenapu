import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pro_image_editor/pro_image_editor.dart';

import 'photo_for_editing.dart';

/// Stores an edited photo. Answers null when it is stored, or a message
/// for the user when it is not.
typedef SaveEditedPhoto = Future<String?> Function(Uint8List jpeg);

/// More than a photo from [photoForEditing] ever needs, so the editor
/// never scales the result itself: its own limit is wrong for tall
/// photos and can enlarge them.
const _noLimit = 2.0 * maxEditSide;

const _failed = "Couldn't save this edit. Try again.";

/// Edits [photo], which comes from [photoForEditing], and hands the result, a full-size JPEG, to [onSave].
///
/// The route pops with true once the edit is stored, and with false
/// when it is closed without that. While [onSave] answers with a
/// message, the message is shown and the edits stay open.
class PhotoEditorScreen extends StatefulWidget {
  const PhotoEditorScreen({
    super.key,
    required this.photo,
    required this.onSave,
    @visibleForTesting this.editorKey,
  });

  final Uint8List photo;
  final SaveEditedPhoto onSave;
  final GlobalKey<ProImageEditorState>? editorKey;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  static const _configs = ProImageEditorConfigs(
    mainEditor: MainEditorConfigs(
      tools: [
        SubEditorMode.cropRotate,
        SubEditorMode.tune,
        SubEditorMode.filter,
        SubEditorMode.paint,
        SubEditorMode.text,
      ],
    ),
    imageGeneration: ImageGenerationConfigs(
      maxOutputSize: Size(_noLimit, _noLimit),
      jpegQuality: 95,
      allowEmptyEditingCompletion: false,
      // Otherwise the full-size photo is drawn again after every change,
      // and each of those is kept.
      enableBackgroundGeneration: false,
    ),
  );

  bool _saved = false;

  /// Why the last save did not work, until it has been shown.
  String? _problem;

  Future<void> _save(Uint8List jpeg) async {
    _problem = await saveEditedPhoto(jpeg, widget.onSave);
    _saved = _problem == null;
  }

  /// The editor calls this after every save as well as when it is closed.
  void _onClose() {
    if (!mounted) return;
    final problem = _problem;
    if (problem == null) {
      Navigator.of(context).pop(_saved);
      return;
    }
    _problem = null;
    // The editor takes its own progress dialog down after this returns.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _show(problem);
    });
  }

  void _show(String message) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ProImageEditor.memory(
      widget.photo,
      key: widget.editorKey,
      configs: _configs,
      callbacks: ProImageEditorCallbacks(
        onImageEditingComplete: _save,
        onCloseEditor: (_) => _onClose(),
      ),
    );
  }
}

/// Hands [jpeg] to [onSave], unless there is nothing in it: the editor
/// gives no bytes when it could not draw the result, for example for
/// lack of memory.
@visibleForTesting
Future<String?> saveEditedPhoto(Uint8List jpeg, SaveEditedPhoto onSave) async {
  if (jpeg.isEmpty) return _failed;
  try {
    return await onSave(jpeg);
  } on Object {
    return _failed;
  }
}
