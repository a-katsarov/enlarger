// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The darkroom while it develops (app.js darkroomScreen): red safelight, the prints coming up in the tray
// of developer, the timer's dial, a clothes line with a peg for every print, and “Stop”.
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../../domain/develop_queue.dart';
import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../media/thumb.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../phone/sheet.dart';
import '../platform/develop_service.dart';
import '../widgets/common.dart';
import '../widgets/similar_to.dart';
import 'dev_session.dart';
import 'failed_list.dart';

/// Prints seen under the safelight (filter: sepia(.7) hue-rotate(-30deg) saturate(1.6) brightness(.85)).
final ColorFilter safelightFilter = ColorFilter.matrix(cssFilter(sepia: .7, hue: -30, saturate: 1.6, brightness: .85));

/// A CSS filter chain (sepia, hue-rotate, saturate, brightness, contrast) as one colour matrix.
List<double> cssFilter({double sepia = 0, double hue = 0, double saturate = 1, double brightness = 1, double contrast = 1}) {
  List<double> mul(List<double> a, List<double> b) {
    // 4x5 matrices (rows), b applied after a: b * a
    final out = List<double>.filled(20, 0);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 5; c++) {
        var v = c == 4 ? b[r * 5 + 4] : 0.0;
        for (var k = 0; k < 4; k++) {
          v += b[r * 5 + k] * (c == 4 ? (k < 4 ? a[k * 5 + 4] : 0) : a[k * 5 + c]);
        }
        out[r * 5 + c] = v;
      }
    }
    return out;
  }

  List<double> rgb(List<double> m3, {List<double> offset = const [0, 0, 0]}) => [
        m3[0], m3[1], m3[2], 0, offset[0], //
        m3[3], m3[4], m3[5], 0, offset[1],
        m3[6], m3[7], m3[8], 0, offset[2],
        0, 0, 0, 1, 0,
      ];
  final s = 1 - sepia;
  final sep = rgb([
    .393 + .607 * s, .769 - .769 * s, .189 - .189 * s, //
    .349 - .349 * s, .686 + .314 * s, .168 - .168 * s,
    .272 - .272 * s, .534 - .534 * s, .131 + .869 * s,
  ]);
  final a = hue * math.pi / 180, cs = math.cos(a), sn = math.sin(a);
  final hr = rgb([
    .213 + cs * .787 - sn * .213, .715 - cs * .715 - sn * .715, .072 - cs * .072 + sn * .928, //
    .213 - cs * .213 + sn * .143, .715 + cs * .285 + sn * .140, .072 - cs * .072 - sn * .283,
    .213 - cs * .213 - sn * .787, .715 - cs * .715 + sn * .715, .072 + cs * .928 + sn * .072,
  ]);
  final t = saturate;
  final sat = rgb([
    .213 + .787 * t, .715 - .715 * t, .072 - .072 * t, //
    .213 - .213 * t, .715 + .285 * t, .072 - .072 * t,
    .213 - .213 * t, .715 - .715 * t, .072 + .928 * t,
  ]);
  final br = rgb([brightness, 0, 0, 0, brightness, 0, 0, 0, brightness]);
  final o = (.5 - .5 * contrast) * 255;
  final ct = rgb([contrast, 0, 0, 0, contrast, 0, 0, 0, contrast], offset: [o, o, o]);
  var m = sep;
  for (final x in [hr, sat, br, ct]) {
    m = mul(m, x);
  }
  return m;
}

class DarkroomScreen extends StatefulWidget {
  final DevSession session;
  const DarkroomScreen(this.session, {super.key});

  @override
  State<DarkroomScreen> createState() => _DarkroomScreenState();
}

class _DarkroomScreenState extends State<DarkroomScreen> with SingleTickerProviderStateMixin {
  late final DialClock _clock = DialClock.of(widget.session);
  // every frame: the dial's seconds run down smoothly between the engine's reports
  late final Ticker _ticker = createTicker(_clock.tick);

