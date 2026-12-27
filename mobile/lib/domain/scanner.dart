// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The rolls on a card and in the library, each frame and whether it is developed or copied: gui_api.scan.
import '../storage/library.dart';
import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'films.dart';
import 'manual_rolls.dart';
import 'models.dart';
import 'print_dirs.dart';
import 'print_exif.dart';
import 'roll_dirs.dart';
import 'roll_log.dart';

class Scanner {
  final FilmCatalog films;
  final RollLibrary library;

  Scanner({required this.films, required this.library});

  /// Reads [source]: a card (a tree with DCIM), or, when [source] is the library's RAW tree, the rolls
  /// whose RAWs were kept. With a card, the rolls kept on the phone and no longer on the card are listed
  /// too. Throws [ScanException] ('no_dcim', or 'no_kept' for an empty library).
  ///
  /// [printOnly]: with the library, also the rolls that have only their prints on the phone (the app's “rolls
  /// on the phone”; the desktop's scan of its RAW copies does not list them).
  ///
  /// [manual]: the rolls loaded by hand from this source (other makes' photos): listed with the card's.
  Future<ScanResult> scan(StorageTree source, {String? name, bool printOnly = false, List<ManualRoll> manual = const []}) async {
    final src = TreeIndex(source);
    final prints = TreeIndex(library.prints);
    final raws = identical(library.raws, library.prints) ? prints : TreeIndex(library.raws);
    final isLibrary = identical(source, library.raws);
    final onCard = !isLibrary && await isCard(src);
    final hasLogs = (await rollLogs(src)).isNotEmpty;
    // the library: the rolls with RAW copies, and those with only their prints
    final printRolls = isLibrary && printOnly ? await _printOnly(prints, raws) : const <Roll>[];
    if (!onCard && !hasLogs && printRolls.isEmpty) {
      throw ScanException(isLibrary ? 'no_kept' : 'no_dcim');
    }
    final rolls = <Roll>[];
    final seen = <(int, String)>{};
    final logs = hasLogs || onCard ? await readRolls(src) : const <RollLog>[];
    // each card roll's folder: NNN-YYYY-MM-DD, or -2 and on when that one holds another roll (roll_dirs.dart)
    await claimRollDirs(logs, prints, raws);
    for (final r in logs) {
      rolls.add(await _roll(r, src, here: onCard, prints: prints, raws: raws));
      seen.add((r.number, r.loaded));
    }
    var unrolled = const <UnrolledPhoto>[];
    if (onCard) {
      final taken = {for (final r in logs) r.dirName: rollKeyOf(r)};
      for (final m in manual) {
        rolls.add(await _manualRoll(m, src, prints, raws, taken));
      }
      unrolled = await _unrolled(src, logs, manual);
    }
    rolls.addAll(printRolls);
    // with a card: the rolls whose RAWs were kept on the phone and are no longer on the card
    if (onCard && await raws.isDir('') && (await rollLogs(raws)).isNotEmpty) {
      for (final r in await readRolls(raws)) {
        if (!seen.contains((r.number, r.loaded)) && !r.broken) {
          rolls.add(await _roll(r, raws, here: false, prints: prints, raws: raws));
        }
      }
    }
    int? free;
    try {
      free = await library.freeBytes();
    } catch (_) {
      free = null;
    }
    return ScanResult(
      films: films,
      source: onCard ? ScanSource.card : ScanSource.library,
      // the library has no name of its own: the UI calls it “On the phone”
      name: name ?? (onCard ? source.displayName : ''),
      sourceId: source.id,
      rolls: rolls,
      outPath: library.displayPath,
      freeBytes: free,
      unrolled: unrolled,
    );
  }

  /// The names a roll log gives its photos, upper case, in both spellings Canon uses (IMG_ and, in Adobe RGB,
  /// _MG_) (sources._logged).
  static Set<String> _logged(Iterable<String> paths) {
    final out = <String>{};
    for (final p in paths) {
      final u = p.toUpperCase();
      out.add(u);
      final n = TreePath.name(u), d = TreePath.parent(u);
      if (n.startsWith('IMG_')) out.add(TreePath.join(d, '_${n.substring(1)}'));
      if (n.startsWith('_MG_')) out.add(TreePath.join(d, 'I${n.substring(1)}'));
    }
    return out;
  }

