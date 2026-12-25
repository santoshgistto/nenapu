import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/report/phone.dart';
import 'package:nenapu/src/report/report_page.dart';
import 'package:nenapu/src/report/test_report.dart';

TestedPhoto _photo(int ms, {int faces = 1}) => TestedPhoto(
  width: 4000,
  height: 3000,
  result: PhotoResult.read,
  gallery: const Duration(milliseconds: 100),
  find: Duration(milliseconds: ms),
  faces: faces,
  usable: faces,
);

TriedLevel _level(double join, List<List<int>> people) => TriedLevel(
  join: join,
  chosen: join == 0.6,
  people: people,
  waiting: const [4],
  unusable: 1,
  questions: const [(a: 0, b: 1, likeness: 0.5)],
);

TestReport _report({List<TestedPhoto>? photos, String? stoppedBy}) =>
    TestReport(
      made: DateTime(2026, 12, 25, 9, 5),
      gallerySize: 1000,
      load: const Duration(milliseconds: 800),
      reference: 0.9931,
      photos: photos ?? [for (var i = 0; i < 5; i++) _photo(400)],
      pictures: [for (var i = 0; i < 5; i++) utf8.encode('face$i')],
      readings: const [
        PhoneReading(model: 'A <b>', battery: 80, temperature: 30, heat: 0),
        PhoneReading(memoryUsed: 512, heat: 2),
        PhoneReading(battery: 78, temperature: 36.5, heat: 0),
      ],
      took: const Duration(minutes: 3),
      levels: [
        for (final join in [0.5, 0.55, 0.6, 0.65])
          _level(join, [
            [0, 1],
            [2, 3],
          ]),
      ],
      stoppedBy: stoppedBy,
    );

void main() {
  test('times are easy to read', () {
    expect(
      [
        const Duration(milliseconds: 620),
        const Duration(milliseconds: 1440),
        const Duration(seconds: 150),
        const Duration(hours: 3, minutes: 20),
        const Duration(hours: 2),
      ].map(duration),
      ['620 ms', '1.4 s', '3 min', '3 h 20 min', '2 h'],
    );
  });

  test('with faces: each picture is in it once, and nothing is fetched', () {
    final page = reportPage(_report(), faces: true);
    for (var i = 0; i < 5; i++) {
      final picture = base64Encode(utf8.encode('face$i'));
      expect(picture.allMatches(page), hasLength(1));
    }
    expect('class="p0"'.allMatches(page).length, greaterThan(4));
    expect(page, contains('<div id="l0.60">'));
    expect(page, contains('<div id="l0.65" hidden>'));
    expect(page, isNot(contains('http')));
    expect(page, contains('500 ms'));
    expect(page, contains('30.0 °C to 36.5 °C'));
    expect(page, contains('Moderately'));
    expect(page, contains('A &lt;b&gt;'));
  });

  test('numbers only: no picture, but the sizes of the groups', () {
    final page = reportPage(_report(), faces: false);
    expect(page, isNot(contains('base64')));
    expect(page, isNot(contains('class="p')));
    expect(page, contains('<p>2, 2</p>'));
  });

  test('an error cannot break the page', () {
    final page = reportPage(
      _report(stoppedBy: 'bad </table><script>alert(1)</script>'),
      faces: false,
    );
    expect(page, isNot(contains('<script>alert')));
  });

  test('the data behind it can be read back', () {
    final page = reportPage(_report(), faces: false);
    final json = RegExp(r'id="data">(.*?)</script>')
        .firstMatch(page)!
        .group(1)!;
    final data = jsonDecode(json) as Map<String, dynamic>;
    expect((data['photos'] as List).first, [
      4000, 3000, 'read', 100, 0, 400, 0, 1, 1, //
    ]);
  });

  test('getting slower shows', () {
    final report = _report(
      photos: [
        for (var i = 0; i < 50; i++) _photo(i < 25 ? 300 : 900, faces: 0),
      ],
    );
    expect(report.startAndEnd, (
      const Duration(milliseconds: 400),
      const Duration(milliseconds: 1000),
    ));
    expect(report.wholeGallery, const Duration(seconds: 700));
  });

  test('time the phone paused the app is not counted as work', () {
    final report = _report(
      photos: [for (var i = 0; i < 50; i++) _photo(i % 25 == 3 ? 600000 : 400)],
    );
    expect(report.paused, const Duration(milliseconds: 1200200));
    expect(report.usual, const Duration(milliseconds: 500));
    expect(report.wholeGallery, const Duration(seconds: 500));
    final page = reportPage(report, faces: false);
    expect(page, contains('2 times, 20 min in all'));
    expect(page, contains('<th>Slowest<td>500 ms'));
    expect(reportPage(_report(), faces: false), isNot(contains('Paused')));
  });

  test('nothing could be read: still a page', () {
    final page = reportPage(
      _report(
        photos: const [
          TestedPhoto(
            width: 1,
            height: 1,
            result: PhotoResult.failed,
            error: 'out of memory',
          ),
        ],
      ),
      faces: true,
    );
    expect(page, contains('out of memory'));
    expect(page, contains('1 where the model failed'));
  });
}
