// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The contact sheet as a file: one JPEG with every print of
// the roll as a small picture, its number under it, and a line with the roll, the film and the date; beside the
// prints (in the gallery on Android) and named as their folder, NNN-YYYY-MM-DD-portra400-contact.jpg. A roll whose frames
// have filters or papers of their own has its prints in several folders and one sheet for them all, in the roll's folder,
// NNN-YYYY-MM-DD-contact.jpg. Drawn with Flutter's own canvas; Android encodes it as JPEG (SystemChannel.kt). Where the
// system cannot, it is kept as PNG.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../domain/enlarger_controller.dart';
import '../../domain/models.dart';
import '../../storage/storage_tree.dart';
import '../format.dart';
import '../l10n.dart';
import '../platform/system.dart';
import '../theme.dart';

/// The sheet's file name in the prints' folder [dir].
String contactSheetName(String dir, {String ext = 'jpg'}) => '${TreePath.name(dir)}-contact.$ext';

/// Makes [r]'s contact sheet from its prints in [dir], one version's folder in the library (and [made], prints
/// just made that the last reading of the rolls may not know yet), and puts it there; in the roll's own folder: from
/// each frame's print as it is chosen now, whatever folder it is in. Returns its path, or null when there are no prints.
Future<String?> makeContactSheet(EnlargerController c, Roll r, String dir, AppLocalizations l,
    {String? filmTitle, Set<String> made = const {}}) async {
  final all = dir == r.dirName && r.frameTags.isNotEmpty;
  String jpgOf(Frame f) => all
      ? made.where((p) => p.startsWith('${r.dirPath}/') && p.endsWith('/${f.name}.jpg')).firstOrNull ?? f.jpgPath
      : c.library.printPath(dir, '${f.name}.jpg');
  final prints = [
    for (final f in r.frames)
      if (made.contains(jpgOf(f)) || (all ? f.developed : r.prints.any((v) => v.dir == dir && v.has(f.name)))) f,
  ];
  if (prints.isEmpty) return null;
  const cols = 6, cellW = 360.0, cellH = 240.0, gap = 24.0, head = 110.0, numH = 44.0;
  final rows = (prints.length + cols - 1) ~/ cols;
  final w = cols * cellW + (cols + 1) * gap;
  final h = head + rows * (cellH + numH) + gap;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = const ui.Color(0xFF0D0B0A));

  ui.Paragraph text(String t, double size, ui.Color color, {double width = 2000}) {
    final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: F.mono, fontSize: size, fontWeight: ui.FontWeight.w600))
      ..pushStyle(ui.TextStyle(color: color, fontFamily: F.mono, fontSize: size, letterSpacing: size * .06))
      ..addText(t);
    return b.build()..layout(ui.ParagraphConstraints(width: width));
  }

  final title = [
    l.roll(r.label).toUpperCase(),
    (filmTitle ?? r.film).toUpperCase(),
    '${prints.length}/${r.exposures}',
    day(l, r.loaded),
  ].where((s) => s.isNotEmpty).join(' · ');
  // one line: a long one (a film on another paper) is written smaller
  final wide = w - 2 * gap;
  final long = text(title, 34, const ui.Color(0xFFE89A3C), width: 20000).maxIntrinsicWidth;
  canvas.drawParagraph(text(title, long > wide ? 34 * wide / long * .99 : 34, const ui.Color(0xFFE89A3C), width: wide), ui.Offset(gap, 38));
  for (var i = 0; i < prints.length; i++) {
    final f = prints[i];
    final x = gap + (i % cols) * (cellW + gap), y = head + (i ~/ cols) * (cellH + numH);
    final cell = ui.Rect.fromLTWH(x, y, cellW, cellH);
    canvas.drawRect(cell, ui.Paint()..color = const ui.Color(0xFF241D1B));
    try {
      final bytes = await File(jpgOf(f)).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: cellW.round());
      final img = (await codec.getNextFrame()).image;
      codec.dispose();
      // cover the cell, as the frame's 3:2
      final iw = img.width.toDouble(), ih = img.height.toDouble();
      final s = (cellW / iw) > (cellH / ih) ? cellW / iw : cellH / ih;
      final sw = cellW / s, sh = cellH / s;
      canvas.drawImageRect(img, ui.Rect.fromLTWH((iw - sw) / 2, (ih - sh) / 2, sw, sh), cell, ui.Paint()..filterQuality = ui.FilterQuality.medium);
      img.dispose();
    } catch (_) {
      // a print that cannot be read stays a dark frame with its number
    }
    canvas.drawParagraph(text(two(f.no), 24, const ui.Color(0xFFE89A3C)), ui.Offset(x, y + cellH + 8));
  }
  final image = await rec.endRecording().toImage(w.round(), h.round());
  final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  image.dispose();
  final jpeg = await SystemBridge.jpeg(png, 90);
  final Uint8List data = jpeg ?? png;
  final name = contactSheetName(dir, ext: jpeg != null ? 'jpg' : 'png');
  final work = c.queue.workDir;
  await work.create(recursive: true);
  final tmp = File('${work.path}/$name');
  await tmp.writeAsBytes(data, flush: true);
  final out = await c.library.publishPrint(dir, name, tmp.path);
  if (await tmp.exists()) await tmp.delete();
  return out;
}
