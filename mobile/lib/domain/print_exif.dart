// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The film a print was developed as, from its EXIF description (develop.py and the phone write the film's
// title there: “KODAK Portra 400”): for a roll on the phone that has only its prints, no RAW copy and no log.
import 'dart:convert';
import 'dart:typed_data';

final _paper = RegExp(r' on a paper like .*$', caseSensitive: false);
final _filter = RegExp(r' (?:through an? [a-z]+(?:[ -][a-z]+)? filter|like wet collodion)$', caseSensitive: false);

/// The film's part of a print's [description], without the filter and the paper the core says after it: "Enlarger, like
/// ILFORD HP5 Plus" of "Enlarger, like ILFORD HP5 Plus through a yellow-green filter on a paper like KODAK Ektalure".
String filmPartOf(String description) => description.trim().replaceFirst(_paper, '').replaceFirst(_filter, '');

/// The JPEG's IFD0 ImageDescription (tag 0x010E), from its first bytes; null if there is none.
String? jpegDescription(Uint8List head) {
  if (head.length < 4 || head[0] != 0xFF || head[1] != 0xD8) return null;
  var p = 2;
  while (p + 4 <= head.length) {
    if (head[p] != 0xFF) return null;
    final marker = head[p + 1];
    final len = (head[p + 2] << 8) | head[p + 3];
    if (marker == 0xDA || marker == 0xD9) return null;
    final start = p + 4, end = p + 2 + len;
    if (marker == 0xE1 && end <= head.length && len > 8 && String.fromCharCodes(head.sublist(start, start + 4)) == 'Exif') {
      return _tiffDescription(Uint8List.sublistView(head, start + 6, end));
    }
    p = end;
  }
  return null;
}

/// When the print's frame was shot, as its EXIF says (the core copies the RAW's: DateTimeOriginal, else IFD0's
/// DateTime), "YYYY:MM:DD HH:MM:SS"; null if there is none (desktop develop._print_time).
String? jpegShotTime(Uint8List head) {
  final t = _exifTiff(head);
  if (t == null) return null;
  final bd = ByteData.sublistView(t);
  final e = t[0] == 0x49 ? Endian.little : Endian.big;
  final ifd0 = bd.getUint32(4, e);
  final sub = _tag(t, bd, e, ifd0, 0x8769);
  final original = sub == null ? null : _ascii(t, bd, e, sub.$2, 0x9003);
  return original ?? _ascii(t, bd, e, ifd0, 0x0132);
}

/// The TIFF inside the JPEG's APP1 Exif segment, from its first bytes.
Uint8List? _exifTiff(Uint8List head) {
  if (head.length < 4 || head[0] != 0xFF || head[1] != 0xD8) return null;
  var p = 2;
  while (p + 4 <= head.length) {
    if (head[p] != 0xFF) return null;
    final marker = head[p + 1];
    final len = (head[p + 2] << 8) | head[p + 3];
    if (marker == 0xDA || marker == 0xD9) return null;
    final start = p + 4, end = p + 2 + len;
    if (marker == 0xE1 && end <= head.length && len > 8 && String.fromCharCodes(head.sublist(start, start + 4)) == 'Exif') {
      final t = Uint8List.sublistView(head, start + 6, end);
      if (t.length < 8 || !((t[0] == 0x49 && t[1] == 0x49) || (t[0] == 0x4D && t[1] == 0x4D))) return null;
      return t;
    }
    p = end;
  }
  return null;
}

/// The IFD at [ifd]'s entry for [tag]: (its type, its value or offset).
(int, int)? _tag(Uint8List t, ByteData bd, Endian e, int ifd, int tag) {
  if (ifd + 2 > t.length) return null;
  final n = bd.getUint16(ifd, e);
  for (var i = 0; i < n; i++) {
    final p = ifd + 2 + i * 12;
    if (p + 12 > t.length) return null;
    if (bd.getUint16(p, e) == tag) return (bd.getUint16(p + 2, e), bd.getUint32(p + 8, e));
  }
  return null;
}

String? _ascii(Uint8List t, ByteData bd, Endian e, int ifd, int tag) {
  if (ifd + 2 > t.length) return null;
  final n = bd.getUint16(ifd, e);
  for (var i = 0; i < n; i++) {
    final p = ifd + 2 + i * 12;
    if (p + 12 > t.length) return null;
    if (bd.getUint16(p, e) != tag || bd.getUint16(p + 2, e) != 2) continue;
    final count = bd.getUint32(p + 4, e);
    final at = count <= 4 ? p + 8 : bd.getUint32(p + 8, e);
    if (count == 0 || at + count > t.length) return null;
    var bytes = t.sublist(at, at + count);
    final z = bytes.indexOf(0);
    if (z >= 0) bytes = bytes.sublist(0, z);
    final s = utf8.decode(bytes, allowMalformed: true).trim();
    return s.isEmpty ? null : s;
  }
  return null;
}

String? _tiffDescription(Uint8List t) {
  if (t.length < 8) return null;
  final bd = ByteData.sublistView(t);
  final Endian e;
  if (t[0] == 0x49 && t[1] == 0x49) {
    e = Endian.little;
  } else if (t[0] == 0x4D && t[1] == 0x4D) {
    e = Endian.big;
  } else {
    return null;
  }
  final ifd = bd.getUint32(4, e);
  if (ifd + 2 > t.length) return null;
  final n = bd.getUint16(ifd, e);
  for (var i = 0; i < n; i++) {
    final p = ifd + 2 + i * 12;
    if (p + 12 > t.length) return null;
    if (bd.getUint16(p, e) != 0x010E || bd.getUint16(p + 2, e) != 2) continue;
    final count = bd.getUint32(p + 4, e);
    final at = count <= 4 ? p + 8 : bd.getUint32(p + 8, e);
    if (count == 0 || at + count > t.length) return null;
    var bytes = t.sublist(at, at + count);
    final z = bytes.indexOf(0);
    if (z >= 0) bytes = bytes.sublist(0, z);
    return utf8.decode(bytes, allowMalformed: true).trim();
  }
  return null;
}
