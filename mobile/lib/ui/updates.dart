// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A new version, from the store the app came from (the owner's decision of 12.12.2026):
//   * Google Play (the `play` build): Play's In-App Updates (StoreUpdates.kt in android/app/src/play): the
//     app asks Play, through Play's own app, whether there is a newer version; Play downloads it while the
//     app is used and installs it on a restart the user asks for. The app itself needs no internet for it.
//   * F-Droid (the `fdroid` build, no Google libraries): F-Droid updates the app itself; the app asks
//     nothing and the settings do not offer it.
//   * iOS: the App Store updates the app; there is nothing to ask.
// Once when the app opens (if the settings say so) and with “Look now” in the settings.
import 'package:flutter/services.dart';

import 'l10n.dart';
import 'ui_state.dart';

/// What the store says.
class StoreUpdate {
  /// A newer version is there.
  final bool available;

  /// Play has downloaded it: it is installed on a restart.
  final bool downloaded;
  const StoreUpdate({required this.available, this.downloaded = false});
}

class StoreUpdates {
  static const _channel = MethodChannel('mfilm/updates');

  /// 'play' in the Play build, 'none' (F-Droid, iOS, tests: no channel).
  static Future<String> store() async {
    try {
      return await _channel.invokeMethod<String>('store') ?? 'none';
    } on MissingPluginException {
      return 'none';
    } on PlatformException {
      return 'none';
    }
  }

  static Future<T?> _call<T>(String m, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(m, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Asks Play; null when there is no answer.
  static Future<StoreUpdate?> check() async {
    final m = await _call<Map<Object?, Object?>>('check');
    if (m == null) return null;
    return StoreUpdate(available: m['available'] == true, downloaded: m['downloaded'] == true);
  }

  /// Play's own update flow: true when it started, false when it could not, 'later' when Play allows only its
  /// immediate update (a whole screen of its own, then the app restarts) and [flexibleOnly] says not now.
  static Future<Object> start({bool flexibleOnly = false}) async =>
      await _call<Object>('update', {'flexibleOnly': flexibleOnly}) ?? false;

  /// Installs what Play has downloaded: the app restarts.
  static Future<void> complete() => _call<void>('complete');

  /// Play says the new version is downloaded.
  static void onDownloaded(void Function() f) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'downloaded') f();
    });
  }
}

/// Asks the store; [manual]: from the settings (then “nothing new” and failures are said too).
Future<void> checkForUpdate(Ui u, AppLocalizations l, {bool manual = false}) async {
  final store = await StoreUpdates.store();
  u.ui.updateStore = store;
  if (store != 'play') {
    u.ui.touch();
    return;
  }
  StoreUpdates.onDownloaded(() {
    u.ui.update = const StoreUpdate(available: true, downloaded: true);
    u.ui.toast(l.updateDownloaded, duration: const Duration(seconds: 6));
  });
  u.ui.updateChecking = true;
  u.ui.touch();
  final info = await StoreUpdates.check();
  u.ui.updateChecking = false;
  u.ui.update = info;
  u.ui.touch();
  if (info == null) {
    if (manual) u.ui.toast(l.updateCheckFailed);
  } else if (info.downloaded) {
    u.ui.toast(l.updateDownloaded, duration: const Duration(seconds: 6));
  } else if (info.available) {
    u.ui.toast(l.updateAvailableShort, duration: const Duration(seconds: 6));
  } else if (manual) {
    u.ui.toast(l.updateNoneShort);
  }
}

/// “Update”: Play's flow, or, once downloaded, the restart into the new version; neither restarts the app while
/// developing or copying: the flexible flow only downloads then, and the immediate one (when Play allows no other)
/// waits.
Future<void> installUpdate(Ui u, AppLocalizations l) async {
  final info = u.ui.update;
  if (info == null || !info.available) return;
  if (info.downloaded) {
    if (u.c.busy != null) {
      u.ui.toast(l.busy);
      return;
    }
    await StoreUpdates.complete();
    return;
  }
  final r = await StoreUpdates.start(flexibleOnly: u.c.busy != null);
  if (r == 'later') {
    u.ui.toast(l.busy);
  } else if (r != true) {
    u.ui.toast(l.updateCheckFailed);
  }
}
