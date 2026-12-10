// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The caption under a print in the tray: the f-stop (from the roll's log), the shutter speed and ISO (from the
// RAW's header, learnt with its thumbnail) and the time: „f/5 · 1/60 · ISO 800 · 18:03“. Where it does not
// fit, the least needed parts go first (the time, then the ISO, ...).
import 'package:material_ui/material_ui.dart';

import '../../domain/cr2_header.dart';
import '../../domain/models.dart';
import '../ui_state.dart';

/// The caption's texts, from the fullest to the shortest.
List<String> captionChoices({String fstop = '', ShotInfo? shot, String time = ''}) {
  final f = fstop.isNotEmpty ? 'f/$fstop' : null;
  final s = shot?.shutter;
  final iso = shot?.isoLabel;
  final t = time.isNotEmpty ? time : null;
  String join(List<String?> p) => p.whereType<String>().join(' · ');
  final out = <String>[];
  for (final c in [
    [f, s, iso, t],
    [f, s, iso],
    [f, s],
    [f],
  ]) {
    final x = join(c);
    if (!out.contains(x)) out.add(x);
  }
  return out;
}

class FrameCaption extends StatefulWidget {
  final Frame frame;

  /// The thumbnail size the print asks for: the caption waits for that request (which reads the RAW's header)
  /// rather than read the header a second time.
  final int thumbSize;
  final TextStyle style;
  const FrameCaption({super.key, required this.frame, required this.thumbSize, required this.style});

  @override
  State<FrameCaption> createState() => _FrameCaptionState();
}

class _FrameCaptionState extends State<FrameCaption> {
  ShotInfo? _shot;
  String? _key;
  String? _thumbKey;
  bool _waitingThumb = false;
  bool _waitingShot = false;
  Ui? _u;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _want();
  }

  @override
  void didUpdateWidget(FrameCaption old) {
    super.didUpdateWidget(old);
    if (old.frame.read != widget.frame.read || old.thumbSize != widget.thumbSize) _want();
  }

  void _want() {
    final u = _u = Ui.read(context);
    final ref = widget.frame.read;
    final key = ref.path;
    if (key == _key) return;
    _release();
    _key = key;
    _shot = null;
    final shots = u.ui.shots;
    if (shots.has(key)) {
      _shot = shots.peek(key);
      return;
    }
    // after the print's own thumbnail (which learns the shot from the header it reads)
    final tk = _thumbKey = UiState.thumbKey(ref, widget.thumbSize);
    _waitingThumb = !u.ui.thumbs.has(tk);
    final thumb = u.ui.thumbs.request(tk, () => u.c.thumbnail(ref, size: widget.thumbSize));
    thumb.whenComplete(() {
      if (!mounted || _key != key) return;
      _waitingThumb = false;
      _waitingShot = true;
      shots.request(key, () => u.c.shot(ref)).then((v) {
        if (!mounted || _key != key) return;
        _waitingShot = false;
        if (v != null) setState(() => _shot = v);
      });
    });
  }

  void _release() {
    final u = _u;
    if (u == null) return;
    if (_waitingThumb && _thumbKey != null) u.ui.thumbs.release(_thumbKey!);
    if (_waitingShot && _key != null) u.ui.shots.release(_key!);
    _waitingThumb = _waitingShot = false;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.frame;
    final choices = captionChoices(fstop: f.fstop, shot: _shot, time: f.time);
    return LayoutBuilder(builder: (context, c) {
      final scaler = MediaQuery.textScalerOf(context);
      var text = choices.last;
      for (final x in choices) {
        final tp = TextPainter(
          text: TextSpan(text: x, style: widget.style),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final w = tp.width;
        tp.dispose();
        if (w <= c.maxWidth) {
          text = x;
          break;
        }
      }
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: widget.style);
    });
  }
}
