// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Developing goes on with the screen locked and in another app (the owner's decision of 12.12.2026).
// Android: a foreground service (DevelopService.kt) holds the process and the CPU while a run is under way,
// with a notification “Developing: 3 of 12” and “Stop”, which stops after the frame in the developer.
// iOS: an app may not go on working in the background for as long as developing takes; there the screen is
// kept on (KeepScreenOn) and developing waits while the app is not in front. Where there is no channel
// (tests, iOS for now) it does nothing.
//
// Android 15+ lets the service run 6 hours in 24: then it stops itself and “stop” comes with the reason
// 'timeout'; the run stops after the frame in the developer and the page says why. The service is not started
// again until the run is over (Android would refuse it).
import 'package:flutter/services.dart';

class DevelopNotice {
  static const _channel = MethodChannel('mfilm/develop');
  static void Function(String? reason)? _onStop;
  static bool _on = false;
  static bool _timedOut = false;

  /// [f] is called when “Stop” in the notification is pressed (reason null), or when Android's time for the
  /// service is up (reason 'timeout').
  static void onStop(void Function(String? reason)? f) {
    _onStop = f;
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method != 'stop') return;
        final args = call.arguments;
        final reason = args is Map ? args['reason'] as String? : null;
        if (reason == 'timeout') _timedOut = true;
        _onStop?.call(reason);
      });
    } catch (_) {
      // no binding yet
    }
  }

  /// Starts the service or brings its notification up to date; [timeout] is what its notification says if
  /// Android's time for it runs out.
  static Future<void> update({required String title, required String text, required String stop, required String channel, required int done, required int total, String timeout = ''}) async {
    if (_timedOut) return;
    _on = true;
    try {
      await _channel.invokeMethod<bool>('update', {'title': title, 'text': text, 'stop': stop, 'channel': channel, 'done': done, 'total': total, 'timeout': timeout});
    } on MissingPluginException {
      // no platform side
    } on PlatformException {
      // the activity is gone
    }
  }

  /// Stops the service (the run is over).
  static Future<void> stop() async {
    _timedOut = false;
    if (!_on) return;
    _on = false;
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // no platform side
    } on PlatformException {
      // the activity is gone
    }
  }
}
