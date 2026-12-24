import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ui/nenapu_ui.dart';

import '../api/server_url.dart';
import 'auth_controller.dart';

/// What the server address field starts with.
///
/// A gallery that the server itself served already knows its server:
/// the address the page came from. A development build is served by
/// Flutter's own tool, whose address is not a Nenapu server.
String initialServerAddress({
  required bool isWeb,
  required bool isRelease,
  required Uri base,
}) {
  if (!isWeb || !isRelease) return '';
  if (base.scheme != 'http' && base.scheme != 'https') return '';
  return base.origin;
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _server = TextEditingController(
    text: initialServerAddress(
      isWeb: kIsWeb,
      isRelease: kReleaseMode,
      base: Uri.base,
    ),
  );
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _server.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    String? error;
    try {
      await ref
          .read(authControllerProvider.notifier)
          .signIn(
            serverUrl: _server.text,
            email: _email.text,
            password: _password.text,
          );
    } on ServerCheckFailure catch (failure) {
      error = switch (failure) {
        ServerCheckFailure.unreachable =>
          "Can't reach that address. Check it and that the server is on.",
        ServerCheckFailure.notNenapu => "That address isn't a Nenapu server.",
        ServerCheckFailure.insecureNotAllowed =>
          'Use https for servers outside your home network.',
      };
    } on InvalidCredentials {
      error = 'Wrong email or password.';
    } on Object {
      error = "Couldn't sign in. Try again.";
    }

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
                      if (MediaQuery.sizeOf(context).height >= 720) ...[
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
                      Text(
                        'Sign in to Nenapu',
                        style: theme.textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Use the account your server admin created for you.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 32),
                      TextFormField(
                        controller: _server,
                        decoration: const InputDecoration(
                          labelText: 'Server address',
                          hintText: 'photos.example.com',
                        ),
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.url],
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter your server address.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(labelText: 'Email'),
                        keyboardType: TextInputType.emailAddress,
                        autocorrect: false,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.username],
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter your email.'
                            : null,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _password,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                        ),
                        obscureText: true,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        onFieldSubmitted: (_) => _submit(),
                        validator: (value) => (value ?? '').isEmpty
                            ? 'Enter your password.'
                            : null,
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Sign in'),
                      ),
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
