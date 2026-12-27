// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The prints, full screen, one after another, with pinch zoom (the desktop opens them in the system's
// viewer). They are in the gallery as well (Pictures/Enlarger).
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show Drag;
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../widgets/icons.dart';

/// [picture]: shown in place of the files' own, for a print not made yet as the frame is shown now (its preview).
Future<void> openPrints(BuildContext context, List<String> files, {int initial = 0, String? title, Widget? picture}) {
  if (files.isEmpty) return Future.value();
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      pageBuilder: (_, _, _) => PrintViewer(files: files, initial: initial.clamp(0, files.length - 1), title: title, picture: picture),
      // the dark ground comes first, the print and its title over it after: the window's header never shows
      // through the title while it fades in
      transitionDuration: const Duration(milliseconds: 260),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      transitionsBuilder: (_, a, _, child) => Stack(
        fit: StackFit.expand,
        children: [
          FadeTransition(
            opacity: CurvedAnimation(
              parent: a,
              curve: const Interval(0, .45, curve: Curves.easeOut),
            ),
            child: const ColoredBox(color: Color(0xFF0A0908)),
          ),
          FadeTransition(
            opacity: CurvedAnimation(
              parent: a,
              curve: const Interval(.4, 1, curve: Curves.easeOut),
            ),
            child: child,
          ),
        ],
      ),
    ),
  );
}

class PrintViewer extends StatefulWidget {
  final List<String> files;
  final int initial;
  final String? title;
  final Widget? picture;
  const PrintViewer({super.key, required this.files, this.initial = 0, this.title, this.picture});

  @override
  State<PrintViewer> createState() => _PrintViewerState();
}

class _PrintViewerState extends State<PrintViewer> {
  late final PageController _pages = PageController(initialPage: widget.initial);
  late int _at = widget.initial;
  bool _zoomed = false;
  bool _chrome = true;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = baseName(widget.files[_at]);
    return Scaffold(
      backgroundColor: const Color(0xFF0A0908),
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            itemCount: widget.files.length,
            onPageChanged: (i) => setState(() => _at = i),
            itemBuilder: (context, i) => _ZoomPage(
              file: widget.files[i],
              picture: widget.picture,
              pages: _pages,
              onZoom: (z) {
                if (z != _zoomed) setState(() => _zoomed = z);
              },
              onTap: () => setState(() => _chrome = !_chrome),
            ),
          ),
          // the title bar along the top only (its shade must not darken the print)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedOpacity(
              opacity: _chrome ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !_chrome,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xCC000000), Color(0x00000000)],
                    ),
                  ),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 16, 18),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: context.l10n.back,
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: backIcon(),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.title != null)
                                  Text(widget.title!.toUpperCase(), style: T.kicker.copyWith(color: C.muted)),
                                Text(name, style: T.b, overflow: TextOverflow.ellipsis),
                              ],
                            ),
                          ),
                          Text('${_at + 1} / ${widget.files.length}', style: T.muted),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ZoomPage extends StatefulWidget {
  final String file;
  final Widget? picture;
  final PageController pages;
  final ValueChanged<bool> onZoom;
  final VoidCallback onTap;
  const _ZoomPage({required this.file, this.picture, required this.pages, required this.onZoom, required this.onTap});

  @override
  State<_ZoomPage> createState() => _ZoomPageState();
}

class _ZoomPageState extends State<_ZoomPage> with SingleTickerProviderStateMixin {
  final _tc = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _to;
  Offset _tapAt = Offset.zero;
  Drag? _swipe;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      if (_to != null) _tc.value = _to!.value;
    });
    _tc.addListener(() => widget.onZoom(_tc.value.getMaxScaleOnAxis() > 1.01));
  }

  @override
  void dispose() {
    _tc.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _doubleTap() {
    final zoomed = _tc.value.getMaxScaleOnAxis() > 1.01;
    final Matrix4 end;
    if (zoomed) {
      end = Matrix4.identity();
    } else {
      const s = 3.0;
      end = Matrix4.identity()
        ..translateByDouble(-_tapAt.dx * (s - 1), -_tapAt.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
    _to = Matrix4Tween(begin: _tc.value, end: end).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  // A quick flick can pass the page view's drag slop and this viewer's pan slop on the same touch event;
  // the viewer, deeper in the tree, then wins the gesture. At 1x its one-finger pan turns the page itself.
  void _panStart(ScaleStartDetails d) {
    if (d.pointerCount != 1 || _tc.value.getMaxScaleOnAxis() > 1.01 || !widget.pages.hasClients) return;
    _swipe = widget.pages.position.drag(
      DragStartDetails(globalPosition: d.focalPoint, localPosition: d.localFocalPoint),
      () => _swipe = null,
    );
  }

  void _panUpdate(ScaleUpdateDetails d) {
    final s = _swipe;
    if (s == null) return;
    if (d.pointerCount != 1) {
      // a second finger: a pinch, the page settles back
      _swipe = null;
      s.end(DragEndDetails(primaryVelocity: 0));
      return;
    }
    final dx = d.focalPointDelta.dx;
    s.update(DragUpdateDetails(
      globalPosition: d.focalPoint,
      localPosition: d.localFocalPoint,
      delta: Offset(dx, 0),
      primaryDelta: dx,
    ));
  }

  void _panEnd(ScaleEndDetails d) {
    final s = _swipe;
    if (s == null) return;
    _swipe = null;
    final v = d.velocity.pixelsPerSecond.dx;
    s.end(DragEndDetails(velocity: Velocity(pixelsPerSecond: Offset(v, 0)), primaryVelocity: v));
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final long = math.max(mq.size.width, mq.size.height) * mq.devicePixelRatio;
    // decoded at about the screen's size, with room for some zoom (a full 5184 px page is ~70 MB)
    final cache = math.min(5184, (long * 1.5).round());
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _tapAt = d.localPosition,
      onDoubleTap: _doubleTap,
      child: InteractiveViewer(
        transformationController: _tc,
        onInteractionStart: _panStart,
        onInteractionUpdate: _panUpdate,
        onInteractionEnd: _panEnd,
        minScale: 1,
        maxScale: 10,
        child: SizedBox.expand(
          child: widget.picture ??
              Image.file(
                File(widget.file),
                fit: BoxFit.contain,
                cacheWidth: cache,
                filterQuality: FilterQuality.medium,
                gaplessPlayback: true,
                errorBuilder: (context, _, _) => Center(child: Text(context.l10n.photoDidNotOpen, style: T.muted)),
              ),
        ),
      ),
    );
  }
}
