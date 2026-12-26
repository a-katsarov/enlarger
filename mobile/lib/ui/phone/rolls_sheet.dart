// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The rolls of the open source, as their films' boxes (A2): which roll goes on the enlarger, where each
// is (card, developed, RAW copy), the tick for the whole roll (all, some, none), the two switches (on
// the card / on the phone / all; to develop / all / developed), “Select all”, and the source's figures.
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../domain/selection.dart';
import '../format.dart';
import '../l10n.dart';
import '../rolls/actions.dart';
import '../rolls/roll_parts.dart' show PlaceTags;
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';
import '../widgets/film_box.dart';
import '../widgets/icons.dart';
import '../widgets/similar_to.dart';
import 'enlarger_screen.dart';
import 'load_roll_sheet.dart';
import 'roll_sheet.dart';
import 'sheet.dart';

Future<void> openRolls(BuildContext context) => showSheet<void>(context, (context) => const RollsSheet());

class RollsSheet extends StatelessWidget {
  const RollsSheet({super.key});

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
    final figures = [
      l.rollCount(scan.rolls.length),
      l.photoCount(scan.photoCount),
      l.toDevelopCount(scan.undevelopedCount),
      if (scan.rawBytes > 0) '${bytes(scan.rawBytes)} RAW',
    ].join(' · ');
    return SafeArea(
      top: false,
      child: CustomScrollView(shrinkWrap: true, slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SheetHead(title: l.rolls, kicker: Text(sourceName(l, c).toUpperCase(), style: T.kicker)),
              const SizedBox(height: 6),
              Text(figures, style: const TextStyle(fontSize: 13, color: C.muted)),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (scan.hasBothPlaces)
                  Seg<RollPlace>(
                    small: true,
                    items: [(RollPlace.card, l.onTheCard), (RollPlace.phone, l.onThePhone), (RollPlace.all, l.all)],
                    value: s.place,
                    onChanged: (v) {
                      s.place = v;
                      u.ui.touch();
                    },
                  ),
                Seg<RollFilter>(
                  small: true,
                  items: [(RollFilter.todo, l.toDevelop), (RollFilter.all, l.all), (RollFilter.developed, l.developedFilter)],
                  value: s.filter,
                  onChanged: (v) {
                    s.filter = v;
                    u.ui.touch();
                  },
                ),
                LinkBtn(l.selectAll, onPressed: () {
                  s.selectAll(scan.rolls);
                  u.ui.touch();
                }),
                LinkBtn(l.selectNone, onPressed: () {
                  s.clear();
                  u.ui.touch();
                }),
              ]),
            ]),
          ),
        ),
        // other makes' photos: loaded by hand as a roll
        if (scan.unrolled.isNotEmpty && !c.readOnly)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            sliver: SliverToBoxAdapter(
              child: SheetRow(
                rowKey: const ValueKey('unrolled'),
                icon: const SourceIcon(SourceKind.camera, size: 30),
                title: l.unrolledTitle(scan.unrolled.length),
                sub: l.unrolledSub,
                dashed: true,
                onTap: () async {
                  final nav = Navigator.of(context);
                  // the roll loaded goes on the enlarger: the list closes too
                  if (await openLoadRoll(context) == true && nav.canPop()) nav.pop();
                },
              ),
            ),
          ),
        if (shown.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
              child: Column(children: [
                Text(s.filter == RollFilter.todo ? l.allDeveloped : l.noRollsHere, style: T.h(22), textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(scan.rolls.isNotEmpty ? l.seeAllHint : l.noMfilmRolls, style: const TextStyle(color: C.soft), textAlign: TextAlign.center),
              ]),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          sliver: SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, i) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _RollItem(shown[i], current: shown[i].key == current?.key),
            ),
          ),
        ),
      ]),
    );
  }
}

class _RollItem extends StatelessWidget {
  final Roll r;
  final bool current;
  const _RollItem(this.r, {required this.current});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final s = c.selection;
    final a = RollActions(context);
    void choose() {
      u.ui.phoneRoll = r.key;
      s.follow(r);
      u.ui.touch();
      Navigator.of(context).maybePop();
    }

    if (r.broken) {
      final m = RegExp(r'after (\d+) of (\d+)').firstMatch(r.note);
      return SheetRow(
        title: l.roll(r.label),
        sub: [l.brokenLog, if (m != null) l.brokenRewound(m.group(1)!, m.group(2)!)].join(' '),
        dashed: true,
        trailing: const Text('⋯', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        onTap: () => openRollSheet(context, r),
      );
    }
    final film = c.films[s.filmOf(r)];
    final check = rollCheck(s, r);
    final showCheck = !(r.fullyDeveloped && !s.redo.contains(r.key));
    final status = [
      l.framesOf(r.frames.length, r.exposures),
      if (r.inCamera) l.inCameraShort,
      if (r.manual) l.manualShort,
      if (film == null) l.unknownFilm,
      if (s.film.containsKey(r.key) && film != null) developedAs(l, film),
      if (c.otherPaperOf(r) case final paper?) l.onPaperLike(paper.name),
      if (s.rollEvOf(r) != 0) l.rollStops(stops(s.rollEvOf(r))),
    ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: FilmBox(
            key: ValueKey('roll-${r.key}'),
            film: film,
            filmKey: r.film,
            top: boxTop(l, r, film?.brand ?? ''),
            exposures: r.exposures,
            chosen: current,
            tags: [if (film != null) BoxChip(boxProcess(l, film), filmKey: film.key)],
            semanticLabel: '${l.roll(r.label)}, ${film == null ? r.film : likeFilm(l, film)}',
            onTap: choose,
          ),
        ),
        if (showCheck)
          CheckSquare(
            state: check,
            tooltip: l.wholeRoll,
            onTap: r.usable.isNotEmpty && s.canDevelop(r) ? () => a.toggleRoll(r) : null,
          )
        else
          const SizedBox(width: 40),
      ]),
      const SizedBox(height: 6),
      Padding(
        padding: const EdgeInsets.only(right: 44),
        child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PlaceTags(r, cardGone: r.onCard && !c.cardHere),
          Text(status, style: const TextStyle(fontSize: 12, color: C.muted)),
        ]),
      ),
    ]);
  }
}
