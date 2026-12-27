// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The enlarger on the phone (B3): the roll on it as its film's box (a tap lists the rolls, ⋯ is what the
// roll can do), the frame as it will come out on paper (the print preview with the filter, the film, the paper and the
// correction; a swipe goes to the next frame), the filter, the film and the paper (look_rows.dart), the roll's frames with
// their ticks and states, the spring timer (the frame's correction as seconds of exposure; the roll's own time beside
// it) with −½ −⅓ +⅓ +½, as on the desktop and the tablet, and at the bottom the paper and extras and “Expose N frames”.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/enlarger_controller.dart' show EnlargerController;
import '../../domain/models.dart';
import '../../domain/selection.dart';
import '../develop/again_choice.dart';
import '../develop/darkroom_screen.dart' show DialPainter;
import '../develop/panels.dart' show startDeveloping;
import '../format.dart';
import '../l10n.dart';
import '../media/paper_prints.dart' show PreviewPicture;
import '../media/thumb.dart';
import '../rolls/actions.dart';
import '../rolls/roll_parts.dart' show RollView;
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart' show CheckState;
import '../widgets/film_box.dart';
import '../widgets/filter_box.dart' show filterWords;
import '../widgets/icons.dart';
import '../widgets/similar_to.dart';
import 'look_rows.dart';
import 'print_sheet.dart';
import 'roll_sheet.dart';
import 'rolls_sheet.dart';
import 'sheet.dart';

/// The roll on the enlarger: the one chosen, else the newest with something to develop, else the newest.
Roll? rollOnEnlarger(Ui u) {
  final c = u.c;
  final scan = c.scan;
  if (scan == null || scan.rolls.isEmpty) return null;
  final n = u.ui.phoneRoll;
  if (n != null) {
    final r = c.roll(n);
    if (r != null) return r;
  }
  final newest = scan.newestFirst;
  return newest.where((r) => r.undeveloped.isNotEmpty && !r.broken).firstOrNull ?? newest.where((r) => !r.broken).firstOrNull ?? newest.first;
}

/// The frame on the enlarger: the focused one on [r], else its first frame to develop, else its first.
Frame? frameOnEnlarger(Ui u, Roll r) {
  final name = u.ui.focusIn(r.key);
  if (name != null) {
    final f = r.frames.where((f) => f.name == name).firstOrNull;
    if (f != null) return f;
  }
  return r.undeveloped.firstOrNull ?? r.usable.firstOrNull ?? r.frames.firstOrNull;
}

/// “KODAK · ROLL 002 · 7 DEC”
String boxTop(AppLocalizations l, Roll r, String brand) =>
    [if (brand.isNotEmpty) brand.toUpperCase(), l.roll(r.label).toUpperCase(), dayMonth(l, r.loaded)].where((s) => s.isNotEmpty).join(' · ');

class EnlargerScreen extends StatefulWidget {
  const EnlargerScreen({super.key});

  @override
  State<EnlargerScreen> createState() => _EnlargerScreenState();
}

