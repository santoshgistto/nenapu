"""Writes the expected token ids for the Dart tokenizer's tests.

Usage: make_tokenizer_fixtures.py <tokenizer.model> <out.json>

The ids come from the reference sentencepiece library, the same way
SigLIP 2's own processor prepares text: lowercase, encode, cut to 63
ids, append the end id (1), pad with 0 to exactly 64.
"""
import json
import random
import sys

import sentencepiece as spm

def dart_lower(s):
    """Lowercases the way the Dart VM does in the app.

    Dart uses simple (one-to-one) case mapping, so U+0130 becomes a plain
    "i", where Python's str.lower() gives "i" plus a combining dot. The
    expected ids must match what the app will actually send.
    """
    return s.replace("\u0130", "i").lower()


sp = spm.SentencePieceProcessor(model_file=sys.argv[1])
rng = random.Random(7)

english = ["a cat", "beach sunset", "my dog at the beach 2019!", "birthday cake with candles",
           "a red car parked on the street", "two people hiking in the mountains", "snow",
           "food on a table", "a baby sleeping", "wedding", "screenshot of a chat",
           "receipt", "a handwritten note", "the moon at night", "city skyline at dusk",
           "children playing football", "a cup of coffee", "selfie", "temple", "flowers in a vase",
           "a man with a camera", "coins", "a horse", "a page of text", "a brick wall", "grass",
           "an astronaut", "a rocket", "galaxies", "rain on a window", "mountains and a lake",
           "a plate of dosa", "grandmother and grandchild", "new year fireworks",
           "passport photo", "whiteboard with diagrams", "a dog running on sand",
           "sunrise over paddy fields", "people dancing at a festival", "bride and groom"]
hindi = ["एक घोड़ा", "बिल्ली", "समुद्र तट पर सूर्यास्त", "जन्मदिन का केक", "पहाड़ों में बर्फ",
         "मेरा परिवार", "शादी की तस्वीरें", "खाने की थाली", "बच्चा सो रहा है", "दीवाली की रोशनी",
         "मंदिर", "फूल", "बारिश", "चाँद", "कुत्ता"]
kannada = ["ಬೆಕ್ಕು", "ನಾಯಿ", "ಸಮುದ್ರ ತೀರದಲ್ಲಿ ಸೂರ್ಯಾಸ್ತ", "ಹುಟ್ಟುಹಬ್ಬದ ಕೇಕ್", "ನನ್ನ ಕುಟುಂಬ",
           "ಮದುವೆ ಫೋಟೋಗಳು", "ಮಗು ಮಲಗಿದೆ", "ದೇವಸ್ಥಾನ", "ಹೂವುಗಳು", "ಮಳೆ", "ಚಂದ್ರ", "ಬೆಟ್ಟ",
           "ದೋಸೆ", "ಹಬ್ಬ", "ಶಾಲೆ"]
other = ["café au lait", "naïve résumé", "İstanbul", "ünïcödé", "日本語のテキスト", "한국어",
         "Привет мир", "🙂", "🎂🎉 party", "👨‍👩‍👧 family", "100%", "$5.99", "a+b=c", "e-mail@example.com",
         "https://example.com/a?b=c&d=e", "#hashtag", "@user", "it's", "don't stop", "rock'n'roll",
         "", " ", "  two  spaces ", "\ttab\tseparated", "line\nbreak", "UPPER CASE TEXT", "MiXeD CaSe",
         "1234567890", "3.14159", "2026-12-23", "10:30am", "<mask>", "<unused5>", "[@BOS@]", "<end_of_turn>",
         "<pad><eos><bos><unk>", "<0x41>", "<mask>cat", "a<mask>b", "x", "xx", "...", "?!", "--", "__",
         "a_b_c", "snake_case_name", "CamelCaseName", "ALLCAPS", "\u00a0nbsp", "zero\u200bwidth",
         "\ufeffbom", "quotes “curly” ‘single’", "arrows → ←", "math ∑ ∫ √", "currency € £ ¥ ₹"]
strings = []
strings += english + hindi + kannada + other
for _ in range(110):
    parts = [rng.choice(english + hindi + kannada) for _ in range(rng.randint(1, 3))]
    strings.append(rng.choice([" ", ", ", "  ", " - "]).join(parts))
for _ in range(20):
    n = rng.randint(1, 6)
    strings.append(" ".join(str(rng.randint(0, 10 ** rng.randint(1, 6))) for _ in range(n)))
strings.append(" ".join(rng.choice(english) for _ in range(40)))  # long: gets cut to 63 ids
strings.append("word " * 120)
# de-duplicate, keep order
seen, uniq = set(), []
for s in strings:
    if s not in seen:
        seen.add(s)
        uniq.append(s)

out = []
for s in uniq:
    ids = sp.encode(dart_lower(s))
    cut = ids[:63] + [1]
    out.append({"text": s, "ids": ids, "input": cut + [0] * (64 - len(cut))})
json.dump(out, open(sys.argv[2], "w"), ensure_ascii=False, separators=(",", ":"))
print(len(out), "fixtures", "max ids", max(len(o["ids"]) for o in out))
