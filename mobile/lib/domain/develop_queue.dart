// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Developing chosen frames, one at a time, through the DarkroomEngine: what develop.py does for the window
// (gui/main.js 'develop'), roll after roll. Each film's prints have their own folder in the roll's, and a frame
// already developed is skipped, or developed again into a new one or in place of its print (print_dirs.dart); with
// “Keep a copy” the RAW and the roll's log are copied to the roll's folder, RAW/, first and developed from the copy;
// without it a RAW on the card is copied to a local staging file (the engine reads local files) and
// developed from there. Either way the card is read once per frame.
import 'dart:async';
import 'dart:io';

import '../engine/engine.dart';
import '../storage/library.dart';
import '../storage/raw_staging.dart';
import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'card_ops.dart';
import 'films.dart';
import 'filters.dart';
import 'look.dart';
import 'models.dart';
import 'papers.dart';
import 'print_dirs.dart';
import 'roll_log.dart';
import 'settings.dart';

/// One roll to develop (a job of the desktop's develop call).
class DevelopJob {
  final Roll roll;

  /// Only these frames (by name, 'IMG_8893'); all usable frames if empty.
  final Set<String> only;

  /// Develop as this film instead of the roll's own (develop.py --film).
  final String? film;

  /// The colour filter each frame is shot through and the paper it is printed on (null: none, the usual one).
  final RollLook? look;

  /// Frame name -> its exposure correction in stops; frames without one are developed at 0.
  final Map<String, double> frameEv;

  /// What frame [name] is developed with, to 0.01.
  double evOf(String name) => ((frameEv[name] ?? 0) * 100).round() / 100;

  /// What to do with frames already developed as this film (“Develop again”; develop.py --force, --replace).
  final PrintMode mode;

  const DevelopJob(
      {required this.roll, this.only = const {}, this.film, this.look, this.frameEv = const {}, this.mode = PrintMode.skip});
}

/// A frame the run will develop.
class PlannedFrame {
  /// The roll's key ([Roll.key], its folder): what tells it from another roll of the same [number].
  final String roll;

  /// The roll's number, as shown.
  final int number;
  final int no;
  final String name;
  final Frame frame;

  /// The folder its print goes to, in the library, and the print.
  final String dir;
  final String jpgPath;

  /// The job's ([DevelopJob.mode]).
  final PrintMode mode;
  const PlannedFrame(this.roll, this.number, this.no, this.name, this.frame, this.dir, this.jpgPath, this.mode);
}

sealed class DevelopEvent {
  const DevelopEvent();
}

/// The work found: [frames] in order (develop.py's 'start').
class DevelopStarted extends DevelopEvent {
  final List<PlannedFrame> frames;
  const DevelopStarted(this.frames);
  int get total => frames.length;
}

/// What a [DevelopInfo] tells; the UI puts it in words.
enum DevelopInfoKind {
  /// The roll's log has no film and no frames: nothing to develop ([rollLabel]).
  brokenLog,

  /// The roll's film ([film]) is not known to this version: the roll is skipped ([rollLabel]).
  unknownFilm,

  /// Frame [frameNo] was shot as JPEG: there is no RAW ([name]).
  jpegOnly,

  /// Frame [frameNo]'s RAW ([name]) is not on the card.
  rawMissing,

  /// The roll's log could not be copied ([rollLabel], [detail]).
  logNotCopied,

  /// Frame [frameNo] failed ([detail]).
  frameFailed,

  /// The run itself failed ([detail]).
  error,
}

/// Something to tell, as develop.py's info lines (a frame without RAW, an unknown film).
class DevelopInfo extends DevelopEvent {
  final DevelopInfoKind kind;
  final int? roll;

  /// The roll's number as shown ('007').
  final String rollLabel;

  /// The film's key (unknownFilm).
  final String film;
  final int frameNo;

  /// The RAW file's name.
  final String name;

  /// The error, as the engine or the system put it.
  final String detail;
  const DevelopInfo(this.kind,
      {this.roll, this.rollLabel = '', this.film = '', this.frameNo = 0, this.name = '', this.detail = ''});