  @override
  void initState() {
    super.initState();
    _ticker.start();
    // the notification of the service that keeps developing with the screen locked; its “Stop” stops after
    // the frame in the developer, as the button by the tray does first
    widget.session.addListener(_notice);
    DevelopNotice.onStop((reason) => reason == 'timeout' ? widget.session.stopForTimeout() : widget.session.stopAfterCurrent());
    WidgetsBinding.instance.addPostFrameCallback((_) => _notice());
  }

  int _noticed = -1;

  void _notice() {
    if (!mounted) return;
    final d = widget.session;
    if (d.finished) {
      DevelopNotice.stop();
      return;
    }
    final key = d.done.length * 1000 + d.total + (d.finishing ? 500000 : 0);
    if (key == _noticed) return;
    _noticed = key;
    final l = context.l10n;
    DevelopNotice.update(
      title: l.noticeTitle(d.done.length, d.total),
      text: d.finishing ? l.finishingFrame : l.noticeText,
      stop: d.finishing ? '' : l.stopAfterFrame,
      channel: l.developingNow,
      done: d.done.length,
      total: d.total,
      timeout: l.noticeTimeout,
    );
  }

  @override
  void dispose() {
    widget.session.removeListener(_notice);
    DevelopNotice.onStop(null);
    DevelopNotice.stop();
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.session;
    return PopScope(
      canPop: false,
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) => LayoutBuilder(builder: (context, cons) {
          final wide = isTablet(context) || (cons.maxWidth >= 700 && cons.maxWidth > cons.maxHeight * 1.05);
          final line = SizedBox(height: wide ? 120 : 96, child: ClothesLine(session: d));
          final tray = DevTray(session: d);
          final side = _Side(session: d, clock: _clock, compact: !wide);
          if (!wide) return _PhoneDarkroom(session: d, clock: _clock);
          if (wide) {
            return Column(children: [
              line,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 60),
                  child: Row(children: [
                    Expanded(flex: 13, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620), child: tray))),
                    const SizedBox(width: 50),
                    Expanded(flex: 10, child: SingleChildScrollView(child: side)),
                  ]),
                ),
              ),
              SizedBox(height: 70, child: Center(child: _Chip(session: d))),
            ]);
          }
          return Column(children: [
            line,
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: tray),
                  const SizedBox(height: 18),
                  side,
                ]),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

/// The developer's tray with the print in it, coming up as it develops.
class DevTray extends StatelessWidget {
  final DevSession session;
  const DevTray({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    final d = session;
    final cur = d.current;
    final last = d.done.lastWhereOrNull((x) => x.ok);
    FileRef? pic;
    double p;
    if (cur != null) {
      pic = cur.frame.read;
      final k = d.fraction.clamp(0.0, 1.0);
      p = math.min(.96, 1 - (1 - k) * (1 - k));
    } else if (last != null) {
      pic = LocalFile(last.jpgPath!);
      p = 1;
    } else {
      p = 0;
    }
    final key = cur != null ? '${cur.roll}-${cur.name}' : (last != null ? 'done-${last.jpgPath}' : 'none');
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: const Color(0xFF5A2219)),
          gradient: const LinearGradient(begin: Alignment(-.5, -1), end: Alignment(.5, 1), colors: [Color(0xFF3A1611), Color(0xFF210B08)]),
          boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 60, offset: Offset(0, 30), spreadRadius: -20)],
        ),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF1B0807), width: 6),
            gradient: const RadialGradient(center: Alignment(0, -.2), colors: [Color(0xFF3B1912), Color(0xFF1D0A08)]),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(fit: StackFit.expand, children: [
            const RepaintBoundary(child: _Ripple()),
            if (pic != null)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 700),
                switchInCurve: Curves.easeOut,
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(scale: Tween(begin: 1.05, end: 1.0).animate(a), child: child),
                ),
                child: RepaintBoundary(key: ValueKey(key), child: _PrintInTray(file: pic, p: p)),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: Text(context.l10n.developerLabel,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 10, letterSpacing: 3, color: Color(0xFF7B3A2C))),
            ),
          ]),
        ),
      ),
    );
  }
}

