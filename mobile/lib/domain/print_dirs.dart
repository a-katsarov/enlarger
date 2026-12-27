// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The folders of a roll's prints, as the desktop names them (desktop/develop.py print_tag, print_dirs,
// plan_prints). A roll's folder holds one folder of prints for each time it was developed, named after the roll
// and the film, so neither another film nor the same film again writes over the prints already there (the owner's
// decision of 26.12.2026):
//
//     001-2026-12-05/001-2026-12-05-portra400/     the first time
//     001-2026-12-05/001-2026-12-05-portra400-2/   the same film again: a new version
//     001-2026-12-05/001-2026-12-05-hp5/           another film
//     001-2026-12-05/001-2026-12-05-hp5_on_kodak_ektalure/   that film on another paper
//     001-2026-12-05/001-2026-12-05-hp5__f25/                that film through a red filter (Wratten 25)
//
// The whole name again, not the film alone: the gallery shows a folder by its last name only. The RAW copies stay
// in 001-2026-12-05/RAW/, once for all of them. Prints right in the roll's folder are from the versions of Enlarger
// before this: they are read as the first version of the film their EXIF names, and never moved. The cases of
// desktop/tests/print_dirs.json are tested here too (test/print_dirs_test.dart).
import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'films.dart';
import 'look.dart';
import 'print_exif.dart';

/// What to do with frames already developed as the film.
enum PrintMode {
  /// They are left as they are.
  skip,

  /// Developed again into a new version's folder; the old prints stay.
  newVersion,

  /// Developed again in place of the old prints.
  replace,
}

const _tagMax = 40;
final _notInTag = RegExp(r'[^\p{L}\p{N}]+', unicode: true);
final _edges = RegExp(r'^_+|_+$');
final _digits = RegExp(r'^\d+$');

/// What a print folder's name says after the roll's: the film's key; for an own [profile] its name too, in lower
/// case with _ for all but letters and digits: portra400_my_warm. Never a "-", which only comes before the
/// version's number. [paper]: a key of papers.json, for a print on another paper than the film's own table is made
/// on: hp5_on_kodak_ektalure. [filter]: a key of filters.json: hp5__f25, hp5__collodion; the two _ never come from a
/// profile's name.
String printTag(String film, [String profile = '', String paper = '', String filter = '']) {
  final through = filter.isEmpty || filter == Look.noFilter ? '' : '__${_digits.hasMatch(filter) ? 'f$filter' : filter}';
  final on = '$through${paper.isEmpty ? '' : '_on_${paper.replaceAll('-', '_')}'}';
  if (profile.isEmpty) return '$film$on';
  final slug = profile.toLowerCase().replaceAll(_notInTag, '_').replaceAll(_edges, '');
  final short = String.fromCharCodes(slug.runes.take(_tagMax)).replaceAll(_edges, '');
  return '${film}_${short.isEmpty ? 'own' : short}$on';
}

/// The prints of [tag] were shot through a filter: another picture, so never a frame's print “as any film”
/// (develop.through_filter).
bool throughFilter(String tag) => tag.contains('__');

/// The folder of version [k] of a roll's prints, inside the roll's folder [roll].
String printDirName(String roll, String tag, int k) => k <= 1 ? '$roll-$tag' : '$roll-$tag-$k';

// not a number alone: 001-2026-12-05-2 is another roll of that number and day
final _printDir = RegExp(r'^(?![0-9]+(?:-|$))([\p{L}\p{N}_]+)(?:-([2-9]|[1-9][0-9]+))?$', unicode: true);

/// The tag and the version of a folder of prints in the roll's folder [roll], or null when [name] is not one.
({String tag, int k})? parsePrintDir(String roll, String name) {
  if (!name.startsWith('$roll-')) return null;
  final m = _printDir.firstMatch(name.substring(roll.length + 1));
  return m == null ? null : (tag: m.group(1)!, k: int.parse(m.group(2) ?? '1'));
}

/// One version of a roll's prints.
class PrintDir {
  /// Its folder in the prints' tree: NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-portra400, or the roll's own (k = 0).
  final String dir;

  /// The film, its filter and paper ([printTag]); '' for a film the darkroom does not know.
  final String tag;

  /// Its number; 0: prints right in the roll's folder.
  final int k;

  /// The prints in it (without .jpg), and when each was made.
  final Map<String, DateTime?> prints;

  const PrintDir(this.dir, this.tag, this.k, this.prints);

  bool has(String name) => prints.containsKey(name);
}

/// The folders of prints in the roll's folder [d], the oldest version first.
Future<List<({String dir, String tag, int k})>> printSubdirs(String d, TreeIndex prints) async {
  final roll = TreePath.name(d);
  final out = <({String dir, String tag, int k})>[];
  for (final e in await prints.list(d)) {
    final p = e.isDir ? parsePrintDir(roll, e.name) : null;
    if (p != null) out.add((dir: TreePath.join(d, e.name), tag: p.tag, k: p.k));
  }
  return out..sort((a, b) => a.k != b.k ? a.k.compareTo(b.k) : a.tag.compareTo(b.tag));
}

