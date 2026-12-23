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

final backupSettingsProvider =
    AsyncNotifierProvider<BackupSettingsController, BackupSettings>(
      BackupSettingsController.new,
    );

class BackupSettingsController extends AsyncNotifier<BackupSettings> {
  static const _enabled = 'backup.enabled';
  static const _wifiOnly = 'backup.wifiOnly';
  static const _includeVideos = 'backup.includeVideos';

  @override
  Future<BackupSettings> build() async {
    final prefs = await SharedPreferences.getInstance();
    const defaults = BackupSettings();
    return BackupSettings(
      enabled: prefs.getBool(_enabled) ?? defaults.enabled,
      wifiOnly: prefs.getBool(_wifiOnly) ?? defaults.wifiOnly,
      includeVideos: prefs.getBool(_includeVideos) ?? defaults.includeVideos,
    );
  }

  Future<void> change(BackupSettings Function(BackupSettings) edit) async {
    final next = edit(await future);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabled, next.enabled);
    await prefs.setBool(_wifiOnly, next.wifiOnly);
    await prefs.setBool(_includeVideos, next.includeVideos);
    state = AsyncData(next);
  }
}
