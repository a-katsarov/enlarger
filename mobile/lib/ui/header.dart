// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The header (B1, B3): the logo and ENLARGER on the left; on the right the source (“Source: EOS_DIGITAL”,
// which opens the choice of source) and the settings' gear.
import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';
import 'l10n.dart';
import 'phone/settings_screen.dart';
import 'phone/source_sheet.dart';
import 'theme.dart';
import 'ui_state.dart';
import 'widgets/icons.dart';

class TopBar extends StatelessWidget {
  final bool safelight;
  const TopBar({super.key, this.safelight = false});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final open = c.scan != null && u.ui.session == null;
    final wordColor = safelight ? const Color(0xFFE2A594) : C.ink;
    final brand = Row(mainAxisSize: MainAxisSize.min, children: [
      ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.asset('assets/images/enlarger.png', width: 24, height: 24)),
      const SizedBox(width: 8),
      Text('ENLARGER', style: TextStyle(fontFamily: F.logo, fontWeight: FontWeight.w700, fontSize: 17, letterSpacing: 1.7, color: wordColor, height: 1)),
    ]);
    return Container(
      height: open ? 56 : 60,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: open ? const BoxDecoration(color: C.bg2, border: Border(bottom: BorderSide(color: C.rule))) : null,
      child: Row(children: [
        brand,
        const SizedBox(width: 10),
        Expanded(child: open ? const Align(alignment: Alignment.centerRight, child: SourceButton()) : const SizedBox.shrink()),
        const SizedBox(width: 6),
        HeadButton(
          tooltip: l.settings,
          filled: !open,
          onTap: () => openSettings(context),
          child: gearIcon(color: wordColor),
        ),
      ]),
    );
  }
}

/// A square button of the header (44 × 44, soft corners).
class HeadButton extends StatelessWidget {
  final String tooltip;
  final Widget child;
  final VoidCallback onTap;
  final bool filled;
  const HeadButton({super.key, required this.tooltip, required this.child, required this.onTap, this.filled = false});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Material(
              color: filled ? C.card : Colors.transparent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12), side: BorderSide(color: filled ? C.line : C.line2)),
              child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: Center(child: child)),
            ),
          ),
        ),
      );
}

/// “SOURCE / EOS_DIGITAL”: what is open; it opens the choice of source. When the open card has been taken
/// out, it says so.
class SourceButton extends StatelessWidget {
  const SourceButton({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final scan = c.scan!;
    final l = context.l10n;
    final gone = scan.source == ScanSource.card && !c.cardHere;
    final name = sourceName(l, c);
    return Tooltip(
      message: gone ? l.cardGoneTip : l.chooseSourceTip,
      child: Semantics(
        button: true,
        label: '${l.sourceLabel}: $name${gone ? ', ${l.noCardShort}' : ''}',
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => openSources(context),
            child: Container(
              key: const ValueKey('source-button'),
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: ExcludeSemantics(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((gone ? l.noCardShort : l.sourceLabel).toUpperCase(),
                      key: const ValueKey('card-dot'),
                      maxLines: 1,
                      style: T.mono(9, color: gone ? C.accentHi : C.muted)),
                  Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.25,
                        color: gone ? C.muted : C.live,
                        shadows: gone ? null : const [Shadow(color: Color(0x8C6EE68C), blurRadius: 8), Shadow(color: Color(0x596EE68C), blurRadius: 2)],
                      )),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