class _EnlargerScreenState extends State<EnlargerScreen> {
  final _frame = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final r = rollOnEnlarger(u);
    final body = <Widget>[];
    if (r == null) {
      body.add(Padding(
        padding: const EdgeInsets.fromLTRB(24, 60, 24, 0),
        child: Column(children: [
          Text(l.noRollsHere, style: T.h(26), textAlign: TextAlign.center),
          const SizedBox(height: 10),
          Text(l.noMfilmRolls, style: const TextStyle(color: C.soft, fontSize: 15, height: 1.5), textAlign: TextAlign.center),
        ]),
      ));
    } else {
      final f = frameOnEnlarger(u, r);
      body.addAll([
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: _RollRow(r)),
        if (r.rawless)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Container(
              key: const ValueKey('rawless-note'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: C.note, borderRadius: BorderRadius.circular(14)),
              child: Text(l.rawlessNote, style: const TextStyle(fontSize: 13, height: 1.45, color: C.noteInk)),
            ),
          ),
        if (r.broken)
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: BrokenNote(r))
        else ...[
          ..._frameAndLook(context, r, f),
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: EnlargerFrames(r, f)),
          Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), child: _Timer(r, f)),
        ],
      ]);
    }
    return PopScope(
      canPop: true,
      child: Column(children: [
        Expanded(child: SingleChildScrollView(key: const PageStorageKey('enlarger'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body))),
        const _BottomBar(),
      ]),
    );
  }

  /// The frame, and under it what it is shot through, developed as and printed on; beside it on a phone lying down.
  List<Widget> _frameAndLook(BuildContext context, Roll r, Frame? f) {
    final screen = MediaQuery.sizeOf(context);
    final look = LookRows(r, f, above: _frame, columns: 2);
    if (screen.width >= 700 && screen.width > screen.height) {
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // as high as the page between the header and the bottom bar
            EnlargerFrame(r, f, key: _frame, width: math.max(240, math.min(screen.width * .42, (screen.height - 230) * 1.5 + 32))),
            const SizedBox(width: 16),
            Expanded(child: look),
          ]),
        ),
      ];
    }
    return [
      Padding(padding: const EdgeInsets.only(top: 12), child: EnlargerFrame(r, f, key: _frame)),
      Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: look),
    ];
  }
}

// ---------------------------------------------------------------- the roll's box

