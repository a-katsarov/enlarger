// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A smoke test of the Android storage channel on a device or emulator, without UI:
//   flutter run -t tool/storage_smoke.dart -d <device>
// It prints SMOKE lines (adb logcat | grep SMOKE): the app's folders, the volumes, the held card trees and
// their state, then publishes a test print into Pictures/M-Film/000-0000-00-00/, reads it back as a plain
// file, and trashes it again.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mfilm_enlarger/storage/android_storage.dart';
import 'package:mfilm_enlarger/storage/card_access.dart';

// a 1 × 1 JPEG
const _jpeg = [
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, //
  0xFF, 0xDB, 0x00, 0x43, 0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09, 0x09, 0x08, 0x0A, 0x0C,
  0x14, 0x0D, 0x0C, 0x0B, 0x0B, 0x0C, 0x19, 0x12, 0x13, 0x0F, 0x14, 0x1D, 0x1A, 0x1F, 0x1E, 0x1D, 0x1A, 0x1C, 0x1C, 0x20,
  0x24, 0x2E, 0x27, 0x20, 0x22, 0x2C, 0x23, 0x1C, 0x1C, 0x28, 0x37, 0x29, 0x2C, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1F, 0x27,
  0x39, 0x3D, 0x38, 0x32, 0x3C, 0x2E, 0x33, 0x34, 0x32, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01, 0x00, 0x01, 0x01, 0x01,
  0x11, 0x00, 0xFF, 0xC4, 0x00, 0x14, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x09, 0xFF, 0xC4, 0x00, 0x14, 0x10, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x2A, 0x9F,
  0xFF, 0xD9,
];

void say(String s) => debugPrint('SMOKE $s');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Center(child: Text('storage smoke', textDirection: TextDirection.ltr)));
  const st = AndroidStorage();
  try {
    final p = await st.paths();
    say('paths files=${p.files} cache=${p.cache} ext=${p.externalFiles} pictures=${p.pictures} sdk=${p.sdk}');
    for (final v in await st.volumes()) {
      say('volume ${v.description} uuid=${v.uuid} removable=${v.removable} state=${v.state}');
    }
    final held = await st.persistedTrees();
    say('held trees: $held');
    for (final u in held) {
      say('tree $u -> ${await st.treeInfo(u)}');
    }
    final access = SafCardAccess(st, File('${p.files}/cards.json'));
    say('card status: ${(await access.check()).presence}');
    say('media permission: ${await st.mediaPermission()}');
    say('free: ${await st.freeBytes(p.pictures)}');
    final src = File('${p.cache}/smoke.jpg')..writeAsBytesSync(_jpeg);
    final path = await st.publishImage('Pictures/M-Film/000-0000-00-00', 'SMOKE_0001.jpg', src.path);
    say('published $path exists=${File(path).existsSync()} size=${File(path).existsSync() ? File(path).lengthSync() : -1}');
    final again = await st.publishImage('Pictures/M-Film/000-0000-00-00', 'SMOKE_0001.jpg', src.path);
    say('published again $again (same name: ${again == path})');
    final listed = Directory('${p.pictures}/M-Film/000-0000-00-00').listSync().map((e) => e.path.split('/').last).toList();
    say('listed $listed');
    final t = await st.trashImages('Pictures/M-Film/000-0000-00-00', deep: true);
    say('trash $t; exists after=${File(path).existsSync()}');
    try {
      await st.treeInfo('content://com.android.externalstorage.documents/tree/0000-0000%3A');
      say('bogus tree answered');
    } catch (e) {
      say('bogus tree: $e');
    }
    final sub = st.events.listen((e) => say('event $e'));
    await Future<void>.delayed(const Duration(seconds: 2));
    await sub.cancel();
    say('DONE');
  } catch (e, s) {
    say('FAILED $e\n$s');
  }
}
