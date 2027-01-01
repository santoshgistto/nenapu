// Writes a date, and a place if there is one, into a JPEG file, the way a
// camera does. Whatever the file said about itself before is replaced; only
// which way is up is kept.
//
// Used by index.html, and by exif_test.mjs with Node.

/** Which way is up, as the file says it (1 to 8), or 1. */
export function orientationOf(bytes) {
  for (const segment of segments(bytes)) {
    if (!isExif(bytes, segment)) continue;
    const tiff = segment.start + 10;
    const view = new DataView(bytes.buffer, bytes.byteOffset + tiff, segment.end - tiff);
    const little = view.getUint16(0) === 0x4949;
    const first = view.getUint32(4, little);
    if (first + 2 > view.byteLength) return 1;
    const count = view.getUint16(first, little);
    for (let i = 0; i < count; i++) {
      const at = first + 2 + i * 12;
      if (at + 12 > view.byteLength) return 1;
      if (view.getUint16(at, little) === 0x0112) {
        const value = view.getUint16(at + 8, little);
        return value >= 1 && value <= 8 ? value : 1;
      }
    }
  }
  return 1;
}

/**
 * Returns the JPEG in `bytes` saying that it was taken at `date` (a Date,
 * read as the time on the camera's clock) and, if `place` is given, at
 * `{lat, lon}` in degrees.
 */
export function withDateAndPlace(bytes, date, place) {
  if (bytes[0] !== 0xff || bytes[1] !== 0xd8) throw new Error('not a JPEG file');
  const exif = exifSegment(date, place, orientationOf(bytes));
  const kept = [];
  let end = 2;
  for (const segment of segments(bytes)) {
    // APP1 holds what the file said before: Exif, and XMP with more dates.
    if (segment.marker !== 0xe1) kept.push(bytes.subarray(segment.start, segment.end));
    end = segment.end;
  }
  const rest = bytes.subarray(end);
  const size = 2 + exif.length + kept.reduce((n, k) => n + k.length, 0) + rest.length;
  const out = new Uint8Array(size);
  out.set([0xff, 0xd8], 0);
  let at = 2;
  for (const part of [exif, ...kept, rest]) {
    out.set(part, at);
    at += part.length;
  }
  return out;
}

/** The segments between the start of the file and the picture itself. */
function* segments(bytes) {
  let at = 2;
  while (at + 4 <= bytes.length && bytes[at] === 0xff) {
    const marker = bytes[at + 1];
    // Start of scan: the picture follows.
    if (marker === 0xda || marker === 0xd9) return;
    const length = (bytes[at + 2] << 8) | bytes[at + 3];
    if (length < 2 || at + 2 + length > bytes.length) return;
    yield { marker, start: at, end: at + 2 + length };
    at += 2 + length;
  }
}

function isExif(bytes, segment) {
  const id = [0x45, 0x78, 0x69, 0x66, 0, 0]; // "Exif\0\0"
  return segment.marker === 0xe1 && id.every((b, i) => bytes[segment.start + 4 + i] === b);
}

const BYTE = 1, ASCII = 2, SHORT = 3, LONG = 4, RATIONAL = 5;

