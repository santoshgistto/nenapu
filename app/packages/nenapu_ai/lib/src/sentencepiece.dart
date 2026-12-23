import 'dart:convert';
import 'dart:typed_data';

// Piece types in a SentencePiece model file. Control (3) and byte (6)
// pieces are never looked up by text, so they need no constant here.
const _typeNormal = 1;
const _typeUnknown = 2;
const _typeUserDefined = 4;
const _typeUnused = 5;

const _space = '\u2581'; // the "lower one eighth block" that stands for a space

class _Piece {
  _Piece(this.text, this.score, this.type);
  final String text;
  final double score;
  final int type;
}

/// A node of the trie used to find user-defined pieces in text.
class _Node {
  final Map<int, _Node> next = {};
  int? id;
}

/// SigLIP 2's tokenizer: SentencePiece BPE over a 256,000-piece
/// vocabulary, with byte fallback for characters outside it.
///
/// It reproduces the reference `sentencepiece` library's encoding for
/// this model: no text normalization, spaces escaped as U+2581 with no
/// dummy prefix, user-defined pieces kept whole.
class SentencePieceBpe {
  SentencePieceBpe._(this._pieces, this._ids, this._userDefined, this._unk);

  final List<_Piece> _pieces;
  final Map<String, int> _ids;
  final _Node _userDefined;
  final int _unk;

  /// Reads a serialized `ModelProto` (the `tokenizer.model` file).
  factory SentencePieceBpe.load(Uint8List modelProto) {
    final pieces = <_Piece>[];
    var unk = 0;
    final reader = _ProtoReader(modelProto);
    while (!reader.done) {
      final (field, wire) = reader.tag();
      if (field == 1 && wire == 2) {
        final sub = _ProtoReader(reader.bytes());
        var text = '';
        var score = 0.0;
        var type = _typeNormal;
        while (!sub.done) {
          final (f, w) = sub.tag();
          if (f == 1 && w == 2) {
            text = _decodeText(sub.bytes());
          } else if (f == 2 && w == 5) {
            score = sub.float32();
          } else if (f == 3 && w == 0) {
            type = sub.varint();
          } else {
            sub.skip(w);
          }
        }
        if (type == _typeUnknown) unk = pieces.length;
        pieces.add(_Piece(text, score, type));
      } else {
        reader.skip(wire);
      }
    }

    final ids = <String, int>{};
    final userDefined = _Node();
    for (var i = 0; i < pieces.length; i++) {
      final piece = pieces[i];
      ids.putIfAbsent(piece.text, () => i);
      if (piece.type == _typeUserDefined) {
        var node = userDefined;
        for (final rune in piece.text.runes) {
          node = node.next.putIfAbsent(rune, _Node.new);
        }
        node.id ??= i;
      }
    }
    return SentencePieceBpe._(pieces, ids, userDefined, unk);
  }

  /// The ids for [text], exactly as the reference library gives them.
  List<int> encode(String text) {
    if (text.isEmpty) return const [];
    final runes = text.replaceAll(' ', _space).runes.toList();

    // Split into words. A word starts at a space mark that does not
    // follow another one, so a run of spaces stays together.
    final words = <List<int>>[];
    var current = <int>[];
    var inSpaces = false;
    var i = 0;
    while (i < runes.length) {
      // Longest user-defined piece starting here, if any.
      var node = _userDefined;
      int? matchId;
      var matchLength = 0;
      for (var j = i; j < runes.length; j++) {
        final next = node.next[runes[j]];
        if (next == null) break;
        node = next;
        if (node.id != null) {
          matchId = node.id;
          matchLength = j - i + 1;
        }
      }
      if (matchId != null) {
        if (current.isNotEmpty) words.add(current);
        words.add([-matchId - 1]); // negative marks a frozen symbol
        current = <int>[];
        inSpaces = false;
        i += matchLength;
        continue;
      }
      final isSpace = runes[i] == 0x2581;
      if (isSpace && !inSpaces && current.isNotEmpty) {
        words.add(current);
        current = <int>[];
      }
      inSpaces = isSpace;
      current.add(runes[i]);
      i++;
    }
    if (current.isNotEmpty) words.add(current);

    final out = <int>[];
    for (final word in words) {
      if (word.length == 1 && word[0] < 0) {
        out.add(-word[0] - 1);
      } else {
        _bpe(word, out);
      }
    }
    return out;
  }

