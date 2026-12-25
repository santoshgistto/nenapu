import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How the phone is doing at one moment. Null is what it does not tell.
class PhoneReading {
  const PhoneReading({
    this.model,
    this.system,
    this.chip,
    this.memoryTotal,
    this.memoryUsed,
    this.battery,
    this.charging,
    this.temperature,
    this.heat,
  });

  factory PhoneReading.fromMap(Map<dynamic, dynamic> map) => PhoneReading(
    model: map['model'] as String?,
    system: map['system'] as String?,
    chip: map['chip'] as String?,
    memoryTotal: map['memoryTotal'] as int?,
    memoryUsed: map['memoryUsed'] as int?,
    battery: map['battery'] as int?,
    charging: map['charging'] as bool?,
    temperature: (map['temperature'] as num?)?.toDouble(),
    heat: map['heat'] as int?,
  );

  /// Such as "Google Pixel 9" and "Android 16".
  final String? model;
  final String? system;
  final String? chip;

  /// Megabytes: of the phone, and what this app takes of it.
  final int? memoryTotal;
  final int? memoryUsed;

  /// Percent.
  final int? battery;
  final bool? charging;

  /// Of the battery, in degrees Celsius.
  final double? temperature;

  /// How far Android is slowing the phone down because of heat: 0 is not
  /// at all, 1 lightly, 2 moderately, 3 and more severely.
  final int? heat;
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