  /// The card's RAW photos that no roll's log names and no roll loaded by hand holds (sources.unrolled).
  Future<List<UnrolledPhoto>> _unrolled(TreeIndex src, List<RollLog> logs, List<ManualRoll> manual) async {
    final taken = _logged([
      for (final r in logs) for (final f in r.frames) f.path,
      for (final m in manual) for (final f in m.frames) f.path,
    ]);
    final out = <UnrolledPhoto>[];
    final dirs = (await src.list('DCIM')).where((e) => e.isDir).map((e) => e.name).toList()..sort();
    for (final d in dirs) {
      final files = (await src.list('DCIM/$d')).where((e) => e.isFile && isRawName(e.name)).toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      for (final f in files) {
        final p = 'DCIM/$d/${f.name}';
        if (!taken.contains(p.toUpperCase())) out.add(UnrolledPhoto(p, f.size, f.modified));
      }
    }
    return out;
  }

  /// A roll loaded by hand, read from the card (sources.roll_entry with manual=True).
  Future<Roll> _manualRoll(ManualRoll m, TreeIndex src, TreeIndex prints, TreeIndex raws, Map<String, String> taken) async {
    // its folder as any roll's (roll_dirs.dart): its number is a new one, so this is NNN-YYYY-MM-DD but for a
    // folder of that name holding something else
    final log = RollLog(m.number)..loaded = m.loaded;
    for (var i = 0; i < m.frames.length; i++) {
      log.frames.add(LogFrame(i + 1, m.frames[i].path, m.frames[i].when, ''));
    }
    final d = await rollDirFor(log, prints, raws, taken);
    taken[d] = rollKeyOf(log);
    final frames = <Frame>[];
    var size = 0;
    for (var i = 0; i < m.frames.length; i++) {
      final fr = m.frames[i];
      final s = await src.size(fr.path);
      if (s != null) size += s;
      final stem = TreePath.stem(fr.path);
      frames.add(Frame(
        no: i + 1,
        name: stem,
        read: CardFile(fr.path),
        source: CardFile(fr.path),
        when: fr.when,
        fstop: '',
        state: s != null ? FrameState.ok : FrameState.missing,
        jpgPath: '',
        developed: false,
        kept: false,
      ));
    }
    return Roll(
      number: m.number,
      film: m.film,
      known: films.knows(m.film),
      exposures: m.frames.length,
      loaded: m.loaded,
      rewound: true,
      broken: false,
      note: '',
      dirName: d,
      dirPath: '${library.prints.root.path}/$d',
      bytes: size,
      frames: frames,
      onCard: true,
      origin: RollOrigin.card,
      keptRoll: false,
      prints: await printDirs(d, prints, films, m.film),
      manual: true,
    ).shownAs(null);
  }

  /// The rolls in the prints' folder with neither a RAW copy nor a log: NNN-YYYY-MM-DD with JPEGs. They are
  /// looked at, not developed (there is no RAW): each version of the prints (print_dirs.dart) as a roll of its own
  /// (sources.rawless_rolls).
  Future<List<Roll>> _printOnly(TreeIndex prints, TreeIndex raws) async {
    final out = <Roll>[];
    final name = rollDirName;       // NNN-YYYY-MM-DD, or -2 and on
    // the folders whose RAW copies have their log: read as rolls of their own
    final logged = {for (final p in await rollLogs(raws)) p.split('/').first};
    Future<List<String>> jpgs(String dir) async => [for (final e in await prints.list(dir)) if (isPrintFile(e)) e.name]..sort();
    for (final d in await prints.list('')) {
      final m = name.firstMatch(d.name);
      if (!d.isDir || m == null || logged.contains(d.name)) continue;
      final versions = [
        for (final v in await printSubdirs(d.name, prints))
          if (await jpgs(v.dir) case final names when names.isNotEmpty) (v.dir, v.tag, names),
      ];
      if (await jpgs(d.name) case final names when names.isNotEmpty) {
        out.add(await _version(d.name, '', names, m, prints, beside: versions.isNotEmpty));
      }
      for (final (dir, tag, names) in versions) {
        out.add(await _version(dir, tag, names, m, prints));
      }
    }
    return out;
  }

