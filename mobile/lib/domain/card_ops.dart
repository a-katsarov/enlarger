// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What writes to the card, only when the user asks and after a confirmation: deleting rolls the camera is
// done with (gui_api.delete_plan, gui_api.delete) and rewinding the roll still in the camera
// (gui_api.rewind). Plus copying a roll's RAWs to the phone without developing (gui_api.keep), which only
// reads the card. Nothing outside DCIM is touched, except filmroll.loaded in ML/SETTINGS/FILMOS.CFG on
// rewinding.
import 'dart:convert';
import 'dart:io';

import '../storage/library.dart';
import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'print_dirs.dart';
import 'roll_dirs.dart';
import 'roll_log.dart';

// ------------------------------------------------------------------ delete

/// What deleting one roll from the card takes (gui_api.delete_plan's entry), and after deleting, what
/// could not go.
class DeletePlan {
  final int number;

  /// The card paths to delete, in order: the roll's log(s), each RAW and its RAW+JPEG JPEG, the camera's
  /// prints in their day folder (DCIM/Dec1205 Portra800, DCIM/DEC1205 …) and its ROLLnnn.TXT.
  final List<String> files = [];
  int bytes = 0;

  /// RAW files and their bytes.
  int raw = 0;
  int rawBytes = 0;

  /// JPEGs beside the RAWs (RAW+JPEG).
  int jpegs = 0;

  /// The camera's own prints (`DCIM/Dec1205 Portra800/FRAME.JPG`).
  int prints = 0;

  /// Roll logs (ROLL_nnn.TXT, and the prints folder's ROLLnnn.TXT).
  int logs = 0;

  /// RAWs with neither a print nor a copy on the phone: they will be lost (ask before deleting).
  int undeveloped = 0;

  /// RAWs with a copy on the phone.
  int kept = 0;

  /// Prints folders that may be left empty (removed after deleting if they are).
  final List<String> dirs = [];

  /// 'not_found' (no such roll), 'in_camera' (not rewound: cannot be deleted), after deleting 'failed'.
  String? error;

  /// After deleting: the files that stayed, each with the reason.
  final List<String> failed = [];

  DeletePlan(this.number);

  bool get ok => error == null;

  /// The roll's log names (ROLL_001.TXT …).
  List<String> get logNames =>
      files.where((f) => RegExp(r'/ROLL_\d{3}\.TXT$', caseSensitive: false).hasMatch(f)).map(TreePath.name).toList();

  /// The prints folders the camera's prints are in (Dec1205 Portra800, NOV1105B …).
  List<String> get printFolders => {
        for (final f in files)
          if (_printFile.hasMatch(f)) TreePath.name(TreePath.parent(f)),
      }.toList();
}

class DeleteResult {
  final List<DeletePlan> rolls;

  /// Something was deleted (or tried).
  final bool deleted;

  /// 'no_dcim': not a card.
  final String? error;
  const DeleteResult(this.rolls, {this.deleted = false, this.error});
}

final _printLog = RegExp(r'^ROLL[0-9]{3}\.TXT$');
final _rollLine = RegExp(r'^roll\s*=\s*(\d+)$');
final _printName = RegExp(r'^[\p{L}\p{N}_-]+\.jpe?g$', caseSensitive: false, unicode: true);
/// The camera's prints folder for a day (M-Film fos_lab.c day_dir): 'Sep0906 Portra400', 'Sep0906 Portra400 2'
/// .. ' 9' (another roll that day), or where the card takes no long names 'SEP0906', 'SEP0906B' .. 'SEP0906Z'
/// (gui_api.PRINTS_DIR).
final printsDir = RegExp(r'^(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d{4}([a-z]|\s.*)?$', caseSensitive: false);
final _printFile =
    RegExp(r'/(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d{4}([a-z]|\s[^/]*)?/[^/]+\.jpe?g$', caseSensitive: false);

/// The camera's prints folder (DCIM/Sep0906 Portra400): {ROLLnnn.TXT: (roll, [listed names])} (gui_api._print_rolls).
Future<Map<String, (int?, List<String>)>> _printRolls(TreeIndex card, String folder) async {
  final out = <String, (int?, List<String>)>{};
  for (final n in await card.names(folder, _printLog, dirs: false)) {
    final t = TreePath.join(folder, n);
    int? roll;
    final names = <String>[];
    try {
      final text = utf8.decode(await card.tree.read(t), allowMalformed: true);
      for (var line in text.split(RegExp('\r\n|[\n\r\x0b\x0c\x1c\x1d\x1e\x85  ]'))) {
        line = line.trim();
        final m = _rollLine.firstMatch(line);
        if (m != null) {
          roll = int.parse(m.group(1)!);
        } else if (_printName.hasMatch(line)) {
          names.add(line.toUpperCase());
        }
      }
    } on StorageException {
      continue;
    }
    out[t] = (roll, names);
  }
  return out;
}

