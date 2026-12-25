import '../api/nenapu_client.dart';
import '../library/asset.dart';

/// How one run through the photos went.
class IndexProgress {
  const IndexProgress({
    required this.indexed,
    required this.skipped,
    required this.waiting,
  });

  /// Photos that were finished in this run.
  final int indexed;

  /// Photos with no readable picture, left out for this session.
  final int skipped;

  /// Photos whose picture is only on the server, waiting for Wi-Fi.
  final int waiting;
}

/// What became of one photo.
enum PhotoOutcome { done, skipped, waiting }

/// Something that goes through the photos that still need it.
abstract interface class PhotoScan {
  Future<IndexProgress> run({
    void Function(IndexProgress progress)? onProgress,
  });

  /// Ends the current run once the photo in hand is finished.
  void stop();
}

/// Goes through an account's photos that match [filter], oldest first.
/// The work on a photo is expected to make it stop matching.
class PendingPhotos {
  PendingPhotos({
    required this.client,
    required this.ownerId,
    required this.filter,
    this.pageSize = 200,
    Set<String>? givenUp,
  }) : _skipped = givenUp ?? {};

  final NenapuClient client;
  final String ownerId;

  /// In PocketBase's filter language, besides the owner.
  final String filter;
  final int pageSize;

  /// Assets that could not be read. They keep matching on the server, and
  /// are not tried again until the app is restarted.
  final Set<String> _skipped;
  bool _stopped = false;

  /// Whether the current run has been told to end.
  bool get stopped => _stopped;

  void stop() => _stopped = true;

  /// Throws when the server cannot be reached or the session has ended;
  /// what was finished up to then stays finished.
  Future<IndexProgress> run(
    Future<PhotoOutcome> Function(Asset asset) work, {
    void Function(IndexProgress progress)? onProgress,
  }) async {
    _stopped = false;
    var done = 0;
    var waiting = 0;
    // Seen in this run and still pending on the server: skipped or
    // waiting. They stay at the front of the server's list, so the
    // next unseen photo comes after this many.
    var stillPending = 0;
    final seen = <String>{};
    IndexProgress progress() => IndexProgress(
      indexed: done,
      skipped: _skipped.length,
      waiting: waiting,
    );

    var page = 1;
    while (!_stopped) {
      final result = await client.guard(
        () => client.pb
            .collection('assets')
            .getList(
              page: page,
              perPage: pageSize,
              skipTotal: true,
              filter: client.pb.filter('owner = {:owner} && $filter', {
                'owner': ownerId,
              }),
              sort: 'created,id',
            ),
      );

      var fresh = 0;
      for (final record in result.items) {
        if (_stopped) break;
        if (!seen.add(record.id)) continue;
        fresh++;
        if (_skipped.contains(record.id)) {
          stillPending++;
          continue;
        }
        switch (await work(Asset.fromRecord(record))) {
          case PhotoOutcome.done:
            done++;
          case PhotoOutcome.skipped:
            _skipped.add(record.id);
            stillPending++;
          case PhotoOutcome.waiting:
            waiting++;
            stillPending++;
        }
        onProgress?.call(progress());
      }

      if (result.items.length < pageSize) break;
      // A full page with nothing new means the list moved under us
      // (another device is working too); look further on.
      page = fresh == 0 ? page + 1 : stillPending ~/ pageSize + 1;
    }
    return progress();
  }
}
