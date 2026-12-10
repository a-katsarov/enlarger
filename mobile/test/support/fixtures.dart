// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Fake cards and libraries for tests: a manifest (paths with sizes, text files verbatim) built into a
// folder. RAWs are sparse files of their real size (their content does not matter here; sizes do, as
// develop.same_file compares sizes).
import 'dart:convert';
import 'dart:io';

/// {'card': [...], 'library': [...]}; each entry {path, size} or {path, text} / {path, text_b64}, or a
/// folder {path: 'x/', dir: true}.
typedef Manifest = Map<String, List<Map<String, dynamic>>>;

Future<void> buildManifest(Manifest m, Directory root) async {
  for (final part in const ['card', 'library']) {
    final base = Directory('${root.path}/${part == 'card' ? 'card' : 'lib'}');
    await base.create(recursive: true);
    for (final e in m[part] ?? const []) {
      final path = '${base.path}/${e['path']}';
      if (e['dir'] == true) {
        await Directory(path).create(recursive: true);
        continue;
      }
      final f = File(path);
      await f.parent.create(recursive: true);
      if (e['text_b64'] != null) {
        await f.writeAsBytes(base64Decode(e['text_b64'] as String));
      } else if (e['text'] != null) {
        await f.writeAsString(e['text'] as String);
      } else {
        final raf = await f.open(mode: FileMode.write);
        await raf.truncate((e['size'] as num).toInt());
        await raf.close();
      }
    }
  }
}

Manifest loadRealManifest() {
  final j = jsonDecode(File('test/fixtures/real_card.json').readAsStringSync()) as Map<String, dynamic>;
  return {for (final k in j.keys) k: [for (final e in j[k] as List) Map<String, dynamic>.from(e as Map)]};
}

Map<String, dynamic> _f(String path, [int size = 1000]) => {'path': path, 'size': size};
Map<String, dynamic> _t(String path, String text) => {'path': path, 'text': text};

String _log(int n, String film, int exp, String loaded, List<String> lines, {String? rewound, String note = ''}) {
  final b = StringBuffer('# ML film mode roll log (filmroll module)$note\n')
    ..write('roll = ${n.toString().padLeft(3, '0')}\nfilm = $film\nexposures = $exp\nloaded = $loaded\n\n');
  for (final l in lines) {
    b.write('$l\n');
  }
  if (rewound != null) b.write('\n# rewound $rewound\n');
  return b.toString();
}

