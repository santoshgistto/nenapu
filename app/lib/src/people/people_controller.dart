import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:pocketbase/pocketbase.dart' show ClientException;

import '../api/nenapu_client.dart';
import '../auth/auth_controller.dart';
import '../indexing/index_controller.dart';
import '../indexing/index_platform.dart' as platform;
import '../indexing/pending_photos.dart';
import '../indexing/scan_controller.dart';
import 'face_model_source.dart';
import 'face_scanner.dart';
import 'people.dart';

final faceModelSourceProvider = Provider<FaceModelSource>(
  (ref) => platform.createFaceModelSource(),
);

/// Whether the user has turned "Group people" on. Off until they do.
final peopleEnabledProvider = AsyncNotifierProvider<ScanSwitch, bool>(
  _PeopleEnabled.new,
);

class _PeopleEnabled extends ScanSwitch {
  // For one account: another on the same phone is asked on its own.
  @override
  String get key => switch (ref.read(authControllerProvider)) {
    SignedIn(:final userId) => 'people.enabled.$userId',
    _ => 'people.enabled',
  };

  @override
  Future<bool> build() {
    ref.watch(
      authControllerProvider.select(
        (auth) => auth is SignedIn ? auth.userId : null,
      ),
    );
    return super.build();
  }
}

final faceScanProvider = NotifierProvider<FaceScanController, IndexStatus>(
  FaceScanController.new,
);

/// Looks for faces in the photos. The search index goes first: both at
/// once would only slow the phone down.
class FaceScanController extends ScanController<FaceReader> {
  /// The copy of a photo that faces are read from. In the smaller one of
  /// the search index, those in group photos are too small to recognize.
  static const longEdge = readEdge;

  IndexController get _index => ref.read(indexControllerProvider.notifier);

  @override
  IndexStatus build() {
    final status = super.build();
    if (status.phase == IndexPhase.unsupported) return status;
    // Keeps the search index alive, and hears when it starts and ends.
    ref.listen(indexControllerProvider, (_, _) {});
    final index = _index;
    void turn() {
      if (index.busy.value) {
        pause();
      } else {
        evaluate();
      }
    }

    index.busy.addListener(turn);
    ref.onDispose(() => index.busy.removeListener(turn));
    return status;
  }

  @override
  bool get mayStart => super.mayStart && !_index.busy.value;

  @override
  AsyncNotifierProvider<ScanSwitch, bool> get enabledProvider =>
      peopleEnabledProvider;

  @override
  String get all => FaceScanner.photos;

  @override
  String get done => FaceScanner.finished;

  @override
  Future<bool> downloaded() => ref.read(faceModelSourceProvider).downloaded();

  @override
  Future<FaceReader> load(void Function(int received, int total) onProgress) =>
      ref.read(faceModelSourceProvider).load(onProgress: onProgress);

  @override
  Future<void> release(FaceReader model) => model.close();

  @override
  PhotoScan scan(ScanSetup setup, FaceReader model) => FaceScanner(
    client: setup.client,
    ownerId: setup.ownerId,
    givenUp: setup.givenUp,
    source: setup.source(longEdge),
    reader: model,
  );

  /// Turns grouping off and deletes everything known about faces, for the
  /// whole account. Returns false when the server could not be asked; it
  /// is off all the same.
  Future<bool> deleteEverything() async {
    final client = ref.read(nenapuClientProvider);
    await ref.read(peopleEnabledProvider.notifier).set(false);
    // The photo in hand is finished, and not sent, before anything is
    // deleted.
    await idle;
    if (client == null) return false;
    try {
      await client.guard(
        () => client.pb.send<void>('/api/nenapu/faces', method: 'DELETE'),
      );
      if (ref.mounted) ref.read(peopleChangesProvider.notifier).changed();
      return true;
    } on ClientException {
      return false;
    } on Unauthorized {
      return false;
    }
  }
}
