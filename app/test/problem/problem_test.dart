import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/backup/backup_controller.dart';
import 'package:nenapu/src/backup/backup_store.dart';
import 'package:nenapu/src/problem/problem_log.dart';
import 'package:nenapu/src/problem/problem_screen.dart';
import 'package:nenapu/src/router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';

class _Backup extends BackupController {
  @override
  BackupStatus build() => const BackupStatus(
    phase: BackupPhase.retrying,
    total: 10,
    done: 8,
    failed: [
      BackupItem(
        localId: 'local-1',
        state: BackupState.failed,
        error: "Something went wrong: cannot open '/storage/0/DCIM/Ravi.jpg'",
      ),
    ],
  );
}

void main() {
  test('what could be private is taken out', () {
    for (final (text, want) in [
      (
        "PathNotFoundException: Cannot open file, path = "
            "'/storage/emulated/0/DCIM/IMG_1.jpg' (OS Error: No such file)",
        'PathNotFoundException: Cannot open file, path = [text] '
            '(OS Error: No such file)',
      ),
      (
        'uri=http://192.168.1.20:8090/api/files/assets/abc?token=x failed',
        'uri=[address] failed',
      ),
      (
        'Failed host lookup: photos.santosh.com:443',
        'Failed host lookup: [address]',
      ),
      ('a@example.com is gone', '[email] is gone'),
      ('address = 192.168.1.20, port = 41', 'address = [address], port = 41'),
      ('at /data/user/0/com.santosh/cache/x done', 'at [path] done'),
      ('no Amma.heic there', 'no [file] there'),
      ('asset 9f8e7d6c5b4a3z2y1 missing', 'asset [id] missing'),
      (
        'Null check operator used on a null value',
        'Null check operator used on a null value',
      ),
    ]) {
      expect(withoutPrivate(text), want);
    }
  });

  test('the last errors are kept, each once in a row', () async {
    SharedPreferences.setMockInitialValues({});
    for (var i = 0; i < 40; i++) {
      await noteProblem(StateError('number $i'), StackTrace.current);
      await noteProblem(StateError('number $i'), StackTrace.current);
    }
    final kept = await loadProblems();
    expect(kept, hasLength(30));
    expect(kept.last, contains('number 39'));
    await forgetProblems();
    expect(await loadProblems(), isEmpty);
  });

  testWidgets('it is shown before it is shared, and is all that is', (t) async {
    SharedPreferences.setMockInitialValues({
      'problems': ['2026-12-26T10:00 StateError: Bad state: no element'],
    });
    String? shared;
    final server = FakeServer()..name = 'Santosh';
    final c = await pumpSignedInApp(
      t,
      server,
      overrides: [
        backupControllerProvider.overrideWith(_Backup.new),
        shareTextProvider.overrideWithValue((text) async => shared = text),
      ],
    );
    c.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Report a problem'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await t.tap(find.text('Report a problem'));
    await t.pumpAndSettle();
    expect(find.textContaining('Server 9.8.7'), findsOneWidget);
    await t.ensureVisible(find.text('Share'));
    await t.tap(find.text('Share'));
    expect(shared, contains('8 of 10 backed up, 1 waiting, 1 given up'));
    expect(shared, contains('1 × Something went wrong: cannot open [text]'));
    expect(shared, contains('Bad state: no element'));
    for (final private in ['Santosh', 'Ravi', 'example.com', 'local-1']) {
      expect(shared, isNot(contains(private)));
    }
  });
}
