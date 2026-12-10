// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Lights on when it is done (app.js litScreen): the prints on the line, a contact sheet per roll, what was
// made and how long it took, the prints (in the gallery too) and “Develop more”.
import 'package:material_ui/material_ui.dart';

import '../../domain/develop_queue.dart';
import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../viewer/print_viewer.dart';
import '../widgets/canister.dart';
import '../widgets/common.dart';
import 'darkroom_screen.dart';
import 'dev_session.dart';
import 'failed_list.dart';
import '../media/thumb.dart';

class LitScreen extends StatefulWidget {
  final DevSession session;
  const LitScreen(this.session, {super.key});

  @override
  State<LitScreen> createState() => _LitScreenState();
}

class _LitScreenState extends State<LitScreen> {
  int _tab = 0;

  void _more() {
    Ui.read(context).ui.setSession(null);
  }

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final d = widget.session;
    final ok = d.done.where((x) => x.ok && x.jpgPath != null).toList()
      ..sort((a, b) => a.frame.roll != b.frame.roll ? a.frame.roll.compareTo(b.frame.roll) : a.frame.no.compareTo(b.frame.no));
    final byRoll = <(int, List<FrameDone>)>[];
    for (final n in d.rollOrder) {
      final prints = ok.where((x) => x.frame.roll == n).toList();
      if (prints.isNotEmpty) byRoll.add((n, prints));
    }
    if (_tab >= byRoll.length) _tab = 0;
    final secs = (d.t1 ?? DateTime.now()).difference(d.t0).inMilliseconds / 1000;
    final allFiles = [for (final x in ok) x.jpgPath!];

    Widget sheet() {
      if (byRoll.isEmpty) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 60),
          child: Column(children: [
            Text(d.stopped ? l.stoppedBeforeFirst : l.noNewPhotos, style: T.h(26), textAlign: TextAlign.center),
            if (!d.stopped) ...[const SizedBox(height: 8), Text(l.alreadyDeveloped, style: T.muted)],
          ]),
        );
      }
      final (n, prints) = byRoll[_tab];
      final r = u.c.roll(n);
      final film = r == null ? null : u.c.films[u.c.selection.filmOf(r)];
      final files = [for (final x in prints) x.jpgPath!];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF1EBE2),
            borderRadius: BorderRadius.circular(10),
            boxShadow: const [BoxShadow(color: Colors.black, blurRadius: 60, offset: Offset(0, 30), spreadRadius: -20)],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              l.contactSheetHead(three(n), (film?.displayTitle ?? r?.film ?? '').toUpperCase(), '${prints.length}',
                  '${r?.exposures ?? '?'}', (r?.loaded ?? '').length >= 10 ? r!.loaded.substring(0, 10) : ''),
              style: const TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w700, fontSize: 9, letterSpacing: .7, color: Color(0xFF2B2622)),
            ),
            const SizedBox(height: 6),
            Container(
              color: const Color(0xFF0D0B0A),
              child: CustomPaint(
                foregroundPainter: _SheetSprockets(),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                  child: LayoutBuilder(builder: (context, c) {
                    final cols = c.maxWidth < 360 ? 4 : 6;
                    final w = (c.maxWidth - (cols - 1) * 4) / cols;
                    return Wrap(spacing: 4, runSpacing: 4, children: [
                      for (var i = 0; i < prints.length; i++)
                        GestureDetector(
                          onTap: () => openPrints(context, files, initial: i, title: l.roll(three(n))),
                          child: SizedBox(width: w, height: w * 2 / 3, child: PrintThumb(LocalFile(files[i]))),
                        ),
                    ]);
                  }),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < byRoll.length; i++)
            Seg<int>(items: [(i, u.c.roll(byRoll[i].$1)?.dirName ?? three(byRoll[i].$1))], value: _tab, onChanged: (v) => setState(() => _tab = v)),
        ]),
      ]);
    }

    final side = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Kicker(d.stopped ? l.stopped : (ok.isNotEmpty ? l.developed : l.nothingToDevelop), color: C.accent),
      const SizedBox(height: 8),
      Text(l.lightsOn, style: T.h(MediaQuery.sizeOf(context).width < 500 ? 44 : 64)),
      const SizedBox(height: 8),
      Text.rich(TextSpan(children: [
        TextSpan(
            text: '${l.photosInTime(ok.length, clock(secs))}'
                '${byRoll.isNotEmpty ? ' · ${l.rollCount(byRoll.length)}' : ''}'),
        if (d.failed > 0) TextSpan(text: ' · ${l.failedCount(d.failed)}', style: const TextStyle(color: Color(0xFFFF8C7A))),
      ]), style: T.muted),
      const SizedBox(height: 18),
      if (d.failed > 0 || d.infos.isNotEmpty) ...[FailedList(d), const SizedBox(height: 14)],
      for (final (n, prints) in byRoll) _LitRoll(n, prints),
      if (ok.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(l.photosAlsoInGallery(u.c.library.displayPath), style: T.small),
        ),
      const SizedBox(height: 18),
      Wrap(spacing: 10, runSpacing: 10, children: [
        if (allFiles.isNotEmpty) Btn(l.showPhotos, icon: Icons.photo_library_outlined, onPressed: () => openPrints(context, allFiles)),
        Btn(l.developMore, icon: Icons.add, kind: BtnKind.ghost, onPressed: _more),
      ]),
    ]);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _more();
      },
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -.4), radius: 1, colors: [Color(0xFF2A241E), Color(0x002A241E)], stops: [0, .7]),
        ),
        child: LayoutBuilder(builder: (context, cons) {
          final wide = cons.maxWidth >= 760 && cons.maxWidth > cons.maxHeight;
          final line = SizedBox(height: wide ? 120 : 96, child: ClothesLine(prints: ok, safelight: false));
          if (wide) {
            return Column(children: [
              line,
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(50, 0, 50, 40),
                  child: Row(children: [
                    Expanded(flex: 14, child: SingleChildScrollView(child: sheet())),
                    const SizedBox(width: 48),
                    Expanded(flex: 10, child: SingleChildScrollView(child: side)),
                  ]),
                ),
              ),
            ]);
          }
          return Column(children: [
            line,
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [side, const SizedBox(height: 26), sheet()]),
              ),
            ),
          ]);
        }),
      ),
    );
  }
}

class _LitRoll extends StatelessWidget {
  final int n;
  final List<FrameDone> prints;
  const _LitRoll(this.n, this.prints);

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final r = u.c.roll(n);
    final film = r == null ? null : u.c.films[u.c.selection.filmOf(r)];
    final files = [for (final x in prints) x.jpgPath!];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: const Color(0xFF24201C), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Canister(CanisterLook.of(film, r?.film ?? ''), leader: false, height: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r?.dirName ?? three(n), style: T.b),
            Text('${context.l10n.photoCount(prints.length)} · ${film?.displayTitle ?? r?.film ?? ''}', style: T.small.copyWith(color: C.faint)),
          ]),
        ),
        Btn('', icon: Icons.photo_library_outlined, kind: BtnKind.ghost, small: true, onPressed: () => openPrints(context, files, title: r?.dirName)),
      ]),
    );
  }
}

class _SheetSprockets extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFF1EBE2);
    for (var x = 0.0; x < size.width; x += 14) {
      canvas.drawRect(Rect.fromLTWH(x, 4, 7, 5), p);
      canvas.drawRect(Rect.fromLTWH(x, size.height - 9, 7, 5), p);
    }
  }

  @override
  bool shouldRepaint(_SheetSprockets old) => false;
}
