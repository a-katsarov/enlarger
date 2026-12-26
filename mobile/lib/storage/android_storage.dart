// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The Android side of storage, through the app's own method channel (android/app/src/main/kotlin/.../
// StorageChannel.kt):
//   * the card (or any USB drive / SD card folder with DCIM) through the Storage Access Framework: the user
//     picks the drive's root once (ACTION_OPEN_DOCUMENT_TREE), the permission is persisted and the tree
//     URI remembered;
//   * storage volume and USB events, so the app knows when the card comes and goes;
//   * the library's prints in Pictures/M-Film through MediaStore (seen by the gallery), and their trash.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'directory_tree.dart';
import 'library.dart';
import 'storage_tree.dart';

/// A storage volume Android knows (the phone's own storage, an SD card, a USB drive).
class StorageVolumeInfo {
  final String? uuid;
  final String description;
  final bool removable;
  final bool primary;

  /// 'mounted', 'mounted_ro', 'unmounted', 'removed', 'checking', …
  final String state;

  const StorageVolumeInfo({this.uuid, required this.description, required this.removable, required this.primary, required this.state});

  bool get mounted => state == 'mounted' || state == 'mounted_ro';

  factory StorageVolumeInfo.fromMap(Map m) => StorageVolumeInfo(
        uuid: m['uuid'] as String?,
        description: '${m['description'] ?? ''}',
        removable: m['removable'] == true,
        primary: m['primary'] == true,
        state: '${m['state'] ?? ''}',
      );
}

/// A tree the user picked (and its persisted permission).
class PickedTree {
  final String uri;
  final String name;
  const PickedTree(this.uri, this.name);
}

/// The app's folders on this device.
class AndroidPaths {
  /// App-private files (settings).
  final String files;

  /// App cache (thumbnails, staged RAWs, prints being developed).
  final String cache;

  /// App-specific external storage (the RAW copies); null if there is none.
  final String? externalFiles;

  /// The shared Pictures folder (prints go to Pictures/M-Film).
  final String pictures;
  final int sdk;
  const AndroidPaths(this.files, this.cache, this.externalFiles, this.pictures, this.sdk);
}

class AndroidStorage {
  static const _ch = MethodChannel('mfilm/storage');
  static const _events = EventChannel('mfilm/storage/events');

