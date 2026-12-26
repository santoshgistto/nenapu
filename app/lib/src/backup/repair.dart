import 'dart:io';

import 'package:nenapu_media/nenapu_media.dart';

import '../api/nenapu_client.dart';
import 'backup_engine.dart' show hashFile;
import 'backup_store.dart';
import 'repair_server.dart';

/// Completes what is on the server already.
///
/// Until Nenapu asked Android for the place of a photo, Android blanked it
/// in every file it handed out, and photos without a date of their own got
/// the day they reached the phone. This looks at each backed-up item once
/// more. Dates and places go first, as they are quick to send; then the
/// files, each only when the server's is not the same.
///
/// Part of a [BackupEngine]'s pass, which holds the lock for it.
class Repair {
  Repair({
    required this.store,
    required this.library,
    required this.server,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// How many items are worked on at the same time.
  static const concurrency = 2;

  /// After this many failures in a row the server is taken to be away.
  static const _givesUpAfter = 3;

  /// An item the server fails on is left as it is after this many tries.
  static const _maxAttempts = 8;

  static const _waits = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 30),
    Duration(hours: 2),
  ];

  final BackupStore store;
  final LocalLibrary library;
  final RepairServer server;
  final DateTime Function() _now;

  bool _supported = false;
  int _failures = 0;

  /// Whether the server can do this at all. Throws when it cannot be
  /// asked.
  Future<bool> supported() async =>
      _supported = _supported || (await server.look('0' * 64)).knowsDetails;

  /// Prepares a pass. False when there is nothing it could do.
  Future<bool> begin() async {
    _failures = 0;
    try {
      if (!await supported()) return false;
    } on Unauthorized {
      rethrow;
    } on Object {
      return false;
    }
    if (await library.locationAllowed() ?? false) {
      await store.lookAgainForPlaces();
    }
    return true;
  }

  /// Works on the next items. False when there are none to do now.
  ///
  /// Throws [Unauthorized] when the session is over.
  Future<bool> step() async {
    if (_failures >= _givesUpAfter) return false;
    for (final (part, work) in [
      (Looked.details, _details),
      (Looked.file, _file),
    ]) {
      final items = await store.toLookAt(part, _now(), limit: concurrency);
      if (items.isEmpty) continue;
      await Future.wait(items.map((item) => _try(item, work)));
      return true;
    }
    return false;
  }

  Future<void> _try(
    BackupItem item,
    Future<BackupItem> Function(BackupItem) work,
  ) async {
    try {
      final done = await work(item);
      _failures = 0;
      await store.update(
        done.copyWith(attempts: 0, nextAttemptAt: null, error: null),
      );
    } on Unauthorized {
      rethrow;
    } on Object catch (error) {
      _failures++;
      // A server that is away says nothing about this item.
      final away = error is ServerAway;
      final failed = away ? item : await _attempted(item);
      await store.update(
        !away && failed.attempts >= _maxAttempts
            ? failed.copyWith(
                looked: item.looked | Looked.all | Looked.refused,
                attempts: 0,
                nextAttemptAt: null,
              )
            : failed.copyWith(nextAttemptAt: _now().add(_wait(failed))),
      );
    }
  }

  Duration _wait(BackupItem item) =>
      _waits[(item.attempts - 1).clamp(0, _waits.length - 1)];

  /// [item] with one more try, unless [_sending] has counted it.
  Future<BackupItem> _attempted(BackupItem item) async {
    final now = await store.get(item.localId) ?? item;
    return now.attempts > item.attempts
        ? now
        : item.copyWith(attempts: item.attempts + 1);
  }

  /// Counts the try before a file is sent. A large one can take longer than
  /// Android lets background work run, and it would then be the first again
  /// every time.
  Future<void> _sending(BackupItem item) {
    final next = item.copyWith(attempts: item.attempts + 1);
    return store.update(next.copyWith(nextAttemptAt: _now().add(_wait(next))));
  }

  /// What to do with an item the phone does not give.
  Future<BackupItem> _missing(BackupItem item) async {
    if (await library.isGone(item.localId)) {
      return item.copyWith(looked: item.looked | Looked.all | Looked.gone);
    }
    throw const OriginalUnavailable('The phone does not show it.');
  }

