// cd tools/sample-photos && node --test
import assert from 'node:assert/strict';
import test from 'node:test';

import { orientationOf, withDateAndPlace } from './exif.js';

// The smallest file that is laid out like a JPEG: an APP0 segment, then
// the picture.
const plain = Uint8Array.from([
  0xff, 0xd8,
  0xff, 0xe0, 0x00, 0x04, 0x4a, 0x46,
  0xff, 0xda, 0x00, 0x02, 0x11, 0x22, 0xff, 0xd9,
]);

const text = (bytes) => String.fromCharCode(...bytes);

test('the date is in the file, and the picture is untouched', () => {
  const out = withDateAndPlace(plain, new Date(2024, 4, 9, 7, 5, 3));
  assert.deepEqual([...out.subarray(0, 4)], [0xff, 0xd8, 0xff, 0xe1]);
  assert.equal(text(out).split('2024:05:09 07:05:03').length - 1, 3);
  assert.deepEqual([...out.subarray(-8)], [...plain.subarray(-8)]);
  assert.ok(text(out).includes('JF'), 'other segments are kept');
});

test('which way is up is kept, and the old date is gone', () => {
  const turned = withDateAndPlace(plain, new Date(2001, 0, 1));
  // Orientation is the first entry of the first directory: its value is
  // 18 bytes after the start of the TIFF part, which begins at byte 12.
  turned[12 + 18] = 6;
  assert.equal(orientationOf(turned), 6);
  const again = withDateAndPlace(turned, new Date(2023, 10, 30, 18, 0, 0));
  assert.equal(orientationOf(again), 6);
  assert.ok(!text(again).includes('2001:01:01'));
  assert.equal(again.length, turned.length);
});

test('a place makes the file longer, south and west are said', () => {
  const date = new Date(2022, 6, 1);
  const without = withDateAndPlace(plain, date);
  const out = withDateAndPlace(plain, date, { lat: -33.8568, lon: -151.2153 });
  assert.ok(out.length > without.length);
  assert.ok(text(out).includes('S\0'));
  assert.ok(text(out).includes('W\0'));
});

test('what is no JPEG is refused', () => {
  assert.throws(() => withDateAndPlace(Uint8Array.from([1, 2, 3]), new Date()));
});
