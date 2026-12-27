import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/nenapu_client.dart';
import '../api/server_url.dart';
import '../router.dart';
import '../setup/setup_api.dart';
import 'auth_controller.dart';
import 'auth_page.dart';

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

/// The server that this page came from; empty in the phone app.
final pageServerProvider = Provider<String>(
  (ref) => initialServerAddress(
    isWeb: kIsWeb,
    isRelease: kReleaseMode,
    base: Uri.base,
  ),
);

/// Whether the server this page came from still has to be set up.
final pageServerNeedsSetupProvider = FutureProvider.autoDispose<bool>((
  ref,
) async {
  final server = ref.watch(pageServerProvider);
  if (server.isEmpty) return false;
  return setupNeeded(
    NenapuClient(
      server,
      httpClientFactory: ref.watch(httpClientFactoryProvider),
    ),
  );
}, retry: (_, _) => null);

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _page = GlobalKey<AuthPageState>();
  late final _server = TextEditingController(
    text: ref.read(pageServerProvider),
  );
  final _email = TextEditingController();
  final _password = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (_server.text.isNotEmpty) _setUpFirst().ignore();
  }

  @override
  void dispose() {
    _server.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Nobody can sign in to a server that is not set up.
  Future<void> _setUpFirst() async {
    if (!await ref.read(pageServerNeedsSetupProvider.future) || !mounted) {
      return;
    }
    context.go(Routes.setup);
  }

  Future<String?> _submit() async {
    try {
      await ref
          .read(authControllerProvider.notifier)
          .signIn(
            serverUrl: _server.text,
            email: _email.text,
            password: _password.text,
          );
      return null;
    } on ServerCheckFailure catch (failure) {
      return describeServerFailure(failure);
    } on TooManyTries {
      return 'Too many wrong passwords. Wait a few minutes, then try again.';
    } on InvalidCredentials {
      return 'Wrong email or password.';
    } on AccountTurnedOff {
      return "This account is turned off. Ask your server's admin.";
    } on ServerNeedsSetup catch (needed) {
      if (mounted) {
        context.go(
          Uri(
            path: Routes.setup,
            queryParameters: {'server': needed.serverUrl},
          ).toString(),
        );
      }
      return null;
    } on Object {
      return "Couldn't sign in. Try again.";
    }
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    key: _page,
    napiOnPhone: true,
    title: 'Sign in to Nenapu',
    intro: 'Use the account your server admin created for you.',
    fields: [
      ServerAddressField(controller: _server),
      EmailField(controller: _email),
      TextFormField(
        controller: _password,
        decoration: const InputDecoration(labelText: 'Password'),
        obscureText: true,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.password],
        onFieldSubmitted: (_) => _page.currentState?.submit(),
        validator: (value) =>
            (value ?? '').isEmpty ? 'Enter your password.' : null,
      ),
    ],
    action: 'Sign in',
    onSubmit: _submit,
    // The gallery knows whether its server needs it.
    other: ref.watch(pageServerProvider).isNotEmpty
        ? null
        : TextButton(
            onPressed: () => context.go(Routes.setup),
            child: const Text('Set up a new server'),
          ),
  );
}
