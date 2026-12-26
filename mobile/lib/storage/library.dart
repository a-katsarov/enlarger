// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The local library: the developed rolls on the phone, in folders NNN-YYYY-MM-DD as on the desktop
// (develop.roll_dir): the prints of each film in a folder of their own in it (domain/print_dirs.dart),
// NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-portra400/IMG_8893.jpg, and with “Keep a copy” the RAW copies and the roll's log
// in NNN-YYYY-MM-DD/RAW/.
//
// On the desktop both live in one folder (~/Photos/M-Film). On Android they are split, each keeping the
// same folder structure:
//   * prints: Pictures/M-Film/NNN-YYYY-MM-DD/ (shared storage, written through MediaStore so the gallery
//     shows them; read back as plain files);
//   * RAW copies: <app-specific external storage>/M-Film/NNN-YYYY-MM-DD/RAW/ (no permission needed, but
//     removed with the app).
// DirectoryLibrary is the desktop's one-folder layout (tests, and any platform with a plain folder).
import 'dart:io';

import 'directory_tree.dart';

/// What happened when a roll was taken off the phone.
class LibraryTrashResult {
  /// Prints moved to the system's trash (MediaStore trash on Android 11+): they can be restored.
  final int printsTrashed;

  /// Prints deleted outright (no trash on this system).
  final int printsDeleted;

  /// RAW copies and logs deleted outright (app-specific storage has no trash).
  final int rawDeleted;

  /// The user declined the system's confirmation (Android asks before trashing files the app did not
  /// make itself, e.g. after reinstalling).
  final bool declined;

  const LibraryTrashResult({this.printsTrashed = 0, this.printsDeleted = 0, this.rawDeleted = 0, this.declined = false});

  @override
  String toString() =>
      'LibraryTrashResult(trashed $printsTrashed, deleted $printsDeleted, raw $rawDeleted${declined ? ', declined' : ''})';
}

abstract class RollLibrary {
  /// The prints' root: `NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-FILM/FRAME.jpg`.
  DirectoryTree get prints;

  /// The RAW copies' root: `NNN-YYYY-MM-DD/RAW/FRAME.CR2` and the roll's log(s).
  DirectoryTree get raws;

  /// Where the prints go, to show.
  String get displayPath;

  /// The prints go to the shared gallery (and through its trash when deleted).
  bool get printsInGallery;

  /// RAW copies cannot be restored once deleted (the UI should say so in its confirmation).
  bool get rawDeleteIsPermanent;

  /// Puts a developed print in place as [dir]/[jpgName] ([dir]: its folder in [prints]), replacing one already
  /// there; the print appears whole or not at all. [developedPath] is a local file the engine wrote; it is moved
  /// or copied (and then removed).
  Future<String> publishPrint(String dir, String jpgName, String developedPath);

  /// Takes a roll off the phone: only its RAW copies (RAW/), or the whole roll (RAW/ and the prints of every
  /// version). With [dirName] the folder of one version of the prints (NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-FILM), that
  /// version; [flatOnly]: only the prints right in the folder, not the versions beside them. Never touches the
  /// card.
  Future<LibraryTrashResult> trashRoll(String dirName, {required bool rawOnly, bool flatOnly = false});

  /// Free space where the prints go, if known.
  Future<int?> freeBytes();

  /// Where the prints were before (Pictures/M-Film), to show; '' when there is no older place.
  String get legacyDisplayPath => '';

  /// The rolls whose prints are still in the older place (NNN-YYYY-MM-DD).
  Future<List<String>> legacyRolls() async => const [];

  /// Asks the user once (where the system wants it) to move prints this install did not make itself; false
  /// when they said no.
  Future<bool> askToMoveLegacy() async => true;

  /// Moves one roll's prints from the older place into the new one, without losing any: a print whose name
  /// is taken there, or that may not be moved, stays where it was.
  Future<({int moved, int left})> moveLegacyRoll(String dirName) async => (moved: 0, left: 0);

  /// Asks (once, where the system wants it) to read prints this install did not make itself, e.g. after the
  /// app was installed again: the rolls on the phone with only their prints are read from them.
  Future<void> askToRead() async {}

  /// Absolute path of a print.
  String printPath(String dirName, String jpgName) => '${prints.root.path}/$dirName/$jpgName';

  /// Absolute path of a RAW copy (develop.kept_raw).
  String rawPath(String dirName, String rawName) => '${raws.root.path}/$dirName/RAW/$rawName';
}

