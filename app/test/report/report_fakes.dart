import 'dart:convert';
import 'dart:typed_data';

import 'package:nenapu/src/report/phone.dart';
import 'package:nenapu/src/report/report_runner.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

import '../backup/backup_fakes.dart';

/// Gets warmer with every reading.
class FakePhone implements Phone {
  bool awake = false;
  int readings = 0;
  bool charging = false;

  @override
  Future<PhoneReading> read() async => PhoneReading(
    model: 'Test <Phone>',
    system: 'Android 16',
    memoryUsed: 300 + readings,
    memoryTotal: 8000,
    battery: 80,
    charge: 4000.0 - readings,
    charging: charging,
    temperature: 30.0 + readings++,
    heat: 0,
  );

  @override
  Future<void> keepAwake(bool awake) async => this.awake = awake;
}

/// A gallery in which some photos have other contents.
class MixedLibrary extends FakeLibrary {
  final contents = <String, String?>{};

  @override
  Future<Uint8List?> rendition(String localId, {int longEdge = 448}) async {
    final usual = await super.rendition(localId, longEdge: longEdge);
    if (!contents.containsKey(localId)) return usual;
    final other = contents[localId];
    return other == null ? null : utf8.encode(other);
  }
}

/// The fake reader finds this vector in everything.
Future<ReferencePortrait> fakePortrait() async => ReferencePortrait(
  utf8.encode('portrait'),
  Float32List(faceVectorLength)..[0] = 1,
);

Future<List<Uint8List>> fakeCut(Uint8List encoded, List<Rect4> boxes) async => [
  for (final _ in boxes) utf8.encode('cut of ${utf8.decode(encoded)}'),
];
