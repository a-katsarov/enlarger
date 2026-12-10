// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Keeps the screen on while the darkroom works (FLAG_KEEP_SCREEN_ON through ScreenChannel.kt), so a long
// develop is not cut short by the phone going to sleep. Where there is no channel (tests, desktop) it does nothing.
import 'package:flutter/services.dart';

class KeepScreenOn {
  static const _channel = MethodChannel('mfilm/screen');
  static bool _on = false;

  /// Turns keeping the screen on or off; repeated calls with the same value are free.
  static Future<void> set(bool on) async {
    if (on == _on) return;
    _on = on;
    try {
      await _channel.invokeMethod<void>('keepOn', on);
    } on MissingPluginException {
      // no platform side
    } on PlatformException {
      // the activity is gone
    }
  }
}