/// A file of a print: a JPEG that is neither the contact sheet nor in the system's trash (.trashed-…).
bool isPrintFile(StorageEntry e) {
  final low = e.name.toLowerCase();
  return e.isFile && low.endsWith('.jpg') && !low.endsWith('-contact.jpg') && !low.startsWith('.');
}

/// The prints in [dir], by their names without .jpg.
Future<Map<String, DateTime?>> _printsIn(String dir, TreeIndex prints) async =>
    {for (final e in await prints.list(dir)) if (isPrintFile(e) && e.name.endsWith('.jpg')) TreePath.stem(e.name): e.modified};

/// A print (the tree, its path, when it was made) -> the film's title in its EXIF.
final Map<(String, String, DateTime?), String> _titles = {};

/// The film's title in the EXIF description of the print at [path], or ''.
Future<String> printTitle(String path, TreeIndex prints) async {
  final key = (prints.tree.id, path, (await prints.stat(path))?.modified);
  final known = _titles[key];
  if (known != null) return known;
  try {
    return _titles[key] = jpegDescription(await prints.tree.read(path, length: 64 * 1024)) ?? '';
  } on StorageException {
    return '';
  }
}

/// The versions of the prints in the roll's folder [d], the oldest first. Prints right in [d] count as version 0 of
/// the film their EXIF names: [own], the roll's film, when it names none, and '' (some other film) when it names one
/// that is not a stock film (an own profile).
Future<List<PrintDir>> printDirs(String d, TreeIndex prints, FilmCatalog films, String own) async {
  final flat = <String, Map<String, DateTime?>>{};
  for (final MapEntry(key: name, value: made) in (await _printsIn(d, prints)).entries) {
    final title = await printTitle('$d/$name.jpg', prints);
    final tag = title.isEmpty ? own : films.byTitle(title)?.key ?? '';
    flat.putIfAbsent(tag, () => {})[name] = made;
  }
  return [
    for (final tag in flat.keys.toList()..sort()) PrintDir(d, tag, 0, flat[tag]!),
    for (final v in await printSubdirs(d, prints)) PrintDir(v.dir, v.tag, v.k, await _printsIn(v.dir, prints)),
  ];
}

/// The names of the prints in the roll's folder [d], as any film.
Future<Set<String>> printedNames(String d, TreeIndex prints) async => {
      ...(await _printsIn(d, prints)).keys,
      for (final v in await printSubdirs(d, prints)) ...(await _printsIn(v.dir, prints)).keys,
    };

/// The folder of the newest print of the frame [name] as the film of [tag], or null. [anyFilm]: when there is none,
/// of the one made last as any film, without a filter: a roll developed only as another film is developed all the same.
String? framePrint(List<PrintDir> versions, String tag, String name, {bool anyFilm = false}) {
  final having = [for (final v in versions) if (v.has(name)) v];
  PrintDir? best;
  for (final v in having) {
    if (v.tag == tag && (best == null || v.k > best.k)) best = v;
  }
  if (best != null || !anyFilm) return best?.dir;
  final never = DateTime(0);
  for (final v in having) {
    if (throughFilter(v.tag)) continue;
    if (best == null || (v.prints[name] ?? never).isAfter(best.prints[name] ?? never)) best = v;
  }
  return best?.dir;
}

/// The version most of the roll is in (the newest of equal ones): where its frames not developed yet go.
PrintDir? mainVersion(List<PrintDir> versions, String tag) {
  PrintDir? best;
  for (final v in versions) {
    if (v.tag != tag) continue;
    final c = best == null ? 1 : v.prints.length.compareTo(best.prints.length);
    if (c > 0 || (c == 0 && v.k > best!.k)) best = v;
  }
  return best;
}

/// Where the print of each frame of [names] goes (its folder, for the roll's folder [d]), without the frames not to
/// be developed:
///   - [PrintMode.skip]: a frame already developed as this film is left out ([anyFilm]: as any film, without a filter); the others go
///     to the main version, or to a first one;
///   - [PrintMode.newVersion]: a new version for all of [names] when one of them is already developed as this film.
///     The newest version is taken when it has none of them, so a stopped run, or corrections made one by one, make
///     one version, not many; no print is ever written over;
///   - [PrintMode.replace]: each frame in place of its newest print.
Map<String, String> planPrints(String d, String tag, List<PrintDir> versions, Iterable<String> names,
    {PrintMode mode = PrintMode.skip, bool anyFilm = false}) {
  final has = {for (final n in names) n: framePrint(versions, tag, n)};
  final first = mainVersion(versions, tag)?.dir ?? TreePath.join(d, printDirName(TreePath.name(d), tag, 1));
  if (mode == PrintMode.newVersion && has.values.any((x) => x != null)) {
    final last = versions.where((v) => v.tag == tag).reduce((a, b) => b.k > a.k ? b : a);
    final dst = has.keys.any(last.has) ? TreePath.join(d, printDirName(TreePath.name(d), tag, last.k + 1)) : last.dir;
    return {for (final n in has.keys) n: dst};
  }
  return {
    for (final MapEntry(key: n, value: at) in has.entries)
      if (at == null) ...{
        if (!(mode == PrintMode.skip && anyFilm && versions.any((v) => !throughFilter(v.tag) && v.has(n)))) n: first,
      } else if (mode == PrintMode.replace)
        n: at,
  };
}
