/// Arranges for backup to run while the app is closed.
abstract class BackgroundScheduler {
  /// Asks the phone to run the background backup regularly, and when new
  /// photos appear. With [unmeteredOnly] it runs only on Wi-Fi.
  Future<void> schedule({required bool unmeteredOnly});

  /// Stops all background backup.
  Future<void> cancel();
}

/// For devices without background backup.
class NoBackgroundScheduler implements BackgroundScheduler {
  const NoBackgroundScheduler();

  @override
  Future<void> schedule({required bool unmeteredOnly}) async {}

  @override
  Future<void> cancel() async {}
}
