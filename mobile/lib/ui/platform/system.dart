// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the app asks of the phone's system beyond storage (SystemChannel.kt): the app's version, a picture
// encoded as JPEG, sharing a picture, the memory free and what is on the USB port. Where there is no channel (tests, a desktop) each says so by returning null or false.
import 'package:flutter/services.dart';

class SystemBridge {
  static const _channel = MethodChannel('mfilm/system');

  static Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// The installed version ('1.0.0'), or null.
  static Future<String?> appVersion() => _call<String>('appVersion');

  /// [png] as JPEG of [quality], or null when the system cannot (then the caller keeps the PNG).
  static Future<Uint8List?> jpeg(Uint8List png, int quality) => _call<Uint8List>('jpeg', {'png': png, 'quality': quality});

  /// The system's share sheet for a picture in the gallery ([path] as the library wrote it). False if it
  /// could not be offered.
  static Future<bool> shareImage(String path, {String? title}) async =>
      await _call<bool>('shareImage', {'path': path, 'title': title}) ?? false;

  /// The devices on the USB port, as the system sees them: “What does the phone see?”.
  static Future<List<String>> usbDevices() async => [
        for (final d in await _call<List<Object?>>('usbDevices') ?? const <Object?>[]) '$d',
      ];

  /// The memory free now, in bytes (Android: ActivityManager.MemoryInfo.availMem; iOS, later:
  /// os_proc_available_memory), or null. For own LUTs (later, as “own profiles”): the core's
  /// mfdev_lut_check tells how much its table needs ("bytes"); a big one against what is free gets a warning,
  /// one that does not fit is refused with the reason.
  static Future<int?> availableMemory() async {
    final m = await _call<Map<Object?, Object?>>('memory');
    return (m?['available'] as num?)?.toInt();
  }

  /// The system's file picker; the file chosen copied into the app's cache: its path, or null.
  static Future<String?> pickFile() => _call<String>('pickFile');
}
