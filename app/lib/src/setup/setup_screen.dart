import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/server_url.dart';
import '../auth/auth_controller.dart';
import '../auth/auth_page.dart';
import '../auth/sign_in_screen.dart';
import '../router.dart';
import 'setup_api.dart';

/// Sets up a new server: gives it a name and makes the first account.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key, this.code = '', this.serverAddress = ''});

  /// From the link the server shows when it starts.
  final String code;

  /// The server someone tried to sign in to.
  final String serverAddress;

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _page = GlobalKey<AuthPageState>();

  /// In the gallery, the server the page came from.
  late final _pageServer = ref.read(pageServerProvider);
  late final _server = TextEditingController(text: widget.serverAddress);
  late final _code = TextEditingController(text: widget.code);
  final _serverName = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (_pageServer.isNotEmpty) _leaveWhenDone().ignore();
  }

  @override
  void dispose() {
    for (final field in [
      _server,
      _code,
      _serverName,
      _name,
      _email,
      _password,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  /// An old link leads to signing in.
  Future<void> _leaveWhenDone() async {
    if (await ref.read(pageServerNeedsSetupProvider.future) || !mounted) return;
    context.go(Routes.signIn);
  }

  Future<String?> _submit() async {
    try {
      await ref
          .read(authControllerProvider.notifier)
          .setUp(
            serverUrl: _pageServer.isEmpty ? _server.text : _pageServer,
            server: NewServer(
              code: _code.text,
              serverName: _serverName.text,
              name: _name.text,
              email: _email.text,
              password: _password.text,
            ),
          );
      return null;
    } on ServerCheckFailure catch (failure) {
      return describeServerFailure(failure);
    } on SetupFailure catch (failure) {
      return switch (failure) {
        SetupFailure.wrongCode =>
          "That code isn't right. It changes each time the server starts.",
        SetupFailure.tooManyTries =>
          'Too many wrong codes. Wait a minute and try again.',
        SetupFailure.alreadySetUp =>
          'This server is already set up. Sign in instead.',
        SetupFailure.invalid =>
          'The server did not accept that. Check the email and password.',
        SetupFailure.failed => "Couldn't set up the server. Try again.",
      };
    } on Object {
      return "Couldn't set up the server. Try again.";
    }
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    key: _page,
    title: 'Set up Nenapu',
    intro:
        'Your server shows a setup code when it starts. '
        'The account you make here is its admin.',
    fields: [
      if (_pageServer.isEmpty) ServerAddressField(controller: _server),
      TextFormField(
        controller: _code,
        decoration: const InputDecoration(
          labelText: 'Setup code',
          hintText: 'XXXX-XXXX',
        ),
        autocorrect: false,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.next,
        validator: notBlank('Enter the code your server shows.'),
      ),
      TextFormField(
        controller: _serverName,
        decoration: const InputDecoration(
          labelText: 'Server name',
          hintText: 'Home photos',
        ),
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        validator: notBlank('Give your server a name.'),
      ),
      TextFormField(
        controller: _name,
        decoration: const InputDecoration(labelText: 'Your name'),
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        validator: notBlank('Enter your name.'),
      ),
      EmailField(controller: _email),
      TextFormField(
        controller: _password,
        decoration: const InputDecoration(
          labelText: 'Password',
          helperText: 'At least $shortestPassword characters',
        ),
        obscureText: true,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.newPassword],
        validator: checkNewPassword,
        onFieldSubmitted: (_) => _page.currentState?.submit(),
      ),
    ],
    action: 'Create account',
    onSubmit: _submit,
    other: TextButton(
      onPressed: () => context.go(Routes.signIn),
      child: const Text('Sign in instead'),
    ),
  );
}
