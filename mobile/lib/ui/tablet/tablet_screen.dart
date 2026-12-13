// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The enlarger on a tablet, as the desktop window has it: the rolls as their film boxes on the left, the roll on the
// enlarger in the middle (its frame large, its frames under it), and on the right the timer, the film, the paper,
// the pace, the extras and “Expose N frames”. In portrait the right column goes under the frames.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../domain/selection.dart';
import '../../domain/settings.dart';
import '../develop/darkroom_screen.dart' show DialPainter;
import '../develop/panels.dart' show startDeveloping;
import '../format.dart';
import '../l10n.dart';
import '../phone/enlarger_screen.dart';
import '../phone/film_sheet.dart';
import '../phone/roll_sheet.dart';
import '../phone/sheet.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../rolls/actions.dart';
import '../rolls/roll_parts.dart' show PlaceTags;
import '../widgets/common.dart';
import '../widgets/film_box.dart';

class TabletScreen extends StatelessWidget {
  const TabletScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final r = rollOnEnlarger(u);
    final f = r == null ? null : frameOnEnlarger(u, r);
    return LayoutBuilder(builder: (context, cons) {
      final wide = cons.maxWidth >= 1150;
      final left = cons.maxWidth >= 1400 ? 300.0 : 260.0;
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: left, child: const _RollsColumn()),
          const SizedBox(width: 14),
          Expanded(child: _Centre(r, f, side: !wide)),
          if (wide) ...[
            const SizedBox(width: 14),
            SizedBox(width: 340, child: _Side(r, f)),
          ],
        ]),
      );
    });
  }
}

// ---------------------------------------------------------------- the rolls

class _RollsColumn extends StatelessWidget {
  const _RollsColumn();

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final scan = c.scan;
    if (scan == null) return const SizedBox.shrink();
    final s = c.selection;
    final shown = c.shownRolls;
    final current = rollOnEnlarger(u);
    return Panel(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text('${l.rolls} · ${scan.rolls.length}'.toUpperCase(), style: T.kicker)),
          LinkBtn(l.selectAll, onPressed: () {
            s.selectAll(scan.rolls);
            u.ui.touch();
          }),
          const SizedBox(width: 12),
          LinkBtn(l.selectNone, onPressed: () {
            s.clear();
            u.ui.touch();
          }),
        ]),
        const SizedBox(height: 10),
        if (scan.hasBothPlaces) ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Seg<RollPlace>(
              small: true,
              items: [(RollPlace.card, l.onTheCard), (RollPlace.phone, l.onThePhone), (RollPlace.all, l.all)],
              value: s.place,
              onChanged: (v) {
                s.place = v;
                u.ui.touch();
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Seg<RollFilter>(
            small: true,
            items: [(RollFilter.todo, l.toDevelop), (RollFilter.all, l.all), (RollFilter.developed, l.developedFilter)],
            value: s.filter,
            onChanged: (v) {
              s.filter = v;
              u.ui.touch();
            },
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.only(top: 30),
                  child: Text(s.filter == RollFilter.todo ? l.allDeveloped : l.noRollsHere,
                      style: const TextStyle(color: C.soft, fontSize: 14), textAlign: TextAlign.center),
                )
              : ListView.builder(
                  key: const PageStorageKey('tablet-rolls'),
                  padding: const EdgeInsets.only(bottom: 14),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _RollCard(shown[i], current: shown[i].key == current?.key),
                  ),
                ),
        ),
      ]),
    );
  }
}

/// A roll in the list, as the desktop window's: its box on end, its film, number and day, how many frames, where it is.
class _RollCard extends StatelessWidget {
  final Roll r;
  final bool current;
  const _RollCard(this.r, {required this.current});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final s = c.selection;
    final a = RollActions(context);
    final film = c.films[s.filmOf(r)];
    void choose() {
      u.ui.phoneRoll = r.key;
      s.follow(r);
      u.ui.touch();
    }

