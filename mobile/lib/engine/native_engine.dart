// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// DarkroomEngine on the shared core (../core, libmfdev.so through dart:ffi).
//
// Each frame is worked in a short-lived worker isolate (Isolate.run): the native call blocks
// until the print is written, using several threads of its own. The calling isolate polls the
// job's progress (a few times a second) and can cancel it.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import 'engine.dart';
import 'mfdev_ffi.dart';

class NativeDarkroomEngine implements DarkroomEngine {
  NativeDarkroomEngine({this.pollInterval = const Duration(milliseconds: 150)});

  final Duration pollInterval;
  String? _dataDir;

  /// What the last finished develop found (develop.py develop_frame's dict: w, h, ev, clip, secs, ...).
  Map<String, dynamic>? lastInfo;

  MfdevLib get _lib => MfdevLib.instance;

  /// The native library's version line (LibRaw's version included).
  String get version => _lib.version;

  @override
  Future<void> init(String dataDir) async {
    _dataDir = dataDir;
    _lib.init(dataDir);
  }

  String get _dir {
    final d = _dataDir;
    if (d == null) throw StateError('NativeDarkroomEngine.init() was not called');
    return d;
  }

  @override
  void setThreads(int threads) => _lib.setThreads(threads);

  @override
  Future<Map<String, dynamic>> lutCheck(String cubePath, String input) async {
    if (!_lib.hasLuts) return {'ok': false, 'error': 'other', 'detail': 'this core takes no own LUTs'};
    final r = await _runJob(_Req(_Kind.lutCheck, cubePath, film: input));
    Map<String, dynamic> info = {};
    try {
      if (r.info.isNotEmpty) info = jsonDecode(r.info) as Map<String, dynamic>;
    } on FormatException {
      info = {};
    }
    return {...info, 'ok': r.status == 0, if (r.status != 0) 'detail': r.error};
  }

  @override
  Future<Map<String, dynamic>> paperTones(String filmKey, {Map<String, Object?> options = const {}}) async {
    if (!_lib.hasPapers) return const {};
    final r = await _runJob(_Req(_Kind.papers, '', opts: jsonEncode({'film': filmKey, 'data_dir': _dir, ...options})));
    if (r.status != 0) throw Exception('papers: ${r.error}');
    return (jsonDecode(r.info) as Map<String, dynamic>)['papers'] as Map<String, dynamic>? ?? const {};
  }

  /// The colour filters the core has for [filmKey] (mfdev_filters), each {"key", "name", "number", "factor"}. The app
  /// reads the same list from filters.json at once (domain/filters.dart); the two are held together by the tests.
  Future<List<Map<String, dynamic>>> filters(String filmKey) async {
    if (!_lib.hasFilters) return const [];
    final r = await _runJob(_Req(_Kind.filters, '', opts: jsonEncode({'film': filmKey, 'data_dir': _dir})));
    if (r.status != 0) throw Exception('filters: ${r.error}');
    return ((jsonDecode(r.info) as Map<String, dynamic>)['filters'] as List? ?? const []).cast<Map<String, dynamic>>();
  }

  @override
  Future<FrameSize?> frameSize(String rawPath) async {
    final s = await _frameSizeInIsolate(rawPath);
    return s == null ? null : FrameSize(s.$1, s.$2, s.$3);
  }

  @override
  Future<Uint8List?> embeddedJpeg(String rawPath) async {
    final r = await _runJob(_Req(_Kind.embedded, rawPath));
    if (r.status != 0 || r.result.isEmpty) return null;
    return r.result;
  }