class _RollRow extends StatelessWidget {
  final Roll r;
  const _RollRow(this.r);

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final s = c.selection;
    final film = c.films[s.filmOf(r)];
    final overridden = s.film.containsKey(r.key);
    final count = c.scan!.rolls.length;
    final tag = BoxChip('${l.rollCount(count)} ▾', filmKey: film?.key ?? r.film, filled: true);
    return SizedBox(
      height: FilmBox.heightOf(context),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: FilmBox(
            key: const ValueKey('roll-box'),
            film: film,
            filmKey: r.film,
            top: boxTop(l, r, film?.brand ?? ''),
            exposures: r.exposures,
            tags: [
              if (overridden) BoxChip(l.otherFilmTag, filmKey: film?.key ?? r.film),
              tag,
            ],
            semanticLabel: l.rollBoxLabel(r.label, film == null ? r.film : likeFilm(l, film), count),
            onTap: () => openRolls(context),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: l.rollMoreTip,
          child: Semantics(
            button: true,
            label: l.rollMoreTip,
            child: SizedBox(
              width: 44,
              child: Material(
                type: MaterialType.transparency,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.line2)),
                child: InkWell(
                  key: const ValueKey('roll-more'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => openRollSheet(context, r),
                  child: const Center(child: Text('⋯', style: TextStyle(fontFamily: F.mono, fontSize: 18, fontWeight: FontWeight.w700, color: C.ink))),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class BrokenNote extends StatelessWidget {
  final Roll r;
  const BrokenNote(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final m = RegExp(r'after (\d+) of (\d+)').firstMatch(r.note);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: C.note, borderRadius: BorderRadius.circular(14)),
      child: Text([l.brokenLog, if (m != null) l.brokenRewound(m.group(1)!, m.group(2)!), l.nothingToDevelopHere].join(' '),
          style: const TextStyle(color: C.noteInk, fontSize: 14, height: 1.5)),
    );
  }
}

// ---------------------------------------------------------------- the frame on the enlarger

class EnlargerFrame extends StatelessWidget {
  final Roll r;
  final Frame? f;

  /// The mount's width; by default the phone's (at most 460).
  final double? width;
  const EnlargerFrame(this.r, this.f, {super.key, this.width});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final v = RollView.of(context, r);
    final f = this.f;
    final a = RollActions(context);
    final w = width ?? math.min(MediaQuery.sizeOf(context).width - 58, 460.0);
    final pw = w - 32, ph = pw * 2 / 3;
    Widget photo;
    if (f != null && !f.usable && f.developed) {
      // a roll with only its prints on the phone: the print itself
      photo = PrintThumb(LocalFile(f.jpgPath), size: thumbSizeFor(pw));
    } else if (f == null || !f.usable) {
      photo = Container(
        color: const Color(0xFF241D1B),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: Text(f == null ? '' : (f.state == FrameState.jpeg ? l.shotAsJpeg : l.rawNotOnCard),
            textAlign: TextAlign.center, style: const TextStyle(color: C.muted, fontSize: 14)),
      );
    } else if (v.film != null && v.canDevelop) {
      // the exposure preview at its own size, as the desktop's (1296 on the longer side), and the frames beside
      // it read ahead at that size, so a swipe shows the next print at once (idempotent: build is often)
      u.c.prefetchAround(r, f, film: v.film!.key);
      photo = PreviewThumb(
          key: ValueKey('big-${f.read.path}'),
          frame: f,
          film: v.film!.key,
          ev: u.c.selection.totalEv(r, f.name),
          filter: u.c.lookOf(r, f.name).filter?.key,
          paper: u.c.lookOf(r, f.name).paper?.key,
          date: u.c.settings.date,
          size: EnlargerController.previewLongEdge,
          first: true,
          spinner: false);
    } else {
      photo = PrintThumb(f.read, size: thumbSizeFor(pw));
    }
    void step(int d) {
      if (f == null) return;
      final i = r.frames.indexOf(f) + d;
      if (i < 0 || i >= r.frames.length) return;
      u.ui.setFocus(r.key, r.frames[i].name);
    }

    // a tap on it, or a swipe to the next frame, leaves an open list of filters or papers down
    return TapRegion(
      groupId: lookTaps,
      child: Center(
        child: GestureDetector(
          onHorizontalDragEnd: (d) {
            final vx = d.primaryVelocity ?? 0;
            if (vx < -150) step(1);
            if (vx > 150) step(-1);
          },
          onTap: f == null ? null : a.opens(r, f),
          onLongPressStart: f != null && f.usable ? (d) => a.showFrameMenu(r, f, at: d.globalPosition) : null,
          child: Semantics(
            label: f == null ? null : [l.frameNo('${f.no}'), if (f.developed) l.frameDeveloped].join(', '),
            hint: l.swipeFramesHint,
            onIncrease: () => step(1),
            onDecrease: () => step(-1),
            child: Container(
              key: const ValueKey('enlarger-frame'),
              width: w,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              decoration: BoxDecoration(
                color: C.mount,
                borderRadius: BorderRadius.circular(12),
                boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 36, offset: Offset(0, 16))],
              ),
              child: Stack(clipBehavior: Clip.none, children: [
                SizedBox(width: pw, height: ph, child: ColoredBox(color: const Color(0xFF241D1B), child: photo)),
                Positioned(left: 2, right: 2, top: -11, height: 6, child: CustomPaint(painter: _RulerPainter())),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -14,
                  child: f == null ? const SizedBox.shrink() : _Caption(f),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Under the frame: its number, the frame's format (without the film border) and the file's size as it will come out
/// with the paper's size and border (a print without its RAW, its JPEG's own): „КАДЪР 12 · 3:2 · 5184 × 3456“. The number alone until the size is
/// known (EnlargerController.learnPrintSize).
class _Caption extends StatefulWidget {
  final Frame f;
  const _Caption(this.f);

  @override
  State<_Caption> createState() => _CaptionState();
}

class _CaptionState extends State<_Caption> {
  String? _asked;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _learn();
  }

  @override
  void didUpdateWidget(_Caption old) {
    super.didUpdateWidget(old);
    _learn();
  }

  void _learn() {
    final f = widget.f;
    final k = '${f.read.path}|${f.jpgPath}|${f.usable}|${f.developed}';
    if (_asked == k) return;
    _asked = k;
    Ui.of(context).c.learnPrintSize(f);
  }

  @override
  Widget build(BuildContext context) {
    final c = Ui.of(context).c;
    final l = context.l10n;
    final f = widget.f;
    return ListenableBuilder(
      listenable: c.printSizes,
      builder: (context, _) {
        final st = c.settings;
        final label = c.printSizes.labelOf(f, half: st.half, border: st.border, decimal: l.decimalMark);
        final text = label == null ? l.frameCaptionNumber('${f.no}') : l.frameCaption('${f.no}', label.format, label.size);
        return Text(text, textAlign: TextAlign.center, style: T.mono(9, color: const Color(0xFFD9CBC7), spacing: .9));
      },
    );
  }
}

/// The ruler above the frame (a tick every 8 px).
class _RulerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF9C8F8B);
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), p);
    }
  }

  @override
  bool shouldRepaint(_RulerPainter old) => false;
}

// ---------------------------------------------------------------- the timer

class _Timer extends StatelessWidget {
  final Roll r;
  final Frame? f;
  const _Timer(this.r, this.f);

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final s = c.selection;
    final f = this.f;
    final on = f != null && f.usable && s.canDevelop(r);
    final rollEv = s.rollEvOf(r);
    final frameEv = f == null ? 0.0 : s.frameEv(r, f.name);
    final total = rollEv + frameEv;
    final secs = exposureSeconds(total);
    void nudge(double d) {
      if (!on) return;
      s.stepEv(r, f.name, d);
      u.ui.setFocus(r.key, f.name);
      u.ui.touch();
    }

    final dial = Semantics(
      label: l.timerLabel(decimal(l, secs), stops(total)),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: math.min(secs, 59.9)),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeInOutCubic,
        builder: (context, v, _) => SizedBox(
          width: 104,
          height: 104,
          child: CustomPaint(key: const ValueKey('timer'), painter: DialPainter(remaining: v, run: 0, seconds: l.seconds)),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(color: C.deep, border: Border.all(color: const Color(0xFF3A211E)), borderRadius: BorderRadius.circular(16)),
      child: LayoutBuilder(builder: (context, cons) {
        final under = Center(child: RollEvLink(r, f, fontSize: 11.5)), steps = EvSteps(on: on, onStep: nudge, height: 48);
        // the steps beside the dial while each is as wide as a finger
        if (cons.maxWidth - 104 - 12 < 4 * 44 + 18) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: dial),
            const SizedBox(height: 4),
            under,
            const SizedBox(height: 8),
            steps,
          ]);
        }
        return Row(children: [
          dial,
          const SizedBox(width: 12),
          Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [under, const SizedBox(height: 6), steps])),
        ]);
      }),
    );
  }
}

