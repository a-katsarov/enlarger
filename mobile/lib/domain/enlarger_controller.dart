// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The one object the UI talks to: the card and its green dot, the rolls (card and phone), the selection,
// the settings, and every action of the desktop window (develop, rewind, delete from the card, copy RAWs,
// take a roll off the phone), one at a time. A ChangeNotifier: listen and rebuild.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../engine/engine.dart';
import '../storage/android_storage.dart';
import '../storage/card_access.dart';
import '../storage/library.dart';
import '../storage/raw_staging.dart';
import '../storage/storage_tree.dart';
import '../storage/ui_thumb_encoder.dart';
import 'card_ops.dart';
import 'cr2_header.dart';
import 'develop_queue.dart';
import 'films.dart';
import 'models.dart';
import 'scanner.dart';
import 'selection.dart';
import 'settings.dart';
import 'thumbnails.dart';

/// Another action is under way (developing, copying, deleting): only one at a time, as on the desktop.
class BusyException implements Exception {
  final String job;
  const BusyException(this.job);
  @override
  String toString() => 'BusyException($job)';
}

/// The job under way.
enum Job { develop, keep, delete, rewind, trash }

/// Why the last source could not be opened or read again; the UI puts it in words.
enum SourceError {
  /// The folder picked has no DCIM: not a camera's card.
  pickedNoDcim,

  /// The source has no DCIM (ScanException 'no_dcim').
  noDcim,

  /// The phone has no rolls with RAW copies yet (ScanException 'no_kept').
  noKept,

  /// The card could not be read.
  unreadable,

  /// The open card could not be read again.
  unreadableAgain,
}

class EnlargerController extends ChangeNotifier {
  final DarkroomEngine engine;
  final CardAccess access;
  final RollLibrary library;
  final FilmCatalog films;
  final SettingsStore settingsStore;
  final CardMonitor monitor;
  late final ThumbnailCache thumbs;
  final RawStaging staging;
  late final DevelopQueue queue;
  final CardOps ops;
  final Scanner _scanner;

  EnlargerController({
    required this.engine,
    required this.access,
    required this.library,
    required this.films,
    required this.settingsStore,
    required Directory cacheDir,
    ThumbEncoder encoder = uiThumbEncoder,
    DateTime Function()? now,
    Duration pollInterval = const Duration(seconds: 3),
  })  : monitor = CardMonitor(access, interval: pollInterval),
        staging = RawStaging(Directory('${cacheDir.path}/raw')),
        _scanner = Scanner(films: films, library: library),
        ops = CardOps(library: library, now: now) {
    thumbs = ThumbnailCache(dir: Directory('${cacheDir.path}/thumbs'), engine: engine, encoder: encoder, staging: staging);
    queue = DevelopQueue(
        engine: engine, library: library, films: films, staging: staging, workDir: Directory('${cacheDir.path}/develop'));
  }

  /// Everything wired for Android: the card through SAF, prints in Pictures/M-Film, RAW copies in the
  /// app's external storage. [films] from the assets' films.json (and TABLES.txt).
  static Future<EnlargerController> android({required DarkroomEngine engine, required FilmCatalog films}) async {
    const storage = AndroidStorage();
    final paths = await storage.paths();
    return EnlargerController(
      engine: engine,
      access: SafCardAccess(storage, File('${paths.files}/cards.json')),
      library: AndroidLibrary(storage, paths),
      films: films,
      settingsStore: SettingsStore(File('${paths.files}/settings.json')),
      cacheDir: Directory(paths.cache),
    );
  }

  // ---------------------------------------------------------------- state

  EnlargerSettings _settings = const EnlargerSettings();
  EnlargerSettings get settings => _settings;

  /// The card's presence (the green dot), from the monitor.
  CardStatus get cardStatus => monitor.status;

  /// What is open: a card's or the library's rolls; null on the connect screen.
  ScanResult? get scan => _scan;
  ScanResult? _scan;

  /// The tree [scan] was read from.
  StorageTree? get source => _source;
  StorageTree? _source;

  /// A source is being read.
  bool get loading => _loading;
  bool _loading = false;

  /// The open card is still in the phone (false: the dot goes grey; the rolls stay listed).
  bool get cardHere =>
      _scan?.source != ScanSource.card || cardStatus.cards.any((c) => c.id == _source?.id);

  /// Looking at the library and a card is in: offer “To the card”.
  bool get cardOffered => _scan?.source == ScanSource.library && cardStatus.presence == CardPresence.present;

  /// The last error to show, cleared by the next action.
  SourceError? get error => _error;
  SourceError? _error;

  final Selection selection = Selection();

  /// The job under way, if any.
  Job? get busy => _busy;
  Job? _busy;

  /// The develop run under way (its events), if any.
  DevelopRun? get run => _run;
  DevelopRun? _run;

  /// Progress of copying RAWs (keepRaw), if under way.
  KeepProgress? get keepProgress => _keepProgress;
  KeepProgress? _keepProgress;

  bool _keepStop = false;
  bool _started = false;

