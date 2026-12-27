import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/backup/backup_health.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Notifier implements BackupNotifier {
  final shown = <String>[];

  @override
  Future<void> ask() async {}

  @override
  Future<void> show(String title, String body) async => shown.add(body);

  @override
  Future<void> clear() async {}
}

void main() {
  final start = DateTime(2026, 12, 20, 9);
  late _Notifier notifier;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    notifier = _Notifier();
  });

  Future<void> watch(Duration after, {bool enabled = true}) =>
      watchBackup(enabled: enabled, notifier: notifier, now: start.add(after));

  test('says nothing while backup works', () async {
    for (var day = 0; day < 30; day++) {
      await noteBackup(null, start.add(Duration(days: day)));
      await watch(Duration(days: day, hours: 12));
    }
    expect(notifier.shown, isEmpty);
  });

  test(
    'tells after three days, why, and again only after three more',
    () async {
      await noteBackup(null, start);
      await noteBackup(
        BackupTrouble.serverAway,
        start.add(const Duration(days: 1)),
      );
      await watch(const Duration(days: 2, hours: 23));
      expect(notifier.shown, isEmpty);

      await watch(const Duration(days: 3));
      expect(notifier.shown, [
        'Nothing for 3 days. Your server could not be reached. Is it on?',
      ]);

      await watch(const Duration(days: 4));
      expect(notifier.shown, hasLength(1));
      await watch(const Duration(days: 6));
      expect(notifier.shown, hasLength(2));
    },
  );

  test('tells when no pass has run at all since backup was on', () async {
    await watch(Duration.zero);
    await watch(const Duration(days: 4));
    expect(notifier.shown.single, contains('Open Nenapu once'));
  });

  test('starts over once it works again', () async {
    await noteBackup(BackupTrouble.signedOut, start);
    await watch(const Duration(days: 3));
    await noteBackup(null, start.add(const Duration(days: 4)));
    await watch(const Duration(days: 6));
    expect(notifier.shown, hasLength(1));
    expect((await loadBackupHealth()).trouble, isNull);
  });

  test('says nothing when backup is off, and forgets', () async {
    await noteBackup(BackupTrouble.noWifi, start);
    await watch(const Duration(days: 9), enabled: false);
    expect(notifier.shown, isEmpty);
    await forgetBackupHealth();
    expect((await loadBackupHealth()).since, isNull);
  });
}
