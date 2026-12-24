import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../api/server_url.dart';
import 'auth_controller.dart';
import 'auth_page.dart';

/// Shown after signing in with a password an admin gave out, until the
/// person has chosen their own.
class NewPasswordScreen extends ConsumerStatefulWidget {
  const NewPasswordScreen({super.key});

  @override
  ConsumerState<NewPasswordScreen> createState() => _NewPasswordScreenState();
}

class _NewPasswordScreenState extends ConsumerState<NewPasswordScreen> {
  final _page = GlobalKey<AuthPageState>();
  final _temporary = TextEditingController();
  final _chosen = TextEditingController();

  /// Kept while this screen makes way for the app.
  late final _asksForTemporary = switch (ref.read(authControllerProvider)) {
    MustChoosePassword(:final asksForTemporary) => asksForTemporary,
    _ => false,
  };

  @override
  void dispose() {
    _temporary.dispose();
    _chosen.dispose();
    super.dispose();
  }

  Future<String?> _submit() async {
    try {
      if (_asksForTemporary && _temporary.text == _chosen.text) {
        return _sameAgain;
      }
      await ref
          .read(authControllerProvider.notifier)
          .choosePassword(
            _chosen.text,
            temporary: _asksForTemporary ? _temporary.text : null,
          );
      return null;
    } on ServerCheckFailure catch (failure) {
      return describeServerFailure(failure);
    } on WrongTemporaryPassword {
      return "The temporary password isn't right.";
    } on SamePassword {
      return _sameAgain;
    } on Object {
      return "Couldn't save the password. Try again.";
    }
  }

  static const _sameAgain = 'Choose a password other than the temporary one.';

  @override
  Widget build(BuildContext context) => AuthPage(
    key: _page,
    title: 'Choose your password',
    intro:
        'You signed in with a temporary password. '
        'Choose one that only you know.',
    fields: [
      if (_asksForTemporary)
        TextFormField(
          controller: _temporary,
          decoration: const InputDecoration(labelText: 'Temporary password'),
          obscureText: true,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.password],
          validator: notBlank('Enter the temporary password.'),
        ),
      TextFormField(
        controller: _chosen,
        decoration: const InputDecoration(
          labelText: 'New password',
          helperText: 'At least $shortestPassword characters',
        ),
        obscureText: true,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.newPassword],
        validator: checkNewPassword,
        onFieldSubmitted: (_) => _page.currentState?.submit(),
      ),
    ],
    action: 'Save',
    onSubmit: _submit,
    other: TextButton(
      onPressed: () => ref.read(authControllerProvider.notifier).signOut(),
      child: const Text('Sign out'),
    ),
  );
}
