import 'dart:convert';

import '../backup/backup_screen.dart' show withThousands;
import 'phone.dart';
import 'test_report.dart';

/// "620 ms", "1.4 s", "12 min", "3 h 20 min".
String duration(Duration time) {
  if (time.inMilliseconds < 1000) return '${time.inMilliseconds} ms';
  if (time.inSeconds < 60) {
    return '${(time.inMilliseconds / 1000).toStringAsFixed(1)} s';
  }
  if (time.inMinutes < 60) return '${(time.inSeconds / 60).round()} min';
  final minutes = time.inMinutes % 60;
  return '${withThousands(time.inHours)} h${minutes == 0 ? '' : ' $minutes min'}';
}

String _several(int n, String one, String many) =>
    n == 1 ? '1 $one' : '${withThousands(n)} $many';

String facesIn(int n) => _several(n, 'face', 'faces');

/// The report as one web page that needs nothing else. Without [faces] it
/// holds numbers only.
String reportPage(TestReport report, {required bool faces}) {
  final page = StringBuffer()
    ..write(
      '<!DOCTYPE html><html lang="en"><meta charset="utf-8">'
      '<title>Nenapu test report</title>'
      '<meta name="viewport" content="width=device-width">'
      '<style>$_style',
    );
  if (faces) {
    // Each picture once, however many levels show it.
    for (final (i, picture) in report.pictures.indexed) {
      page.write(
        '.p$i{background-image:url(data:image/jpeg;base64,'
        '${base64Encode(picture)})}',
      );
    }
  }
  page
    ..write('</style><h1>Nenapu test report</h1><p>')
    ..write(_text(_when(report.made)))
    ..write(
      faces
          ? '. This page holds pictures of faces. Delete it when you no '
                'longer need it.</p>'
          : '. Numbers only, no pictures.</p>',
    );
  _summary(page, report);
  _groups(page, report, faces: faces);
  page
    ..write('<script type="application/json" id="data">')
    ..write(jsonEncode(_data(report)).replaceAll('<', r'\u003c'))
    ..write('</script><script>$_script</script></html>');
  return page.toString();
}

String _when(DateTime time) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';
}