class _PrintInTray extends StatelessWidget {
  final FileRef file;
  final double p;
  const _PrintInTray({required this.file, required this.p});

  @override
  Widget build(BuildContext context) {
    final m = cssFilter(
      sepia: .75,
      hue: -28,
      saturate: 1.5,
      brightness: .85 + .55 * (1 - p),
      contrast: .4 + .6 * p,
    );
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth * .76;
      return Center(
        child: Transform.translate(
          offset: Offset(c.maxWidth * .03, c.maxHeight * .0),
          child: Transform.rotate(
            angle: -2 * math.pi / 180,
            child: Container(
              width: w,
              padding: EdgeInsets.fromLTRB(w * .034, w * .034, w * .034, w * .044),
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.all(Radius.circular(2)),
                gradient: LinearGradient(
                  begin: Alignment(-.3, -1),
                  end: Alignment(.3, 1),
                  colors: [Color(0xFFF3DCD2), Color(0xFFEBCDC1), Color(0xFFE1BFB2)],
                  stops: [0, .6, 1],
                ),
                boxShadow: [
                  BoxShadow(color: Color(0xA6000000), blurRadius: 30, offset: Offset(0, 18), spreadRadius: -6),
                  BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 2)),
                ],
              ),
              child: AspectRatio(
                aspectRatio: 3 / 2,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: p),
                  duration: const Duration(milliseconds: 300),
                  // the print's fading in is in its colour matrix (alpha): an Opacity would draw it into a layer
                  // of its own every frame
                  builder: (context, pp, _) => PrintThumb(file, size: 900, filter: ColorFilter.matrix([...m]..[18] = (.03 + .97 * pp).clamp(0, 1))),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

class _Ripple extends StatefulWidget {
  const _Ripple();

  @override
  State<_Ripple> createState() => _RippleState();
}

class _RippleState extends State<_Ripple> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 5))..repeat(reverse: true);

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        builder: (context, _) => Transform.scale(
          scale: 1 + .15 * Curves.easeInOut.transform(_a.value),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: .9,
                colors: [Color(0x00000000), Color(0x00000000), Color(0x0DFF785A), Color(0x00000000)],
                stops: [0, .30, .31, .34],
              ),
            ),
          ),
        ),
      );
}

/// The clothes line: a peg for every print, filled as they come.
class ClothesLine extends StatefulWidget {
  final DevSession? session;

  /// Lights on: the prints made, as they are.
  final List<FrameDone>? prints;
  final bool safelight;

  /// Bigger prints (lights on, on a phone: B6).
  final double scale;
  const ClothesLine({super.key, this.session, this.prints, this.safelight = true, this.scale = 1});

  @override
  State<ClothesLine> createState() => _ClothesLineState();
}

class _ClothesLineState extends State<ClothesLine> {
  final _scroll = ScrollController();
  int _seen = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.session;
    final done = widget.prints ?? d?.done ?? const <FrameDone>[];
    final total = widget.prints?.length ?? d?.total ?? 0;
    if (done.length != _seen) {
      _seen = done.length;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final view = _scroll.position.viewportDimension;
        final x = (done.length - 1) * (70 * widget.scale + 12) + 35 * widget.scale - view / 2;
        _scroll.animateTo(x.clamp(0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 400), curve: Curves.easeOut);
      });
    }
    return Stack(children: [
      Positioned(
        left: 30,
        right: 30,
        top: 18,
        child: Transform.rotate(
          angle: -.15 * math.pi / 180,
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              gradient: const LinearGradient(colors: [Color(0xFF4A2C22), Color(0xFF8A5A45), Color(0xFF4A2C22)]),
            ),
          ),
        ),
      ),
      ListView.builder(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(30, 10, 30, 0),
        itemCount: total,
        itemBuilder: (context, i) => Padding(
          padding: const EdgeInsets.only(right: 12),
          child: _Slot(done: i < done.length ? done[i] : null, safelight: widget.safelight, scale: widget.scale),
        ),
      ),
    ]);
  }
}

