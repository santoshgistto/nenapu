import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:nenapu_media/src/gallery/photo_manager_library.dart';

/// Answers the gallery plugin's calls with [answer].
List<MethodCall> _phone(Object? Function(MethodCall call) answer) {
  final calls = <MethodCall>[];
  const channel = MethodChannel('com.fluttercandies/photo_manager');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    return answer(call);
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return calls;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const library = PhotoManagerLibrary();
  final photo = Uint8List.fromList([1, 2, 3]);

  test('adds the photo under its own date and answers its id', () async {
    final calls = _phone(
      (_) => {'id': 'new-1', 'type': 1, 'width': 40, 'height': 30},
    );
    final id = await library.savePhoto(
      photo,
      filename: 'edit.jpg',
      takenAt: DateTime.utc(2024, 3, 3, 10),
    );

    expect(id, 'new-1');
    final sent = calls.single.arguments as Map;
    expect(calls.single.method, 'saveImage');
    expect(sent['image'], photo);
    expect(sent['filename'], 'edit.jpg');
    expect(sent['title'], 'edit.jpg', reason: 'the file name on Android');
    expect(sent['relativePath'], 'Pictures/Nenapu');
    expect(
      sent['creationDate'],
      DateTime.utc(2024, 3, 3, 10).millisecondsSinceEpoch,
    );
    // iOS refuses to save when these are given; the place is in the file.
    expect(sent['latitude'], isNull);
    expect(sent['longitude'], isNull);
  });

  test('a phone that refuses is reported', () async {
    _phone((_) => throw PlatformException(code: 'denied'));
    await expectLater(
      library.savePhoto(photo, filename: 'edit.jpg'),
      throwsA(isA<GallerySaveFailed>()),
    );
  });
}