/// A file of the card's DCIM (never DCIM itself, never a link), by its stored path; null if not.
Future<String?> _insideDcim(TreeIndex card, String p) async {
  if (!TreePath.isClean(p) || !p.startsWith('DCIM/')) return null;
  final e = await card.stat(p);
  if (e == null || e.isDir || e.isLink) return null;
  // every folder on the way must be a real folder too
  var dir = TreePath.parent(p);
  while (dir.isNotEmpty) {
    final d = await card.stat(dir);
    if (d == null || !d.isDir || d.isLink) return null;
    dir = TreePath.parent(dir);
  }
  return card.actual(p);
}

class CardOps {
  final RollLibrary library;

  /// The time written into a rewound roll's log (tests fix it).
  final DateTime Function() now;

  CardOps({required this.library, DateTime Function()? now}) : now = now ?? DateTime.now;

  /// The card's rolls, each with its folder among the prints and RAW copies (-2 and on when the one of its name
  /// holds another roll), as the scan gives them.
  Future<List<RollLog>> _cardRolls(TreeIndex card, {TreeIndex? prints, TreeIndex? raws}) async {
    final p = prints ?? TreeIndex(library.prints);
    final r = raws ?? (identical(library.raws, library.prints) ? p : TreeIndex(library.raws));
    return claimRollDirs(await readRolls(card), p, r);
  }

  /// What deleting [numbers] from the card would take (gui_api.delete_plan). Nothing is written.
  Future<List<DeletePlan>> deletePlan(StorageTree cardTree, List<int> numbers) async {
    final card = TreeIndex(cardTree);
    final prints = TreeIndex(library.prints);
    final raws = identical(library.raws, library.prints) ? prints : TreeIndex(library.raws);
    final rolls = {for (final r in await _cardRolls(card, prints: prints, raws: raws)) r.number: r};
    final decs = <String>[];
    for (final e in await card.list('DCIM')) {
      if (e.isDir && !e.isLink && printsDir.hasMatch(e.name)) decs.add('DCIM/${e.name}');
    }
    decs.sort();
    final decTxt = {for (final d in decs) d: await _printRolls(card, d)};
    final plan = <DeletePlan>[];
    for (final n in numbers) {
      final e = DeletePlan(n);
      plan.add(e);
      final r = rolls[n];
      if (r == null) {
        e.error = 'not_found';
        continue;
      }
      if (!(r.rewound || r.broken)) {
        e.error = 'in_camera';
        continue;
      }
      final seen = <String>{};
      Future<bool> add(String p, String kind) async {
        final real = await _insideDcim(card, p);
        if (real == null) return false;
        final key = cardTree.caseInsensitive ? real.toLowerCase() : real;
        if (!seen.add(key)) return false;
        final size = (await card.size(real)) ?? 0;
        e.files.add(real);
        e.bytes += size;
        switch (kind) {
          case 'logs':
            e.logs++;
          case 'raw':
            e.raw++;
            e.rawBytes += size;
          case 'jpegs':
            e.jpegs++;
          case 'prints':
            e.prints++;
        }
        return true;
      }

      final nnn = n.toString().padLeft(3, '0');
      final logs = <String>[];
      for (final d in await card.list('DCIM')) {
        if (!d.isDir) continue;
        final log = await card.actual('DCIM/${d.name}/ROLL_$nnn.TXT');
        if (log != null) logs.add(log);
      }
      logs.sort(TreePath.compare);
      for (final log in logs) {
        await add(log, 'logs');
      }
      final dir = r.dirName;
      final printed = await printedNames(dir, prints);        // as any film
      final other = <String>{
        for (final o in rolls.values)
          if (o.number != n)
            for (final fr in o.frames) fr.stem.toUpperCase(),
      };
      final stems = <String>{};
      for (final fr in r.frames) {
        final stem = fr.stem;
        stems.add(stem.toUpperCase());
        final kept = await card.sameSize(fr.path, raws, '$dir/$rawDirName/${TreePath.name(fr.path)}');
        if (await add(fr.path, 'raw')) {
          if (kept) e.kept++;
          if (!kept && !printed.contains(stem)) e.undeveloped++;
        }
        for (final ext in const ['.JPG', '.jpg']) {
          // RAW+JPEG: the camera's JPEG beside the CR2
          await add(TreePath.withSuffix(fr.path, ext), 'jpegs');
        }
      }
      // the camera's prints: <day folder>/<stem>.JPG. A print another roll's log claims, or with a name another
      // roll on the card also has (the counter wrapped at 9999), stays.
      for (final dec in decs) {
        final mine = <String>{}, theirs = <String>{}, gone = <String>[];
        for (final v in decTxt[dec]!.values) {
          (v.$1 == n ? mine : theirs).addAll(v.$2);
        }
        final entries = [...await card.list(dec)]..sort((a, b) => a.name.compareTo(b.name));
        for (final p in entries) {
          final suffix = TreePath.suffix(p.name).toLowerCase();
          if (suffix != '.jpg' && suffix != '.jpeg') continue;
          final name = p.name.toUpperCase(), stem = TreePath.stem(p.name).toUpperCase();
          if (!stems.contains(stem) || theirs.contains(name)) continue;
          if (!mine.contains(name) && other.contains(stem)) continue;
          if (await add('$dec/${p.name}', 'prints')) gone.add(name);
        }
        // its ROLLnnn.TXT goes too, once none of the prints it lists is left behind
        for (final t in decTxt[dec]!.entries) {
          if (t.value.$1 != n) continue;
          final left = <String>[];
          for (final x in t.value.$2) {
            if (!gone.contains(x) && await card.exists('$dec/$x')) left.add(x);
          }
          if (left.isEmpty && await add(t.key, 'logs')) e.dirs.add(dec);
        }
        if (gone.isNotEmpty && !e.dirs.contains(dec)) e.dirs.add(dec);
      }
    }
    return plan;
  }

