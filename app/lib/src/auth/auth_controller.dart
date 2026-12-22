import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether somebody is signed in to a Nenapu server.
sealed class AuthState {
  const AuthState();
}

class SignedOut extends AuthState {
  const SignedOut();
}

class SignedIn extends AuthState {
  const SignedIn({required this.userId, required this.serverUrl});

  final String userId;
  final String serverUrl;
}

/// Holds the session. Signing in, signing out and restoring a saved
/// session are added with the sign-in screen.
class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() => const SignedOut();
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);