  @override
  String toString() => 'DevelopInfo(${kind.name}, roll $rollLabel, frame $frameNo, $film$name $detail)';
}

/// Frame [index] (0-based) of [total] goes into the developer.
class FrameStarted extends DevelopEvent {
  final PlannedFrame frame;
  final int index;
  final int total;
  const FrameStarted(this.frame, this.index, this.total);
}

/// The frame's own progress: copying the RAW ('copy'), then the engine's stages.
class FrameProgress extends DevelopEvent {
  final PlannedFrame frame;
  final double fraction;
  final String stage;
  const FrameProgress(this.frame, this.fraction, this.stage);
}

/// A frame done (develop.py's 'frame'): [ok] with [jpgPath], or [error] (and the storage's [errorCode]
/// when it was a StorageException, e.g. 'not_found').
class FrameDone extends DevelopEvent {
  final PlannedFrame frame;
  final int index;
  final int total;
  final bool ok;
  final String? jpgPath;
  final String? error;
  final String? errorCode;
  final Duration took;
  const FrameDone(this.frame, this.index, this.total,
      {required this.ok, this.jpgPath, this.error, this.errorCode, required this.took});
}

/// The run is over (develop.py's 'done' / main.js 'all-done').
class DevelopFinished extends DevelopEvent {
  final int total;
  final int developed;
  final int failed;
  final bool stopped;
  const DevelopFinished({required this.total, required this.developed, required this.failed, required this.stopped});
}

/// A run under way: its events, its end, and a way to stop it.
class DevelopRun {
  final Stream<DevelopEvent> events;
  final Future<DevelopFinished> done;
  final void Function() _cancel;
  final void Function() _finish;
  DevelopRun._(this.events, this.done, this._cancel, this._finish);

  /// Stops after the frame in the developer is abandoned; nothing half-made is left behind.
  void cancel() => _cancel();

  /// Stops once the frame in the developer is done (“Stop after this frame”): it is finished and kept.
  void stopAfterCurrent() => _finish();
}

class DevelopQueue {
  final DarkroomEngine engine;
  final RollLibrary library;
  final FilmCatalog films;
  final RawStaging staging;

  /// Where the engine writes a print before it is put in the library.
  final Directory workDir;

  /// An own profile's key -> its base film and its keys for the core (null: a stock film).
  ({String base, Map<String, Object?> options})? Function(String key)? resolve;

  DevelopQueue({required this.engine, required this.library, required this.films, required this.staging, required this.workDir});