  /// The rolls shown by the selection's switches, newest on top.
  List<Roll> get shownRolls => _scan == null ? const [] : selection.shown(_scan!.newestFirst);

  Roll? roll(int number) {
    for (final r in _scan?.rolls ?? const <Roll>[]) {
      if (r.number == number) return r;
    }
    return null;
  }

  // ---------------------------------------------------------------- start

  /// Loads the settings and starts watching for the card; a single card that is in is opened.
  Future<void> start({bool lifecycle = true}) async {
    if (_started) return;
    _started = true;
    _settings = await settingsStore.load();
    monitor.addListener(_onCard);
    monitor.start(lifecycle: lifecycle);
    unawaited(thumbs.prune(const Duration(days: 30)));
    notifyListeners();
  }

  void _onCard() {
    final s = monitor.status;
    // the connect screen opens a single card by itself (app.js poll)
    if (_scan == null && !_loading && s.presence == CardPresence.present && s.cards.length == 1) {
      unawaited(openCard(s.cards.first));
    }
    notifyListeners();
  }

  /// Look for the card again now (e.g. a refresh button).
  Future<void> recheckCard() => monitor.refresh();

  @override
  void dispose() {
    monitor.removeListener(_onCard);
    monitor.dispose();
    _run?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------- sources

  /// Opens a card's rolls (and the phone's rolls no longer on it).
  Future<bool> openCard(StorageTree card) => _open(card);

  /// The system's folder picker: the card's (or USB drive's) root. False if nothing was opened.
  Future<bool> pickCard() async {
    _error = null;
    StorageTree? t;
    try {
      t = await access.pick();
    } on StorageException catch (e) {
      _error = e.code == 'no_dcim' ? SourceError.pickedNoDcim : SourceError.unreadable;
      notifyListeners();
      return false;
    }
    if (t == null) return false;
    unawaited(monitor.refresh());
    return _open(t);
  }

  /// “The rolls on the computer”: the rolls whose RAWs were copied to the phone, without the card.
  Future<bool> openLibrary() => _open(library.raws);

  /// Back to the connect screen.
  void close() {
    _scan = null;
    _source = null;
    notifyListeners();
  }

  Future<bool> _open(StorageTree tree) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final res = await _scanner.scan(tree);
      final same = _source?.id == tree.id;
      _source = tree;
      _setScan(res, fresh: !same);
      if (access is SafCardAccess) await (access as SafCardAccess).used(tree);
      return true;
    } on ScanException catch (e) {
      _error = switch (e.code) {
        'no_dcim' => SourceError.noDcim,
        'no_kept' => SourceError.noKept,
        _ => SourceError.unreadable,
      };
      return false;
    } on StorageException {
      _error = SourceError.unreadable;
      return false;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Reads the open source again (after a change on the card or in the library).
  Future<void> rescan() async {
    final t = _source;
    if (t == null) return;
    try {
      final res = await _scanner.scan(t);
      _setScan(res, fresh: false);
    } on ScanException {
      if (_scan?.source == ScanSource.library) {
        close();
        return;
      }
      _error = SourceError.unreadableAgain;
    } on StorageException {
      _error = SourceError.unreadableAgain;
    }
    notifyListeners();
  }

  void _setScan(ScanResult res, {required bool fresh}) {
    _scan = res;
    thumbs.invalidate();
    if (fresh) {
      selection.reset(res.rolls);
      selection.place = RollPlace.all;
    } else {
      selection.keep(res.rolls);
    }
  }

  // ---------------------------------------------------------------- settings

  Future<void> updateSettings(EnlargerSettings s) async {
    _settings = s;
    notifyListeners();
    await settingsStore.save(s);
  }

  // ---------------------------------------------------------------- jobs

  Future<T> _job<T>(Job j, Future<T> Function() f) async {
    if (_busy != null) throw BusyException(_busy!.name);
    _busy = j;
    _error = null;
    notifyListeners();
    try {
      return await f();
    } finally {
      _busy = null;
      notifyListeners();
    }
  }

  StorageTree _card() {
    final s = _source;
    if (s == null || _scan?.source != ScanSource.card) throw const StorageException('no_card', 'no card open');
    return s;
  }

  /// What rewinding the roll would write (for the confirmation): frames shot, the log, the camera's
  /// settings file. Nothing is written.
  Future<RewindResult> rewindPlan(Roll r) {
    if (_busy != null) throw BusyException(_busy!.name);
    return ops.rewind(_card(), r.number, dry: true);
  }

  /// Rewinds the roll still in the camera, then reads the card again.
  Future<RewindResult> rewind(Roll r) => _job(Job.rewind, () async {
        final res = await ops.rewind(_card(), r.number);
        await rescan();
        return res;
      });

  /// What deleting the roll from the card would take (for the confirmation).
  Future<DeletePlan> deletePlan(Roll r) async {
    if (_busy != null) throw BusyException(_busy!.name);
    return (await ops.deletePlan(_card(), [r.number])).first;
  }

  /// Deletes the roll from the card. Refused (error 'needs_confirm') if frames would be lost and
  /// [loseUndeveloped] is not set, as the window's “I understand” checkbox.
  Future<DeleteResult> deleteFromCard(Roll r, {bool loseUndeveloped = false}) => _job(Job.delete, () async {
        final card = _card();
        final plan = (await ops.deletePlan(card, [r.number])).first;
        if (plan.ok && plan.undeveloped > 0 && !loseUndeveloped) {
          return DeleteResult([plan], error: 'needs_confirm');
        }
        final res = await ops.delete(card, [r.number]);
        selection.frames.remove(r.number);
        await rescan();
        return res;
      });

  /// Copies the RAWs (and log) of a roll on the card to the phone without developing it.
  Future<KeepResult> keepRaw(Roll r) => _job(Job.keep, () async {
        _keepStop = false;
        try {
          final res = await ops.keep(_card(), [r.number], onProgress: (p) {
            _keepProgress = p;
            notifyListeners();
          }, cancel: () => _keepStop);
          await rescan();
          return res;
        } finally {
          _keepProgress = null;
        }
      });

  /// Takes a roll off the phone: its RAW copies only, or the whole roll (prints to the gallery's trash
  /// where Android has one; RAW copies are deleted outright). Nothing on the card changes.
  Future<LibraryTrashResult> trashFromPhone(Roll r, {required bool rawOnly}) => _job(Job.trash, () async {
        final res = await library.trashRoll(r.dirName, rawOnly: rawOnly);
        await rescan();
        return res;
      });

  /// Starts developing what is chosen (with the settings), or null if nothing is to be developed.
  /// Listen to [DevelopRun.events]; the rolls are read again when it is done.
  DevelopRun? developChosen() {
    final s = _scan;
    if (s == null) return null;
    final jobs = selection.takeJobs(s.rolls);
    if (jobs.isEmpty) return null;
    return develop(jobs);
  }

  /// Starts developing [jobs].
  DevelopRun develop(List<DevelopJob> jobs) {
    if (_busy != null) throw BusyException(_busy!.name);
    _busy = Job.develop;
    _error = null;
    final card = _scan?.source == ScanSource.card ? _source : null;
    final run = queue.start(card, jobs, _settings);
    _run = run;
    _developIdle = Completer<void>();
    // a frame developed uses up its exposure correction
    run.events.listen((e) {
      // ...and its tick: a developed frame stays chosen only when picked again (then it is redone)
      if (e is FrameDone && e.ok) {
        selection.clearEv(e.frame.roll, e.frame.name);
        selection.frames[e.frame.roll]?.remove(e.frame.name);
      }
    });
    notifyListeners();
    run.done.whenComplete(() async {
      // the rolls read again before the next job may start
      try {
        await rescan();
      } finally {
        _run = null;
        _busy = null;
        if (!_developIdle.isCompleted) _developIdle.complete();
        notifyListeners();
      }
    });
    return run;
  }

  /// Stops the job under way (developing or copying RAWs), as the window's “Stop”.
  void stop() {
    _run?.cancel();
    _keepStop = true;
  }

  // ---------------------------------------------------------------- pictures

  /// A thumbnail of a frame (its RAW's embedded JPEG) or of a print, as a cached local file.
  Future<File?> thumbnail(FileRef f, {int size = ThumbnailCache.defaultSize}) =>
      thumbs.thumb(f, card: f is CardFile ? _source : null, size: size);

  /// A frame's shutter speed and ISO (from its RAW's header, kept with the thumbnails); null when unknown.
  Future<ShotInfo?> shot(FileRef f) async {
    if (f is CardFile && _source == null) return null;
    return thumbs.shot(f, card: f is CardFile ? _source : null);
  }

  /// The exposure preview's size: a quarter of the RAW's width, as gui_api.preview (PREVIEW_W).
  static const previewLongEdge = 1296;

  /// The print a frame will make, small (the exposure preview), as [film] and [ev] stops; JPEG bytes.
  /// A RAW on the card is staged on the phone first (and then developed from there).
  ///
  /// Waits while a develop runs: the two would share the CPU and the memory (the desktop has them in
  /// separate processes), and the develop comes first.
  Future<Uint8List> preview(Frame f, {required String film, double ev = 0, int longEdge = previewLongEdge}) async {
    for (var run = _run; run != null; run = _run) {
      await _developIdle.future;
    }
    switch (f.read) {
      case LocalFile(:final path):
        return engine.preview(path, film, ev, longEdge: longEdge);
      case CardFile(path: final p):
        final card = _card();
        final e = (await card.list(TreePath.parent(p))).where((x) => x.name == TreePath.name(p)).firstOrNull;
        if (e == null) throw const StorageException('not_found', 'the RAW file is not on the card');
        // held while the engine reads it, so neither a develop nor other previews remove it meanwhile
        final staged = await staging.lease(card, p, e.size);
        try {
          return await engine.preview(staged.path, film, ev, longEdge: longEdge);
        } finally {
          staged.release();
        }
    }
  }

  /// Completes when the develop under way (and the reading of the rolls after it) is over.
  Completer<void> _developIdle = Completer<void>()..complete();
}