  @override
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200, Map<String, Object?> options = const {}}) async {
    final dir = _dir;
    if (options.isNotEmpty) {
      if (!_lib.hasProfiles) throw Exception('preview failed: this core takes no profiles');
      final opts = jsonEncode({'film': filmKey, 'ev': ev, 'long_edge': longEdge, 'data_dir': dir, ...options});
      final r = await _runJob(_Req(_Kind.previewOpts, rawPath, opts: opts, dataDir: dir));
      if (r.status != 0) throw Exception('preview failed: ${r.error}');
      return r.result;
    }
    final r = await _runJob(_Req(_Kind.preview, rawPath, film: filmKey, ev: ev, longEdge: longEdge, dataDir: dir));
    if (r.status != 0) throw Exception('preview failed: ${r.error}');
    return r.result;
  }

  @override
  PreviewPrefetch prefetchPreview(String rawPath, String filmKey, {int longEdge = 1200, Map<String, Object?> options = const {}}) {
    if (!_lib.hasPrefetch) return PreviewPrefetch.none();
    final opts = jsonEncode({'film': filmKey, 'long_edge': longEdge, 'data_dir': _dir, ...options});
    // the job made here, so it can be cancelled from here while a worker isolate reads
    final job = _lib.jobNew();
    var freed = false;
    Future<bool> run() async {
      try {
        final status = await _prefetchInIsolate(job.address, rawPath, opts);
        return status == 0 && _lib.jobInfo(job).contains('true');
      } catch (_) {
        return false;
      } finally {
        freed = true;
        _lib.jobFree(job);
      }
    }

    return PreviewPrefetch(run(), () {
      if (!freed) _lib.jobCancel(job);
    });
  }

  @override
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options) {
    final opts = jsonEncode({
      'film': options.filmKey,
      'ev': options.ev,
      'half': options.half,
      'quality': options.quality,
      'dust': options.dust,
      'border': options.border,
      'date': options.date,
      'demosaic': options.demosaic,
      'film_note': options.filmNote,
      'when': ?options.when,
      'frame_name': ?options.frameName,
      'lut': ?options.lut,
      'lut_input': ?options.lutInput,
      ...options.extra,
      'data_dir': _dir,
    });
    late StreamController<DevelopProgress> ctl;
    Pointer<Void>? job;
    Timer? timer;
    var lastStage = '';
    var lastFrac = -1.0;

    void poll() {
      final j = job;
      if (j == null || ctl.isClosed) return;
      final f = _lib.jobFraction(j);
      final st = _lib.jobStage(j);
      if (st != lastStage || (f - lastFrac).abs() >= 0.005) {
        lastStage = st;
        lastFrac = f;
        if (st != 'done' && st != 'failed' && st != 'cancelled') ctl.add(DevelopProgress(f, st));
      }
    }

    Future<void> start() async {
      final j = _lib.jobNew();
      job = j;
      final addr = j.address;
      timer = Timer.periodic(pollInterval, (_) => poll());
      int status;
      try {
        status = await _developInIsolate(addr, rawPath, outPath, opts);
      } catch (e) {
        status = -1;
      }
      timer?.cancel();
      final err = _lib.jobError(j);
      final info = _lib.jobInfo(j);
      if (status == 0 && info.isNotEmpty) {
        try {
          lastInfo = jsonDecode(info) as Map<String, dynamic>;
        } on FormatException {
          lastInfo = null;
        }
      }
      job = null;
      _lib.jobFree(j);
      if (ctl.isClosed) return;
      if (status == 0) {
        ctl.add(DevelopProgress(1.0, 'done', outPath: outPath));
      } else {
        ctl.add(DevelopProgress(lastFrac.clamp(0, 1).toDouble(), status == -2 ? 'cancelled' : 'failed',
            error: err.isEmpty ? 'develop failed' : err));
      }
      await ctl.close();
    }

    ctl = StreamController<DevelopProgress>(
      onListen: () => start(),
      onCancel: () {
        final j = job;
        if (j != null) _lib.jobCancel(j);
        // the worker finishes (cancelled) on its own; start() frees the job then
      },
    );
    return ctl.stream;
  }

  /// What the native develop found for the last frame (w, h, ev, clip, secs, ...), as a map;
  /// develop_frame's dict in develop.py. Use [developWithInfo] to get it.
  Future<({int status, String error, Map<String, dynamic> info})> developWithInfo(
      String rawPath, String outPath, DevelopOptions options) async {
    final dir = _dir;
    final opts = jsonEncode({
      'film': options.filmKey, 'ev': options.ev, 'half': options.half, 'quality': options.quality,
      'dust': options.dust, 'border': options.border, 'date': options.date, 'demosaic': options.demosaic,
      'film_note': options.filmNote, 'when': ?options.when, 'frame_name': ?options.frameName, 'data_dir': dir,
    });
    final r = await _runJob(_Req(_Kind.develop, rawPath, out: outPath, opts: opts));
    Map<String, dynamic> info = {};
    if (r.info.isNotEmpty) info = jsonDecode(r.info) as Map<String, dynamic>;
    return (status: r.status, error: r.error, info: info);
  }

  Future<_JobResult> _runJob(_Req req) => _runInIsolate(req);
}

// The isolate entries are top-level so that their closures hold nothing but sendable values.

Future<int> _developInIsolate(int addr, String raw, String out, String opts) =>
    Isolate.run(() => MfdevLib.instance.develop(Pointer<Void>.fromAddress(addr), raw, out, opts));

Future<(int, int, int)?> _frameSizeInIsolate(String raw) => Isolate.run(() => MfdevLib.instance.frameSize(raw));

Future<int> _prefetchInIsolate(int addr, String raw, String opts) =>
    Isolate.run(() => MfdevLib.instance.previewPrefetch(Pointer<Void>.fromAddress(addr), raw, opts));

enum _Kind { develop, preview, previewOpts, lutCheck, papers, filters, embedded }

class _Req {
  _Req(this.kind, this.raw, {this.out = '', this.opts = '', this.film = '', this.ev = 0, this.longEdge = 0,
      this.dataDir = ''});
  final _Kind kind;
  final String raw, out, opts, film, dataDir;
  final double ev;
  final int longEdge;
}

Future<_JobResult> _runInIsolate(_Req req) => Isolate.run(() => _work(req));

_JobResult _work(_Req req) {
  final lib = MfdevLib.instance;
  final job = lib.jobNew();
  try {
    int status;
    switch (req.kind) {
      case _Kind.develop:
        status = lib.develop(job, req.raw, req.out, req.opts);
      case _Kind.preview:
        if (req.dataDir.isNotEmpty) lib.init(req.dataDir);
        status = lib.preview(job, req.raw, req.film, req.ev, req.longEdge);
      case _Kind.previewOpts:
        if (req.dataDir.isNotEmpty) lib.init(req.dataDir);
        status = lib.previewOpts(job, req.raw, req.opts);
      case _Kind.lutCheck:
        status = lib.lutCheck(job, req.raw, req.film);
      case _Kind.papers:
        status = lib.papers(job, req.opts);
      case _Kind.filters:
        status = lib.filters(job, req.opts);
      case _Kind.embedded:
        status = lib.embeddedJpeg(job, req.raw) < 0 ? -1 : 0;
    }
    return _JobResult(status, lib.jobError(job), lib.jobResult(job), lib.jobInfo(job));
  } finally {
    lib.jobFree(job);
  }
}

class _JobResult {
  _JobResult(this.status, this.error, this.result, this.info);
  final int status;
  final String error;
  final Uint8List result;
  final String info;
}