  /// Starts developing [jobs]. [card]: the card's tree (null when developing from the library only).
  DevelopRun start(StorageTree? card, List<DevelopJob> jobs, EnlargerSettings settings) {
    final ctl = StreamController<DevelopEvent>.broadcast();
    final done = Completer<DevelopFinished>();
    var stopped = false;
    // “Stop after this frame”: no frame after the one in the developer
    var finishing = false;
    StreamSubscription<DevelopProgress>? current;
    Completer<void>? currentDone;
    void cancel() {
      if (stopped) return;
      stopped = true;
      current?.cancel();
      if (currentDone != null && !currentDone!.isCompleted) currentDone!.complete();
    }

    Future<void> run() async {
      final cardIdx = card == null ? null : TreeIndex(card);
      final prints = TreeIndex(library.prints);
      final raws = identical(library.raws, library.prints) ? prints : TreeIndex(library.raws);
      final keeper = RawKeeper(library);
      final keep = settings.keepRaw && card != null;
      final work = <(DevelopJob, PlannedFrame, Film, ColourFilter?, Paper?)>[];
      // what to do, as develop.py works it out
      for (final j in jobs) {
        final r = j.roll;
        final key = j.film ?? r.film;
        final film = films[key];
        if (r.broken) {
          ctl.add(DevelopInfo(DevelopInfoKind.brokenLog, roll: r.number, rollLabel: r.label));
          continue;
        }
        if (film == null) {
          ctl.add(DevelopInfo(DevelopInfoKind.unknownFilm, roll: r.number, rollLabel: r.label, film: key));
          continue;
        }
        final onCard = r.origin == RollOrigin.card && cardIdx != null;
        final able = <Frame>[];
        for (final fr in r.frames) {
          final src = fr.source;
          final rawName = TreePath.name(src.path);
          final local = onCard ? '${r.dirName}/$rawDirName/$rawName' : null;
          final srcThere = switch (src) {
            CardFile(:final path) => cardIdx != null && await cardIdx.exists(path),
            LocalFile(:final path) => await File(path).exists(),
          };
          if (!srcThere && !(local != null && await raws.exists(local))) {
            final why = fr.state == FrameState.jpeg ? DevelopInfoKind.jpegOnly : DevelopInfoKind.rawMissing;
            ctl.add(DevelopInfo(why, roll: r.number, rollLabel: r.label, frameNo: fr.no, name: rawName));
            continue;
          }
          if (j.only.isNotEmpty && !j.only.contains(fr.name) && !j.only.contains(fr.name.replaceAll('_MG_', 'IMG_'))) {
            continue;
          }
          able.add(fr);
        }
        // each frame's folder: by its filter and paper, those of one folder planned together. With no other film, filter
        // or paper chosen, a roll developed as another film before is developed
        final own = resolve?.call(film.key);
        final looks = {for (final fr in able) fr.name: films.chosen(film, j.look ?? RollLook(), fr.name)};
        final byTag = <String, List<String>>{};
        for (final MapEntry(key: name, value: k) in looks.entries) {
          final tag = printTag(own?.base ?? film.key, own == null ? '' : film.name, k.paper?.key ?? '', k.filter?.key ?? '');
          byTag.putIfAbsent(tag, () => []).add(name);
        }
        final versions = await printDirs(r.dirName, prints, films, r.film);
        final where = <String, String>{};
        for (final MapEntry(key: tag, value: names) in byTag.entries) {
          final k = looks[names.first]!;
          where.addAll(planPrints(r.dirName, tag, versions, names,
              mode: j.mode, anyFilm: j.film == null && k.filter == null && k.paper == null));
        }
        for (final fr in able) {
          final dir = where[fr.name];
          if (dir == null) continue;
          final pf = PlannedFrame(r.key, r.number, fr.no, fr.name, fr, dir, library.printPath(dir, '${fr.name}.jpg'), j.mode);
          work.add((j, pf, film, looks[fr.name]!.filter, looks[fr.name]!.paper));
        }
        if (keep && where.isNotEmpty && onCard && !r.manual) {
          // the roll's log beside its RAW copies, so it opens without the card
          try {
            await keeper.keepLogs(cardIdx, _logFor(r, RollLog(r.number)));
          } on Exception catch (e) {
            ctl.add(DevelopInfo(DevelopInfoKind.logNotCopied, roll: r.number, rollLabel: r.label, detail: '$e'));
          }
        }
      }
      ctl.add(DevelopStarted([for (final w in work) w.$2]));
      var failed = 0, developed = 0;
      await workDir.create(recursive: true);
      for (var i = 0; i < work.length && !stopped && !finishing; i++) {
        final (j, pf, film, filter, paper) = work[i];
        final r = j.roll, fr = pf.frame;
        final t0 = DateTime.now();
        ctl.add(FrameStarted(pf, i, work.length));
        final out = '${workDir.path}/${TreePath.name(pf.dir)}-${fr.name}.jpg';
        StagedRaw? staged;
        try {
          // the RAW to develop from, read from the card once
          String raw;
          final src = fr.source;
          final rawName = TreePath.name(src.path);
          void copying(int b, int size) => ctl.add(FrameProgress(pf, size > 0 ? (b / size).clamp(0, 1) * 0.15 : 0, 'copy'));
          if (src is CardFile && card != null && r.origin == RollOrigin.card) {
            final local = '${r.dirName}/$rawDirName/$rawName';
            final size = await cardIdx!.size(src.path);
            if (keep && size != null && !r.manual) {
              final lf = LogFrame(fr.no, src.path, fr.when, fr.fstop);
              raw = await keeper.keepRaw(cardIdx, _logFor(r, RollLog(r.number)..loaded = r.loaded), lf,
                  onBytes: (b) => copying(b, size));
              raws.clear();
            } else if ((size != null && await cardIdx.sameSize(src.path, raws, local)) ||
                (size == null && await raws.exists(local))) {
              raw = library.rawPath(r.dirName, rawName);
            } else if (size != null) {
              // held until the engine is done with it: a preview staging others must not remove it
              staged = await staging.lease(card, src.path, size, onBytes: (b) => copying(b, size));
              raw = staged.path;
            } else {
              throw const StorageException('not_found', 'the RAW file is not on the card');
            }
          } else {
            raw = src.path;
          }
          if (stopped) break;
          // an own profile: its base film and its keys; another make's photos: the film's white balance
          final own = resolve?.call(film.key);
          final opts = DevelopOptions(
            filmKey: own?.base ?? film.key,
            extra: {...?own?.options, if (r.manual) 'film_wb': true, 'filter': ?filter?.key, 'paper': ?paper?.key},
            ev: j.evOf(fr.name),
            half: settings.half,
            quality: settings.quality,
            dust: settings.dust,
            border: settings.border,
            date: settings.date,
            demosaic: settings.demosaic,
            filmNote: film.exifTitle,
            // the RAW's own name (a staged copy is named otherwise): the grain's seed depends on it
            frameName: TreePath.name(fr.source.path),
            // develop.py --date stamps the roll log's time of the frame
            when: settings.date && fr.when.trim().isNotEmpty ? fr.when : null,
          );
          String? result, error;
          currentDone = Completer<void>();
          current = engine.develop(raw, out, opts).listen(
            (p) {
              ctl.add(FrameProgress(pf, 0.15 + 0.85 * p.fraction.clamp(0, 1), p.stage));
              if (p.error != null) error = p.error;
              if (p.outPath != null) result = p.outPath;
            },
            onError: (Object e) => error = '$e',
            onDone: () {
              if (!currentDone!.isCompleted) currentDone!.complete();
            },
            cancelOnError: true,
          );
          await currentDone!.future;
          current = null;
          if (stopped) break;
          if (error == null && result == null && await File(out).exists()) result = out;
          if (error != null || result == null) throw Exception(error ?? 'no print');
          final jpg = await library.publishPrint(pf.dir, '${fr.name}.jpg', result!);
          developed++;
          ctl.add(FrameDone(pf, i, work.length, ok: true, jpgPath: jpg, took: DateTime.now().difference(t0)));
        } catch (e) {
          if (stopped) break;
          failed++;
          ctl.add(FrameDone(pf, i, work.length,
              ok: false, error: '$e', errorCode: e is StorageException ? e.code : null, took: DateTime.now().difference(t0)));
        } finally {
          staged?.release();
          // a print cut off half-way does not stay (main.js removes the .part files)
          try {
            final f = File(out);
            if (await f.exists()) await f.delete();
          } on FileSystemException {
            // gone
          }
        }
      }
      final fin = DevelopFinished(total: work.length, developed: developed, failed: failed, stopped: stopped || finishing);
      ctl.add(fin);
      done.complete(fin);
      await ctl.close();
    }

    // started on the next turn, so the caller can listen first
    scheduleMicrotask(() => run().catchError((Object e) {
          final fin = DevelopFinished(total: 0, developed: 0, failed: 0, stopped: stopped);
          if (!ctl.isClosed) {
            ctl.add(DevelopInfo(DevelopInfoKind.error, detail: '$e'));
            ctl.add(fin);
            ctl.close();
          }
          if (!done.isCompleted) done.complete(fin);
        }));
    return DevelopRun._(ctl.stream, done.future, cancel, () => finishing = true);
  }

  /// A RollLog with what RawKeeper needs of the roll (number and folder name).
  RollLog _logFor(Roll r, RollLog log) {
    log.outDir ??= r.dirName;           // its folder as the scan chose it (-2 and on)
    if (log.loaded.isEmpty && r.loaded.isNotEmpty) log.loaded = r.loaded;
    if (log.loaded.isEmpty && r.frames.isNotEmpty) {
      log.frames.add(LogFrame(r.frames.first.no, r.frames.first.source.path, r.frames.first.when, r.frames.first.fstop));
    }
    return log;
  }
}
