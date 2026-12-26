import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nenapu_media/nenapu_media.dart';
import 'package:nenapu_media/src/gallery/photo_manager_library.dart';

/// Tests run as on Android unless told otherwise.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const library = PhotoManagerLibrary();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const gallery = MethodChannel('com.fluttercandies/photo_manager');
  const permissions = MethodChannel('flutter.baseflow.com/permissions/methods');

  late List<MethodCall> calls;

  void answer(Object? Function(MethodCall call) gives, {bool? location}) {
    calls = [];
    messenger.setMockMethodCallHandler(gallery, (call) async {
      calls.add(call);
      return gives(call);
    });
    messenger.setMockMethodCallHandler(
      permissions,
      location == null ? null : (call) async => location ? 1 : 0,
    );
    addTearDown(() {
      messenger
        ..setMockMethodCallHandler(gallery, null)
        ..setMockMethodCallHandler(permissions, null);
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

  test('only the copies in its own cache are deleted', () async {
    final dir = Directory.systemTemp.createTempSync('nenapu');
    addTearDown(() => dir.deleteSync(recursive: true));
    File file(String name) => File('${dir.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    final copy = file('cache/pm_42_o_IMG 1.jpg');
    final other = file('cache/IMG_1.jpg');
    // Since Android 11 it is the photo itself, whatever it is called.
    final photo = file('DCIM/Camera/pm_42_IMG 1.jpg');
    for (final f in [copy, other, photo, copy]) {
      await library.release(f);
    }
    expect(copy.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
    expect(photo.existsSync(), isTrue);
  });

  test('gone means that Android has looked and found nothing', () async {
    Object? Function(MethodCall) phone(int access, int? count) =>
        (call) => switch (call.method) {
          'getAssetCount' => count ?? (throw PlatformException(code: 'x')),
          _ => access,
        };
    for (final (access, count, gone) in [
      (3, 0, true),
      (3, 1, false),
      (3, null, false),
      // Only chosen photos are shown.
      (4, 0, false),
    ]) {
      answer(phone(access, count));
      expect(await library.isGone('42'), gone, reason: '$access, $count');
    }
  });

  test('a date in the file counts even if Android does not know it', () async {
    final dir = Directory.systemTemp.createTempSync('nenapu');
    addTearDown(() => dir.deleteSync(recursive: true));
    final exif = img.ExifData();
    exif.exifIfd[0x9003] = img.IfdValueAscii('2015:07:08 09:10:11');
    final file = File('${dir.path}/DSC_0001.JPG')
      ..writeAsBytesSync(
        img.injectJpgExif(img.encodeJpg(img.Image(width: 9, height: 9)), exif)!,
      );
    final arrived = DateTime(2026, 12, 25);
    answer(
      (call) => switch (call.method) {
        'fetchEntityProperties' => {
          'id': '42',
          'title': 'IMG-20220319-WA0001.jpg',
          'type': 1,
          'width': 9,
          'height': 9,
          'createDt': arrived.millisecondsSinceEpoch ~/ 1000,
          'modifiedDt': arrived.millisecondsSinceEpoch ~/ 1000,
        },
        'getAssetCount' => 1,
        _ => null,
      },
    );
    final item = await _WithFile(file).item('42');
    expect(item!.takenAt, DateTime(2015, 7, 8, 9, 10, 11));
    expect(item.takenFrom, TakenFrom.camera);
    expect(item.addedAt, arrived);
    expect(file.existsSync(), isTrue);
  });
}

/// The plugin hands out files on a phone only.
class _WithFile extends PhotoManagerLibrary {
  const _WithFile(this.file);

  final File file;

  @override
  Future<File> original(String localId) async => file;
}
