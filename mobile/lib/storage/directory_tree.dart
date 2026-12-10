// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A StorageTree over a plain local folder (dart:io): the local library, and a card in tests or wherever
// the card is mounted as a folder.
import 'dart:io';
import 'dart:typed_data';

import 'storage_tree.dart';

class DirectoryTree implements StorageTree {
  final Directory root;
  @override
  final bool caseInsensitive;

  DirectoryTree(String rootPath, {this.caseInsensitive = false}) : root = Directory(rootPath);

  @override
  String get id => root.absolute.path;

  @override
  String get displayName {
    final parts = root.absolute.path.split(Platform.pathSeparator).where((p) => p.isNotEmpty);
    return parts.isEmpty ? '/' : parts.last;
  }

  String _abs(String path) {
    if (!TreePath.isClean(path)) {
      throw StorageException('denied', 'path outside the tree', path: path);
    }
    return path.isEmpty ? root.path : '${root.path}/$path';
  }

  @override
  String? localPath(String path) => _abs(path);

  @override
  Future<List<StorageEntry>> list(String dir) async {
    final d = Directory(_abs(dir));
    if (!await d.exists()) return const [];
    final out = <StorageEntry>[];
    try {
      await for (final e in d.list(followLinks: false)) {
        final name = e.path.substring(e.path.lastIndexOf('/') + 1);
        final link = e is Link;
        // a link counts as what it points at (as Python's exists/is_dir follow links), but is marked
        FileStat st;
        try {
          st = await FileStat.stat(e.path);
        } on FileSystemException {
          continue;
        }
        if (st.type == FileSystemEntityType.notFound) continue;
        out.add(StorageEntry(
          name: name,
          isDir: st.type == FileSystemEntityType.directory,
          isLink: link,
          size: st.type == FileSystemEntityType.file ? st.size : 0,
          modified: st.modified,
        ));
      }
    } on FileSystemException catch (e) {
      throw StorageException('io', e.message, path: dir);
    }
    return out;
  }

  @override
  Future<Uint8List> read(String path, {int offset = 0, int? length}) async {
    final f = File(_abs(path));
    try {
      if (offset == 0 && length == null) return await f.readAsBytes();
      final raf = await f.open();
      try {
        await raf.setPosition(offset);
        final n = length ?? (await raf.length() - offset);
        return await raf.read(n < 0 ? 0 : n);
      } finally {
        await raf.close();
      }
    } on FileSystemException catch (e) {
      throw StorageException(e.osError?.errorCode == 2 ? 'not_found' : 'io', e.message, path: path);
    }
  }

  @override
  Future<void> write(String path, List<int> bytes, {bool append = false}) async {
    final f = File(_abs(path));
    if (await FileSystemEntity.isLink(f.path)) {
      throw StorageException('denied', 'a link', path: path);
    }
    try {
      final raf = await f.open(mode: append ? FileMode.append : FileMode.write);
      try {
        await raf.writeFrom(bytes);
        await raf.flush();
      } finally {
        await raf.close();
      }
    } on FileSystemException catch (e) {
      throw StorageException('io', e.message, path: path);
    }
  }

  @override
  Future<void> replace(String path, List<int> bytes) async {
    // as gui_api.rewind: beside it as NAME.tmp, flushed, then renamed over it
    final dst = File(_abs(path));
    final tmp = File('${dst.path}.tmp');
    try {
      final raf = await tmp.open(mode: FileMode.write);
      try {
        await raf.writeFrom(bytes);
        await raf.flush();
      } finally {
        await raf.close();
      }
      await tmp.rename(dst.path);
    } on FileSystemException catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } on FileSystemException {
        // already gone
      }
      throw StorageException('io', e.message, path: path);
    }
  }

  @override
  Future<void> delete(String path) async {
    final p = _abs(path);
    final type = await FileSystemEntity.type(p, followLinks: false);
    if (type != FileSystemEntityType.file) {
      throw StorageException(type == FileSystemEntityType.notFound ? 'not_found' : 'denied', 'not a file', path: path);
    }
    try {
      await File(p).delete();
    } on FileSystemException catch (e) {
      throw StorageException('io', e.message, path: path);
    }
  }

  @override
  Future<bool> removeEmptyDir(String path) async {
    final p = _abs(path);
    if (await FileSystemEntity.type(p, followLinks: false) != FileSystemEntityType.directory) return false;
    final d = Directory(p);
    try {
      if (!await d.list().isEmpty) return false;
      await d.delete();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<void> copyToLocal(String path, String localDest, {void Function(int copied)? onBytes}) async {
    final src = File(_abs(path));
    final dst = File(localDest);
    try {
      await dst.parent.create(recursive: true);
      final out = await dst.open(mode: FileMode.write);
      var done = 0;
      try {
        await for (final chunk in src.openRead()) {
          await out.writeFrom(chunk);
          done += chunk.length;
          onBytes?.call(done);
        }
        await out.flush();
      } finally {
        await out.close();
      }
      // keep the RAW's time, as shutil.copy2 does (the developed JPEG's fallback date comes from it)
      try {
        await dst.setLastModified(await src.lastModified());
      } on FileSystemException {
        // not every storage takes it
      }
    } on FileSystemException catch (e) {
      throw StorageException('io', e.message, path: path);
    }
  }

  @override
  Future<bool> isAvailable() => root.exists();
}
