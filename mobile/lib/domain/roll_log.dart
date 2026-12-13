// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The camera's roll logs, DCIM/*/ROLL_nnn.TXT (develop.read_rolls), and the copies kept beside the RAWs on
// the phone, NNN-YYYY-MM-DD/RAW/ROLL_nnn*.TXT. A log as the camera writes it:
//
//   # ML film mode roll log (filmroll module)
//   roll = 001
//   film = portra800
//   exposures = 36
//   loaded = 2026-12-05 18:16:26
//
//   1  IMG_8893.CR2  2026-12-05 18:17:06  f/5.6
//   ...
//
//   # rewound 2026-12-05 20:05:57 after 36 of 36 frames
//
// A roll that ran past IMG_9999 has a log in each DCIM folder; they are one roll. A log that lost its
// header and frames (the camera kept only its last line) is a broken roll.
import 'dart:convert';

import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';

/// One frame line of a log.
class LogFrame {
  final int no;

  /// The RAW as the log names it, as a path in the tree the log was read from (Adobe RGB frames are
  /// found as _MG_nnnn when IMG_nnnn is not there, as develop.py does).
  final String path;

  /// "2026-12-05 18:17:06"
  final String when;

  /// "5.6", or '' if the line has none.
  final String fstop;

  const LogFrame(this.no, this.path, this.when, this.fstop);

  /// The RAW's name without its suffix: the developed JPEG's name.
  String get stem => TreePath.stem(path);
}

/// A roll as its log(s) describe it.
class RollLog {
  final int number;
  String film = '';
  int exposures = 0;
  String loaded = '';
  bool rewound = false;

  /// The camera's "rewound 2026-12-05 20:05:57 after 36 of 36 frames" line, without its '#'.
  String note = '';
  final List<LogFrame> frames = [];

  /// The logs this roll was read from, in the tree's own paths.
  final List<String> logs = [];

  RollLog(this.number);

  /// A log with neither the film nor any frame: the camera kept only its last line.
  bool get broken => film.isEmpty && frames.isEmpty;

  /// Read from its RAWs kept on the phone: the folder they are in (NNN-YYYY-MM-DD, or -2 and on), its own
  /// (develop.py kept_in). Two rolls of one number there stay two rolls.
  String? keptIn;

  /// The folder chosen for it among the prints and RAW copies (roll_dirs.dart claimRollDirs): NNN-YYYY-MM-DD,
  /// or -2 and on when that one holds another roll.
  String? outDir;

  /// The roll's folder: its own (keptIn), the one chosen for it (outDir), else [baseDirName].
  String get dirName => keptIn ?? outDir ?? baseDirName;

  /// NNN-YYYY-MM-DD: its number and the day it was loaded (develop.roll_dir before a -2 is added).
  String get baseDirName {
    String day;
    if (loaded.isNotEmpty) {
      day = loaded.length >= 10 ? loaded.substring(0, 10) : loaded;
    } else if (frames.isNotEmpty) {
      final w = frames.first.when;
      day = w.length >= 10 ? w.substring(0, 10) : w;
    } else {
      day = '0000-00-00';
    }
    return '${number.toString().padLeft(3, '0')}-$day';
  }

  /// "after N of M frames" from the rewound line, if there is one.
  ({int shot, int of})? get rewoundAfter {
    final m = RegExp(r'after (\d+) of (\d+)').firstMatch(note);
    return m == null ? null : (shot: int.parse(m.group(1)!), of: int.parse(m.group(2)!));
  }
}

/// Python's str.splitlines line boundaries.
final _lineBreaks = RegExp('\r\n|[\n\r\x0b\x0c\x1c\x1d\x1e\x85  ]');
final _keyValue = RegExp(r'^([\p{L}\p{N}_]+)\s*=\s*(.*)', unicode: true);
final _digits = RegExp(r'^[0-9]+$');
final _ws = RegExp(r'\s+');

/// Python's str.strip() for the whitespace a log can hold.
String pyStrip(String s) => s.trim();

