// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The rolls on a card and in the library, each frame and whether it is developed or copied: gui_api.scan.
import '../storage/library.dart';
import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'films.dart';
import 'models.dart';
import 'roll_log.dart';

class Scanner {
  final FilmCatalog films;
  final RollLibrary library;

  Scanner({required this.films, required this.library});

  /// Reads [source]: a card (a tree with DCIM), or, when [source] is the library's RAW tree, the rolls
  /// whose RAWs were kept. With a card, the rolls kept on the phone and no longer on the card are listed
  /// too. Throws [ScanException] ('no_dcim', or 'no_kept' for an empty library).
  Future<ScanResult> scan(StorageTree source, {String? name}) async {
    final src = TreeIndex(source);
    final prints = TreeIndex(library.prints);
    final raws = identical(library.raws, library.prints) ? prints : TreeIndex(library.raws);
    final isLibrary = identical(source, library.raws);
    final onCard = !isLibrary && await isCard(src);
    if (!onCard && (await rollLogs(src)).isEmpty) {
      throw ScanException(isLibrary ? 'no_kept' : 'no_dcim');
    }
    final rolls = <Roll>[];
    final seen = <(int, String)>{};
    for (final r in await readRolls(src)) {
      rolls.add(await _roll(r, src, here: onCard, prints: prints, raws: raws));
      seen.add((r.number, r.loaded));
    }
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
      final jpg = '$d/$stem.jpg';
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
        jpgPath: library.printPath(d, '$stem.jpg'),
        developed: await prints.exists(jpg),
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
    );
  }
}