class _Slot extends StatelessWidget {
  final FrameDone? done;
  final bool safelight;
  final double scale;
  const _Slot({required this.done, required this.safelight, this.scale = 1});

  @override
  Widget build(BuildContext context) {
    final d = done;
    Widget paper;
    if (d == null) {
      paper = Container(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x40E28C6E)),
          borderRadius: BorderRadius.circular(2),
        ),
      );
    } else {
      paper = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 600),
        curve: const Cubic(.3, 1.6, .5, 1),
        builder: (context, t, child) => Opacity(
          opacity: t.clamp(0, 1),
          child: Transform.translate(
            offset: Offset(0, -30 * (1 - t)),
            child: Transform.rotate(alignment: Alignment.topCenter, angle: (1 - t) * -6 * math.pi / 180, child: child),
          ),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 9),
          decoration: BoxDecoration(
            color: const Color(0xFFF1E7DC),
            border: d.ok ? null : Border.all(color: const Color(0x99FF5A3C)),
            boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 10, offset: Offset(0, 6))],
          ),
          child: Stack(fit: StackFit.expand, children: [
            if (d.ok && d.jpgPath != null) PrintThumb(LocalFile(d.jpgPath!), filter: safelight ? safelightFilter : null),
            Positioned(
              right: 1,
              bottom: -9,
              child: Text(two(d.frame.no), style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w700, color: Color(0xFF8B7A6E))),
            ),
          ]),
        ),
      );
    }
    final k = scale;
    return SizedBox(
      width: 70 * k,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(left: 0, right: 0, top: 8, height: 56 * k, child: Transform.rotate(angle: (((done?.frame.no ?? 0) % 3) - 1) * .03 * (k > 1 ? 1 : 0), child: paper)),
        Positioned(
          left: 35 * k - 5,
          top: -6,
          child: Container(
            width: 10,
            height: 26,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              gradient: const LinearGradient(colors: [Color(0xFF8A5F3C), Color(0xFFC9935E), Color(0xFF8A5F3C)]),
              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 4, offset: Offset(0, 2))],
            ),
          ),
        ),
      ]),
    );
  }
}