    final showCheck = !r.broken && !(r.fullyDeveloped && !s.redo.contains(r.key));
    final status = [
      if (!r.broken) l.framesOf(r.frames.length, r.exposures),
      if (r.broken) l.brokenLog,
      if (r.inCamera) l.inCameraShort,
      if (r.manual) l.manualShort,
      if (film == null && !r.broken) l.unknownFilm,
      if (s.film.containsKey(r.key) && film != null) l.asFilm(film.displayTitle),
      if (s.rollEvOf(r) != 0) l.rollStops(stops(s.rollEvOf(r))),
    ];
    return Semantics(
      button: true,
      selected: current,
      label: '${l.roll(r.label)}, ${film?.displayTitle ?? r.film}',
      child: Material(
        color: current ? const Color(0xFF2A1210) : const Color(0xFF1B1513),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14), side: BorderSide(color: current ? C.accent : C.line, width: current ? 1.5 : 1)),
        child: InkWell(
          key: ValueKey('roll-${r.key}'),
          borderRadius: BorderRadius.circular(14),
          onTap: choose,
          onLongPress: () => openRollSheet(context, r),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FilmSpine(film: film, filmKey: r.film),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(film?.displayTitle ?? r.film, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, height: 1.2)),
                  const SizedBox(height: 4),
                  Text([three(r.number), dayMonth(l, r.loaded)].where((x) => x.isNotEmpty).join(' · ').toUpperCase(),
                      style: T.mono(10.5, color: current ? C.accentHi : C.muted, spacing: .6)),
                  const SizedBox(height: 6),
                  Text(status.join(' · '), style: const TextStyle(fontSize: 12, color: C.soft, height: 1.35)),
                  const SizedBox(height: 6),
                  PlaceTags(r, cardGone: r.onCard && !c.cardHere),
                ]),
              ),
              if (showCheck)
                CheckSquare(
                  state: rollCheck(s, r),
                  size: 22,
                  tooltip: l.wholeRoll,
                  onTap: r.usable.isNotEmpty && s.canDevelop(r) ? () => a.toggleRoll(r) : null,
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- the enlarger

/// A quiet button above the frame (“Keep RAW”, “Open the folder”, “Delete…”).
class _HeadButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const _HeadButton(this.label, this.onTap);

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 40,
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(child: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: C.ink))),
            ),
          ),
        ),
      );
}

class _Centre extends StatelessWidget {
  final Roll? r;
  final Frame? f;

  /// Portrait: the timer and the paper go under the frames.
  final bool side;
  const _Centre(this.r, this.f, {required this.side});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final r = this.r;
    if (r == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(l.noRollsHere, style: T.h(26), textAlign: TextAlign.center),
          const SizedBox(height: 10),
          Text(l.noMfilmRolls, style: const TextStyle(color: C.soft, fontSize: 15, height: 1.5), textAlign: TextAlign.center),
        ]),
      );
    }
    final film = u.c.films[u.c.selection.filmOf(r)];
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 0, 12),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              [l.roll(r.label), film?.displayTitle ?? r.film, dayMonth(l, r.loaded)].where((s) => s.isNotEmpty).join(' · ').toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: T.mono(12, color: C.ink, weight: FontWeight.w600, spacing: .8),
            ),
            const SizedBox(height: 4),
            Text(l.framesOf(r.frames.length, r.exposures).toUpperCase(), style: T.mono(10, spacing: .8)),
          ]),
        ),
        // landscape: the roll's buttons, as the desktop's; in portrait they are in ⋯
        if (!side && r.canKeep) ...[_HeadButton(l.keepRawShort, () => RollActions(context).keepRaw(r)), const SizedBox(width: 8)],
        if (!side && r.usable.any((f) => f.developed)) ...[_HeadButton(l.openFolder, () => RollActions(context).openFolder(r)), const SizedBox(width: 8)],
        if (!side && r.canDeleteFromCard) ...[_HeadButton(l.deleteShort, () => RollActions(context).deleteFromCard(r)), const SizedBox(width: 8)],
        Tooltip(
          message: l.rollMoreTip,
          child: SizedBox(
            width: 44,
            height: 40,
            child: Material(
              type: MaterialType.transparency,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line2)),
              child: InkWell(
                key: const ValueKey('roll-more'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => openRollSheet(context, r),
                child: const Center(child: Text('⋯', style: TextStyle(fontFamily: F.mono, fontSize: 18, fontWeight: FontWeight.w700, color: C.ink))),
              ),
            ),
          ),
        ),
      ]),
    );
    final note = r.rawless
        ? Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              key: const ValueKey('rawless-note'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: C.note, borderRadius: BorderRadius.circular(14)),
              child: Text(l.rawlessNote, style: const TextStyle(fontSize: 13, height: 1.45, color: C.noteInk)),
            ),
          )
        : null;
    if (r.broken) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, ?note, BrokenNote(r)]);
    }
    final frames = EnlargerFrames(r, f);
    if (!side) {
      // landscape: the frame fills what the head and the frames leave
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        ?note,
        Expanded(
          child: LayoutBuilder(builder: (context, cons) {
            // the mount: 16 around the picture, the caption under it; the picture 3:2
            final w = math.min(cons.maxWidth, (cons.maxHeight - 40) * 1.5 + 32);
            return Center(child: EnlargerFrame(r, f, width: math.max(240, w)));
          }),
        ),
        const SizedBox(height: 14),
        frames,
      ]);
    }
    // portrait: one column that scrolls, “Expose” stays at the bottom
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          key: const PageStorageKey('tablet-centre'),
          child: LayoutBuilder(builder: (context, cons) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              head,
              ?note,
              Padding(padding: const EdgeInsets.only(top: 6), child: Center(child: EnlargerFrame(r, f, width: cons.maxWidth))),
              const SizedBox(height: 22),
              frames,
              const SizedBox(height: 14),
              _Side(r, f, inline: true),
            ]);
          }),
        ),
      ),
      const SizedBox(height: 12),
      const _Expose(),
    ]);
  }
}

