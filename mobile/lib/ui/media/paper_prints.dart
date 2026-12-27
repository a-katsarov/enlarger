// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A frame printed on every paper of its film's kind, for the choice of paper: developed once, on the usual paper (the
// enlarger's own preview, often there already), and brought to the others by their tones (the core's mfdev_papers),
// which differ from a frame developed on them by less than half a level. The date in the corner does not go through the
// paper: the core lays it over the finished print, and by the tones it comes out up to some 20 levels off. So with it the
// large picture is developed on the paper looked at; in the small ones its digits are a few pixels high. And that preview
// as a small picture, for the box on the enlarger.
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

/// The pictures of one choice of paper; dispose of it with the sheet.
class PaperPrints extends ChangeNotifier {
  final EnlargerController c;
  final LifoLoader<Uint8List> previews;

  /// The width the boxes' pictures and the large one are made at, in pixels.
  final int smallWidth, largeWidth;
  PaperPrints(this.c, this.previews, {this.smallWidth = 300, this.largeWidth = 1080});

  Map<String, PaperTones> _tones = const {};
  _Pixels? _small, _large;
  final Map<String, ui.Image> _smallOf = {}, _largeOf = {};
  final Set<String> _making = {};
  String? _key;
  bool _disposed = false;

  /// With the date: the preview of the frame on a paper, and those asked for and not here yet.
  ({String key, Future<Uint8List> Function() make}) Function(String paper)? _dated;
  final Set<String> _asked = {};

  /// The frame is being developed.
  bool get waiting => _key != null;

  /// The tones of paper [key], once the core gave them.
  PaperTones? tones(String key) => _tones[key];

  /// Loads [frame]'s print as [film] with [ev] on the usual paper, and the papers' tones.
  Future<void> load(Frame? frame, String film, double ev) async {
    const size = EnlargerController.previewLongEdge;
    final date = c.settings.date;
    final key = frame == null ? null : PreviewThumb.keyFor(frame, film, ev, size, date: date);
    _key = key;
    try {
      _tones = await c.paperTones(film);
    } catch (e) {
      debugPrint('papers: $e');
    }
    _tell();
    if (frame == null || key == null || _disposed) return;
    if (date) {
      _dated = (paper) => (
            key: PreviewThumb.keyFor(frame, film, ev, size, paper: paper, date: true),
            make: () => c.preview(frame, film: film, ev: ev, paper: paper, date: true, longEdge: size),
          );
    }
    final jpg = await previews.request(key, () => c.preview(frame, film: film, ev: ev, date: date, longEdge: size), first: true);
    _key = null;
    if (jpg == null || _disposed) {
      _tell();
      return;
    }
    try {
      _small = await _decode(jpg, smallWidth);
      _tell();
      _large = await _decode(jpg, largeWidth);
      _tell();
    } catch (e) {
      debugPrint('papers: $e');
    }
  }

  /// The frame printed on [p], small or [large]; null while it is made.
  ui.Image? on(Paper p, {bool large = false}) {
    final made = large ? _largeOf : _smallOf, src = large ? _large : _small;
    final img = made[p.key];
    // without a paper's tones (a core that knows no papers) its picture is the usual one's
    if (img == null && src != null && _making.add('${p.key}|$large')) {
      unawaited(_make(p.key, src, made).then((_) => large && !p.reference ? _develop(p.key) : null));
    }
    return img;
  }

  /// The large picture on [paper] developed on it, in place of the one by its tones, when it has the date. It is the
  /// preview the enlarger shows once this paper is chosen.
  Future<void> _develop(String paper) async {
    final it = _dated?.call(paper);
    if (it == null || _disposed) return;
    _asked.add(it.key);
    final jpg = await previews.request(it.key, it.make, first: true);
    _asked.remove(it.key);
    if (jpg == null || _disposed) return;
    try {
      final img = await _image(jpg, largeWidth);
      if (_disposed) {
        img.dispose();
        return;
      }
      final before = _largeOf[paper];
      _largeOf[paper] = img;
      _tell();
      before?.dispose();
    } catch (e) {
      debugPrint('papers: $e');
    }
  }

  Future<void> _make(String key, _Pixels src, Map<String, ui.Image> into) async {
    final t = _tones[key];
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(t == null ? src.rgba : t.apply(src.rgba), src.w, src.h, ui.PixelFormat.rgba8888, done.complete);
    final img = await done.future;
    if (_disposed) {
      img.dispose();
      return;
    }
    into[key] = img;
    _tell();
  }

  static Future<ui.Image> _image(Uint8List jpg, int width) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(jpg);
    final codec = await ui.instantiateImageCodecWithSize(buffer,
        getTargetSize: (w, h) => w <= width ? const ui.TargetImageSize() : ui.TargetImageSize(width: width));
    final img = (await codec.getNextFrame()).image;
    codec.dispose();
    return img;
  }

  static Future<_Pixels> _decode(Uint8List jpg, int width) async {
    final img = await _image(jpg, width);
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
    if (_key != null) previews.release(_key!);
    _asked.forEach(previews.release);
    for (final i in [..._smallOf.values, ..._largeOf.values]) {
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

/// The enlarger's preview of a frame once more, small: the picture on the box of the paper it is printed on. It asks
/// for the very preview the enlarger shows (the loader makes it once); nothing until it is there.
class PreviewPicture extends StatefulWidget {
  final Frame frame;
  final String film;
  final double ev;
  final String? paper;
  final bool date;
  const PreviewPicture({super.key, required this.frame, required this.film, required this.ev, this.paper, this.date = false});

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
    final key = PreviewThumb.keyFor(w.frame, w.film, w.ev, size, paper: w.paper, date: w.date);
    if (key == _key) return;
    final u = Ui.read(context);
    _loader = u.ui.previews;
    if (_key != null && _waiting) _loader!.release(_key!);
    _key = key;
    _waiting = false;
    if (_loader!.has(key)) {
      _bytes = _loader!.peek(key) ?? _bytes;
      return;
    }
    _waiting = true;
    _loader!.request(key, () => u.c.preview(w.frame, film: w.film, ev: w.ev, paper: w.paper, date: w.date, longEdge: size), first: true).then((v) {
      if (!mounted || _key != key) return;
      setState(() {
        _waiting = false;
        _bytes = v ?? _bytes;
      });
    });
  }

  @override
  void dispose() {
    if (_key != null && _waiting) _loader?.release(_key!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _bytes == null
      ? const SizedBox.expand()
      : Image.memory(_bytes!,
          fit: BoxFit.cover,
          cacheWidth: 240,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox.expand());
}
