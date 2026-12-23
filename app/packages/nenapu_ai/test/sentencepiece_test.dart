import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nenapu_ai/nenapu_ai.dart';

void main() {
  late SentencePieceBpe tokenizer;
  late List<dynamic> fixtures;

  setUpAll(() {
    tokenizer = SentencePieceBpe.load(
      File('test/fixtures/tokenizer.model').readAsBytesSync(),
    );
    fixtures = jsonDecode(
      File('test/fixtures/tokenizer_fixtures.json').readAsStringSync(),
    ) as List<dynamic>;
  });

  test('gives the same ids as the reference library for every fixture', () {
    expect(fixtures.length, greaterThanOrEqualTo(200));
    final wrong = <String>[];
    for (final fixture in fixtures) {
      final text = fixture['text'] as String;
      final expected = (fixture['ids'] as List).cast<int>();
      final got = tokenizer.encode(text.toLowerCase());
      if (got.length != expected.length ||
          !Iterable<int>.generate(got.length)
              .every((i) => got[i] == expected[i])) {
        wrong.add('${jsonEncode(text)}\n  want $expected\n  got  $got');
      }
    }
    expect(wrong, isEmpty, reason: wrong.take(60).join('\n'));
  });

  test('known ids', () {
    expect(tokenizer.encode('a cat'), [235250, 4401]);
    expect(tokenizer.encode('एक घोड़ा'), [124025, 39097, 235631, 93078]);
    expect(tokenizer.encode('  two  spaces '), [139, 9721, 139, 46633, 235248]);
  });

  test('empty text has no ids', () {
    expect(tokenizer.encode(''), isEmpty);
  });

  test('user-defined pieces are never split', () {
    expect(tokenizer.encode('<mask>'), [4]);
    expect(tokenizer.encode('<unused5>'), [12]);
    final ids = tokenizer.encode('a<mask>b');
    expect(ids, contains(4));
    expect(ids.length, 3);
  });

  test('a character outside the vocabulary becomes its UTF-8 bytes', () {
    // U+12000 (a cuneiform sign) is not a piece; its bytes F0 92 80 80
    // map to the byte pieces, which start at id 217 for <0x00>.
    expect(tokenizer.encode('\u{12000}'), [
      217 + 0xF0,
      217 + 0x92,
      217 + 0x80,
      217 + 0x80,
    ]);
  });

  test('a character that has its own piece is not split into bytes', () {
    expect(tokenizer.encode('\u{10FFFF}'), [253242]);
  });

  group('siglipInput', () {
    test('lowercases, ends with the end id and pads with 0 to 64', () {
      final input = siglipInput(tokenizer, 'A Cat');
      expect(input, isA<Int64List>());
      expect(input.length, 64);
      expect(input.sublist(0, 3), [235250, 4401, 1]);
      expect(input.sublist(3).every((id) => id == 0), isTrue);
    });

    test('cuts a long query to 63 ids before the end id', () {
      final input = siglipInput(tokenizer, 'word ' * 120);
      expect(input.length, 64);
      expect(input[63], 1);
      expect(input.sublist(0, 63).every((id) => id != 0 && id != 1), isTrue);
    });

    test('an empty query is the end id and padding', () {
      final input = siglipInput(tokenizer, '');
      expect(input.first, 1);
      expect(input.sublist(1).every((id) => id == 0), isTrue);
    });
  });
}
