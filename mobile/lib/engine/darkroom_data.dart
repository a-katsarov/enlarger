// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The darkroom's data (films.json and the film tables of ../core/data, the data both apps develop
// with, bundled as assets/data/ through a link) unpacked to a folder the native core can read.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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

  /// A number for the names and the contents of [blobs]. Every byte counts, eight at a time: the data is some 12 MB and is
  /// read at each start. One change anywhere always gives another number (each step can be undone).
  static int fingerprint(Map<String, ByteData> blobs) {
    var h = 0xcbf29ce484222325;
    void add(int v) {
      h = (h ^ v) * 0x100000001b3;
      h ^= h >>> 32;
    }

    for (final MapEntry(key: name, value: d) in blobs.entries) {
      utf8.encode(name).forEach(add);
      final n = d.lengthInBytes, whole = n & ~7;
      add(n);
      for (var i = 0; i < whole; i += 8) {
        add(d.getUint64(i, Endian.little));
      }
      for (var i = whole; i < n; i++) {
        add(d.getUint8(i));
      }
    }
    return h;
  }

  /// Copies assets/data/** to [targetDir] (default [defaultDir]) unless the copy there is of
  /// the same assets already; returns the folder to give DarkroomEngine.init().
  static Future<String> ensure({String? targetDir, AssetBundle? bundle}) async {
    final b = bundle ?? rootBundle;
    final dir = Directory(targetDir ?? defaultDir());
    final manifest = await AssetManifest.loadFromAssetBundle(b);
    final assets = manifest.listAssets().where((a) => a.startsWith(assetRoot)).toList()..sort();
    if (assets.isEmpty) throw StateError('no darkroom data in the app (assets/data/)');
    final blobs = {for (final a in assets) a: await b.load(a)};
    final stamp = File('${dir.path}/.assets_stamp');
    final want = '${fingerprint(blobs).toRadixString(16)} ${assets.length}';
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
