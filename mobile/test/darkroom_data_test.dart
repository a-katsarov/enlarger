// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The phone's copy of the darkroom's data (lib/engine/darkroom_data.dart): made anew when a release changes anything in
// it, be it one digit of one file, and left alone when nothing has changed.
import 'dart:io';

import 'package:mfilm_enlarger/engine/darkroom_data.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's assets with one byte of [asset] another.
class _Changed extends CachingAssetBundle {
  _Changed(this.asset, this.at);
  final String asset;
  final int at;

  @override
  Future<ByteData> load(String key) async {
    final d = await rootBundle.load(key);
    if (key != asset) return d;
    final bytes = Uint8List.fromList(d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes));
    bytes[at] ^= 1;
    return ByteData.sublistView(bytes);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const film = 'assets/data/films.json', table = 'assets/data/tables/LOOK05.LUT';
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('darkroom_data_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('a new version of the data replaces the copy, wherever the change is', () async {
    final dir = await DarkroomData.ensure(targetDir: tmp.path);
    for (final (asset, name) in [(film, 'films.json'), (table, 'tables/LOOK05.LUT')]) {
      final f = File('$dir/$name');
      final was = f.readAsBytesSync();
      expect(was, (await rootBundle.load(asset)).buffer.asUint8List());
      // the first byte, some in the middle, the last
      for (final at in [0, 1, 96, 97, 1000, was.length ~/ 2, was.length - 1]) {
        await DarkroomData.ensure(targetDir: tmp.path, bundle: _Changed(asset, at));
        expect(f.readAsBytesSync()[at], was[at] ^ 1, reason: 'byte $at of $name');
        await DarkroomData.ensure(targetDir: tmp.path);
        expect(f.readAsBytesSync(), was, reason: '$name as it was');
      }
    }
  });

  test('the same data is not copied again', () async {
    final dir = await DarkroomData.ensure(targetDir: tmp.path);
    File('$dir/films.json').writeAsStringSync('{}');
    await DarkroomData.ensure(targetDir: tmp.path);
    expect(File('$dir/films.json').readAsStringSync(), '{}');
  });

  test('every bit of eight bytes, and the length and the names, change the fingerprint', () {
    final zero = Uint8List(24);
    final was = DarkroomData.fingerprint({'a': ByteData.sublistView(zero)});
    final seen = {was};
    for (var bit = 0; bit < 64; bit++) {
      final b = Uint8List(24);
      b[8 + bit ~/ 8] = 1 << (bit % 8);
      seen.add(DarkroomData.fingerprint({'a': ByteData.sublistView(b)}));
    }
    expect(seen.length, 65);
    expect(DarkroomData.fingerprint({'b': ByteData.sublistView(zero)}), isNot(was));
    expect(DarkroomData.fingerprint({'a': ByteData.sublistView(zero, 0, 23)}), isNot(was));
  });
}
