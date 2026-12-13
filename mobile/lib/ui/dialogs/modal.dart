// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The window's modal (.modal / .del-modal) and its right-click menu (.ctx), which on a touch screen is
// opened by the ⋮ button or a long press: a popup on a tablet, a bottom sheet on a phone.
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../phone/sheet.dart';
import '../theme.dart';
import '../widgets/icons.dart';

/// A modal as the window draws it: a title with ×, a body, buttons at the foot.
Future<R?> showModal<R>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext context, StateSetter setState) body,
  required List<Widget> Function(BuildContext context, StateSetter setState) actions,
}) {
  return showGeneralDialog<R>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.l10n.close,
    barrierColor: const Color(0x9E080706),
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (context, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(begin: .97, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)),
        child: child,
      ),
    ),
    pageBuilder: (context, _, _) => StatefulBuilder(
      builder: (context, setState) {
        final size = MediaQuery.sizeOf(context);
        return SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: (size.width - 32).clamp(0, 560), maxHeight: size.height - 48),
              // a soft drop under it (box-shadow: 0 40px 90px -20px), not Material's heavy elevation
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: const [
                    BoxShadow(color: Color(0x73000000), offset: Offset(0, 24), blurRadius: 48, spreadRadius: -16),
                  ],
                ),
                child: Material(
                  color: C.modal,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                    side: const BorderSide(color: Color(0xFF2F2B27)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 22, 12, 12),
                        child: Row(
                          children: [
                            Expanded(child: Text(title, style: T.h(size.width < 400 ? 24 : 28))),
                            IconButton(
                              tooltip: context.l10n.close,
                              onPressed: () => Navigator.of(context).pop(),
                              icon: closeIcon(color: C.muted),
                            ),
                          ],
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
                          child: DefaultTextStyle(
                            style: T.body.copyWith(color: C.muted),
                            child: body(context, setState),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 14, 22, 20),
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 10,
                          runSpacing: 10,
                          children: actions(context, setState),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// .del-list: rows of what and how much.
class DelList extends StatelessWidget {
  final List<(String, String)> rows;
  const DelList(this.rows, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: C.line),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                border: i == 0 ? null : const Border(top: BorderSide(color: C.line)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: const TextStyle(color: C.ink, fontWeight: FontWeight.w600),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Flexible(
                    child: Text(
                      rows[i].$2,
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: C.faint, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// .del-warn
class DelWarn extends StatelessWidget {
  final String text;
  final Widget? child;
  const DelWarn(this.text, {super.key, this.child});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(top: 6, bottom: 4),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: const Color(0x596E1E14),
      border: Border.all(color: const Color(0xFF6A2A1E)),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: const TextStyle(color: Color(0xFFFFC7B8), fontWeight: FontWeight.w600),
        ),
        ?child,
      ],
    ),
  );
}

/// An item of a frame's menu.
class MenuAction {
  final String label;
  final VoidCallback onTap;
  final bool danger;
  const MenuAction(this.label, this.onTap, {this.danger = false});
}

/// A frame's menu, as a sheet like the roll's.
Future<void> showActionMenu(BuildContext context, {required String title, required List<MenuAction> items}) async {
  if (items.isEmpty) return;
  final chosen = await showSheet<MenuAction>(
    context,
    (context) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text(title.toUpperCase(), style: T.kicker),
          const SizedBox(height: 6),
          for (final it in items)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => Navigator.of(context).pop(it),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Text(it.label,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: it.danger ? C.accentHi : C.ink, height: 1.35)),
              ),
            ),
        ]),
      ),
    ),
  );
  chosen?.onTap();
}
