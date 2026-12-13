// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A roll as the window draws it (app.js rollCard, rollBody): its canister and labels, the film strip,
// the tools above its prints, and the prints lying in the developing tray.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/models.dart';
import '../../domain/selection.dart';
import '../../domain/settings.dart';
import '../format.dart';
import '../l10n.dart';
import '../media/thumb.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/canister.dart';
import '../widgets/common.dart';
import '../widgets/paint.dart';
import 'actions.dart';
import 'frame_caption.dart';

/// What a roll card needs to know, worked out once per build.
class RollView {
  final Roll r;

  /// The roll's own film, if the darkroom knows it.
  final Film? own;

  /// The film it will be developed as (own or chosen), if known.
  final Film? film;

  /// Another film was chosen for it.
  final bool overridden;
  final Set<String> sel;
  final bool redo;
  final bool canDevelop;

  /// The focused frame's name, if it is on this roll.
  final String? focus;
  final Selection _s;

  RollView._(this.r, this.own, this.film, this.overridden, this.sel, this.redo, this.canDevelop, this.focus, this._s);

  /// A frame's own exposure correction.
  double frameEv(String name) => _s.frameEv(r, name);

  /// What a frame is developed with (the roll's correction and its own); 0 when it cannot be developed.
  double effectiveEv(String name) => canDevelop && film != null ? _s.totalEv(r, name) : 0;

  /// The focused frame, if it is one of this roll's usable frames.
  Frame? get focused => focus == null ? null : r.usable.where((f) => f.name == focus).firstOrNull;

  factory RollView.of(BuildContext context, Roll r) {
    final u = Ui.of(context);
    final c = u.c;
    final s = c.selection;
    final own = c.films[r.film];
    final film = c.films[s.filmOf(r)];
    final can = s.canDevelop(r);
    return RollView._(
      r,
      own,
      film,
      s.film.containsKey(r.key),
      s.of(r),
      s.redo.contains(r.key),
      can,
      u.ui.focusIn(r.key),
      s,
    );
  }

  int get usable => r.usable.length;
  CheckState get check => sel.isEmpty ? CheckState.off : (sel.length >= usable ? CheckState.on : CheckState.some);

  /// The roll's check is shown unless all is developed (and it is not being developed again).
  bool get showCheck => !(r.fullyDeveloped && !redo);

  CanisterLook get look => CanisterLook.of(own, r.film);
  String get title => own?.displayTitle ?? r.film;

  /// "12 of 36 frames · 300 MB · negative · ISO 400"
  String meta(AppLocalizations l) => [
    l.framesOf(r.frames.length, r.exposures),
    bytes(r.bytes),
    own != null ? filmKind(l, own!) : '',
    own != null ? 'ISO ${own!.iso}' : r.film,
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// The labels by the roll's number: Card, Developed (n/m), RAW copy (n/m) (app.js placeTags).
class PlaceTags extends StatelessWidget {
  final Roll r;
  final bool cardGone;
  const PlaceTags(this.r, {super.key, this.cardGone = false});

  @override
  Widget build(BuildContext context) {
    final tags = r.places;
    if (tags.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final t in tags)
          Tooltip(
            message: switch (t.kind) {
              PlaceKind.card => cardGone ? l.cardGoneTip : l.rawFilesOnCard,
              PlaceKind.developed => l.developedPhotosIn(t.count, r.dirName),
              PlaceKind.rawCopy => l.rawCopiedIn(t.count, t.of, r.dirName),
            },
            child: _Place(t, cardGone: cardGone),
          ),
      ],
    );
  }
}

class _Place extends StatelessWidget {
  final PlaceTag t;
  final bool cardGone;
  const _Place(this.t, {required this.cardGone});

  @override
  Widget build(BuildContext context) {
    var border = const Color(0xFF4A433B), fg = const Color(0xFFB9AFA2);
    var dashed = t.partial;
    if (t.kind == PlaceKind.card) {
      if (cardGone) {
        fg = C.faint;
        dashed = true;
      } else {
        border = const Color(0x735CC46A);
        fg = const Color(0xFF8FD99A);
      }
    } else if (t.kind == PlaceKind.rawCopy) {
      border = const Color(0x73E9E2D6);
      fg = const Color(0xFFE9E2D6);
    }
    return CustomPaint(
      painter: OutlinePainter(color: border, radius: 6, dashed: dashed),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 1, 8, 2),
        child: Text(
          placeLabel(context.l10n, t).toUpperCase(),
          style: TextStyle(
            fontFamily: F.sans,
            fontWeight: FontWeight.w600,
            fontSize: 10,
            letterSpacing: 1.4,
            height: 1.5,
            color: fg,
          ),
        ),
      ),
    );
  }
}

