// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The window's small parts (gui/app.css): buttons, segmented switches, checks, badges, panels, options.
import 'package:material_ui/material_ui.dart';

import '../l10n.dart';
import '../theme.dart';

enum BtnKind { primary, ghost, danger, stop }

/// .btn (accent), .btn.ghost, .btn.danger, .btn.stop; [small] as .btn.small.
class Btn extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final bool small;
  final bool expand;
  const Btn(this.label,
      {super.key, this.icon, this.onPressed, this.kind = BtnKind.primary, this.small = false, this.expand = false});

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border, glow) = switch (kind) {
      BtnKind.primary => (C.accent, C.accentInk, null, true),
      BtnKind.danger => (C.red, C.accentInk, null, true),
      BtnKind.ghost => (C.ghost, C.ink, C.line, false),
      BtnKind.stop => (const Color(0x736E1E14), const Color(0xFFFFC7B8), const Color(0xFF6A2A1E), false),
    };
    final r = BorderRadius.circular(small ? 10 : 12);
    final enabled = onPressed != null;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: small ? 16 : 17, color: fg), SizedBox(width: small ? 8 : 10)],
        Flexible(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontFamily: F.sans,
                  fontWeight: kind == BtnKind.ghost ? FontWeight.w600 : FontWeight.w700,
                  fontSize: small ? 14 : 15,
                  color: fg)),
        ),
      ],
    );
    return Opacity(
      opacity: enabled ? 1 : .4,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: glow && enabled
              ? const [BoxShadow(color: Color(0x8CE5483A), blurRadius: 24, offset: Offset(0, 6), spreadRadius: -6)]
              : null,
        ),
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(borderRadius: r, side: border == null ? BorderSide.none : BorderSide(color: border)),
          child: InkWell(
            borderRadius: r,
            onTap: onPressed,
            child: Padding(
              padding: small ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8) : const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// .link-btn: a quiet text button.
class LinkBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  const LinkBtn(this.label, {super.key, this.onPressed, this.icon});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 17, color: C.muted), const SizedBox(width: 6)],
          Text(label, style: const TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 14.5, color: C.muted)),
        ]),
      ),
    );
  }
}

/// .seg: a segmented switch.
class Seg<V> extends StatelessWidget {
  final List<(V, String)> items;
  final V value;
  final ValueChanged<V> onChanged;
  final bool small;
  const Seg({super.key, required this.items, required this.value, required this.onChanged, this.small = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: C.seg, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (v, label) in items)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: _SegButton(label: label, on: v == value, small: small, onTap: () => onChanged(v)),
          ),
      ]),
    );
  }
}

class _SegButton extends StatelessWidget {
  final String label;
  final bool on;
  final bool small;
  final VoidCallback onTap;
  const _SegButton({required this.label, required this.on, required this.small, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(9);
    return Semantics(
      selected: on,
      button: true,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          color: on ? C.accent : Colors.transparent,
          borderRadius: r,
          boxShadow: on ? const [BoxShadow(color: Color(0x99E5483A), blurRadius: 12, offset: Offset(0, 2), spreadRadius: -2)] : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: r,
            onTap: onTap,
            child: Padding(
              padding: small ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5) : const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
              child: Text(label,
                  style: TextStyle(
                      fontFamily: F.sans,
                      fontWeight: FontWeight.w600,
                      fontSize: small ? 13 : 14,
                      color: on ? C.accentInk : C.ink)),
            ),
          ),
        ),
      ),
    );
  }
}

enum CheckState { off, some, on }

/// .check: the roll's or a frame's tick box.
class CheckSquare extends StatelessWidget {
  final CheckState state;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;
  const CheckSquare({super.key, required this.state, this.onTap, this.size = 24, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final on = state == CheckState.on, some = state == CheckState.some;
    Widget box = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: on ? C.accent : (some ? const Color(0xFF3D1A16) : C.seg),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: on || some ? C.accent : const Color(0xFF4A443E), width: 1.5),
      ),
      alignment: Alignment.center,
      child: on
          ? Icon(Icons.check_rounded, size: size * .62, color: C.accentInk)
          : some
              ? Container(width: 10, height: 2.5, decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(2)))
              : null,
    );
    if (onTap == null) return Opacity(opacity: .35, child: box);
    box = InkResponse(onTap: onTap, radius: size, child: Padding(padding: const EdgeInsets.all(8), child: box));
    return tooltip == null ? box : Tooltip(message: tooltip!, child: box);
  }
}

enum BadgeKind { accent, green, grey, red }

/// .badge
class Pill extends StatelessWidget {
  final String text;
  final BadgeKind kind;
  final VoidCallback? onTap;
  final String? tooltip;
  const Pill(this.text, {super.key, this.kind = BadgeKind.grey, this.onTap, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final (fg, bg, border) = switch (kind) {
      BadgeKind.accent => (C.accent, const Color(0x1FE5483A), const Color(0x59E5483A)),
      BadgeKind.green => (const Color(0xFF8FD99A), const Color(0x1A5CC46A), const Color(0x4D5CC46A)),
      BadgeKind.grey => (C.muted, C.card2, C.line),
      BadgeKind.red => (const Color(0xFFFF8C7A), const Color(0x1FE0442F), const Color(0x59E0442F)),
    };
    final r = BorderRadius.circular(999);
    Widget w = Material(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: r, side: BorderSide(color: border)),
      child: InkWell(
        borderRadius: r,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: onTap != null ? 6 : 3),
          child: Text(text, maxLines: 1, style: TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 12, color: fg)),
        ),
      ),
    );
    if (tooltip != null) w = Tooltip(message: tooltip!, child: w);
    return w;
  }
}

