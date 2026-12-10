// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The bar at the bottom while something is chosen (app.js dock): how many rolls and photos, “Clear”,
// “Develop…”.
import 'package:material_ui/material_ui.dart';

import '../develop/panels.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';
import '../widgets/paint.dart';

class Dock extends StatelessWidget {
  /// Only the chosen frames of one roll count (the phone's roll screen shows the whole choice too).
  final bool compact;
  const Dock({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final scan = u.c.scan;
    if (scan == null) return const SizedBox.shrink();
    final ch = u.c.selection.chosen(scan.rolls);
    if (ch.photos == 0) return const SizedBox.shrink();
    final l = context.l10n;
    final title = '${l.rollCount(ch.rolls.length)} · ${l.photoCount(ch.photos)}';
    final sub = ch.todo == ch.photos ? l.toDevelopCount(ch.todo) : l.toDevelopAndDeveloped(ch.todo, ch.photos - ch.todo);
    final radius = BorderRadius.circular(18);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      builder: (context, t, child) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 20 * (1 - t)), child: child)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: const [BoxShadow(color: Color(0xB3000000), blurRadius: 50, offset: Offset(0, 20), spreadRadius: -10)],
        ),
        child: frosted(
          radius: radius,
          child: Container(
            padding: EdgeInsets.fromLTRB(compact ? 16 : 22, 12, 12, 12),
            decoration: BoxDecoration(
              color: const Color(0xEB1C1916),
              borderRadius: radius,
              border: Border.all(color: const Color(0xFF34302B)),
            ),
            child: Row(mainAxisSize: compact ? MainAxisSize.max : MainAxisSize.min, children: [
              Flexible(
                fit: compact ? FlexFit.tight : FlexFit.loose,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, style: T.h(compact ? 19 : 22), maxLines: 1)),
                  const SizedBox(height: 2),
                  Text(sub, style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              SizedBox(width: compact ? 4 : 22),
              LinkBtn(l.clear, onPressed: () {
                u.c.selection.clear();
                u.ui.touch();
              }),
              const SizedBox(width: 6),
              Btn(l.developEllipsis, icon: Icons.camera, onPressed: () => openDevelop(context)),
            ]),
          ),
        ),
      ),
    );
  }
}
