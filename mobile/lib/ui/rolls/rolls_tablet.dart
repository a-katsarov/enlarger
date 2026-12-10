// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The tablet: the desktop window's rolls screen as it is (app.js rollsScreen): the source on the left, the
// rolls on the right, each opening its prints in a tray, the dock at the bottom.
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

class RollsTablet extends StatefulWidget {
  const RollsTablet({super.key});

  @override
  State<RollsTablet> createState() => _RollsTabletState();
}

class _RollsTabletState extends State<RollsTablet> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final shown = c.shownRolls;
    final w = MediaQuery.sizeOf(context).width;
    final sideW = w >= 1100 ? 290.0 : 240.0;
    final pad = w >= 1100 ? 28.0 : 18.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: sideW,
          child: SingleChildScrollView(padding: const EdgeInsets.only(top: 64, bottom: 24), child: const SourcePanel()),
        ),
        SizedBox(width: w >= 1100 ? 24 : 18),
        Expanded(
          child: Stack(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 12, 6, 18),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [Text(context.l10n.rolls, style: T.h(30)), const ListSwitches()],
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? const SingleChildScrollView(child: EmptyRolls())
                    : CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          for (final r in shown) _rollSliver(context, r),
                          const SliverToBoxAdapter(child: SizedBox(height: 140)),
                        ],
                      ),
              ),
            ]),
            const Positioned(left: 0, right: 0, bottom: 22, child: SafeArea(top: false, child: Center(child: Dock()))),
          ]),
        ),
      ]),
    );
  }

  Widget _rollSliver(BuildContext context, Roll r) {
    final key = ValueKey('roll-${r.number}-${r.origin.name}');
    if (r.broken) {
      return SliverPadding(
        key: key,
        padding: const EdgeInsets.only(bottom: 14, right: 6),
        sliver: SliverToBoxAdapter(child: BrokenRoll(r)),
      );
    }
    final u = Ui.of(context);
    final v = RollView.of(context, r);
    final open = u.ui.open.contains(r.number);
    final thumb = (u.c.settings.thumbSize == 'l' ? 420 : u.c.settings.thumbSize == 'm' ? 260 : 160).toDouble();
    final toolsH = MediaQuery.textScalerOf(context).scale(48) + 16;
    return SliverPadding(
      key: key,
      padding: const EdgeInsets.only(bottom: 14, right: 6),
      sliver: DecoratedSliver(
        decoration: rollBox(selected: v.sel.isNotEmpty),
        sliver: SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          sliver: SliverMainAxisGroup(slivers: [
            SliverToBoxAdapter(child: _RollHead(v, open: open)),
            if (open) ...[
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(top: 18, bottom: 10),
                  child: _DashedLine(),
                ),
              ),
              SliverPersistentHeader(
                pinned: true,
                delegate: ToolsHeader(height: toolsH, child: RollTools(r)),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 6)),
              traySliver(context, v, thumb),
            ],
          ]),
        ),
      ),
    );
  }
}

class _DashedLine extends StatelessWidget {
  const _DashedLine();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => Row(children: [
          for (var i = 0; i < (c.maxWidth / 7).floor(); i++)
            Container(width: 4, height: 1, margin: const EdgeInsets.only(right: 3), color: const Color(0xFF2C2825)),
        ]),
      );
}

/// The top of a roll card (.roll-top) and its strip.
class _RollHead extends StatelessWidget {
  final RollView v;
  final bool open;
  const _RollHead(this.v, {required this.open});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final a = RollActions(context);
    final r = v.r;
    final narrow = MediaQuery.sizeOf(context).width < 1000;
    final canH = narrow ? 96.0 : 120.0;
    final badges = rollBadges(context, v);
    final acts = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (badges.isNotEmpty) Wrap(spacing: 8, runSpacing: 6, alignment: WrapAlignment.end, children: badges),
      const SizedBox(height: 6),
      Row(mainAxisSize: MainAxisSize.min, children: [
        ...rollButtons(context, v, withCheck: false),
        const SizedBox(width: 4),
        _FramesBtn(open: open, onTap: () {
          if (!u.ui.open.remove(r.number)) u.ui.open.add(r.number);
          u.ui.touch();
        }),
        ?rollCheck(context, v),
        MoreBtn(onTap: (at) => a.showRollMenu(r, at: at)),
      ]),
    ]);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPressStart: (d) => a.showRollMenu(r, at: d.globalPosition),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(width: canH * .8, child: Center(child: Canister(v.look, height: canH))),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('${context.l10n.roll(r.label).toUpperCase()} · ${day(context.l10n, r.loaded)}', style: T.kicker),
                PlaceTags(r, cardGone: r.onCard && !u.c.cardHere),
              ]),
              const SizedBox(height: 4),
              Text(v.title, style: T.h(narrow ? 26 : 30), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 3),
              Text(v.meta(context.l10n), style: T.muted),
            ]),
          ),
          const SizedBox(width: 12),
          Align(alignment: Alignment.topRight, child: acts),
        ]),
        Padding(
          padding: EdgeInsets.only(left: canH * .8 + 16, top: 14),
          child: FilmStrip(r),
        ),
      ]),
    );
  }
}

/// “Frames ▾” (.frames-btn)
class _FramesBtn extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;
  const _FramesBtn({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF23201C),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(context.l10n.frames, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(width: 8),
            AnimatedRotation(
              turns: open ? .5 : 0,
              duration: const Duration(milliseconds: 200),
              child: const Icon(Icons.expand_more, size: 18),
            ),
          ]),
        ),
      ),
    );
  }
}
