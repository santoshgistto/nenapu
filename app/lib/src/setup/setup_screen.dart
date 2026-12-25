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

  /// First the server, then the account.
  bool _aboutServer = true;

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

  String get _address => _pageServer.isEmpty ? _server.text : _pageServer;

  /// Goes on to the account, once the server is known to be a new one.
  Future<String?> _next() async {
    if (_pageServer.isEmpty) {
      try {
        await ref
            .read(authControllerProvider.notifier)
            .checkNewServer(_address);
      } on ServerCheckFailure catch (failure) {
        return describeServerFailure(failure);
      } on SetupFailure catch (failure) {
        return _describe(failure);
      }
      if (!mounted) return null;
    }
    setState(() => _aboutServer = false);
    return null;
  }

  void _back() {
    setState(() => _aboutServer = true);
    _page.currentState?.clearError();
  }

  Future<String?> _submit() async {
    try {
      await ref
          .read(authControllerProvider.notifier)
          .setUp(
            serverUrl: _address,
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
      // Back to where the code is.
      if (mounted &&
          (failure == SetupFailure.wrongCode ||
              failure == SetupFailure.tooManyTries)) {
        setState(() => _aboutServer = true);
      }
      return _describe(failure);
    } on Object {
      return _describe(SetupFailure.failed);
    }
  }

  static String _describe(SetupFailure failure) => switch (failure) {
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _aboutServer,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: _aboutServer ? _serverStep(context) : _accountStep(),
  );

  Widget _serverStep(BuildContext context) => AuthPage(
    key: _page,
    step: 'Step 1 of 2',
    title: 'Set up your server',
    intro: 'It shows a setup code in its terminal when it starts.',
    fields: [
      if (_pageServer.isEmpty)
        ServerAddressField(key: const ValueKey('server'), controller: _server),
      TextFormField(
        key: const ValueKey('code'),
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
        key: const ValueKey('server-name'),
        controller: _serverName,
        decoration: const InputDecoration(
          labelText: 'Server name',
          hintText: 'Home photos',
        ),
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        validator: notBlank('Give your server a name.'),
        onFieldSubmitted: (_) => _page.currentState?.submit(),
      ),
    ],
    action: 'Next',
    onSubmit: _next,
    other: TextButton(
      onPressed: () => context.go(Routes.signIn),
      child: const Text('Sign in instead'),
    ),
  );

  Widget _accountStep() => AuthPage(
    key: _page,
    step: 'Step 2 of 2',
    title: 'Create your account',
    intro: 'You will be the admin, who can add other people later.',
    fields: [
      TextFormField(
        key: const ValueKey('name'),
        controller: _name,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Your name'),
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        validator: notBlank('Enter your name.'),
      ),
      EmailField(key: const ValueKey('email'), controller: _email),
      TextFormField(
        key: const ValueKey('password'),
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
    other: TextButton(onPressed: _back, child: const Text('Back')),
  );
}