  const AndroidStorage();

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw StorageException(e.code, e.message ?? e.code, path: args?['path'] as String?);
    }
  }

  Future<AndroidPaths> paths() async {
    final m = (await _call<Map>('paths'))!;
    return AndroidPaths('${m['files']}', '${m['cache']}', m['externalFiles'] as String?, '${m['pictures']}', (m['sdk'] as num).toInt());
  }

  /// Opens the system's folder picker at the root of [volumeUuid] (or the first removable drive); the
  /// picked tree's permission is persisted. Null if the user backed out.
  Future<PickedTree?> pickTree({String? volumeUuid}) async {
    final m = await _call<Map>('pickTree', {'volume': volumeUuid});
    return m == null ? null : PickedTree('${m['uri']}', '${m['name']}');
  }

  /// The trees whose permission the app holds.
  Future<List<String>> persistedTrees() async => [for (final u in (await _call<List>('persistedTrees')) ?? const []) '$u'];

  Future<void> releaseTree(String uri) => _call('releaseTree', {'uri': uri});

  Future<List<StorageVolumeInfo>> volumes() async =>
      [for (final v in (await _call<List>('volumes')) ?? const []) StorageVolumeInfo.fromMap(v as Map)];

  /// Whether the tree can be read now, its name and whether it has DCIM.
  Future<({bool available, String name, bool hasDcim})> treeInfo(String uri) async {
    final m = (await _call<Map>('treeInfo', {'uri': uri}))!;
    return (available: m['available'] == true, name: '${m['name'] ?? ''}', hasDcim: m['hasDcim'] == true);
  }

  /// Volume and USB events (a drive put in or taken out); each is only a signal to look again.
  Stream<String> get events => _events.receiveBroadcastStream().map((e) => '$e');

  Future<int?> freeBytes(String path) async => (await _call<num>('freeBytes', {'path': path}))?.toInt();

  /// Copies a local JPEG into the shared Pictures/[relDir] through MediaStore (pending until whole),
  /// replacing one of the same name the app made. Returns the file's path.
  /// The roll folders with pictures under [from] (a Pictures/... path).
  Future<List<String>> legacyRolls(String from) async => [for (final d in (await _call<List>('legacyRolls', {'from': from})) ?? const []) '$d'];

  /// Android 11+: one question for the pictures under [from] the app did not make; false if refused.
  Future<bool> askToMove(String from) async => (await _call<bool>('askToMove', {'from': from})) ?? false;

  /// Moves [dir]'s pictures from [from] to [to] (Pictures/... paths).
  Future<({int moved, int left})> moveRoll(String from, String to, String dir) async {
    final m = (await _call<Map>('moveRoll', {'from': from, 'to': to, 'dir': dir}))!;
    return (moved: (m['moved'] as num).toInt(), left: (m['left'] as num).toInt());
  }

  Future<String> publishImage(String relDir, String name, String src) async =>
      (await _call<String>('publishImage', {'dir': relDir, 'name': name, 'src': src}))!;

  /// Moves the images in Pictures/[relDir] ([deep]: and in the folders in it) to the gallery's trash (Android 11+;
  /// the system asks the user for files the app did not make), or deletes them on older systems.
  Future<({int trashed, int deleted, bool declined})> trashImages(String relDir, {required bool deep}) async {
    final m = (await _call<Map>('trashImages', {'dir': relDir, 'deep': deep}))!;
    return (trashed: (m['trashed'] as num).toInt(), deleted: (m['deleted'] as num).toInt(), declined: m['declined'] == true);
  }

  /// Whether the app may read images it did not make (READ_MEDIA_IMAGES); asks if [request].
  Future<bool> mediaPermission({bool request = false}) async => (await _call<bool>('mediaPermission', {'request': request})) ?? false;

  // ---------------------------------------------------------------- the SAF tree's files

  Future<List<StorageEntry>> list(String uri, String path) async {
    final l = (await _call<List>('list', {'uri': uri, 'path': path})) ?? const [];
    return [
      for (final e in l.cast<Map>())
        StorageEntry(
          name: '${e['name']}',
          isDir: e['dir'] == true,
          size: (e['size'] as num?)?.toInt() ?? 0,
          modified: (e['mtime'] as num?) != null && (e['mtime'] as num) > 0
              ? DateTime.fromMillisecondsSinceEpoch((e['mtime'] as num).toInt())
              : null,
        ),
    ];
  }

  Future<Uint8List> read(String uri, String path, int offset, int? length) async =>
      (await _call<Uint8List>('read', {'uri': uri, 'path': path, 'offset': offset, 'length': length ?? -1}))!;

  Future<void> write(String uri, String path, List<int> bytes, bool append) =>
      _call('write', {'uri': uri, 'path': path, 'bytes': Uint8List.fromList(bytes), 'append': append});

  Future<void> replace(String uri, String path, List<int> bytes) =>
      _call('replace', {'uri': uri, 'path': path, 'bytes': Uint8List.fromList(bytes)});

  Future<void> delete(String uri, String path) => _call('delete', {'uri': uri, 'path': path});

  Future<bool> removeEmptyDir(String uri, String path) async =>
      (await _call<bool>('removeEmptyDir', {'uri': uri, 'path': path})) ?? false;

  Future<int> copyToLocal(String uri, String path, String dest) async =>
      ((await _call<num>('copyToLocal', {'uri': uri, 'path': path, 'dest': dest})) ?? 0).toInt();
}

/// The card (any picked folder with DCIM: an SD card in a USB reader or in the phone, a USB drive with a
/// copy of a card) through the Storage Access Framework.
class SafTree implements StorageTree {
  final AndroidStorage storage;
  final String uri;
  final String name;

  SafTree(this.storage, this.uri, {this.name = ''});

  @override
  String get id => uri;
  /// Empty when the system gave no name: the UI then calls it “Card”.
  @override
  String get displayName => name;

  /// FAT/exFAT: names are looked up regardless of case (the Kotlin side does the same).
  @override
  bool get caseInsensitive => true;

  @override
  String? localPath(String path) => null;

  @override
  Future<List<StorageEntry>> list(String dir) => storage.list(uri, dir);

