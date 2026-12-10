// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Cached lookups in a StorageTree for one pass of the domain logic (a scan, a delete plan): each folder is
// listed once, so a card behind SAF is asked once per folder rather than once per file.
import 'storage_tree.dart';

class TreeIndex {
  final StorageTree tree;
  final Map<String, Future<List<StorageEntry>>> _lists = {};

  TreeIndex(this.tree);

  /// The folder's entries (cached).
  Future<List<StorageEntry>> list(String dir) => _lists.putIfAbsent(dir, () => tree.list(dir));

  /// Forget what was listed (after writing to the tree).
  void clear() => _lists.clear();

  /// The entry at [path], or null. A lookup by name falls back to any case on a case-insensitive tree.
  Future<StorageEntry?> stat(String path) async {
    if (path.isEmpty || !TreePath.isClean(path)) return null;
    final dir = TreePath.parent(path), name = TreePath.name(path);
    if (dir.isNotEmpty && !await isDir(dir)) return null;
    final entries = await list(dir);
    for (final e in entries) {
      if (e.name == name) return e;
    }
    if (tree.caseInsensitive) {
      final low = name.toLowerCase();
      for (final e in entries) {
        if (e.name.toLowerCase() == low) return e;
      }
    }
    return null;
  }

  /// The path as the tree stores it (its own case), or null if it is not there.
  Future<String?> actual(String path) async {
    if (path.isEmpty) return '';
    final e = await stat(path);
    if (e == null) return null;
    final dir = TreePath.parent(path);
    final parent = dir.isEmpty ? '' : await actual(dir);
    return parent == null ? null : TreePath.join(parent, e.name);
  }

  Future<bool> exists(String path) async => path.isEmpty || await stat(path) != null;

  Future<bool> isFile(String path) async => (await stat(path))?.isFile ?? false;

  Future<bool> isDir(String path) async => path.isEmpty || ((await stat(path))?.isDir ?? false);

  /// Size of a file, or null if it is not a file.
  Future<int?> size(String path) async {
    final e = await stat(path);
    return (e != null && e.isFile) ? e.size : null;
  }

  /// Python's develop.same_file: both are there with the same size.
  Future<bool> sameSize(String a, TreeIndex other, String b) async {
    final sa = await size(a);
    if (sa == null) return false;
    return sa == await other.size(b);
  }

  /// Names in [dir] matching [pattern] (case as stored, matched case-sensitively as Python's glob),
  /// files or folders as asked, sorted.
  Future<List<String>> names(String dir, RegExp pattern, {bool? dirs}) async {
    final out = <String>[];
    for (final e in await list(dir)) {
      if (dirs != null && e.isDir != dirs) continue;
      if (pattern.hasMatch(e.name)) out.add(e.name);
    }
    out.sort();
    return out;
  }
}