/// Moves a file to the desktop's trash, if the platform has one; returns false if it could not.
typedef Trasher = Future<bool> Function(String path);

/// The desktop layout: prints and RAW copies in one folder.
class DirectoryLibrary extends RollLibrary {
  final DirectoryTree _tree;
  final Trasher? trasher;

  /// Free space of a path, if the platform can tell.
  final Future<int?> Function(String path)? freeSpace;

  /// An older place of the prints, whose rolls can be moved here (tests of the move to Pictures/Enlarger).
  final String? legacy;

  DirectoryLibrary(String outPath, {this.trasher, this.freeSpace, this.legacy}) : _tree = DirectoryTree(outPath);

  @override
  String get legacyDisplayPath => legacy ?? '';

  @override
  Future<List<String>> legacyRolls() async {
    final l = legacy;
    if (l == null || !await Directory(l).exists()) return const [];
    final out = <String>[];
    await for (final d in Directory(l).list()) {
      final name = d.path.split('/').last;
      if (d is Directory && RegExp(r'^\d{3}-\d{4}-\d{2}-\d{2}(?:-(?:[2-9]|[1-9]\d+))?$').hasMatch(name) && await d.list().any((e) => e is File)) out.add(name);
    }
    return out..sort();
  }

  @override
  Future<({int moved, int left})> moveLegacyRoll(String dirName) async {
    final from = Directory('$legacy/$dirName');
    final to = Directory('${_tree.root.path}/$dirName');
    await to.create(recursive: true);
    var moved = 0, left = 0;
    await for (final f in from.list()) {
      if (f is! File) continue;
      final dst = File('${to.path}/${f.path.split('/').last}');
      if (await dst.exists()) {
        left++;
        continue;
      }
      await f.rename(dst.path);
      moved++;
    }
    if (await from.list().isEmpty) await from.delete();
    return (moved: moved, left: left);
  }

  @override
  DirectoryTree get prints => _tree;
  @override
  DirectoryTree get raws => _tree;
  @override
  String get displayPath => _tree.root.path;
  @override
  bool get printsInGallery => false;
  @override
  bool get rawDeleteIsPermanent => trasher == null;

  @override
  Future<String> publishPrint(String dir, String jpgName, String developedPath) async {
    final folder = Directory('${_tree.root.path}/$dir');
    await folder.create(recursive: true);
    final dst = '${folder.path}/$jpgName';
    final src = File(developedPath);
    try {
      await src.rename(dst);
    } on FileSystemException {
      // another file system: copied beside it (as develop.py's .part), then renamed into place
      final stem = jpgName.contains('.') ? jpgName.substring(0, jpgName.lastIndexOf('.')) : jpgName;
      final tmp = '${folder.path}/$stem.part';
      await src.copy(tmp);
      await File(tmp).rename(dst);
      await src.delete();
    }
    return dst;
  }

  @override
  Future<LibraryTrashResult> trashRoll(String dirName, {required bool rawOnly, bool flatOnly = false}) async {
    final d = Directory('${_tree.root.path}/$dirName');
    bool isJpg(FileSystemEntity e) => e is File && e.path.toLowerCase().endsWith('.jpg');
    if (flatOnly) {
      var trashed = 0, deleted = 0;
      for (final f in await d.list().where(isJpg).toList()) {
        if (trasher != null && await trasher!(f.path)) {
          trashed++;
        } else {
          await f.delete();
          deleted++;
        }
      }
      return LibraryTrashResult(printsTrashed: trashed, printsDeleted: deleted);
    }
    final raw = Directory('${d.path}/RAW');
    final target = rawOnly ? raw : d;
    if (!await target.exists()) return const LibraryTrashResult();
    var rawFiles = 0, prints = 0;
    if (await raw.exists()) rawFiles = await raw.list().where((e) => e is File).length;
    if (!rawOnly) {
      prints = await d.list(recursive: true).where((e) => isJpg(e) && !e.path.startsWith('${raw.path}/')).length;
    }
    if (trasher != null && await trasher!(target.path)) {
      return LibraryTrashResult(printsTrashed: prints, rawDeleted: 0);
    }
    await target.delete(recursive: true);
    return LibraryTrashResult(printsDeleted: prints, rawDeleted: rawFiles);
  }

  @override
  Future<int?> freeBytes() async => freeSpace == null ? null : freeSpace!(_tree.root.path);
}