/// .kicker
class Kicker extends StatelessWidget {
  final String text;
  final Color? color;
  final EdgeInsetsGeometry padding;
  const Kicker(this.text, {super.key, this.color, this.padding = EdgeInsets.zero});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: padding, child: Text(text.toUpperCase(), style: color == null ? T.kicker : T.kicker.copyWith(color: color)));
}

/// .panel
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(18)});

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B1917), Color(0xFF171513)]),
          border: Border.all(color: C.line),
          borderRadius: BorderRadius.circular(18),
        ),
        child: child,
      );
}

/// .folder-btn: where the prints go. On the phone it is a fixed place (the gallery's Pictures/M-Film).
class FolderBtn extends StatelessWidget {
  final String path;
  final VoidCallback? onTap;
  const FolderBtn(this.path, {super.key, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: C.seg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(children: [
            const Icon(Icons.folder_outlined, size: 18, color: C.ink),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                // the end of the path matters (direction: rtl in the window)
                final room = (c.maxWidth / 7.6).floor();
                final t = path.length > room && room > 4 ? '…${path.substring(path.length - room + 1)}' : path;
                return Text(t, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14));
              }),
            ),
          ]),
        ),
      ),
    );
  }
}

/// .icon-btn / .trash: a quiet square icon button.
class QuietIcon extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool off;
  final double size;
  final Color? color;
  const QuietIcon(this.icon, {super.key, this.onTap, this.tooltip, this.off = false, this.size = 40, this.color});

  @override
  Widget build(BuildContext context) {
    Widget w = SizedBox(
      width: size,
      height: size,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Opacity(
            opacity: off ? .3 : .85,
            child: Icon(icon, size: 19, color: color ?? C.faint.withValues(alpha: 1)),
          ),
        ),
      ),
    );
    if (tooltip != null) w = Tooltip(message: tooltip!, child: w);
    return Semantics(button: true, label: tooltip, child: w);
  }
}

/// .opt: an option with its explanation and its control.
class Opt extends StatelessWidget {
  final String title;
  final String sub;
  final Widget control;
  final bool last;
  const Opt({super.key, required this.title, required this.sub, required this.control, this.last = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFF221F1C)))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: T.b),
            const SizedBox(height: 2),
            Text(sub, style: T.small),
          ]),
        ),
        const SizedBox(width: 14),
        control,
      ]),
    );
  }
}

/// No / Yes, as the window's extras.
class YesNo extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const YesNo({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) =>
      Seg<bool>(items: [(false, context.l10n.no), (true, context.l10n.yes)], value: value, onChanged: onChanged);
}

/// .stepper: the roll's EV.
class EvStepper extends StatelessWidget {
  /// What it shows: “Frame 07 · EV +0.3”, or “EV — choose a frame” when off.
  final String label;

  /// Null: off (no focused frame).
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  const EvStepper({super.key, required this.label, required this.onMinus, required this.onPlus});

  /// “Frame 07 · EV +0.3”
  static String frameLabel(AppLocalizations l, int no, double ev) =>
      l.evFrame(no.toString().padLeft(2, '0'), '${ev > 0 ? '+' : ''}${ev.toStringAsFixed(1)}');

  @override
  Widget build(BuildContext context) {
    final on = onPlus != null;
    final l = context.l10n;
    Widget b(String t, VoidCallback? f, String label) => Semantics(
          button: true,
          enabled: f != null,
          label: label,
          child: InkWell(
            onTap: f,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
                width: 40,
                height: 40,
                child: Center(child: Text(t, style: TextStyle(fontSize: 19, color: f != null ? C.muted : C.faint)))),
          ),
        );
    return Tooltip(
      message: on ? l.evTip : l.evHint,
      child: Container(
        decoration: BoxDecoration(color: C.seg, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          b('−', onMinus, l.darker),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 64),
              child: Text(label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: on ? FontWeight.w700 : FontWeight.w600, fontSize: 14, color: on ? C.ink : C.faint)),
            ),
          ),
          b('+', onPlus, l.lighter),
        ]),
      ),
    );
  }
}

/// The ⋮ button that stands for the window's right-click menu.
class MoreBtn extends StatelessWidget {
  final void Function(Offset at) onTap;
  final double size;
  final Color color;
  const MoreBtn({super.key, required this.onTap, this.size = 40, this.color = C.muted});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: context.l10n.more,
      child: SizedBox(
        width: size,
        height: size,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTapUp: (d) => onTap(d.globalPosition),
            onTap: () {},
            child: Icon(Icons.more_vert, size: 20, color: color),
          ),
        ),
      ),
    );
  }
}

/// The bottom message (app.js toast).
class ToastView extends StatelessWidget {
  final String text;
  const ToastView(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 560),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          color: C.toast,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFF3A332D)),
          boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 30, offset: Offset(0, 10))],
        ),
        child: Text(text, style: T.body, textAlign: TextAlign.center),
      );
}