/// The badges: “In the camera · rewind”, “Unknown film”, and the film chosen instead.
List<Widget> rollBadges(BuildContext context, RollView v) {
  final a = RollActions(context);
  final r = v.r;
  final l = context.l10n;
  return [
    if (r.inCamera)
      Pill(
        l.inCameraRewind,
        kind: BadgeKind.accent,
        tooltip: l.rewindTip,
        onTap: () => a.rewind(r),
      ),
    if (v.own == null && !r.broken && !v.overridden) Pill(l.unknownFilm, kind: BadgeKind.red),
    if (v.overridden && v.film != null)
      Pill(
        l.asFilm(v.film!.displayTitle),
        kind: BadgeKind.green,
        tooltip: l.asOtherFilmTip,
        onTap: () => a.pickFilm(r),
      ),
  ];
}

/// The roll's check (hidden when all is developed, unless it is developed again).
Widget? rollCheck(BuildContext context, RollView v) {
  if (!v.showCheck) return null;
  final a = RollActions(context);
  return CheckSquare(
    state: v.check,
    tooltip: context.l10n.wholeRoll,
    onTap: v.usable > 0 && v.canDevelop ? () => a.toggleRoll(v.r) : null,
  );
}

/// The copy arrow and the trash (app.js keepBtn, trashBtn), and the roll's check.
List<Widget> rollButtons(BuildContext context, RollView v, {bool withCheck = true}) {
  final a = RollActions(context);
  final r = v.r;
  final l = context.l10n;
  final out = <Widget>[];
  if (r.canKeep) {
    final ok = r.usable.where((f) => f.kept).length;
    out.add(
      QuietIcon(
        Icons.download,
        tooltip: ok > 0 ? l.keepRawTipPart(ok, r.usable.length) : l.keepRawTip,
        onTap: () => a.keepRaw(r),
      ),
    );
  }
  if (!r.onCard) {
    out.add(QuietIcon(Icons.delete_outline, tooltip: l.deleteFromPhoneTip, onTap: () => a.trashFromPhone(r)));
  } else {
    final ok = r.canDeleteFromCard;
    out.add(
      QuietIcon(
        Icons.delete_outline,
        off: !ok,
        tooltip: ok ? l.deleteFromCardTip : l.stillInCameraTip,
        onTap: () => a.deleteFromCard(r),
      ),
    );
  }
  final check = withCheck ? rollCheck(context, v) : null;
  if (check != null) out.add(check);
  return out;
}

/// The strip of the roll's first 40 frames, with sprocket holes (.strip).
class FilmStrip extends StatelessWidget {
  final Roll r;
  final double height;
  const FilmStrip(this.r, {super.key, this.height = 40});

