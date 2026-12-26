import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nenapu/src/people/people.dart';
import 'package:nenapu/src/people/questions.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu_ui/nenapu_ui.dart';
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
            takenAt: '2024-03-20 10:0${9 - i}:00.000Z',
          ),
        FakeServer.assetJson(
          'v0',
          kind: 'video',
          takenAt: '2024-02-01 10:00:00.000Z',
        ),
      ]);
    people = FakePeople(server)
      ..add('p1', 'Amma', ['a0', 'a1', 'a2'])
      ..add('p2', 'Ravi', ['a3', 'a4', 'a1'])
      ..add('p3', '', ['a5', 'a6', 'a7']);
  });

  Finder tile(String id) => find.byKey(ValueKey('tile-$id')).hitTestable();
  Finder face(String id) => find.byKey(ValueKey('face-$id'));

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t,
    String route, {
    Size window = const Size(400, 800),
  }) async {
    final container = await pumpSignedInApp(t, server, window: window);
    container.read(routerProvider).go(route);
    await t.pumpAndSettle();
  }

  /// Opens a photo from the timeline with its details.
  Future<void> details(WidgetTester t, String id) async {
    await pumpSignedInApp(t, server);
    await tap(t, tile(id));
    await tap(t, find.byTooltip('Details'));
  }

  group('not in these photos', () {
    testWidgets('several at once', (t) async {
      await open(t, Routes.person('p1'));
      await t.longPress(tile('a0'));
      await t.pumpAndSettle();
      await tap(t, tile('a1'));
      await tap(t, find.byTooltip('Not Amma'));
      expect(tile('a0'), findsNothing);
      expect(tile('a2'), findsOneWidget);
      expect(people.byId('p1')!.assets, ['a2']);
    });

    testWidgets('from the page that shows the faces', (t) async {
      await open(t, Routes.person('p1'));
      await tap(t, find.text('Remove wrong photos'));
      expect(find.textContaining('that is not Amma'), findsOneWidget);
      final remove = find.byType(FilledButton);
      expect(t.widget<FilledButton>(remove).onPressed, isNull);

      Finder choice(String id) => find.byKey(ValueKey('choose-$id'));
      await tap(t, choice('a0'));
      await tap(t, choice('a1'));
      await tap(t, choice('a2'));
      // Not that one after all.
      await tap(t, choice('a0'));
      await tap(t, find.text('Remove 2 photos'));

      expect(people.byId('p1')!.assets, ['a0']);
      expect(tile('a0'), findsOneWidget);
      expect(tile('a1'), findsNothing);
      expect(find.text('1 photo'), findsOneWidget);
    });

    testWidgets('leaving that page changes nothing', (t) async {
      await open(t, Routes.person('p1'));
      await tap(t, find.text('Remove wrong photos'));
      await tap(t, find.byKey(const ValueKey('choose-a0')));
      await tap(t, find.byType(CloseButton));
      expect(people.byId('p1')!.assets, hasLength(3));
    });

    testWidgets('come back when it cannot be saved', (t) async {
      people.refuses = true;
      await open(t, Routes.person('p1'));
      await t.longPress(tile('a0'));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('Not Amma'));
      expect(tile('a0'), findsOneWidget);
      expect(find.text("Couldn't save that. Try again."), findsOneWidget);
    });

    testWidgets('all of them leads back to People', (t) async {
      await open(t, Routes.person('p1'));
      await t.longPress(tile('a0'));
      await t.pumpAndSettle();
      await tap(t, tile('a1'));
      await tap(t, tile('a2'));
      await tap(t, find.byTooltip('Not Amma'));
      expect(find.byType(PersonTile), findsNWidgets(2));
    });
  });

  group('questions', () {
    setUp(() {
      people.strangers['x-1'] = 'a8';
      people.questions.addAll([
        ('p1', other: 'p3', face: null),
        ('p2', other: null, face: 'x-1'),
      ]);
    });

    testWidgets('one at a time, until there are none', (t) async {
      await open(t, Routes.people);
      expect(find.text('Same person?'), findsOneWidget);
      await tap(t, find.text('No'));
      expect(people.answers.last, containsPair('same', false));
      expect(people.answers.last, containsPair('other', 'p3'));

      expect(find.text('Is this Ravi?'), findsOneWidget);
      await tap(t, find.text('Yes'));
      expect(people.answers.last, containsPair('face', 'x-1'));
      expect(people.byId('p2')!.assets, contains('a8'));
      expect(find.text('4 photos'), findsOneWidget);
      expect(find.text('Yes'), findsNothing);
    });

    testWidgets('yes brings two people together', (t) async {
      await open(t, Routes.people);
      await tap(t, find.text('Yes'));
      expect(find.byType(PersonTile), findsNWidgets(2));
      expect(find.text('6 photos'), findsOneWidget);
    });

    testWidgets('an answer that cannot be saved is asked again', (t) async {
      people.refuses = true;
      await open(t, Routes.people);
      await tap(t, find.text('No'));
      expect(find.text('Same person?'), findsOneWidget);
      expect(find.text("Couldn't save the answer. Try again."), findsOneWidget);
    });
  });

  testWidgets('an answered question does not come back with a late reply', (
    t,
  ) async {
    people.questions.addAll([
      ('p1', other: 'p3', face: null),
      ('p2', other: 'p3', face: null),
    ]);
    final container = await pumpSignedInApp(t, server);
    container.read(routerProvider).go(Routes.people);
    await t.pumpAndSettle();
    // The list is being read again, from before the answer.
    final before = [...people.questions];
    final late = Completer<void>();
    people.beforeQuestions = () async {
      await late.future;
      people.questions
        ..clear()
        ..addAll(before);
    };
    container.read(peopleProvider.notifier).refresh().ignore();
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('No'));
    await t.pump(const Duration(milliseconds: 50));
    late.complete();
    await t.pumpAndSettle();
    final shown = container.read(questionsProvider).value!;
    expect(shown.map((q) => q.person.id), ['p2']);
  });

  group('in the details of a photo', () {
    testWidgets('a screen reader can open the choices', (t) async {
      final handle = t.ensureSemantics();
      people.strangers['x-1'] = 'a0';
      people.strangers['x-2'] = 'a0';
      await details(t, 'a0');
      expect(
        t.getSemantics(find.bySemanticsLabel('Amma')),
        isSemantics(isButton: true, hasTapAction: true),
      );
      expect(find.bySemanticsLabel('Add name, face 2'), findsOneWidget);
      expect(find.bySemanticsLabel('Add name, face 3'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('who is in it, following the photo', (t) async {
      server.assets.removeWhere((a) => a['id'] == 'a2');
      await pumpSignedInApp(t, server, window: const Size(1360, 900));
      await tap(t, tile('a1'));
      await tap(t, find.byTooltip('Details'));
      expect(face('a1-p1'), findsOneWidget);
      expect(face('a1-p2'), findsOneWidget);
      await tap(t, find.byTooltip('Next'));
      expect(face('a1-p1'), findsNothing);
      expect(face('a3-p2'), findsOneWidget);
    });

    testWidgets('opens all their photos', (t) async {
      await details(t, 'a0');
      await tap(t, face('a0-p1'));
      await tap(t, find.text('All photos of Amma'));
      expect(find.text('Amma'), findsOneWidget);
      expect(tile('a2'), findsOneWidget);
      expect(tile('a3'), findsNothing);
      await tap(t, find.byType(BackButton));
      expect(find.byType(PersonTile), findsNWidgets(3));
    });

    testWidgets('not them', (t) async {
      await details(t, 'a0');
      await tap(t, face('a0-p1'));
      await tap(t, find.text('Not Amma'));
      expect(people.byId('p1')!.assets, ['a1', 'a2']);
      expect(
        find.descendant(of: face('a0-p1'), matching: find.text('Add name')),
        findsOneWidget,
      );
    });

    testWidgets('somebody else', (t) async {
      await details(t, 'a0');
      await tap(t, face('a0-p1'));
      await tap(t, find.text('Somebody else…'));
      await tap(t, find.text('Ravi'));
      expect(people.byId('p2')!.assets, contains('a0'));
      expect(face('a0-p2'), findsOneWidget);
    });

    testWidgets('a stranger gets a new name, which shows in People', (t) async {
      people.strangers['x-1'] = 'a8';
      await details(t, 'a8');
      await tap(t, face('x-1'));
      await tap(t, find.text('New name'));
      await t.enterText(find.byType(TextField), 'Appa');
      await t.pump();
      await tap(t, find.text('Save'));
      expect(people.byId('newAppa')!.assets, ['a8']);
      expect(find.text('Appa'), findsOneWidget);
    });

    testWidgets('a name goes to the whole group', (t) async {
      await details(t, 'a5');
      await tap(t, face('a5-p3'));
      await tap(t, find.text('Add name').last);
      await t.enterText(find.byType(TextField), 'Appa');
      await t.pump();
      await tap(t, find.text('Save'));
      expect(people.byId('p3')!.name, 'Appa');
      expect(people.byId('p3')!.assets, hasLength(3));
    });

    testWidgets('a correction that fails says so', (t) async {
      people.refuses = true;
      await details(t, 'a0');
      await tap(t, face('a0-p1'));
      await tap(t, find.text('Not Amma'));
      expect(people.byId('p1')!.assets, contains('a0'));
      expect(face('a0-p1'), findsOneWidget);
    });

    testWidgets('nothing without faces', (t) async {
      await details(t, 'a8');
      expect(find.text('Date'), findsOneWidget);
      expect(find.text('People').hitTestable(), findsNothing);
    });

    testWidgets('nothing on an older server', (t) async {
      server.knowsPeople = false;
      await details(t, 'a0');
      expect(find.text('Date'), findsOneWidget);
      expect(face('a0-p1'), findsNothing);
    });
  });
}