class _Side extends StatelessWidget {
  final DevSession session;
  final DialClock clock;
  final bool compact;
  const _Side({required this.session, required this.clock, required this.compact});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final d = session;
    final cur = d.current ?? (d.planned.isNotEmpty && d.done.length < d.planned.length ? d.planned[d.done.length] : null);
    // the roll by its key (two rolls can have one number); its number, as shown
    final rollNo = cur?.roll ?? (d.done.isNotEmpty ? d.done.last.frame.roll : null);
    final shownNo = cur?.number ?? (d.done.isNotEmpty ? d.done.last.frame.number : null);
    final r = rollNo == null ? null : u.c.roll(rollNo);
    final film = r == null ? null : u.c.films[u.c.selection.filmOf(r)];
    final order = d.rollOrder;
    final inRoll = d.planned.where((f) => f.roll == rollNo).length;
    final doneHere = d.done.where((f) => f.frame.roll == rollNo).length;
    final phase = d.stopping ? l.phaseStopping : (!d.started ? l.phaseGettingReady : (d.finished ? l.phaseDone : l.developing));
    final what = d.current != null
        ? '${l.frameInDeveloper(two(d.current!.no))}${d.stage == 'copy' ? ' · ${l.copyingRawFile}' : ''} · ${(d.fraction * 100).round()}%'
        : (d.started ? l.drying : l.findingFrames);
    final dial = SizedBox(
      width: compact ? 120 : 190,
      height: compact ? 120 : 190,
      // its own layer: turning every frame, it repaints nothing else (the tray's shadows, the prints)
      child: RepaintBoundary(
        child: CustomPaint(painter: DialPainter.live(clock, run: d.total == 0 ? 0 : d.done.length / d.total, seconds: l.seconds)),
      ),
    );
    final stats = Wrap(spacing: 26, runSpacing: 8, children: [
      _Stat('${d.done.length}/${d.total}', l.statDeveloped),
      ValueListenableBuilder<String>(valueListenable: clock.left, builder: (context, left, _) => _Stat(left, l.statLeft)),
      _Stat('1', l.statAtATime),
    ]);
    // first “Stop after this frame”, then “Stop now” (the owner's decision of 12.12.2026)
    final stop = Btn(d.finishing ? l.stopNow : l.stopAfterFrame,
        key: const ValueKey('stop'),
        icon: Icons.stop_rounded,
        kind: BtnKind.stop,
        onPressed: d.stopping || d.finished
            ? null
            : d.finishing
                ? () {
                    d.stop();
                    u.c.stop();
                  }
                : d.stopAfterCurrent);
    final head = [
      Kicker(shownNo == null ? l.developing : l.roll(three(shownNo)), color: C.darkKicker),
      const SizedBox(height: 6),
      if (film != null && film.stock) SimilarTo(size: compact ? 15 : 19, color: C.darkSub),
      Text(film?.displayTitle ?? r?.film ?? '', style: T.h(compact ? 34 : 48, color: C.darkHi)),
      const SizedBox(height: 4),
      if (rollNo != null && inRoll > 0)
        Text(l.frameOfRoll(math.min(doneHere + 1, inRoll), inRoll, order.indexOf(rollNo) + 1, order.length),
            style: const TextStyle(color: C.darkSub)),
    ];
    if (compact) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ...head,
        const SizedBox(height: 14),
        Row(children: [
          dial,
          const SizedBox(width: 18),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(phase, style: T.h(24, color: C.darkHi)),
              const SizedBox(height: 4),
              Text(what, style: const TextStyle(color: C.darkSub, fontSize: 13.5)),
              const SizedBox(height: 10),
              stats,
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        Align(alignment: Alignment.centerLeft, child: stop),
        if (d.failed > 0 || d.infos.isNotEmpty) ...[const SizedBox(height: 14), FailedList(d, dark: true)],
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      ...head,
      const SizedBox(height: 22),
      dial,
      const SizedBox(height: 22),
      Text(phase, style: T.h(28, color: C.darkHi)),
      const SizedBox(height: 4),
      Text(what, style: const TextStyle(color: C.darkSub)),
      const SizedBox(height: 10),
      stats,
      const SizedBox(height: 18),
      stop,
      if (d.failed > 0 || d.infos.isNotEmpty) ...[const SizedBox(height: 14), FailedList(d, dark: true)],
    ]);
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat(this.value, this.label);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: T.h(30, color: C.darkHi)),
        Text(label.toUpperCase(),
            style: const TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 10, letterSpacing: 1.6, color: Color(0xFFA8604F))),
      ]);
}

class _Chip extends StatelessWidget {
  final DevSession session;
  const _Chip({required this.session});

  @override
  Widget build(BuildContext context) {
    final cur = session.current;
    if (cur == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.fromLTRB(5, 5, 14, 5),
      decoration: BoxDecoration(
        color: const Color(0x8046140E),
        border: Border.all(color: const Color(0xFF5A2219)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        ClipOval(
          child: SizedBox(
            width: 30,
            height: 30,
            child: PrintThumb(cur.frame.read, filter: ColorFilter.matrix(cssFilter(sepia: .8, hue: -30, saturate: 1.5, brightness: .75))),
          ),
        ),
        const SizedBox(width: 10),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: '№ ${two(cur.no)}', style: const TextStyle(color: C.darkHi, fontWeight: FontWeight.w700)),
            TextSpan(text: context.l10n.inTheDeveloper),
          ]),
          style: const TextStyle(fontSize: 13, color: C.darkInk),
        ),
      ]),
    );
  }
}

/// A spring darkroom timer: the dial, its numbers turned to the centre, is wound to the time and turns back
/// under the fixed pointer at the top until 0 is there; the inner ring is the whole job.
class DialPainter extends CustomPainter {
  final double _fixed;
  final DialClock? _clock;
  final double run;

