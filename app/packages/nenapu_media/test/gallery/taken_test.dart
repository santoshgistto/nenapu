import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_media/nenapu_media.dart';

final _now = DateTime(2026, 12, 26, 12);

void main() {
  group('dates in names', () {
    final day = DateTime(2022, 3, 19, 12);
    final time = DateTime(2022, 3, 19, 15, 30, 5);
    for (final (name, date) in [
      ('IMG-20220319-WA0001.jpg', day),
      ('VID-20220319-WA0012.mp4', day),
      ('WhatsApp Image 2022-03-19 at 15.30.05.jpeg', time),
      ('WhatsApp Image 2022-03-19 at 3.30.05 PM (1).jpeg', time),
      (
        'WhatsApp Image 2022-03-19 at 12.30.05 AM.jpeg',
        DateTime(2022, 3, 19, 0, 30, 5),
      ),
      ('IMG_20220319_153005.jpg', time),
      ('IMG_20220319_153005123_HDR.jpg', time),
      ('VID_20220319_153005.mp4', time),
      ('20220319_153005.jpg', time),
      ('20220319_153005(0).jpg', time),
      ('PXL_20220319_153005123.jpg', DateTime.utc(2022, 3, 19, 15, 30, 5)),
      ('PXL_20220319_153005123.MP.jpg', DateTime.utc(2022, 3, 19, 15, 30, 5)),
      ('Screenshot_20220319-153005.png', time),
      ('Screenshot_2022-03-19-15-30-05-123_com.app.jpg', time),
      ('signal-2022-03-19-15-30-05-123.jpg', time),
      ('signal-2022-03-19-153005.jpg', time),
      ('photo_2022-03-19_15-30-05.jpg', time),
      ('2022-03-19 15.30.05.jpg', time),
      ('received 2022_03_19.jpg', day),
      ('IMG_20220319_993005.jpg', day),
    ]) {
      test(name, () => expect(dateInName(name, now: _now), date));
    }

    for (final name in [
      'IMG_0042.JPG',
      'DSC_20220.jpg',
      'IMG_20221399_120000.jpg',
      'IMG_20220230_120000.jpg',
      'FB_IMG_1647703805123.jpg',
      'received_120220319153005.jpeg',
      'IMG_20270319_153005.jpg',
      '19850319.jpg',
      '2022-0319.jpg',
      '',
    ]) {
      test('none in "$name"', () {
        expect(dateInName(name, now: _now), isNull);
      });
    }
  });

  group('the surest date counts', () {
    final camera = DateTime(2020, 5, 5);
    final modified = DateTime(2021, 6, 6);
    final added = DateTime(2026, 12, 25);
    final dated = 'IMG-20220319-WA0001.jpg';

    ({DateTime at, TakenFrom from}) taken({
      DateTime? camera,
      String name = 'a.jpg',
      DateTime? changed,
    }) => takenOf(
      camera: camera,
      name: name,
      modified: changed ?? modified,
      added: added,
      now: _now,
    );

    test('the camera, the name, the file, the phone', () {
      expect(taken(camera: camera, name: dated), (
        at: camera,
        from: TakenFrom.camera,
      ));
      expect(taken(name: dated), (
        at: DateTime(2022, 3, 19, 12),
        from: TakenFrom.name,
      ));
      expect(taken(), (at: modified, from: TakenFrom.file));
    });

    test('a file changed as it arrived, later or never says nothing', () {
      for (final changed in [
        added.subtract(const Duration(hours: 20)),
        added.add(const Duration(days: 3)),
        DateTime.fromMillisecondsSinceEpoch(0),
      ]) {
        expect(taken(changed: changed), (at: added, from: TakenFrom.added));
      }
    });
  });
}