/// Under the timer: the roll's own time (a tap sets the whole roll's correction) and the frame's correction. Off on a
/// roll with nothing to develop (only its prints on the phone): a correction there changes nothing.
class RollEvLink extends StatelessWidget {
  final Roll r;
  final Frame? f;
  final double fontSize;
  const RollEvLink(this.r, this.f, {super.key, this.fontSize = 12});

  @override
  Widget build(BuildContext context) {
    final s = Ui.of(context).c.selection;
    final l = context.l10n;
    final f = this.f;
    final on = rollEvOn(s, r);
    final rollEv = s.rollEvOf(r);
    return InkWell(
      key: const ValueKey('roll-ev'),
      borderRadius: BorderRadius.circular(8),
      onTap: on ? () => openRollEv(context, r) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Text.rich(
          TextSpan(children: [
            TextSpan(
                text: l.rollTime(decimal(l, exposureSeconds(rollEv))),
                style: on ? const TextStyle(color: C.accentHi, decoration: TextDecoration.underline, decorationColor: C.accentHi) : null),
            if (f != null) TextSpan(text: ' · ${l.frameStops(stops(s.frameEv(r, f.name)))}'),
          ]),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: fontSize, color: C.muted),
        ),
      ),
    );
  }
}

/// Whether the whole roll's correction can be set: the roll can be developed and has frames with their RAW.
bool rollEvOn(Selection s, Roll r) => s.canDevelop(r) && r.usable.isNotEmpty;

