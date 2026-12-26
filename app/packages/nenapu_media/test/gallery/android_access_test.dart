import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:nenapu_media/src/gallery/photo_manager_library.dart';

/// Tests run as on Android unless told otherwise.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const library = PhotoManagerLibrary();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const gallery = MethodChannel('com.fluttercandies/photo_manager');
  const phone = MethodChannel('nenapu/phone');

  late List<MethodCall> calls;

  void answer(Object? Function(MethodCall call) gives, {bool? location}) {
    calls = [];
    messenger.setMockMethodCallHandler(gallery, (call) async {
      calls.add(call);
      return gives(call);
    });
    messenger.setMockMethodCallHandler(
      phone,
      location == null ? null : (call) async => location,
    );
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(gallery, null)
        ..setMockMethodCallHandler(phone, null);
    });
  }

  /// Whether each question to the person included the place.
  List<bool> asked() => [
    for (final call in calls)
      if (call.method == 'requestPermissionExtend')
        ((call.arguments as Map)['androidPermission'] as Map)['mediaLocation']
            as bool,
  ];

  test('the first question is for photos and their places', () async {
    var allowed = 2;
    answer((call) {
      if (call.method == 'requestPermissionExtend') allowed = 3;
      return allowed;
    }, location: false);
    // The place was refused, the photos were not.
    expect(await library.permission(), LocalPermission.granted);
    expect(asked(), [true]);
    // It does not ask again.
    expect(await library.permission(), LocalPermission.granted);
    expect(asked(), [true]);
    expect(await library.locationAllowed(), isFalse);
  });

  test('looking never asks', () async {
    answer((_) => 2);
    expect(await library.currentPermission(), LocalPermission.denied);
    expect(asked(), isEmpty);
    // As in background work, where the app's own code is not there.
    expect(await library.locationAllowed(), isNull);
  });

  test('the place can be asked for by itself', () async {
    answer((_) => 3, location: true);
    expect(await library.askForLocation(), isTrue);
    expect(asked(), [true]);
  });

  group('a photo without a date of its own', () {
    final entity = {
      'id': '42',
      'title': 'IMG-20220319-WA0001.jpg',
      'type': 1,
      'width': 40,
      'height': 30,
      // When it reached the phone.
      'createDt': DateTime(2026, 12, 25).millisecondsSinceEpoch ~/ 1000,
      'modifiedDt': DateTime(2026, 12, 25).millisecondsSinceEpoch ~/ 1000,
    };

    Object? Function(MethodCall) phoneWith(int? undated) =>
        (call) => switch (call.method) {
          'fetchEntityProperties' => entity,
          'getAssetCount' => undated ?? (throw PlatformException(code: 'x')),
          _ => null,
        };

    test('takes it from the name', () async {
      answer(phoneWith(1));
      final item = await library.item('42');
      expect(item!.takenAt, DateTime(2022, 3, 19, 12));
      expect(item.takenFrom, TakenFrom.name);
      final where = calls
          .firstWhere((c) => c.method == 'getAssetCount')
          .arguments
          .toString();
      expect(where, contains('_id = 42 AND'));
      expect(where, contains('datetaken'));
    });

    test('the date in the file counts, whatever the name says', () async {
      answer(phoneWith(0));
      final item = await library.item('42');
      expect(item!.takenAt, DateTime(2026, 12, 25));
      expect(item.takenFrom, TakenFrom.camera);
    });

    test('when that cannot be found out, it does not claim to know', () async {
      answer(phoneWith(null));
      final item = await library.item('42');
      expect(item!.takenAt, DateTime(2026, 12, 25));
      expect(item.takenFrom, isNull);
    });
  });

  test(
    'tells whole files from blanked ones, and removes only copies',
    () async {
      final dir = Directory.systemTemp.createTempSync('nenapu');
      addTearDown(() => dir.deleteSync(recursive: true));
      File file(String name) =>
          File('${dir.path}/$name')..writeAsStringSync('x');
      final whole = file('pm_42_o_IMG 1.jpg');
      final blanked = file('pm_42_IMG 1.jpg');
      final original = file('IMG_o_1.jpg');
      expect(library.isWhole(whole), isTrue);
      expect(library.isWhole(blanked), isFalse);
      expect(library.isWhole(original), isTrue);
      for (final f in [whole, blanked, original, whole]) {
        await library.release(f);
      }
      expect(dir.listSync().map((f) => f.path), [original.path]);
    },
  );
}
