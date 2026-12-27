import 'package:flutter/widgets.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu/src/api/server_url.dart';
import 'package:nenapu/src/api/nenapu_client.dart';
import 'package:nenapu/src/router.dart';
import 'package:nenapu/src/version/server_version.dart';
import 'package:nenapu/src/version/version.dart';

import '../fake_server.dart';
import '../signed_in.dart';

void main() {
  testWidgets('a newer server covers the app until the app is updated', (
    t,
  ) async {
    final server = FakeServer()..serverFit = fit + 1;
    final c = await pumpSignedInApp(t, server);
    expect(find.text('Update the Nenapu app'), findsOneWidget);
    expect(find.text('Photos'), findsNothing);

    server.serverFit = fit;
    await t.tap(find.text('Check again'));
    await t.pumpAndSettle();
    expect(find.text('Update the Nenapu app'), findsNothing);
    expect(c.read(misfitProvider), isFalse);
  });

  testWidgets('an older server is to be updated', (t) async {
    await pumpSignedInApp(t, FakeServer()..serverFit = fit - 1);
    expect(find.text('Update your Nenapu server'), findsOneWidget);
  });

  testWidgets('a server that does not answer covers nothing', (t) async {
    final server = FakeServer()..reachable = false;
    final c = await pumpSignedInApp(t, server);
    expect(c.read(serverVersionProvider), isNull);
    expect(find.text('Update your Nenapu server'), findsNothing);
  });

  testWidgets('settings say both versions', (t) async {
    final c = await pumpSignedInApp(t, FakeServer());
    c.read(routerProvider).go(Routes.settings);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Version'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('App development\nServer 9.8.7'), findsOneWidget);
  });

  test('signing in to a server that does not fit says which is old', () async {
    for (final (theirs, failure) in [
      (fit + 1, ServerCheckFailure.appIsOld),
      (fit - 1, ServerCheckFailure.serverIsOld),
    ]) {
      final server = FakeServer()..serverFit = theirs;
      final client = NenapuClient(
        'https://photos.example.com',
        httpClientFactory: server.client,
      );
      await expectLater(client.checkServer(), throwsA(failure));
    }
  });
}
