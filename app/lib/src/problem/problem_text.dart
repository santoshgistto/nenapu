import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup/backup_controller.dart';
import '../backup/backup_health.dart';
import '../backup/backup_settings.dart';
import '../indexing/index_controller.dart';
import '../people/people_controller.dart';
import '../report/phone.dart';
import '../version/server_version.dart';
import '../version/version.dart';
import 'problem_log.dart';

/// What somebody can send along when something goes wrong. Everything in it
/// is a number, a setting, or an error with whatever could be private taken
/// out.
final problemTextProvider = FutureProvider.autoDispose<String>((ref) async {
  final backup = ref.read(backupControllerProvider);
  final settings = await ref.read(backupSettingsProvider.future);
  final server = ref.read(serverVersionProvider);
  final index = ref.read(indexControllerProvider);
  final people = ref.read(faceScanProvider);
  PhoneReading? phone;
  try {
    phone = await ref
        .read(phoneProvider)
        .read()
        .timeout(const Duration(seconds: 3));
  } on Object {
    // Not on every device.
  }
  final health = await loadBackupHealth();
  final problems = await loadProblems();

  String yes(bool value) => value ? 'on' : 'off';
  String day(DateTime? at) =>
      at == null ? 'never' : at.toUtc().toIso8601String().substring(0, 16);
  final reasons = <String, int>{};
  for (final item in backup.failed) {
    final reason = withoutPrivate(item.error ?? 'Unknown');
    reasons[reason] = (reasons[reason] ?? 0) + 1;
  }

  return [
    'App $appVersion',
    'Server ${server == null || server.version.isEmpty ? 'unknown' : server.version}',
    if (kIsWeb)
      'Web gallery'
    else
      [phone?.model, phone?.system].nonNulls.join(', '),
    '',
    'Backup ${yes(settings.enabled)}, ${backup.phase.name}, '
        'Wi-Fi only ${yes(settings.wifiOnly)}, '
        'videos ${yes(settings.includeVideos)}',
    if (backup.phase != BackupPhase.unsupported) ...[
      '${backup.done} of ${backup.total} backed up, '
          '${backup.waiting} waiting, ${backup.failed.length} given up',
      'Last backup ${day(health.lastGood)}'
          '${health.trouble == null ? '' : ', since then ${health.trouble!.name}'}',
      if (backup.permission case final permission?)
        'Photos ${permission.name}, places '
            '${backup.locationAllowed ?? false ? 'shown' : 'hidden'}',
      if (settings.completing || backup.repair.toCheck > 0)
        'Completing ${yes(settings.completing)}, '
            '${backup.repair.toCheck} to check',
      for (final MapEntry(key: reason, value: count) in reasons.entries)
        '  $count × $reason',
      'Search index ${index.phase.name}, ${index.indexed} of ${index.total}',
      'People ${people.phase.name}, ${people.indexed} of ${people.total}',
    ],
    '',
    if (problems.isEmpty) 'No errors' else 'Errors, the last one first:',
    ...problems.reversed.take(10),
  ].join('\n');
});