  /// Deletes [numbers] from the card (gui_api.delete): only rolls the camera is done with (rewound or
  /// broken). Each file is checked again just before it goes; prints folders left empty are removed.
  Future<DeleteResult> delete(StorageTree cardTree, List<int> numbers) async {
    final card = TreeIndex(cardTree);
    if (!await card.isDir('DCIM')) return const DeleteResult([], error: 'no_dcim');
    final plan = await deletePlan(cardTree, numbers);
    var deleted = false;
    for (final e in plan) {
      if (e.error != null) continue;
      for (final f in e.files) {
        card.clear();
        if (await _insideDcim(card, f) == null) {
          e.failed.add(f);
          continue;
        }
        try {
          await cardTree.delete(f);
        } on StorageException catch (ex) {
          e.failed.add('$f: ${ex.message}');
        }
      }
      for (final d in e.dirs) {
        card.clear();
        final st = await card.stat(d);
        if (st != null && st.isDir && !st.isLink && (await cardTree.list(d)).isEmpty) {
          await cardTree.removeEmptyDir(d);
        }
      }
      if (e.failed.isNotEmpty) e.error = 'failed';
      deleted = true;
    }
    return DeleteResult(plan, deleted: deleted);
  }

  // ------------------------------------------------------------------ rewind

  /// The camera's settings file, ML/SETTINGS/FILMOS.CFG (any case), or null (gui_api._camera_cfg).
  static Future<String?> cameraCfg(TreeIndex card) async {
    if (!await card.isDir('ML/SETTINGS')) return null;
    for (final e in await card.list('ML/SETTINGS')) {
      if (e.name.toUpperCase() == 'FILMOS.CFG' && e.isFile && !e.isLink) return 'ML/SETTINGS/${e.name}';
    }
    return null;
  }

  /// key = value lines of a Magic Lantern config (gui_api._cfg_values).
  static Map<String, String> cfgValues(String text) {
    final out = <String, String>{};
    for (final m in RegExp(r'^\s*([\w.]+)\s*=\s*(.*?)\s*$', multiLine: true).allMatches(text)) {
      out[m.group(1)!] = m.group(2)!.trim();
    }
    return out;
  }