  @override
  Widget build(BuildContext context) {
    final h = height * .6;
    return Container(
      height: height,
      decoration: BoxDecoration(color: const Color(0xFF0B0A09), borderRadius: BorderRadius.circular(4)),
      clipBehavior: Clip.hardEdge,
      child: CustomPaint(
        foregroundPainter: SprocketPainter(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: LayoutBuilder(
            builder: (context, c) {
              final w = h * 1.5 + 3;
              final n = math.min(math.min(r.frames.length, 40), (c.maxWidth / w).floor() + 1);
              // The last frame runs off the edge on purpose (as the desktop's overflow: hidden): a
              // non-scrolling scroll view clips it without Flutter's overflow warning.
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                child: Row(
                  children: [
                    for (final f in r.frames.take(n))
                      Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(1),
                          child: SizedBox(
                            width: h * 1.5,
                            height: h,
                            child: f.usable
                                ? ColoredBox(color: const Color(0xFF1D1B19), child: PrintThumb(f.read))
                                : const ColoredBox(color: Color(0xFF1D1B19)),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The tools above the prints (.roll-tools): EV, the size of the prints, how many are chosen, and the
/// quick choices.
class RollTools extends StatelessWidget {
  final Roll r;
  final bool twoRows;
  const RollTools(this.r, {super.key, this.twoRows = false});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final v = RollView.of(context, r);
    void sel({required bool all, bool onlyNew = false}) {
      c.selection.selectFrames(r, all: all, onlyNew: onlyNew);
      u.ui.touch();
    }

    // the EV of the roll's focused frame (tap a photo to focus it); what is chosen does not change
    final ff = v.canDevelop ? v.focused : null;
    void step(double d) {
      c.selection.stepEv(r, ff!.name, d);
      u.ui.touch();
    }

    final stepper = EvStepper(
      label: ff != null ? EvStepper.frameLabel(l, ff.no, v.frameEv(ff.name)) : l.evOff,
      onMinus: ff != null ? () => step(-1 / 3) : null,
      onPlus: ff != null ? () => step(1 / 3) : null,
    );
    final sizes = Seg<String>(
      small: true,
      items: [for (final k in EnlargerSettings.thumbSizes.keys) (k, thumbSizeLabel(l, k))],
      value: c.settings.thumbSize,
      onChanged: (k) => c.updateSettings(c.settings.copyWith(thumbSize: k)),
    );
    final count = Pill(l.selectedOf(v.sel.length, v.usable));
    final links = [
      LinkBtn(l.all, onPressed: () => sel(all: true)),
      LinkBtn(l.notDeveloped, onPressed: () => sel(all: true, onlyNew: true)),
      LinkBtn(l.none, onPressed: () => sel(all: false)),
    ];
    final deco = BoxDecoration(
      color: const Color(0xFF181614),
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [BoxShadow(color: Color(0xB3000000), blurRadius: 14, offset: Offset(0, 10), spreadRadius: -10)],
    );
    if (twoRows) {
      return Container(
        decoration: deco,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Flexible(child: stepper),
                const SizedBox(width: 8),
                count,
              ],
            ),
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [sizes, const SizedBox(width: 6), ...links]),
            ),
          ],
        ),
      );
    }
    return Container(
      decoration: deco,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: LayoutBuilder(
        builder: (context, cons) {
          final row = Row(
            children: [
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 280), child: stepper),
              const SizedBox(width: 10),
              sizes,
              const SizedBox(width: 10),
              if (cons.maxWidth.isFinite) const Spacer() else const SizedBox(width: 10),
              count,
              const SizedBox(width: 6),
              ...links,
            ],
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: cons.maxWidth),
              child: IntrinsicWidth(child: row),
            ),
          );
        },
      ),
    );
  }
}

/// A pinned header holding the roll's tools while its prints scroll by (position: sticky).
class ToolsHeader extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;
  final Color background;
  ToolsHeader({required this.child, required this.height, this.background = Colors.transparent});

  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(
    child: Container(color: background, padding: const EdgeInsets.only(bottom: 8), child: child),
  );

  @override
  bool shouldRebuild(ToolsHeader old) => true;
}

// ---------------------------------------------------------------- the tray

/// Each print lies a little askew in the tray, the same way every time (app.js tilt).
double frameTilt(int no) => (((no * 37) % 7) - 3) * 0.28 * math.pi / 180;

/// The height of the print's lower margin, with the system's font size.
double frameMargin(BuildContext context) => MediaQuery.textScalerOf(context).scale(25);

/// One frame as a paper print (.frame), or a gap where there is no RAW (.frame.na).
class FrameTile extends StatelessWidget {
  final RollView v;
  final Frame f;
  final int thumbSize;
  const FrameTile(this.v, this.f, {super.key, this.thumbSize = 480});