/// The frame's correction in halves and thirds of a stop (−½ −⅓ +⅓ +½), as the desktop and the tablet have it.
/// Dimmed when off (a frame without its RAW, a roll that cannot be developed).
class EvSteps extends StatelessWidget {
  final bool on;
  final void Function(double d) onStep;
  final double height;
  const EvSteps({super.key, required this.on, required this.onStep, this.height = 44});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget b(String t, double d, String label) => Expanded(
          child: Semantics(
            button: true,
            enabled: on,
            label: label,
            child: SizedBox(
              height: height,
              child: Material(
                type: MaterialType.transparency,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line2)),
                child: InkWell(
                  key: ValueKey('ev-$t'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: on ? () => onStep(d) : null,
                  child: Center(child: ExcludeSemantics(child: Text(t, style: T.mono(15, color: C.ink)))),
                ),
              ),
            ),
          ),
        );
    return Opacity(
      opacity: on ? 1 : .4,
      child: Row(children: [
        b('−½', -.5, l.darkerBy(stops(-.5))),
        const SizedBox(width: 6),
        b('−⅓', -1 / 3, l.darkerBy(stops(-1 / 3))),
        const SizedBox(width: 6),
        b('+⅓', 1 / 3, l.lighterBy(stops(1 / 3))),
        const SizedBox(width: 6),
        b('+½', .5, l.lighterBy(stops(.5))),
      ]),
    );
  }
}

/// “The whole roll”: its correction, added to each frame's own.
Future<void> openRollEv(BuildContext context, Roll r) => showSheet<void>(context, (context) {
      final u = Ui.of(context);
      final s = u.c.selection;
      final l = context.l10n;
      final ev = s.rollEvOf(r);
      void step(double d) {
        s.stepRollEv(r, d);
        u.ui.touch();
      }

      Widget b(String t, double d, String label) => Semantics(
            button: true,
            label: label,
            child: OutlineButton(t, height: 48, onTap: () => step(d)),
          );
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SheetHead(title: l.rollExposure, kicker: Text(l.roll(r.label).toUpperCase(), style: T.kicker)),
            const SizedBox(height: 10),
            Text(l.rollEvExplain, style: const TextStyle(fontSize: 14, height: 1.5, color: C.soft)),
            const SizedBox(height: 16),
            Row(children: [
              b('−½', -.5, l.darkerBy(stops(-.5))),
              const SizedBox(width: 6),
              b('−⅓', -1 / 3, l.darkerBy(stops(-1 / 3))),
              Expanded(
                child: Column(children: [
                  Text(stops(ev), key: const ValueKey('roll-ev-value'), style: T.mono(22, color: C.ink, weight: FontWeight.w600)),
                  Text(l.secondsShort(decimal(l, exposureSeconds(ev))), style: const TextStyle(fontSize: 12, color: C.muted)),
                ]),
              ),
              b('+⅓', 1 / 3, l.lighterBy(stops(1 / 3))),
              const SizedBox(width: 6),
              b('+½', .5, l.lighterBy(stops(.5))),
            ]),
            if (ev != 0) ...[
              const SizedBox(height: 12),
              Center(child: TextButton(onPressed: () => step(-ev), child: Text(l.backToZero, style: const TextStyle(color: C.accentHi)))),
            ],
          ]),
        ),
      );
    });

// ---------------------------------------------------------------- the roll's frames

class EnlargerFrames extends StatefulWidget {
  final Roll r;
  final Frame? focus;
  const EnlargerFrames(this.r, this.focus, {super.key});

  @override
  State<EnlargerFrames> createState() => _EnlargerFramesState();
}

class _EnlargerFramesState extends State<EnlargerFrames> {
  final _scroll = ScrollController();
  static const _w = 86.0;

  @override
  void didUpdateWidget(EnlargerFrames old) {
    super.didUpdateWidget(old);
    if (old.focus?.name != widget.focus?.name || old.r.key != widget.r.key) _reveal();
  }

  @override
  void initState() {
    super.initState();
    _reveal(jump: true);
  }