void _summary(StringBuffer page, TestReport report) {
  void section(String title, List<(String, String?)> rows) {
    final known = [
      for (final (name, value) in rows)
        if (value != null) (name, value),
    ];
    if (known.isEmpty) return;
    page.write('<section><h2>${_text(title)}</h2><table>');
    for (final (name, value) in known) {
      page.write('<tr><th>${_text(name)}<td>${_text(value)}');
    }
    page.write('</table></section>');
  }

  final read = report.read;
  Duration of(Duration Function(TestedPhoto photo) part) =>
      median([for (final photo in report.timed) part(photo)]);
  final sorted = [for (final photo in report.timed) photo.total]..sort();
  final count = report.count;
  final found = read.fold(0, (sum, photo) => sum + photo.faces);
  final usable = read.fold(0, (sum, photo) => sum + photo.usable);
  final errors = <String, int>{};
  for (final photo in report.photos) {
    if (photo.error case final error?) {
      errors[error] = (errors[error] ?? 0) + 1;
    }
  }
  final reference = report.reference;

  section('Result', [
    (
      'Photos',
      '${withThousands(report.photos.length)} tested of '
          '${withThousands(report.gallerySize)} on the phone',
    ),
    ('Faces', '$found found, $usable clear enough to group'),
    (
      'Models',
      reference == null
          ? 'WRONG: the face in the known portrait was not found'
          : '${report.modelsRight ? 'Right' : 'WRONG'}: the known portrait '
                'matches ${reference.toStringAsFixed(3)} of 1',
    ),
    ('Not readable', _problems(count)),
    for (final MapEntry(:key, :value) in errors.entries)
      ('Error, ${_several(value, 'photo', 'photos')}', key),
    ('Stopped early by', report.stoppedBy),
    ('Real scan so far', report.scan),
  ]);
  section('Speed', [
    ('A photo, usually', duration(report.usual)),
    ('Copy from the gallery', duration(of((p) => p.gallery))),
    ('Preparing', duration(of((p) => p.prepare))),
    ('Finding faces', duration(of((p) => p.find))),
    ('Reading faces', duration(of((p) => p.read))),
    if (sorted.isNotEmpty) ...[
      ('Slowest tenth', 'over ${duration(sorted[sorted.length * 9 ~/ 10])}'),
      ('Slowest', duration(sorted.last)),
    ],
    if (report.startAndEnd case (final start, final end))
      ('At the start, at the end', '${duration(start)}, ${duration(end)}'),
    ('Loading the models', duration(report.load)),
    if (report.repeats.isNotEmpty)
      ('Read again', '${withThousands(report.repeats.length)} times'),
    ('This test', duration(report.took)),
    if (report.pauses > 0)
      (
        'Paused by the phone',
        '${_several(report.pauses, 'time', 'times')}, '
            '${duration(report.paused)} in all; not counted above',
      ),
    ('All photos on the phone', 'about ${duration(report.wholeGallery)}'),
  ]);
  final first = report.moments.firstOrNull?.reading ?? const PhoneReading();
  String megabytes(int? n) => n == null ? '' : '${withThousands(n)} MB';
  section('Phone', [
    ('Model', first.model),
    ('System', first.system),
    ('Chip', first.chip),
    if (first.memoryTotal != null)
      (
        'Memory',
        '${megabytes(first.memoryTotal)}'
            '${first.memoryFree == null ? '' : ', ${megabytes(first.memoryFree)} free'}',
      ),
    if (first.saving ?? false) ('Battery Saver', 'On: the phone is slower'),
  ]);

  final from = first.temperature;
  final hottest = report.highest((r) => r.temperature);
  section('Battery and heat', [
    if (report.moments.any((m) => m.reading.battery != null)) ...[
      ('Used', batteryUse(report)),
      if (report.battery case final use?) ...[
        (
          'For 1,000 photos',
          switch (use.percentFor(1000)) {
            final percent? => 'about ${percent.toStringAsFixed(1)}%',
            null => null,
          },
        ),
        if (report.pauses > 0)
          ('Note', 'Includes the time the app was paused, so it is too high'),
      ],
    ],
    if (from != null && hottest != null)
      ('Temperature', '$from °C before, $hottest °C at most'),
    (
      'Slowed down by heat',
      switch (report.highest((r) => r.heat)) {
        null => null,
        0 => 'No',
        1 => 'Lightly',
        2 => 'Moderately',
        _ => 'Severely',
      },
    ),
  ]);

  void grid(String title, List<String> head, List<List<Object?>> rows) {
    // Columns the phone says nothing about are left out.
    final shown = [
      for (var i = 0; i < head.length; i++)
        if (i == 0 || rows.any((row) => row[i] != null)) i,
    ];
    if (rows.isEmpty || shown.length == 1) return;
    page.write('<section><h2>${_text(title)}</h2><div class="w"><table><tr>');
    for (final i in shown) {
      page.write('<th>${_text(head[i])}');
    }
    for (final row in rows) {
      page.write('<tr>');
      for (final i in shown) {
        final value = row[i];
        page.write(
          '<td>${value == null ? '' : _text(value is int ? withThousands(value) : '$value')}',
        );
      }
    }
    page.write('</table></div></section>');
  }

  List<Object?> memory(String step, PhoneReading r) => [
    step,
    r.memoryUsed,
    r.native,
    r.java,
    r.graphics,
    r.code,
    r.swapped,
  ];
  final peak = report.moments
      .where((m) => m.step == null && m.reading.memoryUsed != null)
      .fold<Moment?>(
        null,
        (top, m) =>
            top == null || m.reading.memoryUsed! > top.reading.memoryUsed!
            ? m
            : top,
      );
  grid(
    'Memory of the app, in MB',
    ['After', 'All', 'Native', 'Java', 'Graphics', 'Code', 'Swapped'],
    [
      for (final m in report.moments)
        if (m.step case final step? when step != 'Models freed')
          memory(step, m.reading),
      if (peak != null) memory('Most, photo ${peak.photos}', peak.reading),
      for (final m in report.moments)
        if (m.step == 'Models freed') memory(m.step!, m.reading),
    ],
  );

  // A dozen rows show the course of it.
  final during = [
    for (final m in report.moments)
      if (m.step == null) m,
  ];
  final every = (during.length / 12).ceil();
  grid(
    'Over time',
    ['Minute', 'Photos', 'Memory, MB', 'Battery, %', 'mAh left', '°C', 'Heat'],
    [
      for (final (i, m) in during.indexed)
        if (i % every == 0 || i == during.length - 1)
          [
            (m.at.inSeconds / 60).toStringAsFixed(1),
            m.photos,
            m.reading.memoryUsed,
            m.reading.battery,
            m.reading.charge?.round(),
            m.reading.temperature,
            m.reading.heat,
          ],
    ],
  );
}

/// "38 mAh, 0.8% of the battery, for 300 photos in 4 min", or why not.
String batteryUse(TestReport report) {
  if (report.charged) return 'not measured, the phone was charging';
  final use = report.battery;
  if (use == null) return 'too little to measure';
  final percent = use.percent;
  return '${use.used.toStringAsFixed(use.used < 10 ? 1 : 0)} mAh'
      '${percent == null ? '' : ', ${percent.toStringAsFixed(1)}% of the battery'}'
      ', for ${withThousands(use.photos)} photos in ${duration(use.time)}, '
      'screen included';
}

String _problems(int Function(PhotoResult result) count) {
  final parts = [
    if (count(PhotoResult.noCopy) case final n when n > 0)
      '$n without a copy on the phone',
    if (count(PhotoResult.notAPicture) case final n when n > 0)
      '$n not a picture',
    if (count(PhotoResult.failed) case final n when n > 0)
      '$n where the model failed',
  ];
  return parts.isEmpty ? 'None' : parts.join(', ');
}