  @override
  Widget build(BuildContext context) {
    if (!f.usable) {
      return CustomPaint(
        painter: OutlinePainter(color: const Color(0xFF3D2620), radius: 2, dashed: true, fill: const Color(0x06FFFFFF)),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${two(f.no)}\n',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: f.state == FrameState.jpeg ? context.l10n.shotAsJpeg : context.l10n.rawNotOnCard,
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(color: C.faint, fontSize: 12.5),
            ),
          ),
        ),
      );
    }
    final a = RollActions(context);
    final l = context.l10n;
    final on = v.sel.contains(f.name);
    final focused = v.focus == f.name;
    final film = v.film;
    final own = v.frameEv(f.name);
    final eff = v.effectiveEv(f.name);
    // the film print preview stands in for the camera's thumbnail (the print at 0 EV already differs from
    // the camera's JPEG, so prints are compared with prints): always on the focused frame, even at 0 EV;
    // on a frame with its own correction; and wherever the print at the frame's EV is made already
    // (stepping back to 0 keeps showing the print)
    final canPreview = film != null && v.canDevelop;
    final preview =
        canPreview &&
        (focused || eff != 0 || Ui.read(context).ui.previews.cached(PreviewThumb.keyFor(f, film.key, eff, thumbSize)));
    final photo = preview
        ? PreviewThumb(frame: f, film: film.key, ev: eff, size: thumbSize, first: focused)
        : PrintThumb(f.read, size: thumbSize);
    final margin = frameMargin(context);
    Widget print = Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(2),
        // an unchosen print's paper is greyer; its photo is never touched (exposure is judged on it)
        gradient: LinearGradient(
          begin: const Alignment(-.3, -1),
          end: const Alignment(.3, 1),
          colors: on
              ? const [Color(0xFFF4EEE5), Color(0xFFECE4D8), Color(0xFFE4DBCD)]
              : const [Color(0xFFB9B4AD), Color(0xFFADA8A1), Color(0xFFA29D96)],
          stops: const [0, .6, 1],
        ),
        // the focused print has a red frame; a chosen one lies straight and bright with its box ticked
        boxShadow: focused
            ? const [
                BoxShadow(color: C.accent, spreadRadius: 3),
                BoxShadow(color: Color(0x8CE5483A), blurRadius: 20, spreadRadius: 0),
                BoxShadow(color: Color(0x99000000), blurRadius: 16, offset: Offset(0, 8), spreadRadius: -2),
              ]
            : on
            ? const [
                BoxShadow(color: Color(0x99000000), blurRadius: 16, offset: Offset(0, 8), spreadRadius: -2),
                BoxShadow(color: Color(0x66000000), blurRadius: 2, offset: Offset(0, 1)),
              ]
            : const [
                BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 7), spreadRadius: -2),
                BoxShadow(color: Color(0x66000000), blurRadius: 2, offset: Offset(0, 1)),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 3 / 2,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFF2A2622)),
                photo,
                if (own != 0) Positioned(left: 6, bottom: 6, child: EvTag(own)),
                // the check in the corner, with a hand-sized target: the only way to choose a frame
                Positioned(
                  top: 0,
                  left: 0,
                  child: Semantics(
                    button: true,
                    checked: on,
                    label: l.selectFrame(f.no),
                    child: GestureDetector(
                      key: ValueKey('check-${v.r.key}-${f.name}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => a.toggleFrame(v.r, f),
                      child: SizedBox(
                        width: 48,
                        height: 48,
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: IgnorePointer(
                              child: CheckSquare(state: on ? CheckState.on : CheckState.off, size: 22, onTap: () {}),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (f.developed)
                  Positioned(
                    top: 3,
                    right: 3,
                    child: _FrameMore(onTap: (at) => a.showFrameMenu(v.r, f, at: at)),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: margin,
            // a narrow print keeps only the tick of “developed”, to leave the caption room
            child: LayoutBuilder(
              builder: (context, c) => Row(
                children: [
                  Text(
                    two(f.no),
                    style: const TextStyle(color: Color(0xFF2A241F), fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FrameCaption(
                      frame: f,
                      thumbSize: thumbSize,
                      style: const TextStyle(color: Color(0xFF7A6F63), fontSize: 10.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (f.developed)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(width: 4),
                        const Icon(Icons.check, size: 12, color: Color(0xFF2F8A3E)),
                        if (c.maxWidth >= 230) ...[
                          const SizedBox(width: 2),
                          Text(
                            l.developedBadge,
                            style: const TextStyle(color: Color(0xFF2F8A3E), fontSize: 10.5, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final u = Ui.read(context);
    // a tap on the photo focuses it (for the EV stepper); it never changes what is chosen
    return Semantics(
      button: true,
      selected: focused,
      label: [
        l.frameNo('${f.no}'),
        if (f.developed) l.frameDeveloped,
        if (own != 0) 'EV ${own > 0 ? '+' : ''}${own.toStringAsFixed(1)}',
      ].join(', '),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => u.ui.setFocus(v.r.key, f.name),
        onLongPressStart: (d) => a.showFrameMenu(v.r, f, at: d.globalPosition),
        child: Transform.rotate(angle: on || focused ? 0 : frameTilt(f.no), child: print),
      ),
    );
  }
}

class _FrameMore extends StatelessWidget {
  final void Function(Offset at) onTap;
  const _FrameMore({required this.onTap});

  @override
  Widget build(BuildContext context) => Tooltip(
    message: context.l10n.more,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => onTap(d.globalPosition),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: const Color(0xB80F0E0D), borderRadius: BorderRadius.circular(13)),
          child: const Icon(Icons.more_vert, size: 17, color: C.ink),
        ),
      ),
    ),
  );
}

/// The tray's grid of prints as a sliver, as many columns as fit [thumb] wide (grid auto-fill).
Widget trayGrid(BuildContext context, RollView v, double thumb) {
  return SliverLayoutBuilder(
    builder: (context, cons) {
      final w = cons.crossAxisExtent;
      const gapX = 16.0, gapY = 18.0;
      final count = math.max(1, ((w + gapX) / (thumb + gapX)).floor());
      final tileW = (w - (count - 1) * gapX) / count;
      final tileH = 6 + (tileW - 12) * 2 / 3 + frameMargin(context);
      final size = thumbSizeFor(tileW);
      return SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: count,
          mainAxisSpacing: gapY,
          crossAxisSpacing: gapX,
          mainAxisExtent: tileH,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => FrameTile(v, v.r.frames[i], thumbSize: size),
          childCount: v.r.frames.length,
          findChildIndexCallback: null,
        ),
      );
    },
  );
}

/// The tray around the prints (.tray-bed), as slivers.
Widget traySliver(BuildContext context, RollView v, double thumb) {
  return DecoratedSliver(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFF3A1D17)),
      gradient: const RadialGradient(
        center: Alignment(0, -.6),
        radius: 1.2,
        colors: [Color(0xFF26140F), Color(0xFF170C0A)],
        stops: [0, .7],
      ),
    ),
    sliver: SliverPadding(
      padding: const EdgeInsets.all(1),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: const Color(0xFF110807), width: 5),
        ),
        sliver: SliverPadding(padding: const EdgeInsets.fromLTRB(13, 13, 13, 15), sliver: trayGrid(context, v, thumb)),
      ),
    ),
  );
}

/// A roll whose log the camera left without its header (.roll.broken).
class BrokenRoll extends StatelessWidget {
  final Roll r;
  const BrokenRoll(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    final a = RollActions(context);
    final l = context.l10n;
    final m = RegExp(r'after (\d+) of (\d+)').firstMatch(r.note);
    return GestureDetector(
      onLongPressStart: (d) => a.showRollMenu(r, at: d.globalPosition),
      child: CustomPaint(
        painter: OutlinePainter(color: C.line, radius: 20, dashed: true),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 14, 10, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.roll(r.label).toUpperCase(), style: T.kicker),
                    const SizedBox(height: 4),
                    Text(
                      [l.brokenLog, if (m != null) l.brokenRewound(m.group(1)!, m.group(2)!), l.nothingToDevelopHere].join(' '),
                      style: const TextStyle(color: C.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              ...rollButtons(context, RollView.of(context, r), withCheck: false),
              MoreBtn(onTap: (at) => a.showRollMenu(r, at: at)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The roll card's box (.roll, .roll.sel).
BoxDecoration rollBox({required bool selected}) => BoxDecoration(
  gradient: const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF1C1A17), Color(0xFF171513)],
  ),
  border: Border.all(color: selected ? const Color(0x8CE5483A) : C.line),
  borderRadius: BorderRadius.circular(20),
  boxShadow: selected
      ? const [
          BoxShadow(color: Color(0x26E5483A), spreadRadius: 1),
          BoxShadow(color: Color(0x59E5483A), blurRadius: 40, offset: Offset(0, 10), spreadRadius: -20),
        ]
      : null,
);