  void _reveal({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final f = widget.focus;
      if (!mounted || !_scroll.hasClients || f == null) return;
      final i = widget.r.frames.indexOf(f);
      final view = _scroll.position.viewportDimension;
      final x = (i * (_w + 6) - (view - _w) / 2).clamp(0.0, _scroll.position.maxScrollExtent);
      if (jump) {
        _scroll.jumpTo(x);
      } else {
        _scroll.animateTo(x, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final r = widget.r;
    final s = c.selection;
    final chosen = s.of(r).length;
    void sel({required bool all, bool onlyNew = false}) {
      s.selectFrames(r, all: all, onlyNew: onlyNew);
      u.ui.touch();
    }

    Widget link(String t, VoidCallback f) => InkWell(
          onTap: s.canDevelop(r) ? f : null,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(t, style: TextStyle(fontSize: 12.5, color: s.canDevelop(r) ? C.accentHi : C.faint)),
          ),
        );
    // a tap on a frame goes to it and leaves an open list of filters or papers down
    return TapRegion(
      groupId: lookTaps,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: Text('${l.framesKicker} · ${l.chosenOf(chosen, r.frames.length)}'.toUpperCase(),
                key: const ValueKey('frames-count'), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.mono(10, spacing: .8)),
          ),
          link(l.all, () => sel(all: true)),
          const SizedBox(width: 4),
          link(l.notDeveloped, () => sel(all: true, onlyNew: true)),
          const SizedBox(width: 4),
          link(l.none, () => sel(all: false)),
        ]),
        const SizedBox(height: 4),
        Container(
          height: 92,
          decoration: BoxDecoration(color: C.deep, borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(6),
            itemCount: r.frames.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (context, i) => _FrameChip(r, r.frames[i], focused: r.frames[i].name == widget.focus?.name),
          ),
        ),
      ]),
    );
  }
}

class _FrameChip extends StatelessWidget {
  final Roll r;
  final Frame f;
  final bool focused;
  const _FrameChip(this.r, this.f, {required this.focused});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final s = u.c.selection;
    final l = context.l10n;
    final a = RollActions(context);
    final on = s.of(r).contains(f.name);
    final ev = s.frameEv(r, f.name);
    final printOnly = !f.usable && f.developed;
    final state = f.developed ? l.stateDeveloped : (!f.usable ? (f.state == FrameState.jpeg ? l.stateJpeg : l.stateNoRaw) : null);
    // through a filter or on another paper: as it was last developed small for the enlarger, else the camera's picture
    final look = f.usable ? u.c.lookOf(r, f.name) : (filter: null, paper: null);
    Widget img = f.usable && (look.filter != null || look.paper != null)
        ? PreviewPicture(
            frame: f,
            film: s.filmOf(r),
            ev: s.totalEv(r, f.name),
            filter: look.filter?.key,
            paper: look.paper?.key,
            date: u.c.settings.date,
            onlyMade: !focused,
            before: PrintThumb(f.read, size: 480))
        : f.usable ? PrintThumb(f.read, size: 480) : (printOnly ? PrintThumb(LocalFile(f.jpgPath), size: 480) : const SizedBox.expand());
    if (f.developed && !on) {
      // a developed frame, not chosen again: paler (saturate .5, brightness .75)
      img = ColorFiltered(colorFilter: ColorFilter.matrix(_dim), child: img);
    }
    final tick = !f.usable
        ? null
        : Semantics(
            button: true,
            checked: on,
            label: l.selectFrame(f.no),
            child: GestureDetector(
              key: ValueKey('check-${r.key}-${f.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => a.toggleFrame(r, f),
              child: SizedBox(
                width: 36,
                height: 36,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: on
                        ? Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(5)),
                            alignment: Alignment.center,
                            child: tickIcon(),
                          )
                        : Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: const Color(0x8C0A0505),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(color: const Color(0xFF8C6F68), width: 1.5),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          );
    return Semantics(
      button: true,
      selected: focused,
      label: [
        l.frameNo('${f.no}'),
        ?state,
        if (ev != 0) l.frameStops(stops(ev)),
        if (look.filter case final filter?) filterWords(l, filter),
        if (look.paper case final paper?) l.onPaperLike(paper.displayTitle),
      ].join(', '),
      child: GestureDetector(
        key: ValueKey('frame-${r.key}-${f.name}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => u.ui.setFocus(r.key, f.name),
        onLongPressStart: f.usable ? (d) => a.showFrameMenu(r, f, at: d.globalPosition) : null,
        child: Container(
          width: 86,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: focused ? C.accent : Colors.transparent, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                width: 78,
                height: 52,
                child: Opacity(
                  opacity: f.usable || printOnly ? 1 : .35,
                  child: Stack(fit: StackFit.expand, children: [
                    const ColoredBox(color: Color(0xFF2A2422)),
                    ExcludeSemantics(child: img),
                    if (state != null)
                      Positioned(
                        left: 3,
                        right: 3,
                        bottom: 3,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(color: const Color(0xC70A0505), borderRadius: BorderRadius.circular(4)),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            if (f.developed) ...[tickIcon(color: C.ink, size: 8), const SizedBox(width: 3)],
                            Flexible(
                              child: Text(state,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: C.ink, height: 1.3)),
                            ),
                          ]),
                        ),
                      ),
                    // in its corner alone: a tap on the picture goes to the frame
                    if (tick != null) Positioned(left: 0, top: 0, child: tick),
                  ]),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('${f.no}${ev != 0 ? ' ${stops(ev)}' : ''}', maxLines: 1, style: T.mono(9, color: C.amber)),
            ),
          ]),
        ),
      ),
    );
  }

  static final _dim = () {
    // saturate(.5) then brightness(.75)
    const t = .5, b = .75;
    return <double>[
      (.213 + .787 * t) * b, (.715 - .715 * t) * b, (.072 - .072 * t) * b, 0, 0, //
      (.213 - .213 * t) * b, (.715 + .285 * t) * b, (.072 - .072 * t) * b, 0, 0,
      (.213 - .213 * t) * b, (.715 - .715 * t) * b, (.072 + .928 * t) * b, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }();
}