  /// The config with `filmroll.loaded = 1` set to 0, nothing else changed (line ends kept).
  static String unloadedCfg(String text) {
    final re = RegExp(r'^(\s*filmroll\.loaded\s*=\s*)1([ \t\f\v]*)(?=\r?$)', multiLine: true);
    final m = re.firstMatch(text);
    if (m == null) return text;
    return text.replaceRange(m.start, m.end, '${m.group(1)}0${m.group(2)}');
  }

  /// Rewinds roll [n] as the camera's own "Rewind roll" does (gui_api.rewind): `filmroll.loaded = 0` in
  /// the camera's settings (only if this roll is the one loaded), then "# rewound WHEN after SHOT of
  /// EXPOSURES frames" appended to the roll's log. With [dry] only says what would be written.
  Future<RewindResult> rewind(StorageTree cardTree, int n, {bool dry = false}) async {
    final card = TreeIndex(cardTree);
    if (!await card.isDir('DCIM')) return const RewindResult.error('no_dcim');
    RollLog? r;
    for (final x in await readRolls(card)) {
      if (x.number == n) r = x;
    }
    if (r == null) return const RewindResult.error('not_found');
    if (r.rewound) return const RewindResult.error('already');
    if (r.broken) return const RewindResult.error('broken');
    final cfg = await cameraCfg(card);
    var text = '';
    if (cfg != null) {
      try {
        text = utf8.decode(await cardTree.read(cfg), allowMalformed: true);
      } on StorageException {
        text = '';
      }
    }
    final v = cfgValues(text);
    final digits = RegExp(r'^[0-9]+$');
    final rollV = v['filmroll.roll'] ?? '';
    final loaded = v['filmroll.loaded'] == '1' && digits.hasMatch(rollV) && int.parse(rollV) == n;
    final shotV = v['filmroll.shot'] ?? '';
    var shot = loaded && digits.hasMatch(shotV) ? int.parse(shotV) : r.frames.length;
    if (r.exposures != 0 && shot > r.exposures) shot = r.exposures;
    // the log the camera writes to: the one in its current folder (filmroll.logdir), else the last
    final nnn = n.toString().padLeft(3, '0');
    final logs = <String>[];
    for (final d in await card.list('DCIM')) {
      if (!d.isDir) continue;
      final log = await card.actual('DCIM/${d.name}/ROLL_$nnn.TXT');
      if (log != null) logs.add(log);
    }
    logs.sort(TreePath.compare);
    if (logs.isEmpty) return const RewindResult.error('not_found');
    final logdir = v['filmroll.logdir'] ?? '';
    final log = logs.firstWhere(
      (p) => logdir.isNotEmpty && TreePath.name(TreePath.parent(p)).startsWith(logdir),
      orElse: () => logs.last,
    );
    if (await _insideDcim(card, log) == null) return const RewindResult.error('not_found');
    final res = RewindResult(roll: n, shot: shot, exposures: r.exposures, log: log, cfg: (cfg != null && loaded) ? cfg : null);
    if (dry) return res;
    if (cfg != null && loaded) {
      try {
        await cardTree.replace(cfg, utf8.encode(unloadedCfg(text)));
      } on StorageException catch (e) {
        return res.failed('cfg_failed', e.message);
      }
    }
    final t = now();
    String two(int x) => x.toString().padLeft(2, '0');
    final when = '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    try {
      await cardTree.write(log, utf8.encode('\n# rewound $when after $shot of ${r.exposures} frames\n'), append: true);
    } on StorageException catch (e) {
      return res.failed('log_failed', e.message);
    }
    return res.done();
  }

  // ------------------------------------------------------------------ back in the camera

  /// `key = value` in a Magic Lantern config, the line changed in place (its line end kept), or added at the
  /// end (gui_api._set_cfg).
  static String setCfg(String text, String key, Object value) {
    final re = RegExp('^(\\s*${RegExp.escape(key)}\\s*=\\s*)[^\\r\\n]*', multiLine: true);
    final m = re.firstMatch(text);
    if (m != null) return text.replaceRange(m.start, m.end, '${m.group(1)}$value');
    final nl = text.contains('\r\n') ? '\r\n' : '\n';
    final sep = text.isEmpty || text.endsWith('\n') || text.endsWith('\r') ? '' : nl;
    return '$text$sep$key = $value$nl';
  }

  /// Lines with their ends, as Python's splitlines(keepends=True) for \n, \r\n and \r.
  static List<String> _lines(String text) =>
      [for (final m in RegExp(r'[^\r\n]*(?:\r\n|\r|\n)|[^\r\n]+$').allMatches(text)) m.group(0)!];

  /// Puts the card's last roll back in the camera to shoot the rest of it: the opposite of rewinding
  /// (gui_api.reopen). The roll's log keeps its frames up to the last one that exists (on the card, as a JPEG
  /// beside it, or kept on the phone); the frames after it and the "# rewound" line go, and a "# reopened"
  /// line says so. Then the camera's settings load the roll again with that many frames shot, and
  /// filmroll.lastfile = -1. Only the camera's current roll (filmroll.roll), the last one on the card. With
  /// [dry] only says what would be written.
  Future<ReopenResult> reopen(StorageTree cardTree, int n, {bool dry = false}) async {
    final card = TreeIndex(cardTree);
    if (!await card.isDir('DCIM')) return const ReopenResult.error('no_dcim');
    final rolls = await _cardRolls(card);
    RollLog? r;
    for (final x in rolls) {
      if (x.number == n) r = x;
    }
    if (r == null) return const ReopenResult.error('not_found');
    if (r.broken) return const ReopenResult.error('broken');
    if (n != rolls.map((x) => x.number).reduce((a, b) => a > b ? a : b)) return const ReopenResult.error('not_last');
    final cfg = await cameraCfg(card);
    if (cfg == null) return const ReopenResult.error('no_cfg');
    String text;
    try {
      text = utf8.decode(await cardTree.read(cfg), allowMalformed: true);
    } on StorageException {
      return const ReopenResult.error('not_found');
    }
    final v = cfgValues(text);
    final digits = RegExp(r'^[0-9]+$');
    final rollV = v['filmroll.roll'] ?? '';
    if (!(digits.hasMatch(rollV) && int.parse(rollV) == n)) return const ReopenResult.error('not_last');
    final loaded = v['filmroll.loaded'] == '1';
    final shotV = v['filmroll.shot'] ?? '';
    final shotNow = loaded && digits.hasMatch(shotV) ? int.parse(shotV) : r.frames.length;
    final raws = TreeIndex(library.raws);
    Future<bool> real(LogFrame fr) async =>
        await card.exists(fr.path) ||
        await card.exists(TreePath.withSuffix(fr.path, '.JPG')) ||
        await raws.exists('${r!.dirName}/$rawDirName/${TreePath.name(fr.path)}');
    var keep = 0;
    for (final fr in r.frames) {
      if (fr.no > keep && await real(fr)) keep = fr.no;
    }
    final gone = [for (final fr in r.frames) if (fr.no > keep) fr];
    if (!r.rewound && loaded && shotNow < r.exposures && gone.isEmpty) return const ReopenResult.error('open');
    if (r.exposures != 0 && keep >= r.exposures) return const ReopenResult.error('full');
    final nnn = n.toString().padLeft(3, '0');
    final logs = <String>[];
    for (final d in await card.list('DCIM')) {
      if (!d.isDir) continue;
      final log = await card.actual('DCIM/${d.name}/ROLL_$nnn.TXT');
      if (log != null) logs.add(log);
    }
    logs.sort(TreePath.compare);
    if (logs.isEmpty) return const ReopenResult.error('not_found');
    for (final p in logs) {
      if (await _insideDcim(card, p) == null) return const ReopenResult.error('not_found');
    }
    final res = ReopenResult(
      roll: n,
      film: r.film,
      exposures: r.exposures,
      shotNow: r.exposures != 0 && shotNow > r.exposures ? r.exposures : shotNow,
      shot: keep,
      removed: [for (final fr in gone) TreePath.name(fr.path)],
      wasRewound: r.rewound,
      log: logs.last,
      cfg: cfg,
    );
    if (dry) return res;
    // the log(s) first: should the camera's settings then fail, the roll shows as in the camera (and cannot
    // be deleted from here) while the camera still thinks it ended, which is the safe way round
    final t = now();
    String two(int x) => x.toString().padLeft(2, '0');
    final when = '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    try {
      for (var i = 0; i < logs.length; i++) {
        final lines = _lines(utf8.decode(await cardTree.read(logs[i]), allowMalformed: true));
        final kept = <String>[];
        for (final ln in lines) {
          final s = ln.trim();
          final tok = s.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
          if (s.startsWith('#') && s.contains('rewound')) continue;
          if (tok.length >= 4 && digits.hasMatch(tok[0]) && int.parse(tok[0]) > keep) continue;
          kept.add(ln);
        }
        var body = kept.join();
        if (i == logs.length - 1) {
          final nl = body.contains('\r\n') ? '\r\n' : '\n';
          body = '${body.replaceFirst(RegExp(r'[\r\n]+$'), '')}$nl$nl# reopened $when at $keep of ${r.exposures} frames$nl';
        }
        await cardTree.replace(logs[i], utf8.encode(body));
      }
    } on StorageException catch (e) {
      return res.failed('log_failed', e.message);
    }
    var next = text;
    for (final (k, val) in [('filmroll.loaded', 1), ('filmroll.shot', keep), ('filmroll.lastfile', -1)]) {
      next = setCfg(next, k, val);
    }
    try {
      await cardTree.replace(cfg, utf8.encode(next));
    } on StorageException catch (e) {
      return res.failed('cfg_failed', e.message);
    }
    return res.done();
  }

  // ------------------------------------------------------------------ keep

  /// Copies the RAWs (and logs) of rolls already developed to the phone, as developing with “Keep a copy” does
  /// (gui_api.keep). [onProgress] gets each frame as it is done. Stops between frames when [cancel] says so.
  Future<KeepResult> keep(StorageTree cardTree, List<int> numbers,
      {void Function(KeepProgress p)? onProgress, bool Function()? cancel}) async {
    final card = TreeIndex(cardTree);
    if (!await isCard(card)) return const KeepResult(error: 'no_dcim');
    final rolls = [for (final r in await _cardRolls(card)) if (numbers.contains(r.number) && !r.broken) r];
    final todo = <(RollLog, LogFrame)>[];
    for (final r in rolls) {
      for (final fr in r.frames) {
        if (await card.exists(fr.path)) todo.add((r, fr));
      }
    }
    final errors = <String>[];
    final keeper = RawKeeper(library);
    for (final r in rolls) {
      try {
        await keeper.keepLogs(card, r);
      } on Exception catch (e) {
        errors.add('roll ${r.number.toString().padLeft(3, '0')}: $e');
      }
    }
    var done = 0, copied = 0, failed = 0;
    for (final (r, fr) in todo) {
      if (cancel?.call() ?? false) {
        return KeepResult(total: todo.length, copied: copied, failed: failed, errors: errors, stopped: true);
      }
      try {
        final had = await keeper.hasCopy(card, r, fr);
        await keeper.keepRaw(card, r, fr);
        if (!had) copied++;
      } on Exception catch (e) {
        failed++;
        errors.add('${TreePath.name(fr.path)}: $e');
      }
      done++;
      onProgress?.call(KeepProgress(r.number, done, todo.length));
    }
    return KeepResult(total: todo.length, copied: copied, failed: failed, errors: errors);
  }
}

