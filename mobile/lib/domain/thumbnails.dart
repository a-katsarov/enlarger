// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Small pictures of frames (the JPEG the camera embedded in each RAW) and of prints, kept in a cache
// (gui_api.thumb). A RAW copied to the phone is read through the engine (DarkroomEngine.embeddedJpeg); a
// RAW still on the card is read in part: only its header and the embedded JPEG (a few MB, not 25) are
// read through the card's tree, which over a USB reader is much faster than copying the RAW first. If that
// fails, the RAW is staged locally and read through the engine.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../engine/engine.dart';
import '../storage/raw_staging.dart';
import '../storage/storage_tree.dart';
import '../storage/tree_index.dart';
import 'cr2_header.dart';
import 'models.dart';

/// Makes a thumbnail: the JPEG scaled so its longer side is [size], turned upright by EXIF [orientation].
/// Returns the encoded picture and its file extension ('png', 'jpg').
typedef ThumbEncoder = Future<(Uint8List, String)> Function(Uint8List jpeg, int orientation, int size);

/// For tests and where no scaling is wanted: the JPEG as it is.
Future<(Uint8List, String)> passthroughEncoder(Uint8List jpeg, int orientation, int size) async => (jpeg, 'jpg');

class ThumbnailCache {
  final Directory dir;
  final DarkroomEngine engine;
  final ThumbEncoder encoder;
  final RawStaging? staging;

  /// Card listings, so each thumbnail does not list its folder again; [invalidate] after a rescan.
  final Map<String, TreeIndex> _cards = {};

  ThumbnailCache({required this.dir, required this.engine, required this.encoder, this.staging});

  void invalidate() => _cards.clear();

  /// Shutter speed and ISO by file (see [shot]); null where the file has none.
  final Map<String, ShotInfo?> _shots = {};

  /// Thumbnails being made, by file: [shot] waits for one rather than read the header a second time.
  final Map<String, Future<void>> _making = {};

  /// The longer side of a thumbnail by default (gui_api THUMB).
  static const defaultSize = 480;

  /// A thumbnail of a frame's RAW, or of a print (a local .jpg), as a cached local file; null if the file
  /// has no picture. [card] is needed for a [CardFile].
  Future<File?> thumb(FileRef ref, {StorageTree? card, int size = defaultSize}) async {
    if (ref is CardFile && card == null) throw ArgumentError('a card file needs its card');
    final f = await _identify(ref, card);
    if (f == null) return null;
    final (:id, :bytes, :mtime) = f;
    final key = stableHash('$id|$bytes|$mtime|$size');
    for (final ext in const ['png', 'jpg']) {
      final f = File('${dir.path}/$key.$ext');
      if (await f.exists()) return f;
    }
    final file = stableHash('$id|$bytes|$mtime');
    final made = _make(ref, card, bytes, key, size, file);
    _making[file] = made;
    try {
      return await made;
    } finally {
      if (identical(_making[file], made)) _making.remove(file);
    }
  }

  /// The file's identity for the cache: where it is, its size and time; null if it is not there.
  Future<({String id, int bytes, int mtime})?> _identify(FileRef ref, StorageTree? card) async {
    switch (ref) {
      case CardFile(:final path):
        if (card == null) return null;
        final idx = _cards.putIfAbsent(card.id, () => TreeIndex(card));
        final e = await idx.stat(path);
        if (e == null || e.isDir) return null;
        return (id: '${card.id}|$path', bytes: e.size, mtime: (e.modified?.millisecondsSinceEpoch ?? 0) ~/ 1000);
      case LocalFile(:final path):
        final st = await FileStat.stat(path);
        if (st.type != FileSystemEntityType.file) return null;
        return (id: path, bytes: st.size, mtime: st.modified.millisecondsSinceEpoch ~/ 1000);
    }
  }

  Future<File?> _make(FileRef ref, StorageTree? card, int bytes, String key, int size, String file) async {
    final (jpeg, orient) = await _picture(ref, card, bytes, file);
    if (jpeg == null) return null;
    final (data, ext) = await encoder(jpeg, orient, size);
    await dir.create(recursive: true);
    final out = File('${dir.path}/$key.$ext');
    final tmp = File('${out.path}.part');
    await tmp.writeAsBytes(data, flush: true);
    await tmp.rename(out.path);
    return out;
  }

