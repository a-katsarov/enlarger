// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The redesign's sheets from the bottom (B2, B4, B8): a dark sheet with soft top corners, its handle, a
// title with “Back” or ×, and what it holds. Rebuilt whenever the controller or the UI state changes (a
// card put in or taken out shows up in an open sheet).
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/icons.dart';

/// Opens a sheet; [body] gets the sheet's context (with [Ui] above it). On a tablet it is a dialog in the middle,
/// [width] wide at most, as the desktop window has it.
Future<R?> showSheet<R>(BuildContext context, Widget Function(BuildContext context) body, {double maxHeight = .92, double width = 640}) {
  final u = Ui.read(context);
  Widget content(BuildContext ctx) => Ui(
        c: u.c,
        ui: u.ui,
        child: ListenableBuilder(listenable: Listenable.merge([u.c, u.ui]), builder: (ctx, _) => body(ctx)),
      );
  if (isTablet(context)) {
    return showGeneralDialog<R>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.l10n.close,
      barrierColor: const Color(0xB3050202),
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (ctx, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: ScaleTransition(scale: Tween(begin: .98, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOut)), child: child),
      ),
      pageBuilder: (ctx, _, _) => SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width, maxHeight: MediaQuery.sizeOf(ctx).height * .88),
            child: Material(
              color: C.sheet,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: C.line)),
              clipBehavior: Clip.antiAlias,
              child: Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: content(ctx)),
            ),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<R>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: C.sheet,
    barrierColor: const Color(0xB3050202),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * maxHeight),
    builder: content,
  );
}

/// The sheet's top: the handle, the title, and a button on the right (“Back”, ×).
class SheetHead extends StatelessWidget {
  final String title;
  final Widget? kicker;

  /// “Back” (a word) instead of ×.
  final String? backLabel;
  final VoidCallback? onClose;
  const SheetHead({super.key, required this.title, this.kicker, this.backLabel, this.onClose});

  @override
  Widget build(BuildContext context) {
    final close = onClose ?? () => Navigator.of(context).maybePop();
    final l = context.l10n;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const SheetHandle(),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ?kicker,
            Text(title, style: T.h(22)),
          ]),
        ),
        const SizedBox(width: 10),
        if (backLabel != null)
          OutlineButton(backLabel!, onTap: close)
        else
          Tooltip(
            message: l.close,
            child: Semantics(
              button: true,
              label: l.close,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Material(
                  type: MaterialType.transparency,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line)),
                  child: InkWell(borderRadius: BorderRadius.circular(12), onTap: close, child: Center(child: closeIcon())),
                ),
              ),
            ),
          ),
      ]),
    ]);
  }
}

/// The handle at the sheet's top (40 × 4).
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => isTablet(context)
      ? const SizedBox(height: 6)
      : Center(
        child: Container(
          margin: const EdgeInsets.only(top: 10),
          width: 40,
          height: 4,
          decoration: BoxDecoration(color: C.line2, borderRadius: BorderRadius.circular(999)),
        ),
      );
}

/// A quiet outlined button (44 high): “Back”, “Choose”, “Again”.
class OutlineButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final double height;
  final bool filled;
  const OutlineButton(this.label, {super.key, this.onTap, this.height = 44, this.filled = false});

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? .45 : 1,
        child: Material(
          color: filled ? C.card : Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: Container(
              height: height,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              child: Text(label, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: C.ink)),
            ),
          ),
        ),
      );
}

/// The red main button at the bottom (52 high): “Expose 4 frames”, “Develop with Ektar 100”.
class MainButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool quiet;
  const MainButton(this.label, {super.key, this.onTap, this.quiet = false});

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    final bg = quiet ? const Color(0xFF2A0E0B) : (on ? C.accent : const Color(0xFF3A1A16));
    final fg = quiet ? C.ink : (on ? C.accentInk : C.faint);
    return Semantics(
      button: true,
      enabled: on,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14), side: quiet ? const BorderSide(color: Color(0xFF5A2219)) : BorderSide.none),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            height: 52,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: fg)),
          ),
        ),
      ),
    );
  }
}

/// A big outlined button of the page (52 high, B1's “Folder of your choice…”, B6's “In the gallery”).
class PageButton extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  const PageButton({super.key, required this.child, this.onTap, this.semanticLabel});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: semanticLabel,
        child: Opacity(
          opacity: onTap == null ? .45 : 1,
          child: Material(
            color: C.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: C.line2)),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Container(
                height: 52,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: DefaultTextStyle.merge(style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: C.ink), child: child),
              ),
            ),
          ),
        ),
      );
}

/// A row of a sheet's list (B2's sources, B8's actions): an icon tile, a title and a line under it, and
/// something on the right.
class SheetRow extends StatelessWidget {
  final Widget? icon;
  final String title;
  final String? sub;
  final Widget? below;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// The thing open now: a red outline.
  final bool current;
  final bool dashed;
  final bool danger;
  final Key? rowKey;
  const SheetRow({
    super.key,
    this.icon,
    required this.title,
    this.sub,
    this.below,
    this.trailing,
    this.onTap,
    this.current = false,
    this.dashed = false,
    this.danger = false,
    this.rowKey,
  });

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(14);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        if (icon != null) ...[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: current ? C.note : C.tile, borderRadius: BorderRadius.circular(12)),
            alignment: Alignment.center,
            child: icon,
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: danger ? C.accentHi : C.ink, height: 1.3)),
            if (sub != null) Text(sub!, style: const TextStyle(fontSize: 12, color: C.muted, height: 1.35)),
            if (below != null) Padding(padding: const EdgeInsets.only(top: 6), child: below),
          ]),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ]),
    );
    final border = current
        ? Border.all(color: C.accent, width: 2)
        : (dashed ? null : Border.all(color: C.line));
    return Semantics(
      button: onTap != null,
      selected: current,
      enabled: onTap != null,
      child: Opacity(
        opacity: onTap == null && !current ? .5 : 1,
        child: CustomPaint(
          foregroundPainter: dashed ? _DashPainter() : null,
          child: Material(
            key: rowKey,
            color: current ? C.card2 : (dashed ? Colors.transparent : C.card),
            shape: RoundedRectangleBorder(borderRadius: r),
            child: Ink(
              decoration: BoxDecoration(borderRadius: r, border: border),
              child: InkWell(borderRadius: r, onTap: onTap, child: content),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius((Offset.zero & size).deflate(.75), const Radius.circular(14));
    final p = Paint()
      ..color = const Color(0xFF5A3832)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final m in (Path()..addRRect(rr)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), p);
      }
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// The pill on the right of the source open now (“now”).
class NowPill extends StatelessWidget {
  final String text;
  const NowPill(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xFF3A1712), borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: const TextStyle(color: Color(0xFFFFB3A6), fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

/// A thin progress bar (reading a card's rolls); indeterminate when [value] is null.
class ThinBar extends StatelessWidget {
  final double? value;
  const ThinBar({super.key, this.value});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(
          height: 6,
          child: LinearProgressIndicator(value: value, backgroundColor: const Color(0xFF2A1A18), color: C.accent),
        ),
      );
}