// ---------------------------------------------------------------- the timer, the film, the paper, “Expose”

class _Side extends StatelessWidget {
  final Roll? r;
  final Frame? f;

  /// Under the frames (portrait), without “Expose” (it stays at the bottom).
  final bool inline;
  const _Side(this.r, this.f, {this.inline = false});

  @override
  Widget build(BuildContext context) {
    final r = this.r;
    final body = [
      if (r != null && !r.broken) ...[_Timer(r, f), const SizedBox(height: 14), _RollFacts(r)],
      const _Paper(),
    ];
    if (inline) {
      return Panel(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body));
    }
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body))),
        const SizedBox(height: 14),
        const _Expose(),
      ]),
    );
  }
}

class _Timer extends StatelessWidget {
  final Roll r;
  final Frame? f;
  const _Timer(this.r, this.f);

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final s = u.c.selection;
    final l = context.l10n;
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

    Widget b(String t, double d, String label) => Expanded(
          child: Semantics(
            button: true,
            enabled: on,
            label: label,
            child: SizedBox(
              height: 44,
              child: Material(
                type: MaterialType.transparency,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line2)),
                child: InkWell(
                  key: ValueKey('ev-$t'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: on ? () => nudge(d) : null,
                  child: Center(child: ExcludeSemantics(child: Text(t, style: T.mono(15, color: on ? C.ink : C.faint)))),
                ),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(color: C.deep, border: Border.all(color: const Color(0xFF3A211E)), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(l.tabletTimer(f == null ? '—' : '${f.no}').toUpperCase(), style: T.kicker)),
          Text('EV ${stops(total)}', style: T.mono(11, color: C.muted)),
        ]),
        const SizedBox(height: 8),
        Center(
          child: Semantics(
            label: l.timerLabel(decimal(l, secs), stops(total)),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: math.min(secs, 59.9)),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeInOutCubic,
              builder: (context, v, _) => SizedBox(
                width: 128,
                height: 128,
                child: CustomPaint(key: const ValueKey('timer'), painter: DialPainter(remaining: v, run: 0, seconds: l.seconds)),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: InkWell(
            key: const ValueKey('roll-ev'),
            borderRadius: BorderRadius.circular(8),
            onTap: s.canDevelop(r) ? () => openRollEv(context, r) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: l.rollTime(decimal(l, exposureSeconds(rollEv))),
                      style: const TextStyle(color: C.accentHi, decoration: TextDecoration.underline, decorationColor: C.accentHi)),
                  if (f != null) TextSpan(text: ' · ${l.frameStops(stops(frameEv))}'),
                ]),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: C.muted),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          b('−½', -.5, l.darkerBy(stops(-.5))),
          const SizedBox(width: 6),
          b('−⅓', -1 / 3, l.darkerBy(stops(-1 / 3))),
          const SizedBox(width: 6),
          b('+⅓', 1 / 3, l.lighterBy(stops(1 / 3))),
          const SizedBox(width: 6),
          b('+½', .5, l.lighterBy(stops(.5))),
        ]),
      ]),
    );
  }
}

