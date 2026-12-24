import 'package:material_ui/material_ui.dart';

import '../auth/auth_page.dart' show shortestPassword;

/// A dialog with some fields and one button. It stays open, and says
/// what is wrong, until [onSubmit] returns null.
class FormDialog extends StatefulWidget {
  const FormDialog({
    super.key,
    required this.title,
    this.text,
    required this.fields,
    required this.action,
    required this.onSubmit,
    this.ready,
  });

  final String title;
  final String? text;
  final List<Widget> fields;
  final String action;
  final Future<String?> Function() onSubmit;

  /// When given, the button works only while this holds.
  final ValueNotifier<bool>? ready;

  @override
  State<FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<FormDialog> {
  final _form = GlobalKey<FormState>();
  late final _ready = widget.ready ?? ValueNotifier(true);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    if (widget.ready == null) _ready.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_ready.value || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit();
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: SizedBox(
          width: 400,
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.text case final text?) ...[
                  Text(text),
                  const SizedBox(height: 16),
                ],
                for (final (index, field) in widget.fields.indexed) ...[
                  if (index > 0) const SizedBox(height: 12),
                  field,
                ],
                if (_error case final error?) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ValueListenableBuilder(
            valueListenable: _ready,
            builder: (context, ready, _) => FilledButton(
              onPressed: _busy || !ready ? null : _submit,
              child: Text(widget.action),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens [dialog] and returns whether it was completed.
Future<bool> showFormDialog(BuildContext context, FormDialog dialog) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => dialog,
    ) ??
    false;

/// A field for a password that is being chosen.
InputDecoration newPasswordDecoration(String label) => InputDecoration(
  labelText: label,
  helperText: 'At least $shortestPassword characters',
);
