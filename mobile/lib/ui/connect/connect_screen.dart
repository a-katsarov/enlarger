// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Before a card is open (app.js connectScreen): the card sliding into its slot over two rows of empty
// frames, what to do, and the button to pick the card's root folder (the system's folder picker, once;
// the card is then found again by itself). A USB flash drive with a copy of the card works the same way.
import 'package:material_ui/material_ui.dart';

import '../../storage/card_access.dart';
import '../../storage/storage_tree.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';
import 'camera_painter.dart';

class ConnectScreen extends StatelessWidget {
  const ConnectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final st = c.cardStatus;
    final loading = c.loading;
    final l = context.l10n;
    String title, lede;
    Widget? below;
    var pulse = true;
    var primary = l.chooseCard;
    var help = true;
    switch (st.presence) {
      case _ when loading:
        title = l.foundIt;
        lede = l.openingIt;
        pulse = false;
        help = false;
        below = _SourceCard(name: st.card != null ? cardName(l, st.card!.displayName) : l.theCard, sub: l.readingRolls);
      case CardPresence.present when st.cards.length > 1:
        title = l.whichCard;
        lede = l.moreThanOneCard;
        help = false;
        below = Column(children: [
          for (final t in st.cards)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _SourceCard(name: cardName(l, t.displayName), sub: l.memoryCard, onTap: () => _open(context, t)),
            ),
        ]);
      case CardPresence.needsAccess:
        title = l.foundDrive(st.pendingVolume ?? l.aDrive);
        lede = l.needsAccess(st.pendingVolume ?? l.theCardLower);
        primary = l.chooseMainFolder;
      case CardPresence.absent:
        title = l.insertCard;
        lede = l.cardAbsentLede;
        primary = l.otherCard;
      case CardPresence.present:
        title = l.foundIt;
        lede = l.openingIt;
        pulse = false;
        help = false;
      case CardPresence.none:
        title = l.insertCard;
        lede = l.noCardLede;
    }
    final size = MediaQuery.sizeOf(context);
    final short = size.height < 560;
    return Stack(children: [
      const Positioned.fill(child: _FrameRows()),
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              CameraSlot(cardIn: loading, width: short ? 190 : (size.width < 400 ? 250 : 300)),
              const SizedBox(height: 6),
              _Pulse(on: pulse, child: Text(title, textAlign: TextAlign.center, style: T.h(short ? 34 : 44))),
              const SizedBox(height: 10),
              Text(lede, textAlign: TextAlign.center, style: T.body.copyWith(color: C.muted)),
              const SizedBox(height: 18),
              ?below,
              if (!loading && !(st.presence == CardPresence.present)) ...[
                Btn(primary, icon: Icons.sd_card_outlined, onPressed: () => _pick(context)),
                if (help) ...[
                  const SizedBox(height: 12),
                  Text(
                    l.pickerHelp,
                    textAlign: TextAlign.center,
                    style: T.small,
                  ),
                ],
              ],
              if (!loading) ...[
                const SizedBox(height: 14),
                Wrap(alignment: WrapAlignment.center, spacing: 18, children: [
                  if (st.presence == CardPresence.present && st.cards.length > 1)
                    LinkBtn(l.otherFolder, icon: Icons.folder_outlined, onPressed: () => _pick(context)),
                  if (c.settings.keepRaw)
                    LinkBtn(l.rollsOnPhone, icon: Icons.folder_outlined, onPressed: () async {
                      if (!await c.openLibrary() && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
                    }),
                ]),
              ],
            ]),
          ),
        ),
      ),
    ]);
  }

  static Future<void> _pick(BuildContext context) async {
    final u = Ui.read(context);
    final l = context.l10n;
    if (!await u.c.pickCard() && u.c.error != null) u.ui.toast(sourceErrorText(l, u.c.error!));
  }

  static Future<void> _open(BuildContext context, StorageTree t) async {
    final u = Ui.read(context);
    final l = context.l10n;
    if (!await u.c.openCard(t) && u.c.error != null) u.ui.toast(sourceErrorText(l, u.c.error!));
  }
}

class _SourceCard extends StatelessWidget {
  final String name;
  final String sub;
  final VoidCallback? onTap;
  const _SourceCard({required this.name, required this.sub, this.onTap});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 300,
      child: Material(
        color: const Color(0xD91A1816),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF2E2A26))),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: const Color(0xFF2E1614), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.sd_card_outlined, color: C.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: T.b.copyWith(fontSize: 16)),
                  Text(sub, style: T.muted),
                ]),
              ),
              const Icon(Icons.chevron_right, color: C.accent),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The title breathing while it waits (.pulse).
class _Pulse extends StatefulWidget {
  final bool on;
  final Widget child;
  const _Pulse({required this.on, required this.child});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 1));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Pulse old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.on && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      if (!_a.isAnimating) _a.repeat(reverse: true);
    } else {
      _a.stop();
      _a.value = 0;
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 1.0, end: .45).animate(CurvedAnimation(parent: _a, curve: Curves.easeInOut)),
        child: widget.child,
      );
}

/// Two rows of empty frames drifting in opposite directions behind it all (.connect .rows).
class _FrameRows extends StatefulWidget {
  const _FrameRows();

  @override
  State<_FrameRows> createState() => _FrameRowsState();
}

class _FrameRowsState extends State<_FrameRows> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(seconds: 60));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _a.stop();
    } else if (!_a.isAnimating) {
      _a.repeat();
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: .8,
        child: AnimatedBuilder(
          animation: _a,
          builder: (context, _) => CustomPaint(painter: _RowsPainter(_a.value)),
        ),
      ),
    );
  }
}

class _RowsPainter extends CustomPainter {
  final double t;
  _RowsPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = const Color(0xFF171513);
    final edge = Paint()
      ..color = const Color(0xFF1D1B19)
      ..style = PaintingStyle.stroke;
    const w = 142.0, h = 94.0, gap = 14.0, step = w + gap;
    for (var row = 0; row < 2; row++) {
      // grid-template-rows: 1fr 1fr with align-content: space-around
      final y = size.height * (row == 0 ? .25 : .75) - h / 2;
      final shift = (row == 0 ? -t : t - 1) * step - (row == 1 ? 60 : 0);
      for (var x = shift; x < size.width + step; x += step) {
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), const Radius.circular(6));
        canvas.drawRRect(r, fill);
        canvas.drawRRect(r, edge);
      }
    }
  }

  @override
  bool shouldRepaint(_RowsPainter old) => old.t != t;
}
