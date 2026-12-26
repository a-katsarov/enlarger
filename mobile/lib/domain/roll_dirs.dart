// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A roll's folder among the prints and the RAW copies, as the desktop names it (desktop/develop.py roll_dir,
// holds, claim_dirs): NNN-YYYY-MM-DD, its number and the day it was loaded. The camera counts from 001 again on
// a new card, so two rolls can have one number and one day: the second goes to NNN-YYYY-MM-DD-2, a third to -3,
// and so on (the owner's decision of 12.12.2026). Folders already there are never renamed, and the same roll
// read again goes back to its own folder.
import 'dart:convert';

import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'print_dirs.dart';
import 'print_exif.dart';
import 'roll_log.dart';

/// A roll's folder: NNN-YYYY-MM-DD, or with -2, -3 ... (never -1 or -02).
final rollDirName = RegExp(r'^(\d{3})-(\d{4}-\d{2}-\d{2})(?:-([2-9]|[1-9]\d+))?$');

const maxSuffix = 99;

/// A print's EXIF time and its frame's in the log: the camera's clock, read twice.
const sameShotSecs = 120;

/// What makes a roll itself: its number, when it was loaded, and when its first frame was shot (roll_key).
String rollKeyOf(RollLog r) => '${r.number}|${r.loaded}|${r.frames.isEmpty ? '' : r.frames.first.when}';

/// '2026-02-10 11:00:00' or EXIF's '2026:02:10 11:00:00' -> the time, or null.
DateTime? shotTime(String? s) {
  final m = RegExp(r'^(\d{4})[-:](\d{2})[-:](\d{2})[ T](\d{2}):(\d{2}):(\d{2})$').firstMatch((s ?? '').trim());
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
  return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
}

final _keptLog = RegExp(r'^ROLL_([0-9]{3}).*\.TXT$');
final _loadedLine = RegExp(r'^\s*loaded\s*=\s*(.+?)\s*$', multiLine: true);

/// Whether folder [d] is [r]'s, by what is in it: true, false (another roll's), or null (nothing in it tells: no
/// kept log and no print). As develop.holds:
///   - RAW copies carry the roll's log: the same number and the same "loaded" is the same roll, anything else
///     another one;
///   - else its prints (in its films' folders too, print_dirs.dart): a print named as one of the roll's frames and shot when that frame was (EXIF against the
///     log, within [sameShotSecs]) is the roll's; prints that are none of its frames, or its names shot at
///     another time (a new card counts IMG_0001 again too), are another roll's.
Future<bool?> holdsRoll(String d, RollLog r, TreeIndex prints, TreeIndex raws) async {
  final rawDir = '$d/$rawDirName';
  final loaded = <String>{};
  if (await raws.isDir(rawDir)) {
    for (final e in await raws.list(rawDir)) {
      final m = _keptLog.firstMatch(e.name);
      if (!e.isFile || m == null) continue;
      if (int.parse(m.group(1)!) != r.number) return false;          // the log of another number
      try {
        final text = utf8.decode(await raws.tree.read('$rawDir/${e.name}'), allowMalformed: true);
        final l = _loadedLine.firstMatch(text);
        if (l != null) loaded.add(l.group(1)!);
      } on StorageException {
        continue;
      }
    }
  }
  if (loaded.isNotEmpty && r.loaded.isNotEmpty) return loaded.contains(r.loaded);
  if (!await prints.isDir(d)) return null;
  final names = <String, String>{};
  for (final dir in [d, for (final v in await printSubdirs(d, prints)) v.dir]) {
    for (final e in await prints.list(dir)) {
      if (isPrintFile(e)) names[TreePath.stem(e.name)] = '$dir/${e.name}';
    }
  }
  if (names.isEmpty) return null;
  final mine = [for (final fr in r.frames) if (names.containsKey(fr.stem)) (fr, names[fr.stem]!)];
  for (final (fr, name) in mine.take(3)) {
    DateTime? a;
    try {
      a = shotTime(jpegShotTime(await prints.tree.read(name, length: 64 * 1024)));
    } on StorageException {
      a = null;
    }
    final b = shotTime(fr.when);
    if (a == null || b == null || a.difference(b).inSeconds.abs() <= sameShotSecs) return true;
  }
  return false;
}

/// The folder for [r] (develop.roll_dir): its own when it was read from its RAW copies (keptIn); else
/// NNN-YYYY-MM-DD, or -2, -3 ... when that folder holds another roll: of the folders of that name, the one that
/// holds this roll, else the first that nothing tells about, else the first not there yet. [taken]: folder ->
/// roll key of the other rolls of the same pass, which hold their folders before any print is in them.
Future<String> rollDirFor(RollLog r, TreeIndex prints, TreeIndex raws, [Map<String, String>? taken]) async {
  if (r.keptIn != null) return r.keptIn!;
  final base = r.baseDirName;
  String? free;
  for (var k = 1; k <= maxSuffix; k++) {
    final d = k == 1 ? base : '$base-$k';
    final t = taken?[d];
    if (t != null) {
      if (t == rollKeyOf(r)) return d;
      continue;
    }
    if (!await prints.isDir(d) && !await raws.isDir(d)) return free ?? d;
    final h = await holdsRoll(d, r, prints, raws);
    if (h == true) return d;
    if (h == null) free ??= d;
  }
  return free ?? base;
}

/// Each roll's folder for one pass, chosen once (develop.claim_dirs): set as its [RollLog.outDir], so two rolls of
/// one number and day get two folders even before either has a print.
Future<List<RollLog>> claimRollDirs(List<RollLog> rolls, TreeIndex prints, TreeIndex raws) async {
  final taken = <String, String>{
    for (final r in rolls)
      if (r.keptIn != null) r.keptIn!: rollKeyOf(r),
  };
  for (final r in rolls) {
    if (r.keptIn != null) continue;
    final d = await rollDirFor(r, prints, raws, taken);
    r.outDir = d;
    taken[d] = rollKeyOf(r);
  }
  return rolls;
}
