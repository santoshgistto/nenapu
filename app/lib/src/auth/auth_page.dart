import 'package:material_ui/material_ui.dart';

import '../api/server_url.dart';
import 'entry_layout.dart';

/// The shortest password the server accepts.
const shortestPassword = 8;

/// Checks a password that is being chosen.
String? checkNewPassword(String? value) =>
    (value ?? '').length < shortestPassword
    ? 'Use at least $shortestPassword characters.'
    : null;

/// Returns a check that fails with [message] when nothing was typed.
FormFieldValidator<String> notBlank(String message) =>
    (value) => (value ?? '').trim().isEmpty ? message : null;

/// What to tell someone whose server address does not work.
String describeServerFailure(ServerCheckFailure failure) => switch (failure) {
  ServerCheckFailure.unreachable =>
    "Can't reach that address. Check it and that the server is on.",
  ServerCheckFailure.notNenapu => "That address isn't a Nenapu server.",
  ServerCheckFailure.insecureNotAllowed =>
    'Use https for servers outside your home network.',
  ServerCheckFailure.appIsOld =>
    'That server is newer than this app. Update the app first.',
  ServerCheckFailure.serverIsOld =>
    'That server is older than this app. Update the server first.',
};

/// A screen before the app opens: a title, some fields and one button.
class AuthPage extends StatefulWidget {
  const AuthPage({
    super.key,
    this.step,
    required this.title,
    required this.intro,
    required this.fields,
    required this.action,
    required this.onSubmit,
    this.other,
    this.napiOnPhone = false,
  });

  /// Such as "Step 1 of 2".
  final String? step;

  final String title;
  final String intro;
  final List<Widget> fields;

  /// The button's label.
  final String action;

  /// Called when every field is filled in well. Returns what went wrong,
  /// or null.
  final Future<String?> Function() onSubmit;

  /// Another way on, under the button.
  final Widget? other;

  /// Shows Napi on a phone too, where there is room.
  final bool napiOnPhone;

  @override
  State<AuthPage> createState() => AuthPageState();
}

class AuthPageState extends State<AuthPage> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  /// Drops what was said, such as when going a step back.
  void clearError() => setState(() => _error = null);

  Future<void> submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onSubmit();
    // On success the router has already replaced this screen.
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return EntryLayout(
      napiOnPhone: widget.napiOnPhone,
      child: Form(
        key: _form,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.step case final step?) ...[
                Text(
                  step,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Text(widget.title, style: theme.textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(
                widget.intro,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 32),
              for (final (index, field) in widget.fields.indexed) ...[
                if (index > 0) const SizedBox(height: 16),
                field,
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : submit,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(widget.action),
              ),
              if (widget.other case final other?) ...[
                const SizedBox(height: 8),
                Center(child: other),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The field for a server's address.
class ServerAddressField extends StatelessWidget {
  const ServerAddressField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: const InputDecoration(
      labelText: 'Server address',
      hintText: 'photos.example.com',
    ),
    keyboardType: TextInputType.url,
    autocorrect: false,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.url],
    validator: notBlank('Enter your server address.'),
  );
}

/// The field for an email address.
class EmailField extends StatelessWidget {
  const EmailField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    decoration: const InputDecoration(labelText: 'Email'),
    keyboardType: TextInputType.emailAddress,
    autocorrect: false,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.username],
    validator: notBlank('Enter your email.'),
  );
}
