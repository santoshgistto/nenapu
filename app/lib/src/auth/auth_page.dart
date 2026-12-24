import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/server_url.dart';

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
};

/// The layout of the screens before the app opens: the logo, a title,
/// some fields and one button.
class AuthPage extends StatefulWidget {
  const AuthPage({
    super.key,
    required this.title,
    required this.intro,
    required this.fields,
    required this.action,
    required this.onSubmit,
    this.other,
    this.prints = false,
  });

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

  /// Shows the three prints where there is room.
  final bool prints;

  @override
  State<AuthPage> createState() => AuthPageState();
}

class AuthPageState extends State<AuthPage> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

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
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Not where they would push the button out of view.
                      if (widget.prints &&
                          MediaQuery.sizeOf(context).height >= 720) ...[
                        const Prints(),
                        const SizedBox(height: 24),
                      ],
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Image.asset(
                          theme.brightness == Brightness.dark
                              ? 'assets/logo/wordmark_dark.png'
                              : 'assets/logo/wordmark.png',
                          width: 130,
                          height: 32,
                          semanticLabel: 'Nenapu',
                        ),
                      ),
                      const SizedBox(height: 12),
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
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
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
            ),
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