function exifSegment(date, place, orientation) {
  const two = (n) => String(n).padStart(2, '0');
  const when =
    `${date.getFullYear()}:${two(date.getMonth() + 1)}:${two(date.getDate())} ` +
    `${two(date.getHours())}:${two(date.getMinutes())}:${two(date.getSeconds())}`;

  // Each list is one directory; `pointer` is filled in once it is known
  // where the directory it points to begins.
  const main = [
    { tag: 0x0112, type: SHORT, values: [orientation] },
    { tag: 0x0132, type: ASCII, text: when },
    { tag: 0x8769, type: LONG, pointer: 'camera' },
  ];
  const camera = [
    { tag: 0x9003, type: ASCII, text: when },
    { tag: 0x9004, type: ASCII, text: when },
  ];
  const directories = { main, camera };
  if (place) {
    main.push({ tag: 0x8825, type: LONG, pointer: 'gps' });
    directories.gps = [
      { tag: 0x0000, type: BYTE, values: [2, 3, 0, 0] },
      { tag: 0x0001, type: ASCII, text: place.lat < 0 ? 'S' : 'N' },
      { tag: 0x0002, type: RATIONAL, values: degrees(place.lat) },
      { tag: 0x0003, type: ASCII, text: place.lon < 0 ? 'W' : 'E' },
      { tag: 0x0004, type: RATIONAL, values: degrees(place.lon) },
    ];
  }

  // Where each directory begins, counted from the start of the TIFF part.
  const order = ['main', 'camera', 'gps'].filter((name) => directories[name]);
  const starts = {};
  let at = 8;
  for (const name of order) {
    starts[name] = at;
    at += directorySize(directories[name]);
  }
  const tiff = new Uint8Array(at);
  const view = new DataView(tiff.buffer);
  view.setUint16(0, 0x4949); // "II": small end first
  view.setUint16(2, 42, true);
  view.setUint32(4, 8, true);
  for (const name of order) writeDirectory(view, tiff, starts[name], directories[name], starts);

  const segment = new Uint8Array(4 + 6 + tiff.length);
  segment.set([0xff, 0xe1, (segment.length - 2) >> 8, (segment.length - 2) & 0xff], 0);
  segment.set([0x45, 0x78, 0x69, 0x66, 0, 0], 4);
  segment.set(tiff, 10);
  return segment;
}

/** Degrees, minutes and hundredths of seconds, each as a fraction. */
function degrees(value) {
  const hundredths = Math.round(Math.abs(value) * 360000);
  const d = Math.floor(hundredths / 360000);
  const m = Math.floor((hundredths - d * 360000) / 6000);
  const s = hundredths - d * 360000 - m * 6000;
  return [d, 1, m, 1, s, 100];
}

const unit = { [BYTE]: 1, [ASCII]: 1, [SHORT]: 2, [LONG]: 4, [RATIONAL]: 4 };

function dataOf(entry) {
  if (entry.text !== undefined) {
    return { count: entry.text.length + 1, size: entry.text.length + 1 };
  }
  if (entry.pointer) return { count: 1, size: 4 };
  const count = entry.type === RATIONAL ? entry.values.length / 2 : entry.values.length;
  return { count, size: entry.values.length * unit[entry.type] };
}

/** Entries, the link to the next directory, then what did not fit in an entry. */
function directorySize(entries) {
  let size = 2 + entries.length * 12 + 4;
  for (const entry of entries) {
    const data = dataOf(entry).size;
    if (data > 4) size += data + (data % 2);
  }
  return size;
}

function writeDirectory(view, tiff, start, entries, starts) {
  entries.sort((a, b) => a.tag - b.tag);
  view.setUint16(start, entries.length, true);
  let extra = start + 2 + entries.length * 12 + 4;
  entries.forEach((entry, i) => {
    const at = start + 2 + i * 12;
    const { count, size } = dataOf(entry);
    view.setUint16(at, entry.tag, true);
    view.setUint16(at + 2, entry.type, true);
    view.setUint32(at + 4, count, true);
    let where = at + 8;
    if (size > 4) {
      view.setUint32(at + 8, extra, true);
      where = extra;
      extra += size + (size % 2);
    }
    if (entry.pointer) {
      view.setUint32(where, starts[entry.pointer], true);
    } else if (entry.text !== undefined) {
      for (let c = 0; c < entry.text.length; c++) tiff[where + c] = entry.text.charCodeAt(c);
    } else {
      entry.values.forEach((value, n) => {
        const size = unit[entry.type];
        if (size === 1) tiff[where + n] = value;
        else if (size === 2) view.setUint16(where + n * 2, value, true);
        else view.setUint32(where + n * 4, value, true);
      });
    }
  });
}
