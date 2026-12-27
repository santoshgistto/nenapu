import 'package:shared_preferences/shared_preferences.dart';

import 'backup_store.dart';

/// Why photos are not reaching the server.
enum BackupTrouble {
  /// The session is over.
  signedOut,

  /// The phone does not let Nenapu see its photos.
  noAccess,

  /// Backup may use Wi-Fi only, and there was none.
  noWifi,

  /// The server did not answer.
  serverAway,

  /// The server has no room left.
  serverFull,

  /// The app and the server do not fit together.
  needsUpdate,

  /// The server answers, but nothing that is waiting gets through.
  stuck,
}

/// Whether a pass got nothing through although something is waiting.
/// Items that were given up on count too: nobody else speaks of them.
bool isStuck(BackupCounts before, BackupCounts after) =>
    after.done <= before.done && after.done < after.total;

/// When backup last did what it should, and what has kept it from it since.
///
/// It is on the phone's storage rather than in memory because the app, the
/// background backup and the check that warns each run on their own.
class BackupHealth {
  const BackupHealth({this.lastGood, this.trouble, this.since, this.toldAt});

  /// When the server last had, or was getting, all that it should have.
  final DateTime? lastGood;

  /// What went wrong the last time, or null when nothing did.
  final BackupTrouble? trouble;

  /// When this record began: with backup being turned on.
  final DateTime? since;

  /// When the phone last showed a notification about it.
  final DateTime? toldAt;

  /// How long backup may stand still before somebody is told, and how long
  /// until they are told again.
  static const patience = Duration(days: 3);

  /// Whether it is time to tell somebody.
  bool shouldTell(DateTime now) {
    final quietSince = lastGood ?? since;
    if (quietSince == null || now.difference(quietSince) < patience) {
      return false;
    }
    final told = toldAt;
    return told == null || now.difference(told) >= patience;
  }

  /// For how many days nothing was backed up.
  int daysWithout(DateTime now) =>
      now.difference(lastGood ?? since ?? now).inDays;
}

const _lastGoodKey = 'backup.health.lastGood';
const _troubleKey = 'backup.health.trouble';
const _sinceKey = 'backup.health.since';
const _toldKey = 'backup.health.told';

Future<SharedPreferences> _open() async {
  final prefs = await SharedPreferences.getInstance();
  // Another part of the app may have written meanwhile.
  await prefs.reload();
  return prefs;
}

Future<BackupHealth> loadBackupHealth() async {
  final prefs = await _open();
  DateTime? at(String key) => switch (prefs.getInt(key)) {
    final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
    null => null,
  };
  return BackupHealth(
    lastGood: at(_lastGoodKey),
    trouble: BackupTrouble.values.asNameMap()[prefs.getString(_troubleKey)],
    since: at(_sinceKey),
    toldAt: at(_toldKey),
  );
}

/// Notes how a pass ended; [trouble] is null when all went well.
Future<void> noteBackup(BackupTrouble? trouble, DateTime now) async {
  final prefs = await _open();
  if (trouble == null) {
    await prefs.setInt(_lastGoodKey, now.millisecondsSinceEpoch);
    await prefs.remove(_troubleKey);
    await prefs.remove(_toldKey);
  } else {
    await prefs.setString(_troubleKey, trouble.name);
  }
  if (!prefs.containsKey(_sinceKey)) {
    await prefs.setInt(_sinceKey, now.millisecondsSinceEpoch);
  }
}

/// Forgets everything, when backup is turned off or somebody signs out.
Future<void> forgetBackupHealth() async {
  final prefs = await SharedPreferences.getInstance();
  for (final key in [_lastGoodKey, _troubleKey, _sinceKey, _toldKey]) {
    await prefs.remove(key);
  }
}

/// Tells people that backup stands still.
abstract class BackupNotifier {
  /// Asks to be allowed to, where the phone wants that.
  Future<void> ask();

  Future<void> show(String title, String body);

  /// Takes the notification away.
  Future<void> clear();
}

/// For devices that do not back up.
class NoBackupNotifier implements BackupNotifier {
  const NoBackupNotifier();

  @override
  Future<void> ask() async {}

  @override
  Future<void> show(String title, String body) async {}

  @override
  Future<void> clear() async {}
}

/// Looks whether backup stands still, and tells somebody if it does. Needs
/// no network, so it also runs when backup cannot.
Future<void> watchBackup({
  required bool enabled,
  required BackupNotifier notifier,
  required DateTime now,
}) async {
  if (!enabled) return;
  final health = await loadBackupHealth();
  final prefs = await SharedPreferences.getInstance();
  if (health.since == null) {
    await prefs.setInt(_sinceKey, now.millisecondsSinceEpoch);
    return;
  }
  if (!health.shouldTell(now)) return;
  final days = health.daysWithout(now);
  await notifier.show(
    'Your photos are not being backed up',
    'Nothing for $days days. ${whatToDo(health.trouble)}',
  );
  await prefs.setInt(_toldKey, now.millisecondsSinceEpoch);
}

/// What helps against [trouble], in words.
String whatToDo(BackupTrouble? trouble) => switch (trouble) {
  BackupTrouble.signedOut => 'Open Nenapu and sign in again.',
  BackupTrouble.noAccess =>
    'Nenapu may not see your photos. Open it to allow '
        'that.',
  BackupTrouble.noWifi => 'Connect to Wi-Fi, or allow mobile data in Nenapu.',
  BackupTrouble.serverAway => 'Your server could not be reached. Is it on?',
  BackupTrouble.serverFull => 'Your server has no room left.',
  BackupTrouble.needsUpdate => 'The app or your server needs an update.',
  BackupTrouble.stuck =>
    'Some photos do not get through. Open Nenapu to see '
        'why.',
  // It never got to run: no Wi-Fi, or the phone put the app to sleep.
  null => 'Open Nenapu once, on Wi-Fi.',
};