/// A card with the cases the darkroom has to find or explain (after M-Film's mkcard.sh --problems and the
/// real card's layout), and a library with copies and prints.
Manifest syntheticManifest() {
  const d = 'DCIM/100CANON';
  return {
    'card': [
      // roll 9: rewound, three frames, prints by the camera in DEC1012 listed by its ROLL009.TXT
      _t('$d/ROLL_009.TXT', _log(9, 'ektar100', 12, '2026-10-12 08:30:00', [
        '1  IMG_0901.CR2  2026-10-12 09:07:13  f/2.8',
        '2  IMG_0902.CR2  2026-10-12 09:14:26  f/2.8',
        '3  IMG_0903.CR2  2026-10-12 09:21:39  f/5.6',
      ], rewound: '2026-10-12 08:30:00 after 3 of 12 frames')),
      _f('$d/IMG_0901.CR2', 2100), _f('$d/IMG_0902.CR2', 2200), _f('$d/IMG_0903.CR2', 2300),
      // roll 10: still in the camera (FILMOS.CFG says it is loaded), two frames
      _t('$d/ROLL_010.TXT', _log(10, 'cinestill800t', 36, '2026-10-21 18:02:00', [
        '1  IMG_1001.CR2  2026-10-21 18:10:00  f/2.8',
        '2  IMG_1002.CR2  2026-10-21 18:11:00',
      ])),
      _f('$d/IMG_1001.CR2', 3100), _f('$d/IMG_1002.CR2', 3200),
      // roll 11: broken, the camera kept only the last line
      _t('$d/ROLL_011.TXT', '\n# rewound 2026-10-20 19:40:00 after 5 of 12 frames\n'),
      // roll 6: shot as JPEG
      _t('$d/ROLL_006.TXT', _log(6, 'portra400', 12, '2026-10-01 09:00:00', [
        '1  IMG_0601.CR2  2026-10-01 09:07:13  f/2.8',
      ], rewound: '2026-10-01 09:30:00 after 1 of 12 frames')),
      _f('$d/IMG_0601.JPG', 600),
      // roll 7: Adobe RGB (_MG_), frame 2 deleted in the camera; CRLF line ends
      _t('$d/ROLL_007.TXT', _log(7, 'notafilm', 12, '2026-10-02 09:00:00', [
        '1  IMG_0701.CR2  2026-10-02 09:07:13  f/2.8',
        '2  IMG_0702.CR2  2026-10-02 09:14:26  f/2.8',
      ], rewound: '2026-10-02 10:00:00 after 2 of 12 frames').replaceAll('\n', '\r\n')),
      _f('$d/_MG_0701.CR2', 7100),
      // roll 8: ran past IMG_9999 into 101CANON (a log in each folder, frames out of order)
      _t('$d/ROLL_008.TXT', _log(8, 'gold200', 12, '2026-10-03 09:00:00', [
        '2  IMG_9999.CR2  2026-10-03 10:02:00  f/2.8',
        '1  IMG_9998.CR2  2026-10-03 10:01:00  f/2.8',
      ])),
      _f('$d/IMG_9998.CR2', 9800), _f('$d/IMG_9999.CR2', 9900),
      _t('DCIM/101CANON/ROLL_008.TXT', _log(8, 'gold200', 12, '2026-10-03 09:00:00', [
        '3  IMG_0001.CR2  2026-10-03 10:03:00  f/2.8',
        '4  IMG_0002.CR2  2026-10-03 10:04:00  f/2.8',
      ], rewound: '2026-10-03 11:00:00 after 4 of 12 frames', note: ' - continued from the previous DCIM folder')),
      _f('DCIM/101CANON/IMG_0001.CR2', 100), _f('DCIM/101CANON/IMG_0002.CR2', 200),
      // roll 12: RAW+JPEG, rewound; a frame named as another roll's (IMG_0001, the counter wrapped)
      _t('$d/ROLL_012.TXT', _log(12, 'portra400', 24, '2026-11-01 10:00:00', [
        '1  IMG_1201.CR2  2026-11-01 10:01:00  f/4',
        '2  IMG_0001.CR2  2026-11-01 10:02:00  f/4',
      ], rewound: '2026-11-01 12:00:00 after 2 of 24 frames')),
      _f('$d/IMG_1201.CR2', 12100), _f('$d/IMG_1201.JPG', 1210), _f('$d/IMG_0001.CR2', 12200),
      // files of no roll
      _f('$d/IMG_5555.CR2', 5555),
      _f('DCIM/EOSMISC/M2100.CTG', 50),
      // the camera's prints: DEC1012 for roll 9 (listed), DEC1103 for roll 8's IMG_0001 (not listed) and
      // roll 12's IMG_1201 (listed by roll 12)
      _t('DCIM/DEC1012/ROLL009.TXT', 'roll = 009\nfilm = ektar100\nIMG_0901.JPG\nIMG_0902.JPG\n'),
      _f('DCIM/DEC1012/IMG_0901.JPG', 901), _f('DCIM/DEC1012/IMG_0902.JPG', 902),
      _t('DCIM/DEC1103/ROLL008.TXT', 'roll = 008\nfilm = gold200\n'),
      _t('DCIM/DEC1103/ROLL012.TXT', 'roll = 012\nfilm = portra400\nIMG_1201.JPG\n'),
      _f('DCIM/DEC1103/IMG_0001.JPG', 1001), _f('DCIM/DEC1103/IMG_1201.JPG', 1201),
      _f('DCIM/DEC1103/notes.txt', 3),
      // other months: the long name (roll 6's camera JPEG print, listed) and the short one with a letter
      // (roll 7's print, not listed); and folders that only look like it, which stay
      _t('DCIM/Nov1105 Portra400/ROLL006.TXT', 'roll = 006\nfilm = portra400\nIMG_0601.JPG\n'),
      _f('DCIM/Nov1105 Portra400/IMG_0601.JPG', 611),
      _t('DCIM/NOV1105B/ROLL007.TXT', 'roll = 007\nfilm = notafilm\n'),
      _f('DCIM/NOV1105B/_MG_0701.JPG', 711),
      _t('DCIM/Sep0906 Portra400 2/ROLL009.TXT', 'roll = 009\nfilm = ektar100\nIMG_0903.JPG\n'),
      _f('DCIM/Sep0906 Portra400 2/IMG_0903.JPG', 903),
      _f('DCIM/DECOY/IMG_0901.JPG', 1), _f('DCIM/EOSMISC/IMG_0902.JPG', 1),
      _f('DCIM/NOV11/IMG_0601.JPG', 1), _f('DCIM/NOV1105BB/_MG_0701.JPG', 1),
      _t('ML/SETTINGS/FILMOS.CFG',
          '# Config file for module filmos (FILMOS.MO)\n\nfilmroll.film = 50\r\nfilmroll.loaded = 1\r\nfilmroll.roll = 10\r\n'
              'filmroll.shot = 2\r\nfilmroll.roll_exp = 36\r\nfilmroll.logdir = 100\r\n'),
    ],
    'library': [
      // roll 9: frame 1 developed, frame 2 kept (same size), frame 3 a copy of another size
      _f('009-2026-10-12/IMG_0901.jpg', 500),
      _f('009-2026-10-12/RAW/IMG_0902.CR2', 2200),
      _f('009-2026-10-12/RAW/IMG_0903.CR2', 1),
      _t('009-2026-10-12/RAW/ROLL_009.TXT', 'roll = 009\nfilm = ektar100\nexposures = 12\nloaded = 2026-10-12 08:30:00\n'),
      // roll 5: only on the phone, one frame kept and developed, one only developed
      _t('005-2026-09-30/RAW/ROLL_005.TXT', _log(5, 'portra400', 12, '2026-09-30 09:00:00', [
        '1  IMG_0501.CR2  2026-09-30 09:07:13  f/2.8',
        '2  IMG_0502.CR2  2026-09-30 09:14:26  f/2.8',
      ], rewound: '2026-09-30 10:00:00 after 2 of 12 frames')),
      _f('005-2026-09-30/RAW/IMG_0501.CR2', 5100),
      _f('005-2026-09-30/IMG_0501.jpg', 510), _f('005-2026-09-30/IMG_0502.jpg', 520),
      // roll 12 developed on another card earlier with the same number and day: same roll (number, loaded)
      _f('012-2026-11-01/IMG_1201.jpg', 1),
      // a folder of something else
      _f('notes/readme.txt', 10),
    ],
  };
}
