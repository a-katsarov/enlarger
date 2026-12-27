// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// By “Expose N frames”, when some of the frames chosen are already developed as the film: a new version of them
// (the old prints stay, the owner's decision of 26.12.2026), or in place of the old prints. For the next run only.
import 'package:material_ui/material_ui.dart';

import '../../domain/print_dirs.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';

class AgainChoice extends StatelessWidget {
  /// The room under it, when it is there.
  final double bottom;
  const AgainChoice({super.key, this.bottom = 0});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final scan = u.c.scan;
    if (scan == null) return const SizedBox.shrink();
    final s = u.c.selection;
    final rolls = s.chosen(scan.rolls).rolls.where((r) => s.toDevelopAgain(r).isNotEmpty).toList();
    if (rolls.isEmpty) return const SizedBox.shrink();
    final into = {for (final r in rolls) ...s.newVersionsOf(r)};
    final hint = s.again == PrintMode.replace
        ? l.againReplaceHint
        : into.length > 1
            ? l.againNewHintMany
            : l.againNewHint(into.single);
    return Padding(
      key: const ValueKey('again'),
      padding: EdgeInsets.only(top: 6, bottom: bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l.againTitle.toUpperCase(), style: T.kicker),
        const SizedBox(height: 6),
        Seg<PrintMode>(
          small: true,
          items: [(PrintMode.newVersion, l.againNew), (PrintMode.replace, l.againReplace)],
          value: s.again,
          onChanged: (v) {
            s.again = v;
            u.ui.touch();
          },
        ),
        const SizedBox(height: 6),
        Text(hint, style: TextStyle(fontSize: 12, height: 1.35, color: s.again == PrintMode.replace ? C.accentHi : C.muted)),
      ]),
    );
  }
}