/// Film, the whole roll's correction, where the photos go: each with its “Change”.
class _RollFacts extends StatelessWidget {
  final Roll r;
  const _RollFacts(this.r);

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final s = c.selection;
    final l = context.l10n;
    final film = c.films[s.filmOf(r)];
    Widget row(String k, String v, {VoidCallback? onTap, Key? key}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(k, style: const TextStyle(fontSize: 13.5, color: C.soft)),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: onTap == null
                    ? Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13.5, color: C.ink))
                    : InkWell(
                        key: key,
                        onTap: onTap,
                        child: Text('$v · ${l.change.toLowerCase()}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 13.5, color: C.accentHi, decoration: TextDecoration.underline, decorationColor: C.accentHi)),
                      ),
              ),
            ),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(l.loadRollFilm, film?.displayTitle ?? l.unknownFilm, key: const ValueKey('tablet-film'), onTap: s.canDevelop(r) ? () => openFilmSheet(context, r) : null),
      row(l.wholeRoll, stops(s.rollEvOf(r)), onTap: s.canDevelop(r) ? () => openRollEv(context, r) : null),
      row(l.photosGoTo, c.library.displayPath),
    ]);
  }
}

/// The paper: size, JPEG quality, pace, extras.
class _Paper extends StatelessWidget {
  const _Paper();

  @override
  Widget build(BuildContext context) {
    final c = Ui.of(context).c;
    final st = c.settings;
    final l = context.l10n;
    void set(EnlargerSettings Function(EnlargerSettings s) f) => c.updateSettings(f(st));
    final free = c.scan?.freeBytes;
    Widget kick(String t) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 8), child: Text(t.toUpperCase(), style: T.kicker));
    Widget pick<V>(List<(V, String)> items, V value, ValueChanged<V> on, {Key? key}) => Row(key: key, children: [
          for (final (i, (v, t)) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 44,
                child: Material(
                  color: v == value ? const Color(0xFF2A0E0B) : Colors.transparent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12), side: BorderSide(color: v == value ? C.accent : C.line2, width: v == value ? 1.5 : 1)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => on(v),
                    child: Center(
                      child: Text(t,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: v == value ? C.ink : C.soft)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ]);
    Widget extra(String t, bool v, ValueChanged<bool> on) => InkWell(
          onTap: () => on(!v),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(width: 32, height: 32, child: Checkbox(value: v, onChanged: (x) => on(x ?? false))),
              const SizedBox(width: 6),
              Expanded(child: Text(t, style: const TextStyle(fontSize: 13.5, color: C.ink, height: 1.25))),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      kick(l.size),
      pick<bool>([(false, l.sizeFull), (true, l.sizeHalf)], st.half, (v) => set((s) => s.copyWith(half: v)), key: const ValueKey('tablet-size')),
      kick(l.jpegQuality),
      Row(children: [
        Expanded(
          child: Slider(
            value: st.quality.toDouble().clamp(70, 100),
            min: 70,
            max: 100,
            divisions: 30,
            onChanged: (v) => set((s) => s.copyWith(quality: v.round())),
          ),
        ),
        SizedBox(width: 32, child: Text('${st.quality}', textAlign: TextAlign.right, style: T.mono(14, color: C.accentHi, weight: FontWeight.w700))),
      ]),
      kick(l.pace),
      pick<String>([('light', l.speedLight), ('medium', l.speedMedium), ('fast', l.speedFast)], st.speed, (v) => set((s) => s.copyWith(speed: v)),
          key: const ValueKey('speed')),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
            [switch (st.speed) { 'light' => l.speedLightSub, 'medium' => l.speedMediumSub, _ => l.speedFastSub }, if (free != null) l.freeSpace(bytes(free))]
                .join(' · '),
            style: T.small),
      ),
      kick(l.extras),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(children: [
            extra(l.dust, st.dust, (v) => set((s) => s.copyWith(dust: v))),
            extra(l.dateStamp, st.date, (v) => set((s) => s.copyWith(date: v))),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(children: [
            extra(l.border, st.border, (v) => set((s) => s.copyWith(border: v))),
            extra(l.contactSheet, st.contactSheet, (v) => set((s) => s.copyWith(contactSheet: v))),
          ]),
        ),
      ]),
    ]);
  }
}

class _Expose extends StatelessWidget {
  const _Expose();

  @override
  Widget build(BuildContext context) {
    final c = Ui.of(context).c;
    final l = context.l10n;
    final scan = c.scan;
    final ch = scan == null ? null : c.selection.chosen(scan.rolls);
    final n = ch?.todo ?? 0;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MainButton(
        n == 0 ? l.nothingChosen : l.exposeFrames(n),
        key: const ValueKey('expose'),
        onTap: n == 0 || c.busy != null ? null : () => startDeveloping(context),
      ),
      if (n > 0)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(l.fromRolls(ch!.rolls.length), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: C.muted)),
        ),
    ]);
  }
}
