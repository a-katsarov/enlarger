// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Local copies of RAWs on the card for the developing engine, which reads local files only. A RAW copied
// for a preview is used again to develop it, so the card is read once; the last few are kept, the rest
// removed. (With “Keep a copy” the RAW goes to the library's RAW/ instead, see RawKeeper.)
//
// A copy keeps its name, size and time once made: the core keeps the frames it has read small by them (its
// preview cache), so a copy used again finds its frame read already (the preview, and the frame read ahead).
// Which copies were used last is kept here, not in their times.
import 'dart:async';
import 'dart:io';

import 'storage_tree.dart';

class RawStaging {
  final Directory dir;

  /// How many staged RAWs to keep (about 25 MB each), besides those in use.
  final int keep;

  RawStaging(this.dir, {this.keep = 4});

  /// Staged copies in use (a develop or a preview reading them), with how many hold each: never removed.
  final Map<String, int> _leases = {};

  /// Copies being made: a second stage of the same RAW waits for the first (they would share the .part).
  final Map<String, Future<void>> _copying = {};

  /// When each copy was last used in this run of the app (the oldest go first; a copy not used yet counts
  /// from when it was made).
  final Map<String, DateTime> _used = {};

  String _key(StorageTree tree, String path, int size) {
    final ext = TreePath.suffix(path);
    return '${stableHash('${tree.id}|$path|$size')}$ext';
  }

  /// A local copy of [path] on [tree] ([size]: its size on the card, to know a copy is whole).
  ///
  /// The copy may be removed again once [keep] newer ones are made: a caller that reads it afterwards
  /// should [lease] it instead.
  Future<String> stage(StorageTree tree, String path, int size, {void Function(int)? onBytes}) async {
    final l = await lease(tree, path, size, onBytes: onBytes);
    l.release();
    return l.path;
  }

  /// A local copy of [path] on [tree], kept until [StagedRaw.release] (call it when the engine is done with
  /// it). A develop and a preview may hold the same copy.
  Future<StagedRaw> lease(StorageTree tree, String path, int size, {void Function(int)? onBytes}) async {
    await dir.create(recursive: true);
    final f = File('${dir.path}/${_key(tree, path, size)}');
    _hold(f.path);
    try {
      // one caller at a time per RAW (a second one waits, then finds the copy whole): two copies at once
      // would write the same .part
      for (var other = _copying[f.path]; other != null; other = _copying[f.path]) {
        try {
          await other;
        } catch (_) {
          // the other copy failed: try here
        }
      }
      final mine = Completer<void>();
      _copying[f.path] = mine.future; // taken before any await
      mine.future.ignore();
      try {
        if (await f.exists() && await f.length() == size) {
          _used[f.path] = DateTime.now(); // its own time stays: the core's preview cache knows it by it
        } else {
          await _copy(tree, path, f, onBytes);
        }
        mine.complete();
      } catch (e) {
        mine.completeError(e);
        rethrow;
      } finally {
        _copying.remove(f.path);
      }
      await _trim();
      return StagedRaw._(f.path, this);
    } catch (_) {
      _release(f.path);
      rethrow;
    }
  }

  Future<void> _copy(StorageTree tree, String path, File f, void Function(int)? onBytes) async {
    final tmp = '${f.path}.part';
    try {
      await tree.copyToLocal(path, tmp, onBytes: onBytes);
      await File(tmp).rename(f.path);
      await f.setLastModified(DateTime.now()); // made now (not the RAW's own time), and kept so
    } catch (_) {
      try {
        await File(tmp).delete();
      } on FileSystemException {
        // not there
      }
      rethrow;
    }
  }

  /// The copy of [path] on [tree] if a whole one is here already, held as [lease] holds it; null otherwise
  /// (nothing is copied: the frames read ahead for their previews never fetch a RAW from the card).
  Future<StagedRaw?> leaseIfStaged(StorageTree tree, String path, int size) async {
    final f = File('${dir.path}/${_key(tree, path, size)}');
    if (_copying.containsKey(f.path)) return null;
    _hold(f.path);
    try {
      if (await f.exists() && await f.length() == size && !_copying.containsKey(f.path)) {
        _used[f.path] = DateTime.now();
        return StagedRaw._(f.path, this);
      }
    } on FileSystemException {
      // gone meanwhile
    }
    _release(f.path);
    return null;
  }

  void _hold(String p) => _leases[p] = (_leases[p] ?? 0) + 1;

  void _release(String p) {
    final n = (_leases[p] ?? 0) - 1;
    if (n <= 0) {
      _leases.remove(p);
    } else {
      _leases[p] = n;
    }
  }

  /// The copy is in use by someone.
  bool inUse(String path) => _leases.containsKey(path);

  /// Removes the oldest copies beyond [keep], never one in use or being made.
  Future<void> _trim() async {
    final files = <File>[];
    await for (final e in dir.list()) {
      if (e is File && !e.path.endsWith('.part')) files.add(e);
    }
    if (files.length <= keep) return;
    final dated = <(File, DateTime)>[];
    for (final f in files) {
      try {
        final made = await f.lastModified();
        final used = _used[f.path];
        dated.add((f, used != null && used.isAfter(made) ? used : made));
      } on FileSystemException {
        // gone meanwhile
      }
    }
    dated.sort((a, b) => b.$2.compareTo(a.$2));
    for (final (f, _) in dated.skip(keep)) {
      if (_leases.containsKey(f.path) || _copying.containsKey(f.path)) continue;
      _used.remove(f.path);
      try {
        await f.delete();
      } on FileSystemException {
        // gone
      }
    }
  }

  /// Removes every staged RAW not in use.
  Future<void> clear() async {
    if (!await dir.exists()) return;
    if (_leases.isEmpty && _copying.isEmpty) {
      await dir.delete(recursive: true);
      return;
    }
    await for (final e in dir.list()) {
      if (e is File && !_leases.containsKey(e.path) && !_copying.containsKey(e.path.replaceAll(RegExp(r'\.part$'), ''))) {
        try {
          await e.delete();
        } on FileSystemException {
          // gone
        }
      }
    }
  }
}

/// A staged RAW held for reading: [release] it when done (twice is harmless).
class StagedRaw {
  final String path;
  final RawStaging _s;
  bool _released = false;
  StagedRaw._(this.path, this._s);

  void release() {
    if (_released) return;
    _released = true;
    _s._release(path);
  }
}
