// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The phone: the same rolls screen taken apart. The list of rolls (with the source on top), a roll's own
// screen with its prints in the tray, and the develop sheet from the dock.
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/canister.dart';
import '../widgets/common.dart';
import 'actions.dart';
import 'dock.dart';
import 'roll_parts.dart';
import 'rolls_common.dart';

class RollsPhone extends StatelessWidget {
  const RollsPhone({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final n = u.ui.phoneRoll;
    final r = n == null ? null : u.c.roll(n);
    return PopScope(
      canPop: r == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && u.ui.phoneRoll != null) {
          u.ui.phoneRoll = null;
          u.ui.touch();
        }
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: r == null || r.broken ? const _RollList(key: ValueKey('list')) : _RollScreen(r, key: ValueKey('roll-${r.number}')),
      ),
    );
  }
}

class _RollList extends StatelessWidget {
  const _RollList({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final shown = u.c.shownRolls;
    return Stack(children: [
      CustomScrollView(
        key: const PageStorageKey('phone-rolls'),
        slivers: [
          const SliverPadding(padding: EdgeInsets.fromLTRB(14, 4, 14, 12), sliver: SliverToBoxAdapter(child: SourcePanel(compact: true))),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
            sliver: SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.l10n.rolls, style: T.h(28)),
                const SizedBox(height: 10),
                const ListSwitches(),
              ]),
            ),
          ),
          if (shown.isEmpty) const SliverToBoxAdapter(child: EmptyRolls()),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: shown[i].broken ? BrokenRoll(shown[i]) : _PhoneRollCard(shown[i]),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
      const Positioned(left: 12, right: 12, bottom: 12, child: SafeArea(top: false, child: Dock(compact: true))),
    ]);
  }
}

class _PhoneRollCard extends StatelessWidget {
  final Roll r;
  const _PhoneRollCard(this.r);

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final a = RollActions(context);
    final v = RollView.of(context, r);
    void open() {
      u.ui.phoneRoll = r.number;
      u.ui.touch();
    }

    final badges = rollBadges(context, v);
    return Container(
      decoration: rollBox(selected: v.sel.isNotEmpty),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: open,
          onLongPress: () => a.showRollMenu(r),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 6, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Canister(v.look, height: 78),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${l.roll(r.label).toUpperCase()} · ${day(l, r.loaded)}', style: T.kicker.copyWith(fontSize: 11)),
                    const SizedBox(height: 3),
                    Text(v.title, style: T.h(23), maxLines: 2, overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text(v.meta(l), style: T.small),
                    const SizedBox(height: 6),
                    PlaceTags(r, cardGone: r.onCard && !u.c.cardHere),
                  ]),
                ),
                MoreBtn(onTap: (_) => a.showRollMenu(r)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Wrap(spacing: 8, runSpacing: 6, children: badges)),
                ...rollButtons(context, v),
                const SizedBox(width: 2),
              ]),
              Padding(padding: const EdgeInsets.only(top: 8, right: 8), child: FilmStrip(r, height: 34)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One roll on the phone: its card, its tools (pinned) and its prints in the tray.
class _RollScreen extends StatelessWidget {
  final Roll r;
  const _RollScreen(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final a = RollActions(context);
    final v = RollView.of(context, r);
    final ts = u.c.settings.thumbSize;
    final w = MediaQuery.sizeOf(context).width;
    // the tray's sizes scaled to a phone: small three across, middle two, large one
    final thumb = switch (ts) { 'l' => w * .7, 'm' => (w - 70) / 2.2, _ => (w - 80) / 3.3 };
    final toolsH = MediaQuery.textScalerOf(context).scale(46) * 2 + 20;
    final badges = rollBadges(context, v);
    return Stack(children: [
      CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 8, 0),
            child: Row(children: [
              IconButton(
                tooltip: l.rollsBack,
                onPressed: () {
                  u.ui.phoneRoll = null;
                  u.ui.touch();
                },
                icon: const Icon(Icons.arrow_back, color: C.ink),
              ),
              Expanded(child: Text(l.roll(r.label), style: T.h(24))),
              MoreBtn(onTap: (_) => a.showRollMenu(r)),
            ]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          sliver: SliverToBoxAdapter(
            child: GestureDetector(
              onLongPress: () => a.showRollMenu(r),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 6, 12),
                decoration: rollBox(selected: v.sel.isNotEmpty),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Canister(v.look, height: 90),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(day(l, r.loaded), style: T.kicker.copyWith(fontSize: 11)),
                        const SizedBox(height: 3),
                        Text(v.title, style: T.h(26)),
                        const SizedBox(height: 3),
                        Text(v.meta(l), style: T.small),
                        const SizedBox(height: 6),
                        PlaceTags(r, cardGone: r.onCard && !u.c.cardHere),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: Wrap(spacing: 8, runSpacing: 6, children: badges)),
                    ...rollButtons(context, v),
                    const SizedBox(width: 2),
                  ]),
                ]),
              ),
            ),
          ),
        ),
        SliverPersistentHeader(
          pinned: true,
          delegate: ToolsHeader(
            height: toolsH,
            background: C.bg,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: RollTools(r, twoRows: true)),
          ),
        ),
        SliverPadding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 0), sliver: traySliver(context, v, thumb)),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ]),
      const Positioned(left: 12, right: 12, bottom: 12, child: SafeArea(top: false, child: Dock(compact: true))),
    ]);
  }
}
