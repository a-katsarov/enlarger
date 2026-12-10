// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The window's header (index.html .top): the brand on the left, the source pill with the card's dot in
// the middle, settings and “Read the card again” on the right.
import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import 'develop/panels.dart';
import 'l10n.dart';
import 'rolls/rolls_common.dart';
import 'theme.dart';
import 'ui_state.dart';

class TopBar extends StatelessWidget {
  final bool safelight;
  const TopBar({super.key, this.safelight = false});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final w = MediaQuery.sizeOf(context).width;
    final wide = w >= 720;
    final showPill = c.scan != null && u.ui.session == null;
    final wordColor = safelight ? const Color(0xFFE2A594) : C.ink;
    final brand = Row(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.asset('assets/images/enlarger.png', width: 26, height: 26)),
      const SizedBox(width: 10),
      if (wide || !showPill)
        Text('ENLARGER', style: TextStyle(fontFamily: F.cond, fontWeight: FontWeight.w600, fontSize: 18, letterSpacing: 1.8, color: wordColor)),
      if (wide) ...[
        Container(width: 1, height: 16, color: C.line, margin: const EdgeInsets.symmetric(horizontal: 14)),
        Flexible(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: l.brandBefore),
              TextSpan(text: 'M-FILM', style: TextStyle(color: C.accent.withValues(alpha: .8))),
              if (l.brandAfter.isNotEmpty) TextSpan(text: l.brandAfter),
            ]),
            maxLines: 1,
            overflow: TextOverflow.fade,
            softWrap: false,
            style: TextStyle(
                fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 11, letterSpacing: 3.08, color: safelight ? wordColor : C.faint),
          ),
        ),
      ],
    ]);
    final acts = Row(mainAxisSize: MainAxisSize.min, children: [
      _HeadIcon(Icons.settings_outlined, l.settings, () => openSettings(context)),
      _HeadIcon(Icons.refresh, l.readCardAgain, () async {
        if (u.ui.session != null) return;
        if (c.scan != null) {
          await c.rescan();
          u.ui.thumbs.clearFailures();
          final e = c.error;
          u.ui.toast(e != null ? sourceErrorText(l, e) : l.cardReadAgain);
        } else {
          await c.recheckCard();
        }
      }),
    ]);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 10),
        child: wide
            ? Row(children: [
                Expanded(child: Align(alignment: Alignment.centerLeft, child: brand)),
                if (showPill) const Flexible(child: SourcePill()),
                Expanded(child: Align(alignment: Alignment.centerRight, child: acts)),
              ])
            : Row(children: [
                brand,
                const SizedBox(width: 8),
                Expanded(child: showPill ? const Center(child: SourcePill()) : const SizedBox.shrink()),
                acts,
              ]),
      ),
    );
  }
}

class _HeadIcon extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  const _HeadIcon(this.icon, this.tip, this.onTap);

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Semantics(
          button: true,
          label: tip,
          child: SizedBox(
            width: 42,
            height: 42,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: Icon(icon, size: 20, color: C.muted),
              ),
            ),
          ),
        ),
      );
}

/// The source in the middle of the header: a green dot while the card is in, grey when it is gone, pale
/// when the copies on the phone are open.
class SourcePill extends StatelessWidget {
  const SourcePill({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final scan = c.scan!;
    final kept = scan.source == ScanSource.library;
    final gone = !kept && !c.cardHere;
    final dot = kept ? const Color(0xFFD8D2C8) : (gone ? C.faint : C.green);
    final l = context.l10n;
    final count = l.rollCount(scan.rolls.length) + (gone ? ' · ${l.noCardShort}' : '');
    final tip = kept
        ? '${l.rawCopiesOnPhone} ${c.cardOffered && c.cardStatus.cards.length == 1 ? l.tapToOpenCard : l.tapForOtherSource}'
        : (gone ? l.cardGoneTip : l.cardInPhoneTapOther);
    return Tooltip(
      message: tip,
      child: Material(
        color: const Color(0xFF181614),
        shape: const StadiumBorder(side: BorderSide(color: C.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () async {
            if (kept && c.cardOffered && c.cardStatus.cards.length == 1) {
              if (!await c.openCard(c.cardStatus.cards.first) && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
              return;
            }
            if (context.mounted) await pickSource(context);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                key: const ValueKey('card-dot'),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dot,
                  shape: BoxShape.circle,
                  boxShadow: !kept && !gone ? const [BoxShadow(color: C.green, blurRadius: 8)] : null,
                ),
              ),
              const SizedBox(width: 8),
              // a long name gives way, the count of rolls always shows
              Flexible(
                child: Text(kept ? l.onThePhone : cardName(l, scan.name),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ),
              Text('  $count', maxLines: 1, style: const TextStyle(color: C.faint, fontSize: 12)),
            ]),
          ),
        ),
      ),
    );
  }
}
