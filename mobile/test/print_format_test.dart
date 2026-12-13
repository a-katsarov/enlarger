// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The print's format and size under the frame on the enlarger (lib/domain/print_format.dart), the same rule as the
// desktop's (desktop/tests/print_format.test.js).
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/print_format.dart';

/// A JPEG's first bytes: SOI, an APP1 Exif segment of [exif] bytes, a quantisation table, then SOF0 of w x h.
Uint8List jpegHead(int w, int h, {int exif = 200, bool fill = false}) => Uint8List.fromList([
      0xFF, 0xD8, //
      0xFF, 0xE1, (exif + 8) >> 8, (exif + 8) & 0xFF, ...'Exif'.codeUnits, 0, 0, ...List.filled(exif, 0x41),
      0xFF, 0xDB, 0x00, 0x05, 0, 1, 2,
      if (fill) 0xFF,
      0xFF, 0xC0, 0x00, 0x11, 8, h >> 8, h & 0xFF, w >> 8, w & 0xFF, 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1,
      0xFF, 0xDA, 0x00, 0x08,
    ]);

Frame frame({bool usable = true, bool developed = false}) => Frame(
    no: 12,
    name: 'IMG_0012',
    read: const LocalFile('/phone/IMG_0012.CR2'),
    source: const CardFile('/DCIM/100CANON/IMG_0012.CR2'),
    when: '',
    fstop: '',
    state: usable ? FrameState.ok : FrameState.missing,
    jpgPath: '/out/IMG_0012.jpg',
    developed: developed,
    kept: true);

void main() {
  test('the size as it will come out: the whole frame, with the film border, at half size', () {
    const f = FrameSize(5184, 3456, 70);
    expect(printSize(f), (5184, 3456));
    expect(printSize(f, half: true), (2592, 1728));
    expect(printSize(f, border: true), (5324, 3596));
    expect(printSize(f, half: true, border: true), (2662, 1798), reason: "the core's develop gave the same");
    expect(printSize(const FrameSize(5975, 3983, 81), half: true), (2988, 1992), reason: 'an odd side: rounded up');
  });

  test('an upright frame stays upright: W × H with H the longer, its format long to short', () {
    expect(printSize(const FrameSize(3456, 5184, 70), half: true), (1728, 2592));
    expect(printRatio(1728, 2592), '3:2');
    expect(printRatio(3456, 5184), printRatio(5184, 3456));
    expect(printRatio(0, 0), '');
  });

  test('the format: the reduced ratio when small, else a common one within 1 %, else the decimal', () {
    final cases = {
      (5184, 3456): '3:2', (5472, 3648): '3:2', (4736, 3552): '4:3', (5184, 3888): '4:3', (1920, 1080): '16:9',
      (4000, 4000): '1:1', (5000, 4000): '5:4', (3500, 2500): '7:5',
      // large reduced numbers: the common ratio they are close to
      (5976, 3992): '3:2', (6048, 4024): '3:2', (6500, 2400): '65:24', (6490, 2400): '65:24', (4667, 4000): '7:6',
      // more than 1 % from any: the decimal
      (5324, 3596): '1.48:1', (2662, 1798): '1.48:1',
    };
    cases.forEach((wh, want) => expect(printRatio(wh.$1, wh.$2), want, reason: '$wh'));
    expect(printRatio(5324, 3596, decimal: ','), '1,48:1');
  });

  test("a print's JPEG: its size from the frame header after the EXIF", () {
    expect(jpegPixelSize(jpegHead(5184, 3456)), (5184, 3456));
    expect(jpegPixelSize(jpegHead(2592, 3888, exif: 30000, fill: true)), (2592, 3888));
    final cut = jpegHead(5184, 3456);
    expect(jpegPixelSize(Uint8List.sublistView(cut, 0, 225)), isNull, reason: 'the header not in the bytes read');
    expect(jpegPixelSize(Uint8List.fromList('not a JPEG'.codeUnits)), isNull);
  });

  test('the sizes learnt: none until told, then as the paper is set; a print without its RAW, its own', () {
    final s = PrintSizes();
    final f = frame();
    var told = 0;
    s.addListener(() => told++);
    expect(s.sizeOf(f), isNull);
    expect(s.ask(f), isTrue);
    expect(s.ask(f), isFalse, reason: 'being learnt already');
    s.setFrame(f, const FrameSize(5184, 3456, 70));
    s.asked(f);
    expect(s.ask(f), isFalse, reason: 'known');
    expect(s.sizeOf(f), (5184, 3456));
    expect(s.sizeOf(f, half: true, border: true), (2662, 1798));
    s.setFrame(f, const FrameSize(5184, 3456, 70));
    expect(told, 1, reason: 'the same size again says nothing');
    final p = frame(usable: false, developed: true);
    expect(s.sizeOf(p), isNull);
    s.setPrint(p.jpgPath, (2592, 1728));
    expect(s.sizeOf(p, half: true, border: true), (2592, 1728), reason: 'made already: the paper does not change it');
    expect(s.sizeOf(frame(usable: false)), isNull, reason: 'neither a RAW nor a print');
    expect(s.labelOf(p, decimal: ','), (format: '3:2', size: '2592 × 1728'));
    s.dispose();
  });

  test("the caption: the frame's own format, the whole file's size (with the border too)", () {
    final s = PrintSizes();
    final f = frame();
    expect(s.labelOf(f), isNull);
    s.setFrame(f, const FrameSize(5472, 3648, 74));
    expect(s.labelOf(f), (format: '3:2', size: '5472 × 3648'));
    expect(s.labelOf(f, border: true), (format: '3:2', size: '5620 × 3796'));
    expect(s.labelOf(f, border: true, half: true), (format: '3:2', size: '2810 × 1898'));
    s.setFrame(f, const FrameSize(3456, 5184, 70));
    expect(s.labelOf(f, border: true, half: true, decimal: ','), (format: '3:2', size: '1798 × 2662'));
    s.dispose();
  });
}