  /// The word under the numbers (“SECONDS”).
  final String seconds;
  DialPainter({required double remaining, required this.run, this.seconds = 'SECONDS'})
      : _fixed = remaining,
        _clock = null;

  /// Repainted by the clock itself, every frame it moves, without a rebuild.
  DialPainter.live(DialClock clock, {required this.run, this.seconds = 'SECONDS'})
      : _fixed = 0,
        _clock = clock,
        super(repaint: clock);

  double get remaining => _clock?.shown ?? _fixed;

  /// The turning face (ticks and numbers), recorded once: text laid out every frame is not cheap.
  static ui.Picture? _face;

  static ui.Picture _recordFace() {
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    Offset pt(double deg, double r) => Offset(100 + math.sin(deg * math.pi / 180) * r, 100 - math.cos(deg * math.pi / 180) * r);
    Paint stroke(Color col, double w) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 60; i++) {
      final big = i % 5 == 0;
      canvas.drawLine(pt(i * 6.0, big ? 70 : 74), pt(i * 6.0, 78), stroke(big ? const Color(0xFFC9634D) : const Color(0xFF7A3426), big ? 1.8 : 1));
      if (big && i % 10 != 0) canvas.drawCircle(pt(i * 6.0, 61), 1.6, Paint()..color = const Color(0xFF8A3C2C));
    }
    for (final n in [0, 10, 20, 30, 40, 50]) {
      final p = pt(n * 6.0, 61);
      final tp = TextPainter(
        text: TextSpan(text: '$n', style: const TextStyle(fontFamily: F.mono, fontWeight: FontWeight.w600, fontSize: 12, color: C.darkHi)),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(n * 6 * math.pi / 180);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
      tp.dispose();
    }
    return rec.endRecording();
  }

  /// The word under the numbers, laid out once (again when the language changes).
  static TextPainter? _label;
  static String? _labelText;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200);
    const c = Offset(100, 100);
    Paint stroke(Color col, double w) => Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, 93, Paint()..color = const Color(0xFF160706));
    canvas.drawCircle(c, 93, stroke(const Color(0xFF3A1510), 1));
    canvas.drawCircle(c, 78, Paint()..color = const Color(0xFF2A0F0B));
    final span = math.min(359.5, remaining * 6);
    canvas.save();
    canvas.translate(100, 100);
    canvas.rotate(-span * math.pi / 180);
    canvas.translate(-100, -100);
    if (span >= .5) {
      const r = 85.5;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, span * math.pi / 180, false,
          stroke(const Color(0xFF8F2C1F).withValues(alpha: .85), 4));
    }
    canvas.drawPicture(_face ??= _recordFace());
    canvas.restore();
    canvas.drawCircle(c, 78, stroke(const Color(0xFF6A2A1E), 2));
    canvas.drawCircle(c, 47, stroke(const Color(0xFF4A1C15), 1));
    if (run > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: 47), -math.pi / 2, run.clamp(0, 1) * 2 * math.pi, false, stroke(const Color(0xFFB8452F), 2));
    }
    if (_labelText != seconds) {
      _label?.dispose();
      _label = null;
      _labelText = seconds;
    }
    final l = _label ??= TextPainter(
      text: TextSpan(
          text: seconds,
          style: const TextStyle(fontFamily: F.mono, fontWeight: FontWeight.w600, fontSize: 6.5, letterSpacing: 1.17, color: Color(0xFF9A5444))),
      textDirection: TextDirection.ltr,
    )..layout();
    l.paint(canvas, Offset(100 - l.width / 2, 103 - l.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    final mark = Path()
      ..moveTo(93.5, 9)
      ..lineTo(106.5, 9)
      ..lineTo(100, 19.5)
      ..close();
    canvas.drawPath(mark, Paint()..color = C.accentHi);
  }

  @override
  bool shouldRepaint(DialPainter old) =>
      old._clock != _clock || old._fixed != _fixed || old.run != run || old.seconds != seconds;
}