// ---------------------------------------------------------------- the bottom

class _BottomBar extends StatelessWidget {
  const _BottomBar();

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final scan = c.scan;
    final st = c.settings;
    final ch = scan == null ? null : c.selection.chosen(scan.rolls);
    final n = ch?.todo ?? 0;
    final summary = [
      st.half ? l.paperHalf : l.paperFull,
      speedWord(l, st.speed),
      if (st.dust) l.extraDust,
      if (st.border) l.extraBorder,
      if (st.date) l.extraDate,
      if (st.contactSheet) l.extraSheet,
    ].join(' · ');
    return Container(
      decoration: const BoxDecoration(color: Color(0xFF0D0706), border: Border(top: BorderSide(color: C.rule))),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(summary, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: C.muted))),
            const SizedBox(width: 8),
            InkWell(
              key: const ValueKey('print-settings'),
              onTap: () => openPrintSheet(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(l.printSettingsLink,
                    style: const TextStyle(fontSize: 12, color: C.accentHi, decoration: TextDecoration.underline, decorationColor: C.accentHi)),
              ),
            ),
          ]),
          const AgainChoice(),
          const SizedBox(height: 8),
          MainButton(
            n == 0 ? l.nothingChosen : l.exposeFrames(n),
            key: const ValueKey('expose'),
            onTap: n == 0 || c.busy != null ? null : () => startDeveloping(context),
          ),
        ]),
      ),
    );
  }
}

/// Light / Moderate / Fast, in the summary's words.
String speedWord(AppLocalizations l, String speed) => switch (speed) {
      'light' => l.speedLightLower,
      'medium' => l.speedMediumLower,
      _ => l.speedFastLower,
    };

/// The roll's whole check, for the list of rolls.
CheckState rollCheck(Selection s, Roll r) {
  final n = s.of(r).length;
  return n == 0 ? CheckState.off : (n >= r.usable.length ? CheckState.on : CheckState.some);
}