/// Adds one log's lines to [r]. [has] tells whether a file of that name is in the log's folder.
void parseRollLog(RollLog r, String text, {required String logDir, required bool Function(String name) has}) {
  for (var line in text.split(_lineBreaks)) {
    line = pyStrip(line);
    if (line.isEmpty) continue;
    if (line.startsWith('#')) {
      if (line.contains('rewound')) {
        r.rewound = true;
        r.note = _lstripChars(line, '# ').trim();
      }
      continue;
    }
    final m = _keyValue.firstMatch(line);
    if (m != null) {
      final k = m.group(1)!, v = m.group(2)!.trim();
      if (k == 'film') {
        r.film = v;
      } else if (k == 'exposures') {
        // develop.py would stop on a value that is not a number; here it counts as unknown (0)
        r.exposures = int.tryParse(v) ?? 0;
      } else if (k == 'loaded' && (r.loaded.isEmpty || v.compareTo(r.loaded) < 0)) {
        r.loaded = v;
      }
      continue;
    }
    final tok = line.split(_ws);
    if (tok.length >= 4 && _digits.hasMatch(tok[0])) {
      final fstop = tok.length >= 5 && tok[4].startsWith('f/') ? tok[4].substring(2) : '';
      var name = tok[1];
      if (!has(name)) {
        // Adobe RGB: Canon wrote _MG_nnnn
        final alt = name.isEmpty ? '_' : '_${name.substring(1)}';
        if (has(alt)) name = alt;
      }
      r.frames.add(LogFrame(int.parse(tok[0]), TreePath.join(logDir, name), '${tok[2]} ${tok[3]}', fstop));
    }
  }
}

String _lstripChars(String s, String chars) {
  var i = 0;
  while (i < s.length && chars.contains(s[i])) {
    i++;
  }
  return s.substring(i);
}

final _cardLog = RegExp(r'^ROLL_[0-9]{3}\.TXT$');
final _keptLog = RegExp(r'^ROLL_[0-9]{3}.*\.TXT$');

/// The folder of developed rolls' RAW copies: NNN-YYYY-MM-DD/RAW/.
const rawDirName = 'RAW';

/// A card: a tree with a DCIM folder (develop.is_card).
Future<bool> isCard(TreeIndex t) => t.isDir('DCIM');

/// The roll logs of a card (DCIM/*/ROLL_nnn.TXT) or of a library of kept RAWs (*/RAW/ROLL_nnn*.TXT),
/// sorted as Python sorts paths (develop.roll_logs).
Future<List<String>> rollLogs(TreeIndex t) async {
  final card = await isCard(t);
  final base = card ? 'DCIM' : '';
  final out = <String>[];
  for (final e in await t.list(base)) {
    if (!e.isDir) continue;
    final dir = card ? TreePath.join(base, e.name) : TreePath.join(e.name, rawDirName);
    if (!card && !await t.isDir(dir)) continue;
    for (final n in await t.names(dir, card ? _cardLog : _keptLog, dirs: false)) {
      out.add(TreePath.join(dir, n));
    }
  }
  out.sort(TreePath.compare);
  return out;
}

/// Every roll whose log is in the tree (develop.read_rolls). On a card, by number (a roll that ran past IMG_9999
/// has a log in each folder); among the RAW copies, each from its own folder (keptIn): there one number can be
/// two rolls, as the camera counts from 001 again on a new card.
Future<List<RollLog>> readRolls(TreeIndex t) async {
  final card = await isCard(t);
  final rolls = <String, RollLog>{};
  for (final log in await rollLogs(t)) {
    final n = int.parse(TreePath.name(log).substring(5, 8));
    final keptIn = card ? null : log.split('/').first;
    final r = rolls.putIfAbsent('$n|${keptIn ?? ''}', () => RollLog(n)..keptIn = keptIn);
    r.logs.add(log);
    final dir = TreePath.parent(log);
    final entries = await t.list(dir);
    final names = {for (final e in entries) e.name};
    final lower = t.tree.caseInsensitive ? {for (final e in entries) e.name.toLowerCase()} : const <String>{};
    bool has(String name) => names.contains(name) || (t.tree.caseInsensitive && lower.contains(name.toLowerCase()));
    String text;
    try {
      text = utf8.decode(await t.tree.read(log), allowMalformed: true);
    } on StorageException {
      continue;
    }
    parseRollLog(r, text, logDir: dir, has: has);
  }
  for (final r in rolls.values) {
    // a stable sort by frame number, as Python's list.sort
    final indexed = r.frames.asMap().entries.toList()
      ..sort((a, b) {
        final c = a.value.no.compareTo(b.value.no);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    final sorted = [for (final e in indexed) e.value];
    r.frames
      ..clear()
      ..addAll(sorted);
  }
  // as develop.read_rolls sorts them: by number, when loaded, and the folder
  return rolls.values.toList()
    ..sort((a, b) {
      final c = a.number.compareTo(b.number);
      if (c != 0) return c;
      final l = a.loaded.compareTo(b.loaded);
      return l != 0 ? l : (a.keptIn ?? '').compareTo(b.keptIn ?? '');
    });
}
