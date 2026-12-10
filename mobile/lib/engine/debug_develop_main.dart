// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A tiny debug entry point that checks the native developing core on a device:
//
//   flutter build apk --debug -t lib/engine/debug_develop_main.dart   (or flutter run -t ...)
//   tools/emulator_check.sh does the rest: pushes a CR2 into the app's files/debug/, starts the
//   app, waits for files/debug/result.json and pulls the JPEGs back.
//
// For each files/debug/*.CR2 it develops a print as files/debug/job.json asks
// ({"film": "portra800", "half": false, ...}; default portra400), makes a preview and reads the
// embedded JPEG, and writes the timing and the process's peak memory to result.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'darkroom_data.dart';
import 'engine.dart';
import 'native_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final log = ValueNotifier<String>('starting\n');
  runApp(Directionality(
    textDirection: TextDirection.ltr,
    child: ValueListenableBuilder<String>(
      valueListenable: log,
      builder: (_, v, _) => Container(
        color: const Color(0xff101010),
        padding: const EdgeInsets.all(24),
        child: Text(v, style: const TextStyle(color: Color(0xffe0e0e0), fontSize: 13)),
      ),
    ),
  ));
  _run((s) => log.value += '$s\n');
}

int _vmHwmKb() {
  try {
    final m = RegExp(r'VmHWM:\s+(\d+)').firstMatch(File('/proc/self/status').readAsStringSync());
    return m == null ? -1 : int.parse(m.group(1)!);
  } catch (_) {
    return -1;
  }
}

Future<void> _run(void Function(String) say) async {
  final results = <String, dynamic>{};
  final dbg = Directory('${Directory(DarkroomData.defaultDir()).parent.path}/debug');
  try {
    final t0 = DateTime.now();
    final dataDir = await DarkroomData.ensure();
    results['data_dir'] = dataDir;
    results['unpack_ms'] = DateTime.now().difference(t0).inMilliseconds;
    final engine = NativeDarkroomEngine();
    await engine.init(dataDir);
    results['version'] = engine.version;
    say('${engine.version}\ndata: $dataDir');
    await dbg.create(recursive: true);
    Map<String, dynamic> job = {};
    final jf = File('${dbg.path}/job.json');
    if (await jf.exists()) job = jsonDecode(await jf.readAsString()) as Map<String, dynamic>;
    final raws = (await dbg.list().toList()).whereType<File>().where((f) => f.path.toUpperCase().endsWith('.CR2')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    results['rss_before_kb'] = _vmHwmKb();
    final frames = [];
    for (final raw in raws) {
      final name = raw.uri.pathSegments.last;
      final stem = name.substring(0, name.length - 4);
      final film = (job['film'] as String?) ?? 'portra400';
      final opts = DevelopOptions(
        filmKey: film,
        ev: (job['ev'] as num?)?.toDouble() ?? 0,
        half: job['half'] == true,
        dust: job['dust'] == true,
        border: job['border'] == true,
        date: job['date'] == true,
        when: job['when'] as String?,
        demosaic: (job['demosaic'] as String?) ?? 'AHD',
      );
      final out = '${dbg.path}/out_${stem}_$film.jpg';
      say('developing $name as $film ...');
      final t1 = DateTime.now();
      final stages = <String>[];
      String? error;
      await for (final p in engine.develop(raw.path, out, opts)) {
        if (stages.isEmpty || stages.last != p.stage) {
          stages.add(p.stage);
          say('  ${(p.fraction * 100).toStringAsFixed(0)}% ${p.stage}');
        }
        if (p.error != null) error = p.error;
      }
      final ms = DateTime.now().difference(t1).inMilliseconds;
      final info = engine.lastInfo;
      final t2 = DateTime.now();
      final pv = await engine.preview(raw.path, film, opts.ev, longEdge: 1296);
      await File('${dbg.path}/preview_${stem}_$film.jpg').writeAsBytes(pv);
      final pvMs = DateTime.now().difference(t2).inMilliseconds;
      final t3 = DateTime.now();
      final pv2 = await engine.preview(raw.path, film, opts.ev + 0.5, longEdge: 1296);
      final pv2Ms = DateTime.now().difference(t3).inMilliseconds;
      final emb = await engine.embeddedJpeg(raw.path);
      frames.add({
        'raw': name, 'film': film, 'out': out, 'develop_ms': ms, 'error': error, 'stages': stages,
        'info': info, 'preview_ms': pvMs, 'preview2_ms': pv2Ms, 'preview_bytes': pv.length,
        'preview2_bytes': pv2.length, 'embedded_bytes': emb?.length ?? 0, 'peak_rss_kb': _vmHwmKb(),
      });
      say('  done in ${ms / 1000} s${error != null ? ', ERROR $error' : ''}; preview ${pvMs / 1000} s, '
          'again ${pv2Ms / 1000} s; embedded ${emb?.length ?? 0} bytes; peak ${_vmHwmKb() ~/ 1024} MB');
    }
    results['frames'] = frames;
    results['ok'] = true;
  } catch (e, st) {
    results['ok'] = false;
    results['error'] = '$e\n$st';
    say('FAILED: $e');
  }
  results['peak_rss_kb'] = _vmHwmKb();
  await dbg.create(recursive: true);
  await File('${dbg.path}/result.json').writeAsString(const JsonEncoder.withIndent(' ').convert(results));
  say('result.json written');
}
