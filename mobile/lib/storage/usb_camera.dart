// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A camera on a USB cable as a source, read only (the Darkrooms PRD: “Camera by cable”). The rolls are read
// and developed from it as from a card; rewinding, putting a roll back and deleting stay with the card.
//
// The platform's part is behind [CameraAccess]:
//   * Android: USB OTG, PTP through the USB Host API. Android's own android.mtp.MtpDevice speaks PTP (MTP is
//     built on it), so the Kotlin side (CameraChannel.kt) finds still-image devices (USB class 6), asks for
//     the permission, opens a session and walks the camera's objects; files are read whole or in parts
//     (GetPartialObject) and copied into the app's cache.
//   * iOS: ImageCaptureCore (iOS/iPadOS 13+), not written yet: [NoCameras].
//   * Desktops and tests: [NoCameras] (the desktop has its own: gphoto2/gvfs, WPD, ImageCaptureCore).
//
// Not yet tried with a camera: whether the camera shows the roll's logs (DCIM/*/ROLL_nnn.TXT) over PTP at
// all. Canon's PTP lists the files the camera itself knows; a text file the camera's software wrote may not
// be among them, and without the log there are no rolls.
import 'dart:async';

import 'package:flutter/services.dart';

import 'storage_tree.dart';

/// A camera on the cable.
class CameraInfo {
  /// The platform's id of the device (Android: its USB device name).
  final String id;

  /// What the camera calls itself ('Canon EOS M').
  final String name;
  const CameraInfo(this.id, this.name);

  @override
  bool operator ==(Object other) => other is CameraInfo && other.id == id;
  @override
  int get hashCode => id.hashCode;
}

/// How the app finds cameras on the cable.
abstract class CameraAccess {
  /// The cameras on the cable now.
  Future<List<CameraInfo>> list();

  /// Something changed (a camera plugged in or out).
  Stream<void> get changes;

  /// Opens [camera] as a read-only tree (asking for the permission first); null if it was refused.
  Future<StorageTree?> open(CameraInfo camera);
}

/// No cameras (tests, desktops, iOS for now).
class NoCameras implements CameraAccess {
  const NoCameras();
  @override
  Future<List<CameraInfo>> list() async => const [];
  @override
  Stream<void> get changes => const Stream.empty();
  @override
  Future<StorageTree?> open(CameraInfo camera) async => null;
}

/// Android: PTP cameras through the USB Host API (CameraChannel.kt).
class UsbPtpCameras implements CameraAccess {
  static const _methods = MethodChannel('mfilm/camera');
  static const _events = EventChannel('mfilm/camera/events');

  const UsbPtpCameras();

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _methods.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      throw StorageException(e.code, e.message ?? '');
    }
  }

  @override
  Future<List<CameraInfo>> list() async {
    try {
      final l = await _call<List<Object?>>('list') ?? const [];
      return [
        for (final m in l.whereType<Map<Object?, Object?>>()) CameraInfo('${m['id']}', '${m['name'] ?? ''}'),
      ];
    } on StorageException {
      return const [];
    }
  }

  @override
  Stream<void> get changes => _events.receiveBroadcastStream().map((_) {}).handleError((Object _) {});

  @override
  Future<StorageTree?> open(CameraInfo camera) async {
    final ok = await _call<bool>('open', {'id': camera.id});
    return ok == true ? CameraTree(camera) : null;
  }
}

/// A camera's storage as a read-only tree: DCIM/100CANON/IMG_8893.CR2 as on its card. Every write throws
/// 'readonly'.
class CameraTree implements StorageTree {
  final CameraInfo camera;
  static const _methods = MethodChannel('mfilm/camera');
  CameraTree(this.camera);

  @override
  String get id => 'camera:${camera.id}';
  @override
  String get displayName => camera.name;
  @override
  bool get caseInsensitive => true;
  @override
  String? localPath(String path) => null;

  Future<T?> _call<T>(String method, Map<String, Object?> args) async {
    try {
      return await _methods.invokeMethod<T>(method, {'id': camera.id, ...args});
    } on MissingPluginException {
      throw const StorageException('gone', 'no camera channel');
    } on PlatformException catch (e) {
      throw StorageException(e.code, e.message ?? '', path: args['path'] as String?);
    }
  }

  @override
  Future<List<StorageEntry>> list(String dir) async {
    final l = await _call<List<Object?>>('listDir', {'path': dir}) ?? const [];
    return [
      for (final m in l.whereType<Map<Object?, Object?>>())
        StorageEntry(
          name: '${m['name']}',
          isDir: m['dir'] == true,
          size: (m['size'] as num?)?.toInt() ?? 0,
          modified: m['modified'] is num ? DateTime.fromMillisecondsSinceEpoch((m['modified'] as num).toInt()) : null,
        ),
    ];
  }

  @override
  Future<Uint8List> read(String path, {int offset = 0, int? length}) async =>
      await _call<Uint8List>('read', {'path': path, 'offset': offset, 'length': length ?? -1}) ?? Uint8List(0);

  static Never _readOnly(String path) => throw StorageException('readonly', 'a camera on the cable is read only', path: path);

  @override
  Future<void> write(String path, List<int> bytes, {bool append = false}) async => _readOnly(path);
  @override
  Future<void> replace(String path, List<int> bytes) async => _readOnly(path);
  @override
  Future<void> delete(String path) async => _readOnly(path);
  @override
  Future<bool> removeEmptyDir(String path) async => false;

  @override
  Future<void> copyToLocal(String path, String localDest, {void Function(int copied)? onBytes}) async {
    final n = await _call<int>('copyToLocal', {'path': path, 'dest': localDest}) ?? 0;
    onBytes?.call(n);
  }

  @override
  Future<bool> isAvailable() async {
    try {
      return await _call<bool>('available', const {}) ?? false;
    } on StorageException {
      return false;
    }
  }
}