  /// Merges the characters of one word into pieces and appends their
  /// ids to [out].
  void _bpe(List<int> word, List<int> out) {
    final texts = [for (final rune in word) String.fromCharCode(rune)];
    while (texts.length > 1) {
      var best = -1;
      var bestScore = double.negativeInfinity;
      for (var k = 0; k + 1 < texts.length; k++) {
        final id = _ids[texts[k] + texts[k + 1]];
        if (id == null) continue;
        final piece = _pieces[id];
        if (piece.type != _typeNormal && piece.type != _typeUserDefined) {
          continue;
        }
        if (piece.score > bestScore) {
          bestScore = piece.score;
          best = k;
        }
      }
      if (best < 0) break;
      texts[best] = texts[best] + texts[best + 1];
      texts.removeAt(best + 1);
    }
    for (final symbol in texts) {
      final id = _ids[symbol];
      if (id != null && _pieces[id].type != _typeUnused) {
        out.add(id);
        continue;
      }
      // Not a piece: spell it out as UTF-8 bytes.
      for (final byte in utf8.encode(symbol)) {
        out.add(_ids[_byteText(byte)] ?? _unk);
      }
    }
  }

  static String _byteText(int byte) =>
      '<0x${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}>';
}

/// The ids to give the SigLIP 2 text model for a typed [query]: the
/// text is lowercased, cut to 63 ids, ended with the end id (1) and
/// padded with 0 to exactly 64.
Int64List siglipInput(SentencePieceBpe tokenizer, String query) {
  const length = 64;
  final ids = tokenizer.encode(query.toLowerCase());
  final cut = ids.length > length - 1 ? ids.sublist(0, length - 1) : ids;
  return Int64List.fromList([
    ...cut,
    1,
    ...List.filled(length - 1 - cut.length, 0),
  ]);
}

/// Decodes UTF-8 without dropping byte-order marks. Dart's own decoder
/// strips one leading U+FEFF, and some pieces of the model consist of
/// exactly that character, so their text must survive intact.
String _decodeText(Uint8List bytes) {
  var boms = 0;
  while (bytes.length >= (boms + 1) * 3 &&
      bytes[boms * 3] == 0xEF &&
      bytes[boms * 3 + 1] == 0xBB &&
      bytes[boms * 3 + 2] == 0xBF) {
    boms++;
  }
  final rest = utf8.decode(
    boms == 0 ? bytes : Uint8List.sublistView(bytes, boms * 3),
  );
  return boms == 0 ? rest : '\ufeff' * boms + rest;
}

/// A minimal reader for the protobuf wire format: just enough to walk
/// the fields of a SentencePiece model.
class _ProtoReader {
  _ProtoReader(this._data);

  final Uint8List _data;
  int _at = 0;

  bool get done => _at >= _data.length;

  /// Reads the next field's number and wire type.
  (int, int) tag() {
    final key = varint();
    return (key >> 3, key & 7);
  }

  int varint() {
    var result = 0;
    var shift = 0;
    while (true) {
      final byte = _data[_at++];
      result |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) return result;
      shift += 7;
    }
  }

  Uint8List bytes() {
    final length = varint();
    final view = Uint8List.sublistView(_data, _at, _at + length);
    _at += length;
    return view;
  }

  double float32() {
    final value = ByteData.sublistView(
      _data,
      _at,
      _at + 4,
    ).getFloat32(0, Endian.little);
    _at += 4;
    return value;
  }

  void skip(int wire) {
    switch (wire) {
      case 0:
        varint();
      case 1:
        _at += 8;
      case 2:
        bytes();
      case 5:
        _at += 4;
      default:
        throw FormatException('Unsupported wire type $wire in the model.');
    }
  }
}
