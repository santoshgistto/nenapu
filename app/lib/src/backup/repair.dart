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
  bool? _placesShown;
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
    _placesShown = await library.locationAllowed();
    if (_placesShown ?? false) await store.lookAgainForPlaces();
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
      final attempts = item.attempts + (away ? 0 : 1);
      await store.update(
        attempts >= _maxAttempts
            ? item.copyWith(
                looked: item.looked | Looked.all | Looked.refused,
                attempts: 0,
                nextAttemptAt: null,
              )
            : item.copyWith(
                attempts: attempts,
                nextAttemptAt: _now().add(
                  _waits[attempts.clamp(0, _waits.length - 1)],
                ),
              ),
      );
    }
  }

  Future<BackupItem> _details(BackupItem item) async {
    final local = await library.item(item.localId);
    if (local == null) {
      return item.copyWith(looked: item.looked | Looked.all | Looked.gone);
    }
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
    if (date?.at != null) looked |= Looked.dated;
    return item.copyWith(remoteId: known.id, looked: looked);
  }

  Future<BackupItem> _file(BackupItem item) async {
    final File original;
    try {
      original = await library.original(item.localId);
    } on OriginalUnavailable {
      return item.copyWith(looked: item.looked | Looked.all | Looked.gone);
    }
    try {
      return await _compare(item, original);
    } finally {
      await library.release(original);
    }
  }

  Future<BackupItem> _compare(BackupItem item, File original) async {
    final before = item.sha256!;
    final known = await server.look(before);
    if (!known.exists) {
      return item.copyWith(looked: item.looked | Looked.all);
    }

    final sha = await hashFile(original);
    final whole = library.isWhole(original);
    var looked = item.looked | Looked.file;
    // While it is not known whether places are shown, as in background
    // work, the app looks again.
    if (!whole && _placesShown != true) looked |= Looked.placeHidden;

    var sameNow = true;
    if (sha == known.sha256) {
      // Sent before, and only the answer was lost; or never blanked.
      if (sha != before) looked |= Looked.completed;
    } else if (sha == before) {
      // Another phone has sent the whole one.
    } else if (!whole) {
      // Changed since by another app. What was backed up stays.
      sameNow = false;
    } else if (await server.complete(known.id, sha, original)) {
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
