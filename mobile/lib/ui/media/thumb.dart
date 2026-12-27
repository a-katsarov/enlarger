// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A frame's or a print's small picture, from the controller's thumbnail cache, fading in when it is there
// (the window keeps an <img> hidden until its thumbnail arrives).
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../ui_state.dart';
import 'loader.dart';

/// The thumbnail size to ask for: 480 as the window, 1100 for large prints (app.js bigThumbs).
int thumbSizeFor(double logicalWidth) => logicalWidth > 300 ? 1100 : 480;

class PrintThumb extends StatefulWidget {
  final FileRef? file;
  final int size;
  final BoxFit fit;

  /// Colour filter for the darkroom (prints under the safelight).
  final ColorFilter? filter;
  const PrintThumb(this.file, {super.key, this.size = 480, this.fit = BoxFit.cover, this.filter});

  @override
  State<PrintThumb> createState() => _ThumbState();
}

class _ThumbState extends State<PrintThumb> {
  LifoLoader<File>? _loader;
  File? _file;
  String? _key;
  bool _waiting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _want();
  }

  @override
  void didUpdateWidget(PrintThumb old) {
    super.didUpdateWidget(old);
    if (old.file != widget.file || old.size != widget.size) _want();
  }

  void _want() {
    final f = widget.file;
    final u = Ui.read(context);
    _loader = u.ui.thumbs;
    final key = f == null ? null : UiState.thumbKey(f, widget.size);
    if (key == _key) return;
    _releaseOld(u);
    _key = key;
    _file = null;
    if (f == null || key == null) return;
    if (u.ui.thumbs.has(key)) {
      _file = u.ui.thumbs.peek(key);
      return;
    }
    _waiting = true;
    u.ui.thumbs.request(key, () => u.c.thumbnail(f, size: widget.size)).then((v) {
      if (!mounted || _key != key) return;
      _waiting = false;
      if (v != null) setState(() => _file = v);
    });
  }

  void _releaseOld(Ui u) {
    if (_key != null && _waiting) u.ui.thumbs.release(_key!);
    _waiting = false;
  }

  @override
  void dispose() {
    final k = _key;
    if (k != null && _waiting) _loader?.release(k);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = _file;
    if (f == null) return const SizedBox.expand();
    return LayoutBuilder(builder: (context, c) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final w = c.maxWidth.isFinite ? (c.maxWidth * dpr).round() : null;
      Widget img = Image.file(
        f,
        fit: widget.fit,
        width: double.infinity,
        height: double.infinity,
        cacheWidth: w != null && w > 0 ? w : null,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: (context, child, frame, sync) => sync
            ? child
            : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 220), child: child),
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      );
      if (widget.filter != null) img = ColorFiltered(colorFilter: widget.filter!, child: img);
      return img;
    });
  }
}

/// A print developed small with an exposure correction (app.js pvImg), in place of the frame's thumbnail.
/// While a new one is being made the one shown before stays, dimmed, under a spinner (the thumbnail if
/// there is none yet), so the tile never goes blank or jumps.
class PreviewThumb extends StatefulWidget {
  final Frame frame;
  final String film;
  final double ev;
  final int size;

  /// The colour filter it is shot through (its key); null: none.
  final String? filter;

  /// Another paper than the film's usual one (its key); null: the usual one.
  final String? paper;

  /// With its date in the corner (the settings' “Date stamp”).
  final bool date;

  /// Made before the other previews waiting (the focused frame).
  final bool first;

  /// While the print is being made: a turning spinner over the old picture, or (false) a still label in
  /// the corner (the enlarger's big frame: nothing turns for as long as a print takes).
  final bool spinner;

  /// [BoxFit.contain]: the whole frame, full screen, decoded at its own size to be zoomed into.
  final BoxFit fit;
  const PreviewThumb(
      {super.key,
      required this.frame,
      required this.film,
      required this.ev,
      this.filter,
      this.paper,
      this.date = false,
      this.size = 480,
      this.first = false,
      this.spinner = true,
      this.fit = BoxFit.cover});