  Future<BackupItem> _details(BackupItem item) async {
    final local = await library.item(item.localId);
    if (local == null) return _missing(item);
    final known = await server.look(item.sha256!);
    if (!known.exists) {
      // Deleted for good. It stays that way.
      return item.copyWith(looked: item.looked | Looked.all);
    }

    final date = betterDate(local, known);
    final place =
        (known.lat == 0 && known.lon == 0) && (local.lat != 0 || local.lon != 0)
        ? (lat: local.lat, lon: local.lon)
        : null;
    if (date != null || place != null) {
      await server.correct(
        known.id,
        takenAt: date?.at,
        takenFrom: date?.from,
        place: place,
      );
    }
    var looked = item.looked | Looked.details;
    if (place != null) looked |= Looked.placed;
    if (date?.at != null) looked |= Looked.dated;
    return item.copyWith(remoteId: known.id, looked: looked);
  }

  Future<BackupItem> _file(BackupItem item) async {
    final shown = await library.locationAllowed() ?? false;
    final File original;
    try {
      original = await library.original(item.localId);
    } on OriginalUnavailable {
      return _missing(item);
    }
    try {
      return await _compare(item, original, shown);
    } finally {
      await library.release(original);
    }
  }

  Future<bool> _complete(
    BackupItem item,
    String id,
    String sha,
    File original,
  ) async {
    await _sending(item);
    return server.complete(id, sha, original);
  }

  Future<BackupItem> _compare(
    BackupItem item,
    File original,
    bool shown,
  ) async {
    final before = item.sha256!;
    final known = await server.look(before);
    if (!known.exists) {
      return item.copyWith(looked: item.looked | Looked.all);
    }

    final sha = await hashFile(original);
    final whole = shown && (await library.locationAllowed() ?? false);
    var looked = item.looked | Looked.file;
    if (!whole) looked |= Looked.placeHidden;

    if (whole &&
        sha == before &&
        sha == known.sha256 &&
        item.looked & Looked.placed != 0) {
      // It has a place that it did not have, and yet nothing changed.
      throw StateError('Android still blanks the file.');
    }

    var sameNow = true;
    if (sha == known.sha256) {
      // Sent before, and only the answer was lost; or never blanked.
      if (sha != before) looked |= Looked.completed;
    } else if (sha == before) {
      // Another phone has sent the whole one.
    } else if (!whole) {
      // Changed since by another app. What was backed up stays.
      sameNow = false;
    } else if (await _complete(item, known.id, sha, original)) {
      looked |= Looked.completed;
    } else {
      looked |= Looked.refused;
      sameNow = false;
    }

    if (sameNow && !known.preview) {
      List<int>? preview;
      try {
        preview = await library.preview(item.localId);
      } on Object {
        // The phone cannot make one either.
      }
      if (preview != null && preview.isNotEmpty) {
        await server.addPreview(known.id, preview);
        looked |= Looked.previewed;
      }
    }
    return item.copyWith(
      remoteId: known.id,
      sha256: sameNow ? sha : before,
      looked: looked,
    );
  }
}

/// What to correct about the date the server has for [local], or null.
/// Without `at`, the date is right and only where it comes from is not
/// known yet.
///
/// The server's date is replaced only when it is the one Nenapu got wrong:
/// the day the item reached the phone. Another one was the camera's, even
/// if the file has lost it since.
({DateTime? at, TakenFrom from})? betterDate(
  LocalItem local,
  ExistsResult known,
) {
  final from = local.takenFrom;
  final at = local.takenAt;
  final kept = known.takenAt;
  final keptFrom = known.takenFrom;
  if (from == null || at == null) return null;
  if (keptFrom != null && keptFrom.index <= from.index) return null;
  if (kept == null) return (at: at, from: from);
  if (_same(kept, at)) return (at: null, from: from);
  if (keptFrom != null) return (at: at, from: from);

  final added = local.addedAt;
  if (added == null) return null;
  // It reached another phone on another day. A name says the day it was
  // sent or taken, so the camera's date cannot be much later.
  final wrong =
      _same(kept, added) ||
      from == TakenFrom.name && kept.difference(at) > const Duration(days: 2);
  return wrong ? (at: at, from: from) : null;
}

bool _same(DateTime a, DateTime b) =>
    a.difference(b).abs() < const Duration(seconds: 2);