class RewindResult {
  final int roll;

  /// Frames shot (the camera's own count when this roll is the one loaded, else the log's).
  final int shot;
  final int exposures;

  /// The log that gets the "# rewound" line (card path).
  final String? log;

  /// The camera's settings file that gets filmroll.loaded = 0, or null if it is not touched.
  final String? cfg;
  final bool rewound;

  /// 'no_dcim', 'not_found', 'already', 'broken', 'cfg_failed', 'log_failed'.
  final String? error;
  final String? detail;

  const RewindResult({
    required this.roll,
    required this.shot,
    required this.exposures,
    required this.log,
    required this.cfg,
    this.rewound = false,
    this.error,
    this.detail,
  });

  const RewindResult.error(this.error)
      : roll = 0,
        shot = 0,
        exposures = 0,
        log = null,
        cfg = null,
        rewound = false,
        detail = null;

  RewindResult failed(String code, String detail) =>
      RewindResult(roll: roll, shot: shot, exposures: exposures, log: log, cfg: cfg, error: code, detail: detail);
  RewindResult done() => RewindResult(roll: roll, shot: shot, exposures: exposures, log: log, cfg: cfg, rewound: true);

  /// Frames not shot: lost with the rewind, as with a real roll.
  int get left => exposures - shot;
}

