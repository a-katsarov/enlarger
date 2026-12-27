// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// dart:ffi bindings of core/include/mfdev.h (libmfdev.so, built from ../core by Gradle; the desktop app uses the same library).
// Kept free of Flutter imports so that worker isolates can use it.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

typedef _JobNewC = Pointer<Void> Function();
typedef _JobFreeC = Void Function(Pointer<Void>);
typedef _JobFreeD = void Function(Pointer<Void>);
typedef _JobDoubleC = Double Function(Pointer<Void>);
typedef _JobDoubleD = double Function(Pointer<Void>);
typedef _JobStrC = Pointer<Utf8Char> Function(Pointer<Void>);
typedef _JobBytesC = Pointer<Uint8> Function(Pointer<Void>);
typedef _JobSizeC = Int64 Function(Pointer<Void>);
typedef _JobSizeD = int Function(Pointer<Void>);
typedef _InitC = Int32 Function(Pointer<Utf8Char>);
typedef _InitD = int Function(Pointer<Utf8Char>);
typedef _ThreadsC = Void Function(Int32);
typedef _ThreadsD = void Function(int);
typedef _DevelopC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _DevelopD = int Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _PreviewC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>, Double, Int32);
typedef _PreviewD = int Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>, double, int);
typedef _EmbeddedC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>);
typedef _EmbeddedD = int Function(Pointer<Void>, Pointer<Utf8Char>);
typedef _AllocC = Pointer<Void> Function(Int64);
typedef _AllocD = Pointer<Void> Function(int);
typedef _FreeC = Void Function(Pointer<Void>);
typedef _FreeD = void Function(Pointer<Void>);
typedef _VersionC = Pointer<Utf8Char> Function();
typedef _PreviewOptsC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _PreviewOptsD = int Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _PapersC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>);
typedef _PapersD = int Function(Pointer<Void>, Pointer<Utf8Char>);
typedef _LutCheckC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _LutCheckD = int Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _FrameSizeC = Int32 Function(Pointer<Utf8Char>, Pointer<Int32>, Pointer<Int32>, Pointer<Int32>);
typedef _FrameSizeD = int Function(Pointer<Utf8Char>, Pointer<Int32>, Pointer<Int32>, Pointer<Int32>);
typedef _PreviewLutC = Int32 Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>, Double, Int32, Pointer<Utf8Char>, Pointer<Utf8Char>);
typedef _PreviewLutD = int Function(Pointer<Void>, Pointer<Utf8Char>, Pointer<Utf8Char>, double, int, Pointer<Utf8Char>, Pointer<Utf8Char>);

/// A byte of a NUL-terminated UTF-8 string (package:ffi is not needed for these few strings).
final class Utf8Char extends Opaque {}

