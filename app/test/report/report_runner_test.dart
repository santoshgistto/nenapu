import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/report/report_runner.dart';
import 'package:nenapu/src/report/test_report.dart';
import 'package:nenapu_media/nenapu_media.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../people/people_fakes.dart';
import 'report_fakes.dart';

LocalItem _item(int day, {AssetKind kind = AssetKind.photo}) => LocalItem(
  localId: '$day',
  kind: kind,
  takenAt: DateTime(2020).add(Duration(days: day)),
  width: 4000,
  height: 3000,
  duration: Duration.zero,
  lat: 0,
  lon: 0,
  modifiedAt: DateTime(2026),
);

void main() {
  group('which photos', () {
    test('few: all of them, newest first, without videos', () {
      final picked = pickPhotos([
        _item(1),
        _item(3),
        _item(9, kind: AssetKind.video),
        _item(2),
      ], count: 5);
      expect(picked.map((i) => i.localId), ['3', '2', '1']);
    });

    test('many: the newest, and a spread down to the oldest', () {
      final picked = pickPhotos([
        for (var day = 0; day < 1000; day++) _item(day),
      ], count: 20);
      final days = [for (final i in picked) int.parse(i.localId)];
      expect(days.toSet(), hasLength(20));
      expect(days.take(10), [for (var d = 999; d > 989; d--) d]);
      expect(days.last, lessThan(100));
      expect(days, [...days]..sort((a, b) => b - a));
    });

    test('just over the number: still that many, none twice', () {
      final picked = pickPhotos([
        for (var day = 0; day < 21; day++) _item(day),
      ], count: 20);
      expect(picked.map((i) => i.localId).toSet(), hasLength(20));
    });
  });

  group('the run', () {
    late MixedLibrary library;
    late FakeFaceReader reader;
    late FakePhone phone;

    setUp(() {
      library = MixedLibrary();
      reader = FakeFaceReader();
      phone = FakePhone();
    });

    ReportRunner runner({Future<List<TriedLevel>?> Function()? group}) =>
        ReportRunner(
          library: library,
          load: () async => reader,
          phone: phone,
          portrait: fakePortrait,
          group: (_) async => group == null ? const [] : await group(),
          cut: fakeCut,
        );

    test('every photo has an outcome', () async {
      for (final id in ['a', 'b', 'c', 'd']) {
        library.add(id);
      }
      library.contents.addAll({'b': null, 'c': 'broken', 'd': 'empty'});
      final report = (await runner().run())!;
      expect(report.photos.map((p) => p.result), [
        PhotoResult.read,
        PhotoResult.noCopy,
        PhotoResult.notAPicture,
        PhotoResult.read,
      ]);
      expect(report.photos.map((p) => p.faces), [1, 0, 0, 0]);
      expect(report.pictures, hasLength(1));
      expect(report.reference, closeTo(1, 1e-6));
      expect(report.modelsRight, isTrue);
      expect(reader.closed, isTrue);
    });

    test('a model that keeps failing ends it, with the reason', () async {
      for (var i = 0; i < 30; i++) {
        library.add('$i');
      }
      final r = ReportRunner(
        library: library,
        load: () async => reader,
        phone: phone,
        portrait: fakePortrait,
        group: (_) async => const [],
        cut: fakeCut,
      );
      final report = (await r.run(
        onProgress: (done, _) {
          if (done == 0) reader.failures = 100;
        },
      ))!;
      expect(report.photos, hasLength(10));
      expect(report.stoppedBy, contains('not in range'));
      expect(reader.closed, isTrue);
    });

    test('without the server, the measurements are still there', () async {
      library.add('a');
      final report = (await runner(group: () => throw ClientException())
          .run())!;
      expect(report.photos, hasLength(1));
      expect(report.levels, isNull);
      expect(report.groupsProblem, 'The server could not be reached.');
    });

    test('the steps are recorded in order', () async {
      library.add('a');
      final report = (await runner().run())!;
      expect(report.moments.map((m) => m.step), [
        'Scans stopped',
        'Models loaded',
        null,
        null,
        'Models freed',
      ]);
      expect(report.battery!.photos, 1);
    });

    test('the long test goes round again, for the times only', () async {
      library
        ..add('a')
        ..add('b');
      library.contents['b'] = null;
      late final ReportRunner r;
      var again = 0;
      r = ReportRunner(
        library: library,
        load: () async => reader,
        phone: phone,
        portrait: fakePortrait,
        group: (_) async => const [],
        cut: fakeCut,
        atLeast: const Duration(minutes: 1),
      );
      final report = (await r.run(
        onRepeating: (left) {
          expect(left, lessThanOrEqualTo(const Duration(minutes: 1)));
          if (++again == 25) r.finish();
        },
      ))!;
      expect(report.photos, hasLength(2));
      expect(report.repeats, hasLength(25));
      expect(report.pictures, hasLength(1));
      expect(report.moments.last.step, 'Models freed');
      expect(report.battery!.photos, 27);
    });

    test('finish keeps what there is; cancel keeps nothing', () async {
      for (var i = 0; i < 30; i++) {
        library.add('$i');
      }
      final first = runner();
      final report = await first.run(
        onProgress: (done, _) {
          if (done == 12) first.finish();
        },
      );
      expect(report!.photos, hasLength(12));

      final second = runner();
      expect(
        await second.run(
          onProgress: (done, _) {
            if (done == 12) second.cancel();
          },
        ),
        isNull,
      );
      expect(reader.closed, isTrue);
    });
  });
}