/// What putting a roll back in the camera does or did (gui_api.reopen).
class ReopenResult {
  final int roll;
  final String film;
  final int exposures;

  /// The camera's own count of frames shot (filmroll.shot), as it is now.
  final int shotNow;

  /// The frames the roll keeps: up to the last one that exists. The camera goes on from [shot] + 1.
  final int shot;

  /// The RAW files the log names after [shot] that are not there: taken out of the log.
  final List<String> removed;

  /// The roll was rewound: its "# rewound" line is taken out.
  final bool wasRewound;

  /// The log that gets the "# reopened" line, and the camera's settings file.
  final String? log;
  final String? cfg;
  final bool reopened;

  /// 'no_dcim', 'not_found', 'broken', 'not_last', 'no_cfg', 'open', 'full', 'log_failed', 'cfg_failed'.
  final String? error;
  final String? detail;

  const ReopenResult({
    required this.roll,
    required this.film,
    required this.exposures,
    required this.shotNow,
    required this.shot,
    required this.removed,
    required this.wasRewound,
    required this.log,
    required this.cfg,
    this.reopened = false,
    this.error,
    this.detail,
  });

  const ReopenResult.error(this.error)
      : roll = 0,
        film = '',
        exposures = 0,
        shotNow = 0,
        shot = 0,
        removed = const [],
        wasRewound = false,
        log = null,
        cfg = null,
        reopened = false,
        detail = null;