class MfdevLib {
  MfdevLib._(DynamicLibrary l)
      : jobNew = l.lookupFunction<_JobNewC, _JobNewC>('mfdev_job_new'),
        jobFree = l.lookupFunction<_JobFreeC, _JobFreeD>('mfdev_job_free'),
        jobFraction = l.lookupFunction<_JobDoubleC, _JobDoubleD>('mfdev_job_fraction'),
        _jobStage = l.lookupFunction<_JobStrC, _JobStrC>('mfdev_job_stage'),
        jobCancel = l.lookupFunction<_JobFreeC, _JobFreeD>('mfdev_job_cancel'),
        _jobError = l.lookupFunction<_JobStrC, _JobStrC>('mfdev_job_error'),
        _jobInfo = l.lookupFunction<_JobStrC, _JobStrC>('mfdev_job_info'),
        _jobResult = l.lookupFunction<_JobBytesC, _JobBytesC>('mfdev_job_result'),
        _jobResultSize = l.lookupFunction<_JobSizeC, _JobSizeD>('mfdev_job_result_size'),
        _init = l.lookupFunction<_InitC, _InitD>('mfdev_init'),
        setThreads = l.lookupFunction<_ThreadsC, _ThreadsD>('mfdev_set_threads'),
        _develop = l.lookupFunction<_DevelopC, _DevelopD>('mfdev_develop'),
        _preview = l.lookupFunction<_PreviewC, _PreviewD>('mfdev_preview'),
        _embedded = l.lookupFunction<_EmbeddedC, _EmbeddedD>('mfdev_embedded_jpeg'),
        _alloc = l.lookupFunction<_AllocC, _AllocD>('mfdev_alloc'),
        _free = l.lookupFunction<_FreeC, _FreeD>('mfdev_free'),
        _version = l.lookupFunction<_VersionC, _VersionC>('mfdev_version'),
        // own LUTs (core: mfdev_lut_*): looked up only if the library has them, so an older core still loads
        _lutInputs = l.providesSymbol('mfdev_lut_inputs') ? l.lookupFunction<_VersionC, _VersionC>('mfdev_lut_inputs') : null,
        _lutCheck = l.providesSymbol('mfdev_lut_check') ? l.lookupFunction<_LutCheckC, _LutCheckD>('mfdev_lut_check') : null,
        _previewLut = l.providesSymbol('mfdev_preview_lut') ? l.lookupFunction<_PreviewLutC, _PreviewLutD>('mfdev_preview_lut') : null,
        // own profiles (core: mfdev_preview_opts, mfdev_profile_limits)
        _previewOpts = l.providesSymbol('mfdev_preview_opts') ? l.lookupFunction<_PreviewOptsC, _PreviewOptsD>('mfdev_preview_opts') : null,
        _profileLimits = l.providesSymbol('mfdev_profile_limits') ? l.lookupFunction<_VersionC, _VersionC>('mfdev_profile_limits') : null,
        // the frames beside the one on the easel read ahead (core: mfdev_preview_prefetch)
        _previewPrefetch = l.providesSymbol('mfdev_preview_prefetch')
            ? l.lookupFunction<_PreviewOptsC, _PreviewOptsD>('mfdev_preview_prefetch')
            : null,
        // the papers a film can be printed on (core: mfdev_papers)
        _papers = l.providesSymbol('mfdev_papers') ? l.lookupFunction<_PapersC, _PapersD>('mfdev_papers') : null,
        // the colour filters a black-and-white film can be shot through (core: mfdev_filters)
        _filters = l.providesSymbol('mfdev_filters') ? l.lookupFunction<_PapersC, _PapersD>('mfdev_filters') : null,
        // the print's size from the RAW's tags (core: mfdev_frame_size)
        _frameSize = l.providesSymbol('mfdev_frame_size') ? l.lookupFunction<_FrameSizeC, _FrameSizeD>('mfdev_frame_size') : null;

  static MfdevLib? _instance;

  /// The library, opened once per isolate.
  static MfdevLib get instance => _instance ??= MfdevLib._(_open());

  static DynamicLibrary _open() {
    // MFDEV_LIB: a library at another path (the host build in core/build/host/, for flutter test)
    final env = Platform.environment['MFDEV_LIB'];
    if (env != null && env.isNotEmpty) return DynamicLibrary.open(env);
    if (Platform.isAndroid || Platform.isLinux) return DynamicLibrary.open('libmfdev.so');
    if (Platform.isMacOS || Platform.isIOS) return DynamicLibrary.process();
    return DynamicLibrary.open('mfdev.dll');
  }

  final Pointer<Void> Function() jobNew;
  final void Function(Pointer<Void>) jobFree;
  final double Function(Pointer<Void>) jobFraction;
  final Pointer<Utf8Char> Function(Pointer<Void>) _jobStage;
  final void Function(Pointer<Void>) jobCancel;
  final Pointer<Utf8Char> Function(Pointer<Void>) _jobError;
  final Pointer<Utf8Char> Function(Pointer<Void>) _jobInfo;
  final Pointer<Uint8> Function(Pointer<Void>) _jobResult;
  final int Function(Pointer<Void>) _jobResultSize;
  final _InitD _init;
  final void Function(int) setThreads;
  final _DevelopD _develop;
  final _PreviewD _preview;
  final _EmbeddedD _embedded;
  final _AllocD _alloc;
  final _FreeD _free;
  final Pointer<Utf8Char> Function() _version;
  final Pointer<Utf8Char> Function()? _lutInputs;
  final _LutCheckD? _lutCheck;
  final _PreviewLutD? _previewLut;
  final _PreviewOptsD? _previewOpts;
  final Pointer<Utf8Char> Function()? _profileLimits;
  final _PreviewOptsD? _previewPrefetch;
  final _FrameSizeD? _frameSize;
  final _PapersD? _papers;
  final _PapersD? _filters;

  /// The print [raw] gives, from its tags: (w, h, border), the frame before the border and the half size and the
  /// border's width on each side; null when it cannot be told or the core is older. Blocks while the core opens the
  /// RAW (behind a read under way): call it from a worker isolate.
  (int, int, int)? frameSize(String raw) {
    final f = _frameSize;
    if (f == null) return null;
    final out = _alloc(12).cast<Int32>();
    try {
      final ok = _withStr(raw, (r) => f(r, out, out + 1, out + 2)) == 0;
      return ok ? (out[0], out[1], out[2]) : null;
    } finally {
      _free(out.cast<Void>());
    }
  }