  /// The loader's key of a preview.
  static String keyFor(Frame frame, String film, double ev, int size, {String? filter, String? paper, bool date = false}) =>
      '${frame.read.path}|$film${filter == null ? '' : '+$filter'}${paper == null ? '' : '@$paper'}${date ? '#date' : ''}|${ev.toStringAsFixed(2)}|$size';

  @override
  State<PreviewThumb> createState() => _PreviewThumbState();
}

class _PreviewThumbState extends State<PreviewThumb> {
  LifoLoader<Uint8List>? _loader;

  /// The preview on screen (perhaps of an earlier EV while the new one is made).
  Uint8List? _bytes;
  String? _key;
  bool _waiting = false;
  bool _failed = false;

  String _keyFor() => PreviewThumb.keyFor(widget.frame, widget.film, widget.ev, widget.size,
      filter: widget.filter, paper: widget.paper, date: widget.date);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _want();
  }

  @override
  void didUpdateWidget(PreviewThumb old) {
    super.didUpdateWidget(old);
    if (old.frame.read.path != widget.frame.read.path) _bytes = null;
    _want();
  }

  void _want() {
    final key = _keyFor();
    if (key == _key) return;
    final u = Ui.read(context);
    _loader = u.ui.previews;
    if (_key != null && _waiting) u.ui.previews.release(_key!);
    _key = key;
    _waiting = false;
    _failed = false;
    if (u.ui.previews.has(key)) {
      final v = u.ui.previews.peek(key);
      if (v != null) {
        _bytes = v;
      } else {
        _failed = true;
      }
      return;
    }
    _waiting = true;
    u.ui.previews
        .request(
            key,
            () => u.c.preview(widget.frame,
                film: widget.film, ev: widget.ev, filter: widget.filter, paper: widget.paper, date: widget.date, longEdge: widget.size),
            first: widget.first)
        .then((v) {
      if (!mounted || _key != key) return;
      setState(() {
        _waiting = false;
        if (v != null) {
          _bytes = v;
        } else {
          _failed = true;
        }
      });
    });
  }

  @override
  void dispose() {
    if (_key != null && _waiting) _loader?.release(_key!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = _failed ? null : _bytes;
    final thumb = PrintThumb(widget.frame.read, size: widget.size, fit: widget.fit);
    Widget pic = b == null
        ? thumb
        : LayoutBuilder(builder: (context, c) {
            final w = c.maxWidth.isFinite ? (c.maxWidth * MediaQuery.devicePixelRatioOf(context)).round() : 0;
            return Image.memory(b,
                fit: widget.fit,
                width: double.infinity,
                height: double.infinity,
                cacheWidth: w > 0 && widget.fit == BoxFit.cover ? w : null,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => thumb);
          });
    return Stack(fit: StackFit.expand, children: [
      AnimatedOpacity(opacity: _waiting ? .5 : 1, duration: const Duration(milliseconds: 180), child: pic),
      if (_waiting && !widget.spinner)
        Positioned(
          right: 8,
          bottom: 8,
          child: Container(
            key: const ValueKey('preview-pending'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xC70A0505), borderRadius: BorderRadius.circular(999)),
            child: Text(context.l10n.developingPreview, style: const TextStyle(fontSize: 11, color: Colors.white)),
          ),
        ),
      if (_waiting && widget.spinner)
        Center(
          child: Semantics(
            label: context.l10n.developingPreview,
            child: Container(
              width: 36,
              height: 36,
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(color: Color(0xB80F0E0D), shape: BoxShape.circle),
              child: const CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
            ),
          ),
        ),
    ]);
  }
}

/// The frame's own exposure correction on its print: „+0.3 EV“.
class EvTag extends StatelessWidget {
  final double ev;
  const EvTag(this.ev, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(7, 1, 7, 2),
        decoration: BoxDecoration(
          color: const Color(0xB80F0E0D),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0x8CE5483A)),
        ),
        child: Text('${stops(ev)} EV',
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white)),
      );
}
