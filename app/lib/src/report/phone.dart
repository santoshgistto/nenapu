import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How the phone is doing at one moment. Null is what it does not tell.
class PhoneReading {
  const PhoneReading({
    this.model,
    this.system,
    this.chip,
    this.memoryTotal,
    this.memoryFree,
    this.memoryUsed,
    this.java,
    this.native,
    this.graphics,
    this.code,
    this.swapped,
    this.battery,
    this.charge,
    this.charging,
    this.saving,
    this.temperature,
    this.heat,
  });

  factory PhoneReading.fromMap(Map<dynamic, dynamic> map) => PhoneReading(
    model: map['model'] as String?,
    system: map['system'] as String?,
    chip: map['chip'] as String?,
    memoryTotal: map['memoryTotal'] as int?,
    memoryFree: map['memoryFree'] as int?,
    memoryUsed: map['memoryUsed'] as int?,
    java: map['java'] as int?,
    native: map['native'] as int?,
    graphics: map['graphics'] as int?,
    code: map['code'] as int?,
    swapped: map['swapped'] as int?,
    battery: map['battery'] as int?,
    charge: (map['charge'] as num?)?.toDouble(),
    charging: map['charging'] as bool?,
    saving: map['saving'] as bool?,
    temperature: (map['temperature'] as num?)?.toDouble(),
    heat: map['heat'] as int?,
  );

  /// Such as "Google Pixel 9" and "Android 16".
  final String? model;
  final String? system;
  final String? chip;

  /// Megabytes: of the phone, what is still free, and what this app
  /// takes.
  final int? memoryTotal;
  final int? memoryFree;
  final int? memoryUsed;

  /// What the app's memory is for: Android's own code, the models and
  /// Flutter, pictures on the screen, and the app's code. The rest is in
  /// none of them.
  final int? java;
  final int? native;
  final int? graphics;
  final int? code;

  /// Of the app, pushed out of memory by Android.
  final int? swapped;

  /// Percent, and milliampere-hours left.
  final int? battery;
  final double? charge;
  final bool? charging;

  /// Whether Battery Saver is on, which slows the phone down.
  final bool? saving;

  /// Of the battery, in degrees Celsius.
  final double? temperature;

  /// How far Android is slowing the phone down because of heat: 0 is not
  /// at all, 1 lightly, 2 moderately, 3 and more severely.
  final int? heat;
}

/// The phone at a point in the test.
class Moment {
  const Moment(
    this.reading, {
    this.step,
    this.at = Duration.zero,
    this.photos = 0,
  });

  final PhoneReading reading;

  /// What had just been done, in words. Null while photos are read.
  final String? step;

  /// Since the first photo, and how many had been read.
  final Duration at;
  final int photos;
}

/// What the test report needs from the phone itself.
abstract class Phone {
  Future<PhoneReading> read();

  /// Keeps the screen on, or lets it go off again.
  Future<void> keepAwake(bool awake);
}

final phoneProvider = Provider<Phone>((ref) => const _ChannelPhone());

/// Answered by MainActivity.kt. An iPhone has no answers yet.
class _ChannelPhone implements Phone {
  const _ChannelPhone();

  static const _channel = MethodChannel('nenapu/phone');

  @override
  Future<PhoneReading> read() async {
    try {
      return PhoneReading.fromMap(
        await _channel.invokeMapMethod<String, Object?>('read') ?? const {},
      );
    } on MissingPluginException {
      return const PhoneReading();
    } on PlatformException {
      return const PhoneReading();
    }
  }

  @override
  Future<void> keepAwake(bool awake) async {
    try {
      await _channel.invokeMethod<void>('keepAwake', awake);
    } on MissingPluginException {
      // The screen goes off as usual.
    } on PlatformException {
      // The same.
    }
  }
}