void _groups(StringBuffer page, TestReport report, {required bool faces}) {
  final levels = report.levels;
  page.write('<h1>Groups</h1>');
  if (levels == null) {
    page.write('<p>${_text(report.groupsProblem ?? 'None')}</p>');
    return;
  }
  void pictures(Iterable<int> numbers) {
    page.write('<div class="f">');
    for (final n in numbers) {
      page.write('<i class="p$n"></i>');
    }
    page.write('</div>');
  }

  page.write(
    '<p>Each box is one person as Nenapu would group them. A person split '
    'over a few boxes is fine: that is one tap on “Same person?”. Two people '
    'in one box is the mistake to look for, children and relatives first.'
    '</p><nav>',
  );
  for (final level in levels) {
    final name = level.join.toStringAsFixed(2);
    page.write(
      '<button data-l="$name" aria-pressed="${level.chosen}">$name · '
      '${_several(level.people.length, 'person', 'people')}</button>',
    );
  }
  page.write('</nav>');
  for (final level in levels) {
    final grouped = level.people.fold(0, (sum, p) => sum + p.length);
    page.write(
      '<div id="l${level.join.toStringAsFixed(2)}"'
      '${level.chosen ? '' : ' hidden'}>'
      '<p>${facesIn(grouped)} in '
      '${_several(level.people.length, 'group', 'groups')}, '
      '${level.waiting.length} waiting, '
      '${level.unusable} too small or unclear.</p>',
    );
    if (faces) {
      for (final (i, person) in level.people.indexed) {
        page.write(
          '<section><h2>Person ${i + 1} · ${facesIn(person.length)}</h2>',
        );
        pictures(person);
        page.write('</section>');
      }
    } else if (level.people.isNotEmpty) {
      page.write(
        '<section><h2>Faces in each group</h2><p>'
        '${level.people.map((p) => p.length).join(', ')}</p></section>',
      );
    }
    if (level.questions.isNotEmpty) {
      page.write('<section><h2>“Same person?” would be asked</h2>');
      for (final q in level.questions) {
        page.write('<div class="q">');
        if (faces) pictures(level.people[q.a].take(4));
        page.write(
          '<b>${q.a + 1} = ${q.b + 1}? '
          '<small>(${q.likeness.toStringAsFixed(2)})</small></b>',
        );
        if (faces) pictures(level.people[q.b].take(4));
        page.write('</div>');
      }
      page.write('</section>');
    }
    if (faces && level.waiting.isNotEmpty) {
      page.write('<section><h2>Waiting: not in any group yet</h2>');
      pictures(level.waiting);
      page.write('</section>');
    }
    page.write('</div>');
  }
}

/// The numbers behind the page, for whoever looks into it: for each photo
/// its size, what became of it, the milliseconds of each step, and faces.
Map<String, Object?> _data(TestReport report) => {
  'photos': [
    for (final p in report.photos)
      [
        p.width,
        p.height,
        p.result.name,
        for (final time in [p.gallery, p.prepare, p.find, p.read])
          time.inMilliseconds,
        p.faces,
        p.usable,
      ],
  ],
  'repeats': [
    for (final p in report.repeats)
      [
        for (final time in [p.gallery, p.prepare, p.find, p.read])
          time.inMilliseconds,
      ],
  ],
  'moments': [
    for (final Moment(:step, :at, :photos, :reading) in report.moments)
      {
        'step': ?step,
        'seconds': at.inSeconds,
        'photos': photos,
        'memory': [
          reading.memoryUsed,
          reading.native,
          reading.java,
          reading.graphics,
          reading.code,
          reading.swapped,
        ],
        'battery': reading.battery,
        'charge': reading.charge,
        'temperature': reading.temperature,
        'heat': reading.heat,
      },
  ],
};

String _text(String text) => const HtmlEscape().convert(text);

const _style = '''
body{font:15px system-ui,sans-serif;margin:20px;background:#f1f7f5;color:#182e2b}
nav{position:sticky;top:0;background:#f1f7f5;padding:12px 0;z-index:1}
button{font:inherit;border:0;border-radius:99px;padding:10px 18px;margin:0 6px 6px 0;background:#e4eeea;color:inherit;cursor:pointer}
button[aria-pressed=true]{background:#006c60;color:#fff}
section{background:#fff;border-radius:18px;padding:16px;margin:12px 0}
h1{font-size:22px}h2{font-size:17px;margin:0 0 10px}p{max-width:70ch;color:#566863}
table{border-collapse:collapse}th{font-weight:400;text-align:left;color:#566863;padding:4px 18px 4px 0;vertical-align:top}td{padding:4px 0;overflow-wrap:anywhere}
.w{overflow-x:auto}.w td{padding-right:18px;white-space:nowrap}
.f{display:flex;flex-wrap:wrap;gap:6px}.f i{width:84px;height:84px;border-radius:8px;background-size:cover}
.q{display:flex;gap:14px;align-items:center;margin:12px 0;flex-wrap:wrap}.q .f i{width:56px;height:56px}
[hidden]{display:none}
''';

const _script = '''
const all=document.querySelectorAll("button");
all.forEach(b=>b.onclick=()=>all.forEach(o=>{const on=o===b;o.setAttribute("aria-pressed",on);document.getElementById("l"+o.dataset.l).hidden=!on}));
''';
