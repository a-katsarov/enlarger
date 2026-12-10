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
        _version = l.lookupFunction<_VersionC, _VersionC>('mfdev_version');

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
