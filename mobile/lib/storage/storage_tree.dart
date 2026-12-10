// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A browsable file tree: the camera's card (SAF on Android, a plain folder in tests and on desktops) or a
// folder of the local library. Paths are relative to the tree's root, '/'-separated, without a leading '/'
// ('' is the root itself), e.g. 'DCIM/100CANON/ROLL_001.TXT'.
import 'dart:typed_data';

/// One file or folder in a [StorageTree] listing.
class StorageEntry {
  final String name;
  final bool isDir;

  /// A symbolic link (only plain folders have them). Links are never deleted or written through.
  final bool isLink;
  final int size;
  final DateTime? modified;

  const StorageEntry({
    required this.name,
    required this.isDir,
    this.isLink = false,
    this.size = 0,
    this.modified,
  });

  bool get isFile => !isDir;

  @override
  String toString() => '${isDir ? 'd' : 'f'} $name $size';
}

/// Raised by a [StorageTree] when the storage refuses or is gone. [code] is a short machine id
/// ('not_found', 'gone', 'denied', 'io'); [message] the platform's own text.
class StorageException implements Exception {
  final String code;
  final String message;
  final String? path;
  const StorageException(this.code, this.message, {this.path});

  @override
  String toString() => 'StorageException($code${path != null ? ', $path' : ''}): $message';
}

/// A file tree the domain reads (and, for a card, writes) through. Implementations: [DirectoryTree]
/// (dart:io) and SafTree (Android Storage Access Framework).
abstract class StorageTree {
  /// A stable id of the tree (a folder's absolute path, a SAF tree URI).
  String get id;

  /// A short name to show (the card's volume label, a folder's name).
  String get displayName;

  /// FAT/exFAT cards look names up regardless of case (as Linux's vfat does for develop.py). Listings
  /// keep the case as stored; only lookups by name fall back to a case-insensitive match.
  bool get caseInsensitive;

  /// The local file behind [path], if the tree is a local folder (the developing engine needs local
  /// files); null for a card behind SAF.
  String? localPath(String path);

  /// The folder's entries; empty if it does not exist or is not a folder.
  Future<List<StorageEntry>> list(String dir);

  /// Bytes of a file: all of it, or [length] bytes from [offset] (fewer at its end).
  Future<Uint8List> read(String path, {int offset = 0, int? length});

  /// Writes a file, creating it (not its folders) if needed: replacing its content, or appending.
  Future<void> write(String path, List<int> bytes, {bool append = false});

  /// Replaces a file's content as safely as the storage allows: written beside it and renamed over it
  /// where renaming over a file works, else written beside it as a backup first.
  Future<void> replace(String path, List<int> bytes);

  /// Deletes one file (never a folder, never through a link).
  Future<void> delete(String path);

  /// Removes a folder if it is empty; false if it was not removed.
  Future<bool> removeEmptyDir(String path);

  /// Copies a file to a local path (written whole; the caller renames it into place).
  /// [onBytes] gets the bytes copied so far.
  Future<void> copyToLocal(String path, String localDest, {void Function(int copied)? onBytes});

  /// The tree can be read right now (the card is in its reader and the permission holds).
  Future<bool> isAvailable();
}

/// Path helpers for tree-relative paths.
class TreePath {
  TreePath._();

  static String join(String a, String b) => a.isEmpty ? b : (b.isEmpty ? a : '$a/$b');

  static String joinAll(List<String> parts) => parts.where((p) => p.isNotEmpty).join('/');

  static String parent(String p) {
    final i = p.lastIndexOf('/');
    return i < 0 ? '' : p.substring(0, i);
  }

  static String name(String p) {
    final i = p.lastIndexOf('/');
    return i < 0 ? p : p.substring(i + 1);
  }

  /// The name without its last suffix, as Python's Path.stem ('IMG_1.CR2' -> 'IMG_1', '.x' -> '.x').
  static String stem(String p) {
    final n = name(p);
    final i = n.lastIndexOf('.');
    return i <= 0 ? n : n.substring(0, i);
  }

  /// The last suffix with its dot, as Python's Path.suffix ('IMG_1.CR2' -> '.CR2').
  static String suffix(String p) {
    final n = name(p);
    final i = n.lastIndexOf('.');
    return (i <= 0 || i == n.length - 1) ? '' : n.substring(i);
  }

  /// The path with another suffix, as Python's Path.with_suffix.
  static String withSuffix(String p, String suffix) {
    final s = TreePath.suffix(p);
    return p.substring(0, p.length - s.length) + suffix;
  }

  /// True when the path stays inside the tree: no '..', '.', empty or absolute parts.
  static bool isClean(String p) {
    if (p.isEmpty) return true;
    if (p.startsWith('/') || p.contains('\\')) return false;
    for (final part in p.split('/')) {
      if (part.isEmpty || part == '.' || part == '..') return false;
    }
    return true;
  }

  /// Python sorts paths part by part; with one depth that is the same as comparing the parts in turn.
  static int compare(String a, String b) {
    final pa = a.split('/'), pb = b.split('/');
    for (var i = 0; i < pa.length && i < pb.length; i++) {
      final c = pa[i].compareTo(pb[i]);
      if (c != 0) return c;
    }
    return pa.length.compareTo(pb.length);
  }
}

/// A short stable hex name for a string (two 32-bit FNV-1a hashes): cache file names.
String stableHash(String s) {
  var a = 0x811c9dc5, b = 0x01000193 ^ 0x5bd1e995;
  for (final c in s.codeUnits) {
    a = ((a ^ c) * 0x01000193) & 0xFFFFFFFF;
    b = ((b ^ (c + 0x9e)) * 0x01000193) & 0xFFFFFFFF;
  }
  return a.toRadixString(16).padLeft(8, '0') + b.toRadixString(16).padLeft(8, '0');
}