/// What the dial needs from a run: the frame in the developer (null when none is), the seconds left of it by
/// the engine's last report, when that report came, and the seconds of the frames after it.
typedef DialReading = ({Object? frame, double frameLeft, DateTime? at, double after});

/// The timer's seconds as a darkroom timer shows them. The engine reports how far a frame is only a few times
/// a second (and copying a RAW from the card once, at its end), and its estimates go up as well as down, so
/// the seconds worked out from each report move in steps, both ways. Here the hand only runs down while a
/// frame is in the developer: a second each second, faster when a report says less is left than shown,
/// slower (down to standing still) when it says more; only its speed is eased, never its position. The one
/// move the other way is the wind-up when the next frame goes in.
class DialClock extends ChangeNotifier {
  final DialReading Function() read;
  final DateTime Function() now;
  DialClock(this.read, {this.now = DateTime.now});

  factory DialClock.of(DevSession d) => DialClock(() {
        final rest = d.finished ? 0 : d.total - d.done.length;
        final cur = d.finished ? null : d.current;
        return (
          frame: cur == null ? null : '${cur.roll}-${cur.name}',
          frameLeft: cur == null ? 0.0 : d.avgSecs * (1 - d.fraction.clamp(0.0, 1.0)),
          at: d.progressAt,
          after: math.max(0, rest - (cur != null ? 1 : 0)) * d.avgSecs,
        );
      });

  /// How long the wind-up takes.
  static const windTime = .6;

  /// The fastest the hand runs down (seconds a second), catching up with a report or going back to 0.
  static const maxRate = 4.0;

  /// Seconds on the dial: what is left of the frame in the developer.
  double shown = 0;

  /// The whole run's time left, as the “left” figure shows it.
  final ValueNotifier<String> left = ValueNotifier('0:00');

  Duration? _last;
  Object? _frame;
  double _rate = 1;

  // the wind-up: from, to, and how far along (null when not winding)
  double _windFrom = 0, _windTo = 0;
  double? _wind;

  /// What the last report says is left of the frame, run down by the time since it.
  double _target(DialReading r) {
    final since = r.at == null ? 0.0 : math.max(0.0, now().difference(r.at!).inMicroseconds / 1e6);
    return math.max(0.0, r.frameLeft - since);
  }

  void tick(Duration elapsed) {
    final dt = _last == null ? 0.0 : (elapsed - _last!).inMicroseconds / 1e6;
    _last = elapsed;
    final r = read();
    final t = r.frame == null ? 0.0 : _target(r);
    var s = shown;
    if (r.frame != null && r.frame != _frame) {
      // the next frame goes in: wind the dial up to its time
      _frame = r.frame;
      _windFrom = s;
      _windTo = t;
      _wind = 0;
      _rate = 1;
    } else if (r.frame == null) {
      _frame = null;
      _wind = null;
    }
    final w = _wind;
    if (w != null) {
      final k = math.min(1.0, w + dt / windTime);
      _wind = k >= 1 ? null : k;
      s = _windFrom + (_windTo - _windFrom) * Curves.easeInOutCubic.transform(k);
    } else {
      // only the speed follows the reports: a second a second, plus what closes the gap in about a second
      final want = (1 + (s - t) * 1.5).clamp(0.0, maxRate);
      _rate += (want - _rate) * (1 - math.exp(-dt * 5));
      var next = s - _rate * dt;
      // the frame is still in the developer: the hand waits half a second before 0
      if (r.frame != null) next = math.max(next, math.min(s, .5));
      s = math.max(0.0, math.min(s, next));
    }
    if ((s - shown).abs() > 1e-5) {
      shown = s;
      notifyListeners();
    }
    left.value = r.frame == null && r.after <= 0 ? '0:00' : clock(shown + r.after);
  }

  @override
  void dispose() {
    left.dispose();
    super.dispose();
  }
}

extension _LastWhere<E> on List<E> {
  E? lastWhereOrNull(bool Function(E) test) {
    for (var i = length - 1; i >= 0; i--) {
      if (test(this[i])) return this[i];
    }
    return null;
  }
}