  /// One version of a roll's prints as a roll to look at: the prints [jpgs] in [dir] (as the film of [tag]); [m]: the
  /// roll's folder's name, matched.
  Future<Roll> _version(String dir, String tag, List<String> jpgs, RegExpMatch m, TreeIndex prints, {bool beside = false}) async {
    final title = await printTitle('$dir/${jpgs.first}', prints);
    final base = tag.split('_').first;
    final film = films.byTitle(title)?.key ?? (title.isNotEmpty ? filmPartOf(title) : (films.byKey.containsKey(base) ? base : ''));
    return Roll(
      number: int.parse(m.group(1)!),
      film: film,
      known: films.knows(film),
      exposures: jpgs.length,
      loaded: '${m.group(2)} 00:00:00',
      rewound: true,
      broken: false,
      note: '',
      dirName: dir,
      dirPath: '${library.prints.root.path}/$dir',
      bytes: 0,
      frames: [
        for (var i = 0; i < jpgs.length; i++)
          Frame(
            no: i + 1,
            name: TreePath.stem(jpgs[i]),
            read: LocalFile(library.printPath(dir, jpgs[i])),
            source: LocalFile(library.printPath(dir, jpgs[i])),
            when: '',
            fstop: '',
            state: FrameState.missing,
            jpgPath: library.printPath(dir, jpgs[i]),
            developed: true,
            kept: false,
          ),
      ],
      onCard: false,
      origin: RollOrigin.library,
      keptRoll: false,
      rawless: true,
      beside: beside,
    );
  }

  /// One roll (gui_api.scan's add). [here]: the roll is read from the card (else from its kept RAWs).
  Future<Roll> _roll(RollLog r, TreeIndex src, {required bool here, required TreeIndex prints, required TreeIndex raws}) async {
    final d = r.dirName;
    final frames = <Frame>[];
    var size = 0;
    FileRef ref(TreeIndex t, String p) =>
        identical(t.tree, library.raws) || identical(t.tree, library.prints)
            ? LocalFile(t.tree.localPath(p)!)
            : CardFile(p);
    for (final fr in r.frames) {
      var state = FrameState.ok;
      final stem = fr.stem;
      // the RAW's copy on the phone (with a card), or the frame itself (read from the copies)
      final localTree = here ? raws : src;
      final local = here ? '$d/$rawDirName/${TreePath.name(fr.path)}' : fr.path;
      final srcSize = await src.size(fr.path);
      final kept = await localTree.exists(local) &&
          (!here || await src.sameSize(fr.path, localTree, local) || srcSize == null);
      if (srcSize != null) {
        size += srcSize;
      } else if (!kept) {
        state = await src.exists(TreePath.withSuffix(fr.path, '.JPG')) ? FrameState.jpeg : FrameState.missing;
      }
      frames.add(Frame(
        no: fr.no,
        name: stem,
        read: kept ? ref(localTree, local) : ref(src, fr.path),
        source: ref(src, fr.path),
        when: fr.when,
        fstop: fr.fstop,
        state: state,
        jpgPath: '',
        developed: false,
        kept: kept,
      ));
    }
    return Roll(
      number: r.number,
      film: r.film,
      known: films.knows(r.film),
      exposures: r.exposures,
      loaded: r.loaded,
      rewound: r.rewound,
      broken: r.broken,
      note: r.note,
      dirName: d,
      dirPath: '${library.prints.root.path}/$d',
      bytes: size,
      frames: frames,
      onCard: here,
      origin: here ? RollOrigin.card : RollOrigin.library,
      keptRoll: await raws.isDir('$d/$rawDirName'),
      logs: List.unmodifiable(r.logs),
      prints: await printDirs(d, prints, films, r.film),
    ).shownAs(null);
  }
}
