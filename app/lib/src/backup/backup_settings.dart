import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's choices about backup, kept on the phone.
class BackupSettings {
  const BackupSettings({
    this.enabled = false,
    this.wifiOnly = true,
    this.includeVideos = true,
  });

  /// Off until the user turns it on.
  final bool enabled;

  /// Mobile data is not used unless this is turned off.
  final bool wifiOnly;

  final bool includeVideos;

  BackupSettings copyWith({
    bool? enabled,
    bool? wifiOnly,
    bool? includeVideos,
  }) {
    return BackupSettings(
      enabled: enabled ?? this.enabled,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      includeVideos: includeVideos ?? this.includeVideos,
    );
  }
}

const _enabledKey = 'backup.enabled';
const _wifiOnlyKey = 'backup.wifiOnly';
const _includeVideosKey = 'backup.includeVideos';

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
    state = AsyncData(next);
  }
}