/// The darkroom on a phone (B5): “Developing” and the roll, the line with a peg for every print, the tray of
/// developer with the print coming up, the timer beside what is done and what is left, and “Stop after this
/// frame” (or at once).
class _PhoneDarkroom extends StatelessWidget {
  final DevSession session;
  final DialClock clock;
  const _PhoneDarkroom({required this.session, required this.clock});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final d = session;
    final cur = d.current ?? (d.planned.isNotEmpty && d.done.length < d.planned.length ? d.planned[d.done.length] : null);
    // the roll by its key (two rolls can have one number); its number, as shown
    final rollNo = cur?.roll ?? (d.done.isNotEmpty ? d.done.last.frame.roll : null);
    final shownNo = cur?.number ?? (d.done.isNotEmpty ? d.done.last.frame.number : null);
    final r = rollNo == null ? null : u.c.roll(rollNo);
    final film = r == null ? null : u.c.films[u.c.selection.filmOf(r)];
    final what = d.stopping
        ? l.phaseStopping
        : d.finishing
        ? (d.timedOut ? l.timeoutFinishing : l.finishingFrame)
        : d.current != null
            ? '${l.frameInDeveloper(two(d.current!.no))}${d.stage == 'copy' ? ' · ${l.copyingRawFile}' : ''} · ${(d.fraction * 100).round()}%'
            : (d.started ? (d.finished ? l.phaseDone : l.drying) : l.findingFrames);
    Widget stat(Widget value, String label) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          DefaultTextStyle.merge(style: const TextStyle(fontFamily: F.mono, fontWeight: FontWeight.w500, fontSize: 22, color: C.darkHi), child: value),
          const SizedBox(height: 2),
          Text(label.toUpperCase(), style: const TextStyle(fontFamily: F.mono, fontWeight: FontWeight.w500, fontSize: 10, letterSpacing: 1.6, color: Color(0xFFA8604F))),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
        child: Row(children: [
          Text(l.developingNow, style: T.h(20, color: C.darkHi)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              [if (shownNo != null) l.roll(three(shownNo)), if (film != null) likeFilm(l, film, short: true)].join(' · ').toUpperCase(),
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: F.mono, fontSize: 11, letterSpacing: .9, color: C.darkSub),
            ),
          ),
        ]),
      ),
      SizedBox(height: 96, child: ClothesLine(session: d)),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: DevTray(session: d)),
            const SizedBox(height: 20),
            Row(children: [
              SizedBox(
                width: 140,
                height: 140,
                child: RepaintBoundary(
                  child: CustomPaint(painter: DialPainter.live(clock, run: d.total == 0 ? 0 : d.done.length / d.total, seconds: l.seconds)),
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  stat(Text('${d.done.length}/${d.total}'), l.statReady),
                  const SizedBox(height: 14),
                  stat(ValueListenableBuilder<String>(valueListenable: clock.left, builder: (context, left, _) => Text(left)), l.statLeft),
                ]),
              ),
            ]),
            const SizedBox(height: 18),
            Text(what, style: const TextStyle(color: C.darkInk, fontSize: 13.5)),
            const SizedBox(height: 6),
            Text(Platform.isIOS ? l.screenStaysOn : l.goesOnLocked, style: const TextStyle(color: C.darkSub, fontSize: 13, height: 1.5)),
            if (d.failed > 0 || d.infos.isNotEmpty) ...[const SizedBox(height: 14), FailedList(d, dark: true)],
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // first “Stop after this frame”, then “Stop now”
            MainButton(
              d.stopping ? l.phaseStopping : (d.finishing ? l.stopNow : l.stopAfterFrame),
              key: const ValueKey('stop'),
              quiet: true,
              onTap: d.stopping || d.finished
                  ? null
                  : d.finishing
                      ? () {
                          d.stop();
                          u.c.stop();
                        }
                      : d.stopAfterCurrent,
            ),
          ]),
        ),
      ),
    ]);
  }
}
