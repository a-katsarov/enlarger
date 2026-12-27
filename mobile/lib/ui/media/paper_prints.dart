// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The small pictures by the choice of filter and paper. The frame printed on every paper of its film's kind: developed
// once, on the usual paper (the enlarger's own preview, often there already), and brought to the others by their tones
// (the core's mfdev_papers), which differ from a frame developed on them by less than half a level. The date in the corner
// does not go through the paper, so by the tones its digits come out up to some 20 levels off: here they are a few pixels
// high. And the enlarger's previews as small pictures: a filter is a step before the film, so the frame through each is
// developed on its own.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../domain/enlarger_controller.dart';
import '../../domain/models.dart';
import '../../domain/papers.dart';
import '../ui_state.dart';
import 'loader.dart';
import 'thumb.dart';

/// The pictures of one open choice of paper; dispose of it with the list.
class PaperPrints extends ChangeNotifier {
  final EnlargerController c;
  final LifoLoader<Uint8List> previews;

  /// The width the boxes' pictures are made at, in pixels.
  final int width;
  PaperPrints(this.c, this.previews, {this.width = 200});

  Map<String, PaperTones> _tones = const {};
  String? _film;
  _Pixels? _src;
  Map<String, ui.Image> _of = {};
  final Set<String> _making = {};
  String? _key;
  bool _waiting = false, _disposed = false;

  /// The tones of paper [key], once the core gave them.
  PaperTones? tones(String key) => _tones[key];

  /// Shows [frame] shot through [filter] as [film] with [ev]; the pictures before stay until it is developed.
  Future<void> show(Frame? frame, String film, double ev, {String? filter}) async {
    const size = EnlargerController.previewLongEdge;
    final date = c.settings.date;
    final key = frame == null ? null : PreviewThumb.keyFor(frame, film, ev, size, filter: filter, date: date);
    if (key == _key && film == _film) return;
    if (_waiting) previews.release(_key!);
    _waiting = false;
    _key = key;
    if (film != _film) {
      _film = film;
      try {
        final tones = await c.paperTones(film);
        if (_film != film) return;
        _tones = tones;
      } catch (e) {
        debugPrint('papers: $e');
      }
      _tell();
    }
    if (frame == null || key == null || _disposed || _key != key || _waiting) return;
    _waiting = true;
    final jpg = await previews.request(key, () => c.preview(frame, film: film, ev: ev, filter: filter, date: date, longEdge: size), first: true);
    if (_key != key) return;
    _waiting = false;
    if (jpg == null || _disposed) return;
    try {
      final src = await _decode(jpg, width);
      if (_disposed || _key != key) return;
      final before = _of;
      _src = src;
      _of = {};
      _making.clear();
      _tell();
      for (final i in before.values) {
        i.dispose();
      }
    } catch (e) {
      debugPrint('papers: $e');
    }
  }

  /// The frame printed on [p]; null while it is made.
  ui.Image? on(Paper p) {
    final src = _src;
    if (_of[p.key] == null && src != null && _making.add(p.key)) unawaited(_make(p.key, src));
    return _of[p.key];
  }

  Future<void> _make(String key, _Pixels src) async {
    // without a paper's tones (a core that knows no papers) its picture is the usual one's
    final t = _tones[key];
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(t == null ? src.rgba : t.apply(src.rgba), src.w, src.h, ui.PixelFormat.rgba8888, done.complete);
    final img = await done.future;
    if (_disposed || !identical(src, _src)) {
      img.dispose();
      return;
    }
    _of[key] = img;
    _tell();
  }

  static Future<_Pixels> _decode(Uint8List jpg, int width) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(jpg);
    final codec = await ui.instantiateImageCodecWithSize(buffer,
        getTargetSize: (w, h) => w <= width ? const ui.TargetImageSize() : ui.TargetImageSize(width: width));
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    try {
      return _Pixels(img.width, img.height, (await img.toByteData())!.buffer.asUint8List());
    } finally {
      img.dispose();
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_waiting) previews.release(_key!);
    for (final i in _of.values) {
      i.dispose();
    }
    super.dispose();
  }
}

class _Pixels {
  final int w, h;
  final Uint8List rgba;
  const _Pixels(this.w, this.h, this.rgba);
}

/// The enlarger's preview of a frame once more, small: the picture on the box of its filter and its paper. It asks for
/// the very preview the enlarger shows (the loader makes it once); the one before, or [before], until it is there.
class PreviewPicture extends StatefulWidget {
  final Frame frame;
  final String film;
  final double ev;
  final String? filter, paper;
  final bool date;

  /// Made before the other previews waiting (the enlarger's own).
  final bool first;

  /// Only a preview made already is shown, none is asked for.
  final bool onlyMade;
  final Widget before;
  const PreviewPicture(
      {super.key,
      required this.frame,
      required this.film,
      required this.ev,
      this.filter,
      this.paper,
      this.date = false,
      this.first = true,
      this.onlyMade = false,
      this.before = const SizedBox.expand()});

  @override
  State<PreviewPicture> createState() => _PreviewPictureState();
}

class _PreviewPictureState extends State<PreviewPicture> {
  LifoLoader<Uint8List>? _loader;
  Uint8List? _bytes;
  String? _key;
  bool _waiting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _want();
  }

  @override
  void didUpdateWidget(PreviewPicture old) {
    super.didUpdateWidget(old);
    if (old.frame.read.path != widget.frame.read.path) _bytes = null;
    _want();
  }

  void _want() {
    const size = EnlargerController.previewLongEdge;
    final w = widget;
    final key = PreviewThumb.keyFor(w.frame, w.film, w.ev, size, filter: w.filter, paper: w.paper, date: w.date);
    if (key == _key && !w.onlyMade && (_waiting || _bytes != null)) return;
    final u = Ui.read(context);
    final loader = _loader = u.ui.previews;
    if (_waiting) loader.release(_key!);
    _waiting = false;
    _key = key;
    if (loader.has(key) || w.onlyMade) {
      final made = loader.peek(key);
      _bytes = w.onlyMade ? made : made ?? _bytes;
      return;
    }
    _waiting = true;
    loader
        .request(key, () => u.c.preview(w.frame, film: w.film, ev: w.ev, filter: w.filter, paper: w.paper, date: w.date, longEdge: size),
            first: w.first)
        .then((v) {
      if (!mounted || _key != key) return;
      setState(() {
        _waiting = false;
        _bytes = v ?? _bytes;
      });
    });
  }

  @override
  void dispose() {
    if (_waiting) _loader?.release(_key!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _bytes == null
      ? widget.before
      : Image.memory(_bytes!,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: 240,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => widget.before);
}