  @override
  Future<Uint8List> read(String path, {int offset = 0, int? length}) => storage.read(uri, path, offset, length);

  @override
  Future<void> write(String path, List<int> bytes, {bool append = false}) => storage.write(uri, path, bytes, append);

  @override
  Future<void> replace(String path, List<int> bytes) => storage.replace(uri, path, bytes);

  @override
  Future<void> delete(String path) => storage.delete(uri, path);

  @override
  Future<bool> removeEmptyDir(String path) => storage.removeEmptyDir(uri, path);

  @override
  Future<void> copyToLocal(String path, String localDest, {void Function(int copied)? onBytes}) async {
    final n = await storage.copyToLocal(uri, path, localDest);
    onBytes?.call(n);
  }

  @override
  Future<bool> isAvailable() async {
    try {
      return (await storage.treeInfo(uri)).available;
    } on StorageException {
      return false;
    }
  }
}

/// The library on Android: prints in Pictures/M-Film (MediaStore, in the gallery), RAW copies in the
/// app-specific external storage, M-Film/NNN-YYYY-MM-DD/RAW/.
class AndroidLibrary extends RollLibrary {
  final AndroidStorage storage;
  final AndroidPaths paths;
  @override
  final DirectoryTree prints;
  @override
  final DirectoryTree raws;

  /// The folder under Pictures (the owner's decision of 12.12.2026; before, M-Film: [legacyFolder]).
  static const folder = 'Enlarger';

  /// Where the prints were before: their rolls are offered to be moved (legacyRolls, moveLegacyRoll).
  static const legacyFolder = 'M-Film';

  /// The RAW copies stay in the app's own storage, in its M-Film folder (nothing to move there).
  static const rawFolder = 'M-Film';

  AndroidLibrary(this.storage, this.paths)
      : prints = DirectoryTree('${paths.pictures}/$folder'),
        raws = DirectoryTree('${paths.externalFiles ?? paths.files}/$rawFolder');

  @override
  String get legacyDisplayPath => 'Pictures/$legacyFolder';

  @override
  Future<List<String>> legacyRolls() async {
    try {
      return await storage.legacyRolls('Pictures/$legacyFolder');
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> askToMoveLegacy() async {
    try {
      return await storage.askToMove('Pictures/$legacyFolder');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<({int moved, int left})> moveLegacyRoll(String dirName) =>
      storage.moveRoll('Pictures/$legacyFolder', 'Pictures/$folder', dirName);

  @override
  String get displayPath => 'Pictures/$folder';
  @override
  bool get printsInGallery => true;
  @override
  bool get rawDeleteIsPermanent => true;

  @override
  Future<String> publishPrint(String dir, String jpgName, String developedPath) async {
    // copied through MediaStore; the engine's file is removed by the develop queue
    return storage.publishImage('Pictures/$folder/$dir', jpgName, developedPath);
  }

  @override
  Future<LibraryTrashResult> trashRoll(String dirName, {required bool rawOnly, bool flatOnly = false}) async {
    var trashed = 0, deleted = 0, declined = false, raw = 0;
    if (!rawOnly) {
      final r = await storage.trashImages('Pictures/$folder/$dirName', deep: !flatOnly);
      trashed = r.trashed;
      deleted = r.deleted;
      declined = r.declined;
      if (declined) return LibraryTrashResult(declined: true);
    }
    final rawDir = Directory('${raws.root.path}/$dirName/RAW');
    if (await rawDir.exists()) {
      raw = await rawDir.list().length;
      await rawDir.delete(recursive: true);
      // the roll's folder in the app's storage, if nothing else is left in it
      try {
        await rawDir.parent.delete();
      } on FileSystemException {
        // something else is still there
      }
    }
    return LibraryTrashResult(printsTrashed: trashed, printsDeleted: deleted, rawDeleted: raw);
  }

  @override
  Future<int?> freeBytes() => storage.freeBytes(paths.pictures);

  /// READ_MEDIA_IMAGES (13+) / READ_EXTERNAL_STORAGE: the prints in Pictures/Enlarger made before the app was
  /// installed again are not the app's own any more.
  @override
  Future<void> askToRead() async {
    try {
      await storage.mediaPermission(request: true);
    } catch (_) {
      // refused or not there: the app's own prints are read all the same
    }
  }
}
