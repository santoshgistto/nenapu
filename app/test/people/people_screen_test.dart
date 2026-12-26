import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/library/asset_picture.dart';
import 'package:nenapu/src/auth/auth_controller.dart';
import 'package:nenapu/src/library/asset.dart';
import 'package:nenapu/src/people/face_picture.dart';
import 'package:nenapu/src/people/person.dart' show wholePhoto;
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
import 'package:pocketbase/pocketbase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake_server.dart';
import '../signed_in.dart';
import 'fake_people.dart';

void main() {
  late FakeServer server;
  late FakePeople people;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = FakeServer()
      ..assets.addAll([
        for (var i = 0; i < 9; i++)
          FakeServer.assetJson(
            'a$i',
            takenAt: '2024-03-${20 - i} 10:00:00.000Z',
          ),
      ]);
    people = FakePeople(server);
  });

  void family() {
    people
      ..add('p1', '', ['a5', 'a6', 'a7', 'a8'])
      ..add('p2', 'Amma', ['a0', 'a1', 'a2'])
      ..add('p3', 'Ravi', ['a3', 'a4', 'a5', 'a6']);
  }

  Finder tile(String id) => find.byKey(ValueKey('tile-$id')).hitTestable();
  Finder person(String id) => find.byKey(ValueKey('person-$id'));

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Finder section() => find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text('People'),
  );

  Future<void> openPeople(WidgetTester t) async {
    await pumpSignedInApp(t, server);
    await tap(t, section());
  }

  Future<void> openPerson(WidgetTester t, String id) async {
    await openPeople(t);
    await tap(
      t,
      find.descendant(of: person(id), matching: find.byType(InkWell)).first,
    );
  }

  Future<void> option(WidgetTester t, String name) async {
    await tap(t, find.byTooltip('Person options'));
    await tap(t, find.text(name).last);
  }

  testWidgets('not offered while there is nobody', (t) async {
    await pumpSignedInApp(t, server);
    expect(section(), findsNothing);
  });

  testWidgets('not offered on an older server', (t) async {
    family();
    server.knowsPeople = false;
    await pumpSignedInApp(t, server);
    expect(section(), findsNothing);
  });

  testWidgets('named people first, then by how many photos', (t) async {
    family();
    await openPeople(t);
    expect(
      t
          .widgetList<PersonTile>(find.byType(PersonTile))
          .map((p) => (p.name, p.detail)),
      [('Ravi', '4 photos'), ('Amma', '3 photos'), ('', '4 photos')],
    );
    expect(find.bySemanticsLabel('Amma, 3 photos'), findsOneWidget);
    expect(find.bySemanticsLabel('No name, 4 photos'), findsOneWidget);
  });

  testWidgets('hidden people show only when asked for', (t) async {
    family();
    people.byId('p2')!.hidden = true;
    await openPeople(t);
    expect(person('p2'), findsNothing);
    await tap(t, find.byTooltip('People options'));
    await tap(t, find.text('Show hidden'));
    expect(person('p2'), findsOneWidget);
  });

  testWidgets('naming somebody from the list', (t) async {
    family();
    await openPeople(t);
    await tap(t, find.text('Add name'));
    await t.enterText(find.byType(TextField), ' Appa ');
    await t.pump();
    await tap(t, find.text('Save'));
    expect(people.byId('p1')!.name, 'Appa');
    expect(find.text('Appa'), findsOneWidget);
  });

  testWidgets('a name that is taken offers to join', (t) async {
    family();
    await openPeople(t);
    await tap(t, find.text('Add name'));
    await t.enterText(find.byType(TextField), 'amma');
    await t.pump();
    await tap(t, find.text('Save'));
    expect(find.text('Is this the same Amma?'), findsOneWidget);
    await tap(t, find.text('Same person'));
    expect(people.byId('p1'), isNull);
    expect(people.byId('p2')!.assets, hasLength(7));
    expect(find.text('7 photos'), findsOneWidget);
  });

  testWidgets('two people may share a name', (t) async {
    family();
    await openPeople(t);
    await tap(t, find.text('Add name'));
    await t.enterText(find.byType(TextField), 'Amma');
    await t.pump();
    await tap(t, find.text('Save'));
    await tap(t, find.text('Somebody else'));
    expect(people.people, hasLength(3));
    expect(people.byId('p1')!.name, 'Amma');
  });

  testWidgets('a name that cannot be saved says so', (t) async {
    family();
    people.refuses = true;
    await openPeople(t);
    await tap(t, find.text('Add name'));
    await t.enterText(find.byType(TextField), 'Appa');
    await t.pump();
    await tap(t, find.text('Save'));
    expect(find.text("Couldn't save the name. Try again."), findsOneWidget);
  });

  testWidgets('a person has their photos, and swiping stays with them', (
    t,
  ) async {
    family();
    await openPerson(t, 'p2');
    expect(find.text('Amma'), findsOneWidget);
    expect(tile('a0'), findsOneWidget);
    expect(tile('a3'), findsNothing);

    await tap(t, tile('a2'));
    await t.fling(find.byType(PageView), const Offset(300, 0), 1000);
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('Back'));
    expect(find.text('Amma'), findsOneWidget);
  });

  testWidgets('photos of a person can be ticked', (t) async {
    family();
    await openPerson(t, 'p2');
    await t.longPress(tile('a0'));
    await t.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byTooltip('Add to album'), findsOneWidget);
  });

  testWidgets('joining asks first and names both', (t) async {
    family();
    await openPerson(t, 'p2');
    await option(t, 'Join with…');
    await tap(t, find.text('Ravi'));
    expect(find.textContaining('photos of Ravi and of Amma'), findsOneWidget);
    await tap(t, find.widgetWithText(FilledButton, 'Join'));
    expect(people.byId('p3'), isNull);
    expect(find.text('Amma'), findsOneWidget);
    expect(tile('a3'), findsOneWidget);
  });

  testWidgets('hiding and changing the cover', (t) async {
    family();
    await openPerson(t, 'p2');
    await tap(t, find.text('Change cover'));
    await tap(t, find.byKey(const ValueKey('choose-a1')));
    expect(people.byId('p2')!.cover, 'a1-p2');
    await option(t, 'Hide');
    expect(people.byId('p2')!.hidden, isTrue);
    await tap(t, find.byType(BackButton));
    expect(person('p2'), findsNothing);
  });

  testWidgets('an older server: the cover is chosen from whole photos', (
    t,
  ) async {
    family();
    people.sendsFaces = false;
    await openPerson(t, 'p2');
    await tap(t, find.text('Change cover'));
    final picture = t.widget<FacePicture>(
      find.descendant(
        of: find.byKey(const ValueKey('choose-a1')),
        matching: find.byType(FacePicture),
      ),
    );
    expect(picture.box, wholePhoto);
    await tap(t, find.byKey(const ValueKey('choose-a1')));
    expect(people.byId('p2')!.cover, 'a1-p2');
  });

  testWidgets('deleting the last photo of somebody leads back', (t) async {
    people.add('p2', 'Amma', ['a0']);
    people.add('p3', 'Ravi', ['a3', 'a4', 'a5']);
    await openPerson(t, 'p2');
    await tap(t, tile('a0'));
    await tap(t, find.byTooltip('Delete'));
    // It says how to undo that, not that somebody has gone.
    expect(find.text('Moved to trash'), findsOneWidget);
    expect(person('p3'), findsOneWidget);
    expect(person('p2'), findsNothing);
  });

  testWidgets('the address of a person opens them', (t) async {
    family();
    final container = await pumpSignedInApp(t, server);
    container.read(routerProvider).go(Routes.person('p3'));
    await t.pumpAndSettle();
    expect(find.text('Ravi'), findsOneWidget);
    await tap(t, find.byType(BackButton));
    expect(person('p2'), findsOneWidget);

    container.read(routerProvider).go(Routes.person('nobody'));
    await t.pumpAndSettle();
    expect(find.text('This person is not here any more.'), findsOneWidget);
  });

  for (final size in const [Size(390, 800), Size(900, 800), Size(1360, 900)]) {
    for (final dark in [false, true]) {
      testWidgets('fits $size, dark: $dark, at 200% text', (t) async {
        t.platformDispatcher
          ..textScaleFactorTestValue = 2
          ..platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
        addTearDown(t.platformDispatcher.clearAllTestValues);
        family();
        final container = await pumpSignedInApp(t, server, window: size);
        container.read(routerProvider).go(Routes.people);
        await t.pumpAndSettle();
        expect(find.byType(PersonTile), findsNWidgets(3));
        container.read(routerProvider).go(Routes.person('p1'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('a new face does not show the old photo while it loads', (
    t,
  ) async {
    final slow = _SlowPictures();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => SignedInAuth(server)),
        assetImageBuilderProvider.overrideWithValue(slow.build),
      ],
    );
    addTearDown(container.dispose);
    const box = (left: 0.1, top: 0.1, width: 0.5, height: 0.5);
    Future<void> show(int i) async {
      final asset = Asset.fromRecord(RecordModel.fromJson(server.assets[i]));
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: FacePicture(asset: asset, box: box),
          ),
        ),
      );
      await t.pumpAndSettle();
    }

    final drawn = find.byWidgetPredicate(
      (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_FacePainter',
    );
    await show(0);
    await t.runAsync(() => slow.arrive('a0'));
    await t.pumpAndSettle();
    expect(drawn, findsOneWidget);
    await show(1);
    expect(drawn, findsNothing);
  });

  group('cutting out a face', () {
    test('is a square of 1.6 times the face around its middle', () {
      final r = faceSquare(
        (left: 0.4, top: 0.4, width: 0.1, height: 0.2),
        1000,
        500,
      );
      expect((r.left, r.top, r.width, r.height), (370, 170, 160, 160));
    });

    test('stays within the photo', () {
      final corner = faceSquare(
        (left: 0, top: 0, width: 0.2, height: 0.4),
        1000,
        500,
      );
      expect((corner.left, corner.top), (0, 0));
      final large = faceSquare(
        (left: 0.1, top: 0, width: 0.8, height: 1),
        1000,
        500,
      );
      expect(large.width, 500);
      expect(large.right, lessThanOrEqualTo(1000));
    });

    test('a small face is cut from the larger copy', () {
      final asset = Asset.fromRecord(
        RecordModel.fromJson(FakeServer.assetJson('a')),
      );
      expect(
        faceCopy(asset, (left: 0, top: 0, width: 0.3, height: 0.3)),
        AssetImageSize.whole,
      );
      expect(
        faceCopy(asset, (left: 0, top: 0, width: 0.1, height: 0.1)),
        AssetImageSize.preview,
      );
    });
  });
}

/// Pictures that arrive when the test says so.
class _SlowPictures {
  final _waiting = <String, Completer<ImageInfo>>{};

  ImageProvider build(_, Asset asset, _, _) =>
      _SlowPicture(asset.id, _waiting[asset.id] ??= Completer());

  Future<void> arrive(String id) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 9, 9), Paint());
    final image = await recorder.endRecording().toImage(9, 9);
    _waiting[id]!.complete(ImageInfo(image: image));
  }
}

class _SlowPicture extends ImageProvider<String> {
  const _SlowPicture(this.id, this.info);

  final String id;
  final Completer<ImageInfo> info;

  @override
  Future<String> obtainKey(ImageConfiguration configuration) async => id;

  @override
  ImageStreamCompleter loadImage(String key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(info.future);
}
