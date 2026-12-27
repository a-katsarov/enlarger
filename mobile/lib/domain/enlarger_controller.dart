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
import '../storage/tree_index.dart';
import '../storage/ui_thumb_encoder.dart';
import '../storage/usb_camera.dart';
import 'card_ops.dart';
import 'cr2_header.dart';
import 'develop_queue.dart';
import 'films.dart';
import 'filters.dart';
import 'look.dart';
import 'manual_rolls.dart';
import 'models.dart';
import 'papers.dart';
import 'print_dirs.dart';
import 'print_format.dart';
import 'profiles.dart';
import 'roll_dirs.dart';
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
enum Job { develop, keep, delete, rewind, trash, move }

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

  /// The camera on the cable was not opened (no permission, or it does not speak PTP).
  cameraRefused,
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

  /// Cameras on a USB cable (read only).
  final CameraAccess cameraAccess;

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
    this.cameraAccess = const NoCameras(),
  })  : monitor = CardMonitor(access, interval: pollInterval),
        staging = RawStaging(Directory('${cacheDir.path}/raw')),
        _scanner = Scanner(films: films, library: library),
        ops = CardOps(library: library, now: now) {
    thumbs = ThumbnailCache(dir: Directory('${cacheDir.path}/thumbs'), engine: engine, encoder: encoder, staging: staging);
    queue = DevelopQueue(
        engine: engine, library: library, films: films, staging: staging, workDir: Directory('${cacheDir.path}/develop'));
    queue.resolve = resolveFilm;
    final files = settingsStore.file.parent.path;
    profileStore = ProfileStore(File('$files/profiles.json'), Directory('$files/luts'));
    manualStore = ManualRollStore(File('$files/manual_rolls.json'));
    lookStore = LookStore(File('$files/looks.json'));
  }

  /// Own profiles and their .cube files (beside the settings).
  late final ProfileStore profileStore;

  /// The rolls loaded by hand, by source (beside the settings).
  late final ManualRollStore manualStore;

  /// The filters and papers chosen for the rolls (beside the settings).
  late final LookStore lookStore;

  /// The memory free now, in bytes (the platform's; null: unknown): an own LUT is weighed against it.
  Future<int?> Function() freeMemory = () async => null;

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
      cameraAccess: const UsbPtpCameras(),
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

  /// The id of the tree being read (a card's, a camera's, the library's), while [loading].
  String? get loadingId => _loadingId;
  String? _loadingId;

  /// The open source is a camera on the cable: it is read, never written (no rewinding, no deleting).
  bool get readOnly => _source is CameraTree;

  /// The cameras on the cable now.
  List<CameraInfo> get cameras => _cameras;
  List<CameraInfo> _cameras = const [];
  StreamSubscription<void>? _cameraSub;

  /// The rolls whose prints are still in the older folder (Pictures/M-Film), to be moved.
  List<String> get legacyRolls => _legacyRolls;
  List<String> _legacyRolls = const [];

  /// Progress of moving them: (done, total), while under way.
  (int, int)? get moveProgress => _moveProgress;
  (int, int)? _moveProgress;

  /// Looks again for rolls in the older folder.
  Future<void> lookForLegacy() async {
    _legacyRolls = await library.legacyRolls();
    notifyListeners();
  }

  /// Moves every roll of the older folder into the new one (asking first where the system wants a yes for
  /// prints this install did not make). Null when the user said no; else what moved and what stayed.
  Future<({int rolls, int moved, int left})?> moveLegacy() => _job(Job.move, () async {
        final dirs = await library.legacyRolls();
        if (dirs.isEmpty) return (rolls: 0, moved: 0, left: 0);
        if (!await library.askToMoveLegacy()) return null;
        var moved = 0, left = 0;
        try {
          for (var i = 0; i < dirs.length; i++) {
            _moveProgress = (i, dirs.length);
            notifyListeners();
            final r = await library.moveLegacyRoll(dirs[i]);
            moved += r.moved;
            left += r.left;
          }
        } finally {
          _moveProgress = null;
        }
        _legacyRolls = await library.legacyRolls();
        await rescan();
        unawaited(countPhoneRolls());
        return (rolls: dirs.length, moved: moved, left: left);
      });

  /// How many rolls the phone keeps RAW copies of (“The rolls on the phone · 2”); null until counted.
  int? get phoneRolls => _phoneRolls;
  int? _phoneRolls;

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

  /// The roll whose key is [key] ([Roll.key]: its folder; two rolls can have one number).
  Roll? roll(String key) {
    for (final r in _scan?.rolls ?? const <Roll>[]) {
      if (r.key == key) return r;
    }
    return null;
  }

  /// The roll loaded by hand as [number] (their numbers are new ones: one each).
  Roll? manualRoll(int number) {
    for (final r in _scan?.rolls ?? const <Roll>[]) {
      if (r.manual && r.number == number) return r;
    }
    return null;
  }

  // ---------------------------------------------------------------- start

  /// Loads the settings and starts watching for the card; a single card that is in is opened.
  Future<void> start({bool lifecycle = true}) async {
    if (_started) return;
    _started = true;
    _settings = await settingsStore.load();
    _manual = await manualStore.load();
    selection.looks.addAll(await lookStore.load());
    _setProfiles(await profileStore.load());
    unawaited(refreshFreeMemory());
    monitor.addListener(_onCard);
    monitor.start(lifecycle: lifecycle);
    unawaited(thumbs.prune(const Duration(days: 30)));
    _cameraSub = cameraAccess.changes.listen((_) => unawaited(_lookForCameras()));
    unawaited(_lookForCameras());
    unawaited(countPhoneRolls());
    _legacyRolls = await library.legacyRolls();
    notifyListeners();
  }

  Future<void> _lookForCameras() async {
    final l = await cameraAccess.list();
    if (l.length == _cameras.length && l.every(_cameras.contains)) return;
    _cameras = l;
    notifyListeners();
  }

  /// Counts the rolls on the phone: a folder NNN-YYYY-MM-DD with RAW/ and its log, or with prints.
  Future<void> countPhoneRolls() async {
    final dirs = <String>{};
    final roll = rollDirName;          // NNN-YYYY-MM-DD, or -2 and on
    try {
      final root = library.raws;
      for (final d in await root.list('')) {
        if (!d.isDir || !roll.hasMatch(d.name)) continue;
        final raw = await root.list('${d.name}/RAW');
        if (raw.any((e) => e.isFile && RegExp(r'^ROLL_\d{3}\.TXT$', caseSensitive: false).hasMatch(e.name))) dirs.add(d.name);
      }
      for (final d in await library.prints.list('')) {
        if (!d.isDir || !roll.hasMatch(d.name) || dirs.contains(d.name)) continue;
        final prints = TreeIndex(library.prints);
        for (final dir in [d.name, for (final v in await printSubdirs(d.name, prints)) v.dir]) {
          if ((await prints.list(dir)).any(isPrintFile)) dirs.add(d.name);
        }
      }
    } catch (_) {
      // the library cannot be read: no count
    }
    final n = dirs.length;
    if (n != _phoneRolls) {
      _phoneRolls = n;
      notifyListeners();
    }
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

  /// Disposed: what finishes later (counting, looking for cameras) tells no one.
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    monitor.removeListener(_onCard);
    monitor.dispose();
    _cameraSub?.cancel();
    _run?.cancel();
    printSizes.dispose();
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

  /// “The rolls on the phone”, without the card: the rolls whose RAWs were copied, and those with only their
  /// prints (looked at, not developed).
  Future<bool> openLibrary() async {
    await library.askToRead();
    return _open(library.raws);
  }

  /// A camera on the cable (asking for the permission first), read only.
  Future<bool> openCamera(CameraInfo camera) async {
    _error = null;
    _loading = true;
    _loadingId = 'camera:${camera.id}';
    notifyListeners();
    StorageTree? t;
    try {
      t = await cameraAccess.open(camera);
    } on StorageException {
      t = null;
    }
    if (t == null) {
      _loading = false;
      _loadingId = null;
      _error = SourceError.cameraRefused;
      notifyListeners();
      return false;
    }
    return _open(t);
  }

  /// Back to the connect screen.
  void close() {
    _scan = null;
    _source = null;
    notifyListeners();
  }

  Future<bool> _open(StorageTree tree) async {
    _loading = true;
    _loadingId = tree.id;
    _error = null;
    notifyListeners();
    try {
      final res = await _scanner.scan(tree, printOnly: identical(tree, library.raws), manual: _manual[tree.id] ?? const []);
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
      _loadingId = null;
      notifyListeners();
    }
  }

  /// Reads the open source again (after a change on the card or in the library).
  Future<void> rescan() async {
    final t = _source;
    if (t == null) return;
    try {
      final res = await _scanner.scan(t, printOnly: identical(t, library.raws), manual: _manual[t.id] ?? const []);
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
      // the rolls as themselves, through the filters and on the papers chosen for them before
      selection.film.clear();
      _showPrints();
      selection.reset(_scan!.rolls);
      selection.place = RollPlace.all;
    } else {
      _showPrints();
      selection.keep(_scan!.rolls);
    }
  }

  /// Each roll's prints as the film, filter and paper chosen for it and for its frames now ([Roll.shownAs]).
  void _showPrints() {
    final s = _scan;
    if (s == null) return;
    _scan = s.withRolls([for (final r in s.rolls) _shown(r)]);
  }

  Roll _shown(Roll r) {
    final tag = _tagOf(r);
    final own = {for (final n in selection.look(r).frames) if (_tagOf(r, n) != tag) n: _tagOf(r, n)};
    return tag == r.shownTag && mapEquals(own, r.frameTags) ? r : r.shownAs(tag, own);
  }

  /// What the folders of the prints of [r]'s frame [name] (without one: of the roll) are named after, with the film, the
  /// filter and the paper chosen for it (null: none chosen).
  String? _tagOf(Roll r, [String? name]) {
    final film = selection.film[r.key], k = lookOf(r, name);
    if (film == null && k.filter == null && k.paper == null) return null;
    final p = profile(film ?? r.film);
    return printTag(p?.base ?? film ?? r.film, p?.name ?? '', k.paper?.key ?? '', k.filter?.key ?? '');
  }

  /// Develops [r] as another [film] (null: its own again): its prints as that film are shown.
  void setFilm(Roll r, String? film) {
    if (film == null) {
      selection.film.remove(r.key);
    } else {
      selection.film[r.key] = film;
    }
    _choiceChanged(r);
  }

  void _choiceChanged(Roll r) {
    _showPrints();
    final now = roll(r.key);
    if (now != null) {
      if (!selection.canDevelop(now)) selection.frames[now.key] = {};
      selection.filmChanged(now);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- filters and papers

  /// The film [r] is developed as: its own, or the one chosen.
  Film? _filmOf(Roll r) => films[selection.filmOf(r)];

  /// The colour filters [r] can be shot through; none for a colour film or a slide.
  List<ColourFilter> filtersOf(Roll r) => films.filters.forFilm(_filmOf(r));

  /// The filter frame [name] of [r] is shot through and the other paper it is printed on (null: none, the usual one);
  /// without a name, those of the roll.
  ({ColourFilter? filter, Paper? paper}) lookOf(Roll r, [String? name]) => films.chosen(_filmOf(r), selection.look(r), name);

  /// The papers [r] can be printed on, the usual one first; none for a slide or a film not known.
  List<Paper> papersOf(Roll r) => films.papers.forFilm(_filmOf(r));

  /// The paper frame [name] of [r] is printed on (without a name: the roll): the one chosen, else the usual one of its
  /// film's kind; null when it has none.
  Paper? paperOf(Roll r, [String? name]) => films.papers.of(_filmOf(r), lookOf(r, name).paper?.key);

  /// One choice of filter and paper for the whole of [r], or frame by frame ([RollLook.mode]).
  void setLookMode(Roll r, LookMode mode) {
    if (selection.look(r).mode != mode) _changeLook(r, (look) => look.mode = mode);
  }

  /// Shoots [r] through a [filter] (a key of filters.json; null: none), or, frame by frame, its [frame] alone: the prints
  /// made so are shown, as with another film ([setFilm]). A filter the film cannot have changes nothing.
  void setFilter(Roll r, String? filter, {String? frame}) {
    final f = films.filters.of(_filmOf(r), filter);
    if (f == null && filter != null && filter != Look.noFilter) return;
    _changeLook(r, (look) => look.set(LookPart.filter, f?.key ?? Look.noFilter, [?frame]));
  }

  /// Prints [r] on another [paper] (a key of papers.json; null or the usual one: the usual one again), or, frame by frame,
  /// its [frame] alone. A paper of the other kind of film changes nothing.
  void setPaper(Roll r, String? paper, {String? frame}) {
    final p = films.papers.of(_filmOf(r), paper);
    if (p == null || (paper != null && p.key != paper)) return;
    _changeLook(r, (look) => look.set(LookPart.paper, p.reference ? Look.usualPaper : p.key, [?frame]));
  }

  /// The filter and the paper of [frame] for the whole of [r]; [undoLook] takes it back, with what was ticked.
  void applyLook(Roll r, String frame) => _changeLook(r, (look) => look.applyToRoll(frame, ticks: selection.of(r)));

  void undoLook(Roll r) {
    Set<String>? ticks;
    _changeLook(r, (look) => ticks = look.undo(), ticks: () => ticks);
  }

  /// [change] of [r]'s choice, which is kept; then its prints as it is now, and what of it is to be developed.
  void _changeLook(Roll r, void Function(RollLook look) change, {Set<String>? Function()? ticks}) {
    final before = roll(r.key) ?? r;
    final look = selection.look(r);
    change(look);
    selection.looks.remove(r.lookKey);
    selection.looks[r.lookKey] = look; // the last one changed
    unawaited(lookStore.save(selection.looks).catchError((Object e) => debugPrint('looks: $e')));
    _showPrints();
    if (roll(r.key) case final now?) {
      final changed = {for (final f in now.usable) if (now.tagOf(f.name) != before.tagOf(f.name)) f.name};
      selection.lookChanged(now, changed, ticks: ticks?.call());
    }
    notifyListeners();
  }

  /// How a finished print as [film] on its usual paper looks on every paper of its kind (their keys): for the choice
  /// of paper. Empty for a slide, or with a core that knows no papers.
  Future<Map<String, PaperTones>> paperTones(String film) async {
    final own = resolveFilm(film);
    final m = await engine.paperTones(own?.base ?? film, options: own?.options ?? const {});
    return {for (final e in m.entries) e.key: ?PaperTones.fromJson(e.value)};
  }

  // ---------------------------------------------------------------- own profiles

  /// The own profiles, in the order they were made.
  List<FilmProfile> get profiles => _profiles;
  List<FilmProfile> _profiles = const [];

  /// The memory free when it was last asked (for the biggest LUT a develop may take).
  int? _free;

  void _setProfiles(List<FilmProfile> list) {
    _profiles = List.unmodifiable(list);
    films.own
      ..clear()
      ..addAll({
        for (final p in list)
          if (films.byKey[p.base] != null) p.key: p.asFilm(films.byKey[p.base]!),
      });
  }

  FilmProfile? profile(String key) => _profiles.where((p) => p.key == key).firstOrNull;

  /// An own profile's key -> its base film and the core's keys (null for a stock film's key).
  ({String base, Map<String, Object?> options})? resolveFilm(String key) {
    final p = profile(key);
    if (p == null) return null;
    return (base: p.base, options: p.coreOptions(lutMaxSize: p.lut == null ? null : lutMaxSize(p.lutSize, p.lutBytes, _free)));
  }

  /// Asks the platform how much memory is free (before developing or previewing with an own LUT).
  Future<int?> refreshFreeMemory() async {
    _free = await freeMemory();
    return _free;
  }

  /// Checks an own LUT for [input] against the core and the memory free: the core's answer with "fit".
  Future<({Map<String, dynamic> info, LutFit fit})> checkLut(String cube, String input) async {
    final info = await engine.lutCheck(cube, input);
    final free = await refreshFreeMemory();
    final bytes = (info['bytes'] as num?)?.toInt() ?? 0;
    return (info: info, fit: info['ok'] == true ? lutFit(bytes, free) : LutFit.fits);
  }

  /// Adds or changes a profile; [cube]: a .cube file to take in (copied into the app's files).
  Future<FilmProfile> saveProfile(FilmProfile p, {String? cube}) async {
    var q = p;
    if (cube != null) {
      final old = profile(p.key)?.lut;
      q = p.copyWith(lut: await profileStore.keepLut('${p.id}-${DateTime.now().millisecondsSinceEpoch}', cube));
      if (old != null && old != q.lut) await profileStore.dropLut(old);
    } else if (p.lut == null) {
      await profileStore.dropLut(profile(p.key)?.lut);
    }
    final list = [for (final x in _profiles) if (x.id != q.id) x];
    final at = _profiles.indexWhere((x) => x.id == q.id);
    list.insert(at < 0 ? list.length : at, q);
    _setProfiles(list);
    _showPrints();                      // renamed, its prints are in the folders of the new name
    await profileStore.save(_profiles);
    notifyListeners();
    return q;
  }

  /// Takes a profile away; rolls set to it go back to their own film.
  Future<void> deleteProfile(FilmProfile p) async {
    _setProfiles([for (final x in _profiles) if (x.id != p.id) x]);
    final set = [for (final e in selection.film.entries) if (e.value == p.key) e.key];
    selection.film.removeWhere((_, k) => k == p.key);
    _showPrints();
    for (final r in _scan?.rolls ?? const <Roll>[]) {
      if (set.contains(r.key)) selection.filmChanged(r);
    }
    await profileStore.dropLut(p.lut);
    await profileStore.save(_profiles);
    notifyListeners();
  }

  /// A new profile's id.
  String newProfileId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  // ---------------------------------------------------------------- rolls loaded by hand

  /// The rolls loaded by hand, by source id.
  Map<String, List<ManualRoll>> _manual = {};

  /// The photos of the rolls loaded by hand from the open source (previewed with the film's white balance).
  Set<String> get _manualPaths => {
        for (final m in _manual[_source?.id] ?? const <ManualRoll>[]) for (final f in m.frames) f.path,
      };

  /// The next free roll number: past every roll on the card, every roll folder on the phone and every roll
  /// loaded by hand (sources.load_roll).
  Future<int> nextRollNumber() async {
    final used = <int>{for (final r in _scan?.rolls ?? const <Roll>[]) r.number};
    for (final list in _manual.values) {
      used.addAll(list.map((m) => m.number));
    }
    final dir = rollDirName;
    for (final tree in {library.prints, library.raws}) {
      try {
        for (final e in await tree.list('')) {
          final m = dir.firstMatch(e.name);
          if (e.isDir && m != null) used.add(int.parse(m.group(1)!));
        }
      } catch (_) {
        // not there yet
      }
    }
    return used.fold<int>(0, (a, b) => a > b ? a : b) + 1;
  }

  /// Loads [paths] (photos of the open card without a roll) as a roll of [film]: in the order they were shot,
  /// at most 36. Returns the roll's number; throws [ArgumentError] ('no_files', 'too_many', 'unknown_film',
  /// 'in_a_roll', 'no_number').
  Future<int> loadRoll(String film, List<String> paths) async {
    final scan = _scan, src = _source;
    if (scan == null || src == null || scan.source != ScanSource.card) throw ArgumentError('no_source');
    if (paths.isEmpty) throw ArgumentError('no_files');
    if (paths.length > maxManualFrames) throw ArgumentError('too_many');
    if (!films.knows(film)) throw ArgumentError('unknown_film');
    final free = {for (final u in scan.unrolled) u.path: u};
    if (paths.any((p) => !free.containsKey(p))) throw ArgumentError('in_a_roll');
    final picked = [for (final p in paths) free[p]!]..sort((a, b) {
        final t = (a.modified ?? DateTime(0)).compareTo(b.modified ?? DateTime(0));
        return t != 0 ? t : a.name.compareTo(b.name);
      });
    final n = await nextRollNumber();
    if (n > 999) throw ArgumentError('no_number');
    String stamp(DateTime t) {
      String two(int x) => x.toString().padLeft(2, '0');
      return '${t.year.toString().padLeft(4, '0')}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
    }

    final roll = ManualRoll(
      number: n,
      film: film,
      loaded: stamp(DateTime.now()),
      frames: [for (final u in picked) ManualFrame(u.path, u.modified == null ? '' : stamp(u.modified!))],
    );
    _manual = {..._manual, src.id: [...?_manual[src.id], roll]};
    await manualStore.save(_manual);
    await rescan();
    final r = manualRoll(n);
    // the roll loaded goes on the enlarger: chosen alone, or beside the rolls chosen by hand
    if (r != null) {
      if (selection.followsEnlarger) {
        selection.chooseOnly(r);
      } else {
        selection.frames[r.key] = {for (final f in r.undeveloped) f.name};
      }
    }
    notifyListeners();
    return n;
  }

  /// “Take the roll away”: a roll loaded by hand leaves the list; the photos and the prints stay.
  Future<void> unloadRoll(Roll r) async {
    final id = _source?.id;
    if (id == null || !r.manual) return;
    _manual = {..._manual, id: [for (final m in _manual[id] ?? const <ManualRoll>[]) if (m.number != r.number) m]};
    selection.frames.remove(r.key);
    await manualStore.save(_manual);
    await rescan();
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
    _stopPrefetch();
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

  /// The card, to write to: never a camera on the cable.
  StorageTree _writableCard() {
    if (readOnly) throw const StorageException('readonly', 'a camera on the cable is read only');
    return _card();
  }

  /// What rewinding the roll would write (for the confirmation): frames shot, the log, the camera's
  /// settings file. Nothing is written.
  Future<RewindResult> rewindPlan(Roll r) {
    if (_busy != null) throw BusyException(_busy!.name);
    return ops.rewind(_writableCard(), r.number, dry: true);
  }

  /// Rewinds the roll still in the camera, then reads the card again.
  Future<RewindResult> rewind(Roll r) => _job(Job.rewind, () async {
        final res = await ops.rewind(_writableCard(), r.number);
        await rescan();
        return res;
      });

  /// What putting the card's last roll back in the camera would write (for the confirmation). Nothing is
  /// written.
  Future<ReopenResult> reopenPlan(Roll r) {
    if (_busy != null) throw BusyException(_busy!.name);
    return ops.reopen(_writableCard(), r.number, dry: true);
  }

  /// Puts the card's last roll back in the camera to shoot the rest of it, then reads the card again.
  Future<ReopenResult> reopen(Roll r) => _job(Job.rewind, () async {
        final res = await ops.reopen(_writableCard(), r.number);
        await rescan();
        return res;
      });

  /// Why the roll cannot go back in the camera now (a code the UI puts in words), or null when it can
  /// (app.js reopenWhy): only the card's last roll, not shot to its end, rewound or counted to its end.
  String? reopenWhy(Roll r) {
    final scan = _scan;
    if (!r.onCard || r.broken || r.manual || scan == null || scan.source != ScanSource.card || readOnly) return 'card';
    final last = scan.rolls.where((x) => x.onCard).map((x) => x.number).fold<int>(0, (a, b) => a > b ? a : b);
    if (r.number != last) return 'not_last';
    final real = r.frames.where((f) => f.state != FrameState.missing).length;
    if (real >= r.exposures) return 'full';
    if (!(r.rewound || r.frames.length >= r.exposures)) return 'open';
    return null;
  }

  /// What deleting the roll from the card would take (for the confirmation).
  Future<DeletePlan> deletePlan(Roll r) async {
    if (_busy != null) throw BusyException(_busy!.name);
    return (await ops.deletePlan(_writableCard(), [r.number])).first;
  }

  /// Deletes the roll from the card. Refused (error 'needs_confirm') if frames would be lost and
  /// [loseUndeveloped] is not set, as the window's “I understand” checkbox.
  Future<DeleteResult> deleteFromCard(Roll r, {bool loseUndeveloped = false}) => _job(Job.delete, () async {
        final card = _writableCard();
        final plan = (await ops.deletePlan(card, [r.number])).first;
        if (plan.ok && plan.undeveloped > 0 && !loseUndeveloped) {
          return DeleteResult([plan], error: 'needs_confirm');
        }
        final res = await ops.delete(card, [r.number]);
        selection.frames.remove(r.key);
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
          unawaited(countPhoneRolls());
          return res;
        } finally {
          _keepProgress = null;
        }
      });

  /// Takes a roll off the phone: its RAW copies only, or the whole roll (prints to the gallery's trash
  /// where Android has one; RAW copies are deleted outright). A roll with only its prints: the version it is.
  /// Nothing on the card changes.
  Future<LibraryTrashResult> trashFromPhone(Roll r, {required bool rawOnly}) => _job(Job.trash, () async {
        final res = await library.trashRoll(r.dirName, rawOnly: rawOnly, flatOnly: r.beside);
        await rescan();
        unawaited(countPhoneRolls());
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
    _stopPrefetch();
    final card = _scan?.source == ScanSource.card ? _source : null;
    engine.setThreads(EnlargerSettings.threadsFor(_settings.speed, Platform.numberOfProcessors));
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
      // the previews again with every core the core takes
      engine.setThreads(0);
      try {
        await rescan();
        unawaited(countPhoneRolls());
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

  /// The print a frame will make, small (the exposure preview), through [filter] (its key; null: none), as [film] and [ev]
  /// stops, on [paper] (the key of another paper than the usual one; null: that one), with its [date] in the corner as a
  /// develop puts it; JPEG bytes.
  /// A RAW on the card is staged on the phone first (and then developed from there).
  ///
  /// Waits while a develop runs: the two would share the CPU and the memory (the desktop has them in
  /// separate processes), and the develop comes first.
  Future<Uint8List> preview(Frame f,
      {required String film, double ev = 0, String? filter, String? paper, bool date = false, int longEdge = previewLongEdge}) async {
    final (:base, options: filmOptions) = _previewFilm(f, film);
    final options = {
      ...filmOptions,
      'filter': ?filter,
      'paper': ?paper,
      if (date) 'date': true,
      if (date && f.when.trim().isNotEmpty) 'when': f.when, // the roll log's, as the develop queue gives it
    };
    film = base;
    for (var run = _run; run != null; run = _run) {
      await _developIdle.future;
    }
    switch (f.read) {
      case LocalFile(:final path):
        final jpg = await engine.preview(path, film, ev, longEdge: longEdge, options: options);
        unawaited(_learnFrameSize(f, path));
        return jpg;
      case CardFile(path: final p):
        final card = _card();
        final e = (await card.list(TreePath.parent(p))).where((x) => x.name == TreePath.name(p)).firstOrNull;
        if (e == null) throw const StorageException('not_found', 'the RAW file is not on the card');
        // held while the engine reads it, so neither a develop nor other previews remove it meanwhile
        final staged = await staging.lease(card, p, e.size);
        try {
          final jpg = await engine.preview(staged.path, film, ev, longEdge: longEdge, options: options);
          // its size, while the copy is held (the core has its tags from the read just made)
          await _learnFrameSize(f, staged.path);
          return jpg;
        } finally {
          staged.release();
        }
    }
  }

  // ---------------------------------------------------------------- the print's size

  /// The sizes of the frames' prints learnt so far, for the caption under the frame on the enlarger (only it
  /// listens): a RAW's from the core, a print's without its RAW from its JPEG.
  final PrintSizes printSizes = PrintSizes();

  /// Learns [f]'s print size, when that needs nothing copied from the card: a RAW on the phone, a card frame's copy
  /// already on the phone, or a print without its RAW. A card frame not copied yet is learnt by its [preview].
  Future<void> learnPrintSize(Frame f) async {
    if (!printSizes.ask(f)) return;
    try {
      if (!f.usable) {
        if (f.developed) printSizes.setPrint(f.jpgPath, await _jpegSize(f.jpgPath));
        return;
      }
      switch (f.read) {
        case LocalFile(:final path):
          await _learnFrameSize(f, path);
        case CardFile(path: final p):
          final card = _card();
          final e = (await card.list(TreePath.parent(p))).where((x) => x.name == TreePath.name(p)).firstOrNull;
          final staged = e == null ? null : await staging.leaseIfStaged(card, p, e.size);
          if (staged == null) return;
          try {
            await _learnFrameSize(f, staged.path);
          } finally {
            staged.release();
          }
      }
    } catch (_) {
      // no card, or the file is not readable now: the caption keeps the frame's number alone
    } finally {
      printSizes.asked(f);
    }
  }

  Future<void> _learnFrameSize(Frame f, String path) async {
    if (printSizes.frame(f) != null || _disposed) return;
    try {
      final s = await engine.frameSize(path);
      if (s != null && !_disposed) printSizes.setFrame(f, s);
    } catch (_) {
      // the core could not tell: nothing to show
    }
  }

  /// A print's width and height from the start of its JPEG (its frame header comes after the EXIF).
  static Future<(int, int)?> _jpegSize(String path) async {
    final raf = await File(path).open();
    try {
      return jpegPixelSize(await raf.read(256 * 1024));
    } finally {
      await raf.close();
    }
  }

  /// Completes when the develop under way (and the reading of the rolls after it) is over.
  Completer<void> _developIdle = Completer<void>()..complete();

  /// What a frame's preview is developed as: an own profile's base and its keys; another make's photo at the
  /// film's white balance.
  ({String base, Map<String, Object?> options}) _previewFilm(Frame f, String film) {
    final own = resolveFilm(film);
    final options = <String, Object?>{...?own?.options, if (_manualPaths.contains(f.source.path)) 'film_wb': true};
    return (base: own?.base ?? film, options: options);
  }

  // ---------------------------------------------------------------- reading ahead

  /// The frames read ahead for their previews, by the path read ([Frame.read]), while they are read; null while a
  /// card frame's copy on the phone is looked for.
  final Map<String, PreviewPrefetch?> _prefetching = {};

  /// The frames read ahead now, and the one on the easel (paths read): what an earlier focus asked for and is
  /// not among them is cancelled.
  Set<String> _prefetchWanted = {};

  /// The frames read ahead now (their paths): for the tests.
  @visibleForTesting
  Set<String> get prefetching => {..._prefetching.keys};

  /// The frames to read ahead when [focus] is on the easel: the next one, then the one before, of those that
  /// can be previewed. One on the card is read ahead only if its copy is on the phone already
  /// ([prefetchAround]): nothing is copied from the card only to be looked at maybe.
  static List<Frame> prefetchTargets(List<Frame> frames, Frame focus) {
    final i = frames.indexOf(focus);
    if (i < 0) return const [];
    return [
      for (final j in [i + 1, i - 1])
        if (j >= 0 && j < frames.length && frames[j].usable) frames[j],
    ];
  }

  /// Reads the frames beside [focus] on [r] ahead (prefetchTargets), as [preview] will read them with [film]
  /// and [longEdge], so stepping to one takes only its developing. What is read ahead for an earlier focus is
  /// cancelled (not the frame now on the easel: its preview finds it read). Nothing while a roll is developed
  /// or copied, or another job runs: they come first.
  void prefetchAround(Roll r, Frame focus, {required String film, int longEdge = previewLongEdge}) {
    final want = _busy != null || _run != null ? const <Frame>[] : prefetchTargets(r.frames, focus);
    _prefetchWanted = {for (final f in want) f.read.path, focus.read.path};
    for (final e in [..._prefetching.entries]) {
      if (!_prefetchWanted.contains(e.key)) {
        e.value?.cancel();
        _prefetching.remove(e.key);
      }
    }
    for (final f in want) {
      if (_prefetching.containsKey(f.read.path)) continue;
      switch (f.read) {
        case LocalFile(:final path):
          _startPrefetch(f, path, film, longEdge, null);
        case CardFile():
          _prefetching[f.read.path] = null;
          unawaited(_prefetchStaged(f, film, longEdge));
      }
    }
  }

  /// A card frame read ahead from its copy on the phone, if there is one already (RawStaging.leaseIfStaged).
  Future<void> _prefetchStaged(Frame f, String film, int longEdge) async {
    final key = f.read.path;
    StagedRaw? staged;
    try {
      final card = _card();
      final e = (await card.list(TreePath.parent(key))).where((x) => x.name == TreePath.name(key)).firstOrNull;
      if (e != null) staged = await staging.leaseIfStaged(card, key, e.size);
    } catch (_) {
      staged = null; // no card, or not readable now: nothing to read ahead
    }
    // still wanted, and nothing started meanwhile
    final wanted = _prefetching.containsKey(key) && _prefetching[key] == null && _busy == null && _run == null;
    if (staged == null || !wanted) {
      staged?.release();
      if (_prefetching.containsKey(key) && _prefetching[key] == null) _prefetching.remove(key);
      return;
    }
    _startPrefetch(f, staged.path, film, longEdge, staged);
  }

  void _startPrefetch(Frame f, String path, String film, int longEdge, StagedRaw? staged) {
    final key = f.read.path;
    final (:base, :options) = _previewFilm(f, film);
    final p = engine.prefetchPreview(path, base, longEdge: longEdge, options: options);
    _prefetching[key] = p;
    p.done.whenComplete(() {
      staged?.release();
      if (identical(_prefetching[key], p)) _prefetching.remove(key);
    }).ignore();
  }

  /// Stops every frame being read ahead (a job starts).
  void _stopPrefetch() {
    for (final p in _prefetching.values) {
      p?.cancel();
    }
    _prefetching.clear();
  }
}