  /// The core knows other papers (mfdev_papers, and the option "paper").
  bool get hasPapers => _papers != null;

  /// The tones of a film's print on every paper of its kind; the job's info is the core's JSON.
  int papers(Pointer<Void> job, String optionsJson) => _withStr(optionsJson, (o) => _papers!(job, o));

  /// The core knows colour filters (mfdev_filters, and the option "filter").
  bool get hasFilters => _filters != null;

  /// The filters a film can be shot through; the job's info is the core's JSON.
  int filters(Pointer<Void> job, String optionsJson) => _withStr(optionsJson, (o) => _filters!(job, o));

  /// The core can read a frame ahead for its preview (mfdev_preview_prefetch).
  bool get hasPrefetch => _previewPrefetch != null;

  /// The frame read small and kept for its preview, without developing it (the preview's options).
  int previewPrefetch(Pointer<Void> job, String raw, String optionsJson) =>
      _withStr(raw, (r) => _withStr(optionsJson, (o) => _previewPrefetch!(job, r, o)));

  /// The core takes own profiles (the preview with all its settings in one JSON object).
  bool get hasProfiles => _previewOpts != null;

  /// The profile keys' ranges ({"grain_size": [0.25, 4], ...}), or {} with an older core.
  Map<String, dynamic> get profileLimits =>
      _profileLimits == null ? const {} : jsonDecode(_str(_profileLimits())) as Map<String, dynamic>;

  /// The preview with all its settings in one JSON object (film, ev, long_edge, lut, the profile keys, ...).
  int previewOpts(Pointer<Void> job, String raw, String optionsJson) =>
      _withStr(raw, (r) => _withStr(optionsJson, (o) => _previewOpts!(job, r, o)));

  /// The core can take an own LUT (.cube) in place of a film's colour table.
  bool get hasLuts => _lutInputs != null && _lutCheck != null && _previewLut != null;

  /// The LUT input formats the core knows (JSON array: logc3, slog3, cineon, rec709, srgb, linear).
  List<String> get lutInputs => _lutInputs == null ? const [] : [for (final v in jsonDecode(_str(_lutInputs())) as List) '$v'];

  /// Checks a .cube file for [input]; the job's result is the core's JSON ({"size": …} or {"error": …}).
  int lutCheck(Pointer<Void> job, String cube, String input) =>
      _withStr(cube, (c) => _withStr(input, (i) => _lutCheck!(job, c, i)));

  /// A preview with an own LUT in place of the film's table.
  int previewLut(Pointer<Void> job, String raw, String film, double ev, int longEdge, String lut, String input) => _withStr(
      raw, (r) => _withStr(film, (f) => _withStr(lut, (t) => _withStr(input, (i) => _previewLut!(job, r, f, ev, longEdge, t, i)))));

  String get version => _str(_version());
  String jobStage(Pointer<Void> job) => _str(_jobStage(job));
  String jobError(Pointer<Void> job) => _str(_jobError(job));
  String jobInfo(Pointer<Void> job) => _str(_jobInfo(job));

  Uint8List jobResult(Pointer<Void> job) {
    final n = _jobResultSize(job);
    if (n <= 0) return Uint8List(0);
    return Uint8List.fromList(_jobResult(job).asTypedList(n));
  }

  int init(String dataDir) => _withStr(dataDir, _init);

  int develop(Pointer<Void> job, String raw, String out, String optionsJson) =>
      _withStr(raw, (r) => _withStr(out, (o) => _withStr(optionsJson, (j) => _develop(job, r, o, j))));

  int preview(Pointer<Void> job, String raw, String film, double ev, int longEdge) =>
      _withStr(raw, (r) => _withStr(film, (f) => _preview(job, r, f, ev, longEdge)));

  int embeddedJpeg(Pointer<Void> job, String raw) => _withStr(raw, (r) => _embedded(job, r));

  T _withStr<T>(String s, T Function(Pointer<Utf8Char>) fn) {
    final bytes = utf8.encode(s);
    final p = _alloc(bytes.length + 1).cast<Uint8>();
    final view = p.asTypedList(bytes.length + 1);
    view.setAll(0, bytes);
    view[bytes.length] = 0;
    try {
      return fn(p.cast<Utf8Char>());
    } finally {
      _free(p.cast<Void>());
    }
  }

  static String _str(Pointer<Utf8Char> p) {
    if (p.address == 0) return '';
    final b = p.cast<Uint8>();
    var n = 0;
    while (b[n] != 0) {
      n++;
    }
    return utf8.decode(b.asTypedList(n), allowMalformed: true);
  }
}
