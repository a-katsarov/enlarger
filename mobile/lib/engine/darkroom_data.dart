// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The darkroom's data (films.json and the film tables of ../core/data, the data both apps develop
// with, bundled as assets/data/ through a link) unpacked to a folder the native core can read.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class DarkroomData {
  static const assetRoot = 'assets/data/';

  /// The app's own files folder on Android (`/data/user/0/<package>/files`), from Dart alone:
  /// Flutter's temp folder is `<app>/code_cache` (or `cache`).
  static String defaultDir() {
    final tmp = Directory.systemTemp.absolute.path;
    if (Platform.isAndroid) return '${Directory(tmp).parent.path}/files/darkroom_data';
    return '$tmp/mfilm_darkroom_data';
  }

  /// Copies assets/data/** to [targetDir] (default [defaultDir]) unless the copy there is of
  /// the same assets already; returns the folder to give DarkroomEngine.init().
  static Future<String> ensure({String? targetDir, AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    final dir = Directory(targetDir ?? defaultDir());
    final manifest = await AssetManifest.loadFromAssetBundle(b);
    final assets = manifest.listAssets().where((a) => a.startsWith(assetRoot)).toList()..sort();
    if (assets.isEmpty) throw StateError('no darkroom data in the app (assets/data/)');
    final blobs = <String, ByteData>{};
    var h = 0xcbf29ce484222325;
    for (final a in assets) {
      final d = await b.load(a);
      blobs[a] = d;
      for (final c in utf8.encode(a)) {
        h = ((h ^ c) * 0x100000001b3) & 0x7fffffffffffffff;
      }
      final bytes = d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
      for (var i = 0; i < bytes.length; i += 97) {
        h = ((h ^ bytes[i] ^ (bytes.length << 8)) * 0x100000001b3) & 0x7fffffffffffffff;
      }
    }
    final stamp = File('${dir.path}/.assets_stamp');
    final want = '${h.toRadixString(16)} ${assets.length}';
    if (await stamp.exists() && (await stamp.readAsString()) == want && await File('${dir.path}/films.json').exists()) {
      return dir.path;
    }
    for (final a in assets) {
      final rel = a.substring(assetRoot.length);
      final f = File('${dir.path}/$rel');
      await f.parent.create(recursive: true);
      final d = blobs[a]!;
      await f.writeAsBytes(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes), flush: true);
    }
    await stamp.writeAsString(want, flush: true);
    return dir.path;
  }
}
