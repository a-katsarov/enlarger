// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The thumbnail encoder for the app: Flutter's own image decoder scales the JPEG down while decoding (fast,
// no full-size bitmap), the picture is turned upright, and saved as PNG.
import 'dart:typed_data';
import 'dart:ui' as ui;

Future<(Uint8List, String)> uiThumbEncoder(Uint8List jpeg, int orientation, int size) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(jpeg);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final w = desc.width, h = desc.height;
  final scale = size / (w > h ? w : h);
  final tw = scale < 1 ? (w * scale).round() : w, th = scale < 1 ? (h * scale).round() : h;
  final codec = await desc.instantiateCodec(targetWidth: tw, targetHeight: th);
  final frame = await codec.getNextFrame();
  var image = frame.image;
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  // EXIF orientation: 3 = 180°, 6 = 90° clockwise, 8 = 90° counter-clockwise (gui_api.thumb's transpose)
  final turn = switch (orientation) { 3 => 2, 6 => 1, 8 => 3, _ => 0 };
  if (turn != 0) {
    final iw = image.width.toDouble(), ih = image.height.toDouble();
    final ow = turn == 2 ? iw : ih, oh = turn == 2 ? ih : iw;
    final rec = ui.PictureRecorder();
    final c = ui.Canvas(rec);
    c.translate(ow / 2, oh / 2);
    c.rotate(turn * 3.141592653589793 / 2);
    c.drawImage(image, ui.Offset(-iw / 2, -ih / 2), ui.Paint()..filterQuality = ui.FilterQuality.medium);
    final turned = await rec.endRecording().toImage(ow.round(), oh.round());
    image.dispose();
    image = turned;
  }
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return (png!.buffer.asUint8List(), 'png');
}
