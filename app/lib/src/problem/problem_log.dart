import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Takes out of [text] whatever could be about somebody's photos or home:
/// addresses, files, emails, and everything in quotation marks.
String withoutPrivate(String text) {
  var out = text;
  for (final (pattern, word) in [
    (RegExp(r'''(["'`“‘«]).*?["'`”’»]''', dotAll: true), '[text]'),
    (RegExp(r'[a-z][a-z0-9+.-]*://\S+', caseSensitive: false), '[address]'),
    (RegExp(r'\S+@\S+'), '[email]'),
    (RegExp(r'\b\d{1,3}(\.\d{1,3}){3}(:\d+)?\b'), '[address]'),
    (
      RegExp(r'\[?([0-9a-f]{0,4}:){3,}[0-9a-f:.]*\]?', caseSensitive: false),
      '[address]',
    ),
    (RegExp(r'(?<![\w.])(/[^\s/:,;()]+){2,}/?'), '[path]'),
    (
      RegExp(
        r'\S+\.(jpe?g|png|heic|heif|gif|webp|dng|mp4|mov|3gp|webm|mkv|db)\b',
        caseSensitive: false,
      ),
      '[file]',
    ),
    (
      RegExp(
        r'\b([\w-]+\.)+(com|net|org|io|dev|app|me|home|lan|local|internal|ts\.net|in|de|uk)\b(:\d+)?',
        caseSensitive: false,
      ),
      '[address]',
    ),
    // Fingerprints, tokens, ids.
    (RegExp(r'\b[\w-]*\d[\w-]{14,}\b'), '[id]'),
  ]) {
    out = out.replaceAll(pattern, word);
  }
  return out;
}

const _key = 'problems';
const _most = 30;

/// Errors nobody caught, the last ones, on this device only. They are
/// cleaned before they are kept, and leave it only with a report somebody
/// has read and shared.
Future<List<String>> loadProblems() async =>
    (await SharedPreferences.getInstance()).getStringList(_key) ?? const [];

Future<void> forgetProblems() async =>
    (await SharedPreferences.getInstance()).remove(_key);

Future<void> noteProblem(Object error, StackTrace? stack) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final kept = prefs.getStringList(_key) ?? const <String>[];
    final at = clock.now().toUtc().toIso8601String().substring(0, 16);
    final text = withoutPrivate('$error').replaceAll(RegExp(r'\s+'), ' ');
    final entry = [
      '$at ${error.runtimeType}: '
          '${text.length > 300 ? text.substring(0, 300) : text}',
      ...ownFrames(stack).map((frame) => '    $frame'),
    ].join('\n');
    // One error can come with every frame.
    if (kept.isNotEmpty && kept.last.substring(16) == entry.substring(16)) {
      return;
    }
    await prefs.setStringList(_key, [
      ...kept.skip(kept.length < _most ? 0 : kept.length - _most + 1),
      entry,
    ]);
  } on Object {
    // Nothing more can be done about it.
  }
}

/// Where in Nenapu's own code it happened.
Iterable<String> ownFrames(StackTrace? stack) => '${stack ?? ''}'
    .split('\n')
    .map((line) => RegExp(r'package:(nenapu\w*/[^)]*)').firstMatch(line)?[1])
    .nonNulls
    .take(5);

/// Keeps errors nobody caught.
void watchForProblems() {
  final shown = FlutterError.onError;
  FlutterError.onError = (details) {
    noteProblem(details.exception, details.stack);
    shown?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    noteProblem(error, stack);
    // Goes on as it would without this.
    return false;
  };
}
