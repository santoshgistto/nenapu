/// The version of this app, given when it is built; see the workflows.
const appVersion = String.fromEnvironment(
  'NENAPU_VERSION',
  defaultValue: 'development',
);

/// Which servers this app works with: those that have the same number, in
/// server/internal/version/version.go.
///
/// It goes up by one with every change after which an app and a server of
/// before and after do not work together.
const fit = 1;

/// Whether the app and the server fit together.
enum Fitting {
  fits,

  /// The app is older than its server.
  appIsOld,

  /// The server is older than the app.
  serverIsOld;

  /// For a server that says [theirs]; null is one from before there was a
  /// number.
  static Fitting of(int? theirs) => switch (theirs) {
    fit => fits,
    final int number when number > fit => appIsOld,
    _ => serverIsOld,
  };
}
