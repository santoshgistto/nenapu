// THROWAWAY. This screen exists to answer two questions on a real
// phone before the AI features are built (issue #55):
//   1. Do the SigLIP 2 image model files load in the app?
//   2. How long does one picture take with each file?
// It is removed again when the indexer is built.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:nenapu_ai/nenapu_ai.dart';
import 'package:path_provider/path_provider.dart';

void openSpikeScreen(BuildContext context) {
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const SpikeScreen()));
}

/// The middle value of [values]; the mean of the middle two when
/// there is an even number.
double median(List<num> values) {
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid].toDouble()
      : (sorted[mid - 1] + sorted[mid]) / 2;
}

class _Candidate {
  const _Candidate(this.label, this.file, this.bytes, this.sha256, this.key);

  final String label;
  final String file;
  final int bytes;
  final String sha256;

  /// Which reference vector in reference.json to compare against.
  final String key;

  Uri get url => Uri.parse(
    'https://huggingface.co/onnx-community/siglip2-base-patch16-224-ONNX'
    '/resolve/dedd1e35000301332db9d8d769b3c0f9d5af72ad/onnx/$file',
  );
}

const _candidates = [
  _Candidate(
    'Half precision (186 MB)',
    'vision_model_fp16.onnx',
    186039516,
    'a1959f7bd3993a607e48839f6d01e25b876fe76afda301b028b78eef68aabd95',
    'fp16',
  ),
  _Candidate(
    '8-bit (95 MB)',
    'vision_model_quantized.onnx',
    94553333,
    '5f2b401c1a4fc095702a5d45348e17ad46c4f87064085365b43c6e8eaa5c0070',
    'int8',
  ),
];

const _runs = 20;

class SpikeScreen extends StatefulWidget {
  const SpikeScreen({super.key});

  @override
  State<SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<SpikeScreen> {
  final _lines = <String>[];
  String _progress = '';
  bool _running = false;

  void _say(String line) {
    if (mounted) setState(() => _lines.add(line));
  }

  void _show(String progress) {
    if (mounted) setState(() => _progress = progress);
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _lines.clear();
    });
    try {
      _say(
        '${Platform.operatingSystem} ${Platform.operatingSystemVersion}, '
        '${Platform.numberOfProcessors} CPU cores',
      );
      final reference = jsonDecode(
        await rootBundle.loadString('assets/ai_spike/reference.json'),
      ) as Map<String, dynamic>;
      final picture = (await rootBundle.load(
        'assets/ai_spike/astronaut_224.png',
      )).buffer.asUint8List();

      final prepare = Stopwatch()..start();
      final input = imageInput(picture);
      _say('Prepare picture: ${prepare.elapsedMilliseconds} ms');

      for (final candidate in _candidates) {
        _say('');
        _say(candidate.label);
        try {
          await _measure(candidate, input, reference);
        } on Object catch (error) {
          _say('  FAILED: $error');
        }
      }
      _say('');
      _say('Done.');
    } on Object catch (error) {
      _say('FAILED: $error');
    } finally {
      _show('');
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _measure(
    _Candidate candidate,
    Float32List input,
    Map<String, dynamic> reference,
  ) async {
    final file = await _ensure(candidate);

    _show('Loading ${candidate.file}');
    final load = Stopwatch()..start();
    final model = await SiglipImageModel.load(file.path);
    _say('  Load: ${load.elapsedMilliseconds} ms');

    try {
      // The first run includes one-off setup, so it is reported apart.
      final first = Stopwatch()..start();
      var vector = await model.embed(input);
      _say('  First picture: ${first.elapsedMilliseconds} ms');

      final timings = <int>[];
      for (var i = 0; i < _runs; i++) {
        _show('Picture ${i + 1} of $_runs');
        final watch = Stopwatch()..start();
        vector = await model.embed(input);
        timings.add(watch.elapsedMilliseconds);
      }
      timings.sort();
      _say(
        '  Per picture: median ${median(timings).round()} ms '
        '(fastest ${timings.first}, slowest ${timings.last})',
      );

      final expected = Float32List.fromList([
        for (final v in reference[candidate.key] as List) (v as num).toDouble(),
      ]);
      _say(
        '  Match with reference: ${cosine(vector, expected).toStringAsFixed(4)}',
      );
    } finally {
      await model.close();
    }
  }

  /// Returns the model file, downloading and checking it first if it
  /// is not already here.
  Future<File> _ensure(_Candidate candidate) async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/ai_spike',
    );
    await dir.create(recursive: true);
    final file = File('${dir.path}/${candidate.file}');
    if (await file.exists() && await file.length() == candidate.bytes) {
      _say('  Already downloaded');
      return file;
    }

    final part = File('${file.path}.part');
    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', candidate.url));
      if (response.statusCode != 200) {
        throw HttpException('Download answered ${response.statusCode}');
      }
      final sink = part.openWrite();
      var received = 0;
      var lastShown = -1;
      final watch = Stopwatch()..start();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          final percent = received * 100 ~/ candidate.bytes;
          if (percent != lastShown) {
            lastShown = percent;
            _show('Downloading ${candidate.file}: $percent%');
          }
        }
      } finally {
        await sink.close();
      }
      _say('  Download: ${watch.elapsed.inSeconds} s');
    } finally {
      client.close();
    }

    _show('Checking ${candidate.file}');
    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != candidate.sha256) {
      await part.delete();
      throw const FormatException('The downloaded file failed its check.');
    }
    return part.rename(file.path);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Model test')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Downloads two versions of the picture model (about 280 MB in '
            'total, use Wi-Fi) and times each on this phone. Keep the app '
            'open until it says Done.',
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _running ? null : _run,
            child: const Text('Run the test'),
          ),
          const SizedBox(height: 16),
          if (_progress.isNotEmpty) ...[
            Text(_progress),
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
            const SizedBox(height: 16),
          ],
          SelectableText(
            _lines.join('\n'),
            style: const TextStyle(fontFamily: 'monospace'),
          ),
        ],
      ),
    );
  }
}