  Future<(Uint8List?, int)> _picture(FileRef ref, StorageTree? card, int size, String file) async {
    final lower = ref.path.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
      // a print (or a camera JPEG): upright already
      final data = ref is LocalFile ? await File(ref.path).readAsBytes() : await card!.read(ref.path);
      return (data, 1);
    }
    switch (ref) {
      case LocalFile(:final path):
        return _viaEngine(path, file);
      case CardFile(:final path):
        try {
          final head = await card!.read(path, length: Cr2Header.headBytes);
          await _remember(file, Cr2Header.shot(head));
          final h = Cr2Header.parse(head);
          if (h != null && h.jpegOffset + h.jpegLength <= size) {
            final data = await card.read(path, offset: h.jpegOffset, length: h.jpegLength);
            if (Cr2Header.isJpeg(data)) return (data, h.orientation);
          }
        } on StorageException {
          // try the whole file below
        }
        if (staging == null) return (null, 1);
        final staged = await staging!.lease(card!, path, size);
        try {
          return await _viaEngine(staged.path, file);
        } finally {
          staged.release();
        }
    }
  }

  Future<(Uint8List?, int)> _viaEngine(String path, String file) async {
    final data = await engine.embeddedJpeg(path);
    var orient = 1;
    try {
      final raf = await File(path).open();
      try {
        final head = await raf.read(Cr2Header.headBytes);
        await _remember(file, Cr2Header.shot(head));
        final h = Cr2Header.parse(head);
        if (h != null) orient = h.orientation;
      } finally {
        await raf.close();
      }
    } on FileSystemException {
      // upright then
    }
    return (data, orient);
  }

  File _shotFile(String file) => File('${dir.path}/$file.shot');

  Future<void> _remember(String file, ShotInfo? s) async {
    _shots[file] = s;
    try {
      await dir.create(recursive: true);
      await _shotFile(file).writeAsString(jsonEncode(s?.toJson() ?? const {}));
    } on FileSystemException {
      // kept in memory only
    }
  }

  /// A RAW's shutter speed and ISO (the caption under its print). Learnt from the header the thumbnail is
  /// made from and kept beside it; read from the header (the first 64 KB) only when there is no thumbnail
  /// being made to learn it from. Null for a print or a file without them.
  Future<ShotInfo?> shot(FileRef ref, {StorageTree? card}) async {
    final lower = ref.path.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return null;
    final f = await _identify(ref, card);
    if (f == null) return null;
    final file = stableHash('${f.id}|${f.bytes}|${f.mtime}');
    if (_shots.containsKey(file)) return _shots[file];
    final making = _making[file];
    if (making != null) {
      try {
        await making;
      } catch (_) {
        // read below
      }
      if (_shots.containsKey(file)) return _shots[file];
    }
    try {
      final saved = _shotFile(file);
      if (await saved.exists()) {
        return _shots[file] = ShotInfo.fromJson(jsonDecode(await saved.readAsString()));
      }
    } on Object {
      // read it again
    }
    try {
      final Uint8List head;
      switch (ref) {
        case CardFile(:final path):
          head = await card!.read(path, length: Cr2Header.headBytes);
        case LocalFile(:final path):
          final raf = await File(path).open();
          try {
            head = await raf.read(Cr2Header.headBytes);
          } finally {
            await raf.close();
          }
      }
      final s = Cr2Header.shot(head);
      await _remember(file, s);
      return s;
    } on Object {
      return null;
    }
  }

  /// Removes cached files older than [age] (main.js prunes its previews after three days).
  Future<void> prune(Duration age) async {
    if (!await dir.exists()) return;
    final old = DateTime.now().subtract(age);
    await for (final e in dir.list()) {
      if (e is File && (await e.lastModified()).isBefore(old)) {
        try {
          await e.delete();
        } on FileSystemException {
          // in use
        }
      }
    }
  }
}