  ReopenResult _with({bool reopened = false, String? error, String? detail}) => ReopenResult(
      roll: roll,
      film: film,
      exposures: exposures,
      shotNow: shotNow,
      shot: shot,
      removed: removed,
      wasRewound: wasRewound,
      log: log,
      cfg: cfg,
      reopened: reopened,
      error: error,
      detail: detail);
  ReopenResult failed(String code, String detail) => _with(error: code, detail: detail);
  ReopenResult done() => _with(reopened: true);

  /// Frames left to shoot.
  int get left => exposures - shot;
}

class KeepProgress {
  final int roll;
  final int done;
  final int total;
  const KeepProgress(this.roll, this.done, this.total);
}

class KeepResult {
  final int total;
  final int copied;
  final int failed;
  final List<String> errors;
  final bool stopped;

  /// 'no_dcim'
  final String? error;
  const KeepResult({this.total = 0, this.copied = 0, this.failed = 0, this.errors = const [], this.stopped = false, this.error});
}

/// Copies RAWs and logs from the card to the library's RAW/ folders (develop.keep_raw, keep_logs): a copy
/// is written beside its place as NAME.part and renamed, so a copy cut short is never taken for the RAW;
/// a copy of the same size already there is left as it is.
class RawKeeper {
  final RollLibrary library;
  RawKeeper(this.library);

  String rawPath(RollLog r, LogFrame fr) => library.rawPath(r.dirName, TreePath.name(fr.path));

  Future<bool> hasCopy(TreeIndex card, RollLog r, LogFrame fr) async {
    final f = File(rawPath(r, fr));
    final s = await card.size(fr.path);
    return s != null && await f.exists() && await f.length() == s;
  }

  /// The local copy of a frame's RAW, made if it is not there yet.
  Future<String> keepRaw(TreeIndex card, RollLog r, LogFrame fr, {void Function(int)? onBytes}) async {
    final dst = rawPath(r, fr);
    if (await hasCopy(card, r, fr)) return dst;
    await Directory(TreePath.parent(dst)).create(recursive: true);
    final tmp = '$dst.part';
    try {
      await card.tree.copyToLocal(fr.path, tmp, onBytes: onBytes);
      await File(tmp).rename(dst);
    } catch (_) {
      try {
        await File(tmp).delete();
      } on FileSystemException {
        // not there
      }
      rethrow;
    }
    return dst;
  }

  /// The roll's log(s) beside its kept RAWs. A roll that ran past IMG_9999 has a log in each folder: the
  /// copies are named ROLL_nnn-FOLDER.TXT then.
  Future<void> keepLogs(TreeIndex card, RollLog r) async {
    final nnn = r.number.toString().padLeft(3, '0');
    final logs = <String>[];
    for (final d in await card.list('DCIM')) {
      if (!d.isDir) continue;
      final log = await card.actual('DCIM/${d.name}/ROLL_$nnn.TXT');
      if (log != null) logs.add(log);
    }
    final dir = '${library.raws.root.path}/${r.dirName}/$rawDirName';
    await Directory(dir).create(recursive: true);
    for (final log in logs) {
      final name = logs.length == 1
          ? TreePath.name(log)
          : '${TreePath.stem(log)}-${TreePath.name(TreePath.parent(log))}.TXT';
      final tmp = '$dir/$name.part';
      await card.tree.copyToLocal(log, tmp);
      await File(tmp).rename('$dir/$name');
    }
  }
}
