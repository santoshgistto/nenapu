import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's choices about backup, kept on the phone.
class BackupSettings {
  const BackupSettings({
    this.enabled = false,
    this.wifiOnly = true,
    this.includeVideos = true,
    this.completing = false,
    this.completionSeen = false,
  });

  /// Off until the user turns it on.
  final bool enabled;

  /// Mobile data is not used unless this is turned off.
  final bool wifiOnly;

  final bool includeVideos;

  /// Whether what was backed up earlier is being completed; see Repair.
  final bool completing;

  /// Whether the user has put away what came of it.
  final bool completionSeen;

  BackupSettings copyWith({
    bool? enabled,
    bool? wifiOnly,
    bool? includeVideos,
    bool? completing,
    bool? completionSeen,
  }) {
    return BackupSettings(
      enabled: enabled ?? this.enabled,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      includeVideos: includeVideos ?? this.includeVideos,
      completing: completing ?? this.completing,
      completionSeen: completionSeen ?? this.completionSeen,
    );
  }
}

const _enabledKey = 'backup.enabled';
const _wifiOnlyKey = 'backup.wifiOnly';
const _includeVideosKey = 'backup.includeVideos';
const _completingKey = 'backup.completing';
const _completionSeenKey = 'backup.completionSeen';

/// Reads the saved settings. Usable from the background task, which has
/// no providers; [reload] makes it see what the app saved since the
/// background process started.
Future<BackupSettings> loadBackupSettings({bool reload = false}) async {
  final prefs = await SharedPreferences.getInstance();
  if (reload) await prefs.reload();
  const defaults = BackupSettings();
  return BackupSettings(
    enabled: prefs.getBool(_enabledKey) ?? defaults.enabled,
    wifiOnly: prefs.getBool(_wifiOnlyKey) ?? defaults.wifiOnly,
    includeVideos: prefs.getBool(_includeVideosKey) ?? defaults.includeVideos,
    completing: prefs.getBool(_completingKey) ?? defaults.completing,
    completionSeen:
        prefs.getBool(_completionSeenKey) ?? defaults.completionSeen,
  );
}

final backupSettingsProvider =
    AsyncNotifierProvider<BackupSettingsController, BackupSettings>(
      BackupSettingsController.new,
    );

class BackupSettingsController extends AsyncNotifier<BackupSettings> {
  @override
  Future<BackupSettings> build() => loadBackupSettings();

  Future<void> change(BackupSettings Function(BackupSettings) edit) async {
    final next = edit(await future);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, next.enabled);
    await prefs.setBool(_wifiOnlyKey, next.wifiOnly);
    await prefs.setBool(_includeVideosKey, next.includeVideos);
    await prefs.setBool(_completingKey, next.completing);
    await prefs.setBool(_completionSeenKey, next.completionSeen);
    state = AsyncData(next);
  }
}
