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
import '../phone/sheet.dart';
import '../platform/system.dart';
import 'contact_sheet.dart';
import 'panels.dart' show startDeveloping;

class LitScreen extends StatefulWidget {
  final DevSession session;
  const LitScreen(this.session, {super.key});

  @override
  State<LitScreen> createState() => _LitScreenState();
}

class _LitScreenState extends State<LitScreen> {
  int _tab = 0;

  /// Each roll's contact sheet as a file, once made (roll -> path).
  final Map<String, String> _sheets = {};          // by the roll's key
  bool _making = false;

  void _more() {
    Ui.read(context).ui.setSession(null);
  }

  @override
  void initState() {
    super.initState();
    // with “Contact sheet” on, a sheet for every roll of the run, in the roll's folder
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Ui.read(context).c.settings.contactSheet) _makeSheets();
    });
  }

  List<FrameDone> get _ok => widget.session.done.where((x) => x.ok && x.jpgPath != null).toList();

  Future<Map<String, String>> _makeSheets({String? only}) async {
    final u = Ui.read(context);
    final l = context.l10n;
    final made = {for (final x in _ok) x.jpgPath!};
    setState(() => _making = true);
    try {
      for (final n in widget.session.rollOrder) {
        if (only != null && n != only) continue;
        if (_sheets.containsKey(n) || !_ok.any((x) => x.frame.roll == n)) continue;
        final r = u.c.roll(n);
        if (r == null) continue;
        final film = u.c.films[u.c.selection.filmOf(r)];
        try {
          final p = await makeContactSheet(u.c, r, l, filmTitle: film?.displayTitle, made: made);
          if (p != null) _sheets[n] = p;
        } catch (e) {
          debugPrint('contact sheet: $e');
        }
      }
    } finally {
      if (mounted) setState(() => _making = false);
    }
    return _sheets;
  }

  /// “Share the sheet”: the roll's contact sheet (made now if it is not there yet) to the share sheet.
  Future<void> _share(String roll) async {
    final u = Ui.read(context);
    final l = context.l10n;
    final sheets = await _makeSheets(only: roll);
    final p = sheets[roll];
    if (p == null) {
      u.ui.toast(l.sheetNotMade);
      return;
    }
    if (!await SystemBridge.shareImage(p, title: l.contactSheet)) u.ui.toast(l.sheetSavedAt(p));
  }

  /// “Next roll: 001 T-MAX”: the newest new roll (no frame developed yet: on a roll developed before, the frames
  /// left out were left out on purpose), other than those just done.
  Roll? _nextRoll() {
    final u = Ui.read(context);
    final scan = u.c.scan;
    if (scan == null) return null;
    final done = widget.session.rollOrder.toSet();
    return scan.newestFirst.where((r) => !r.broken && r.untouched && r.undeveloped.isNotEmpty && !done.contains(r.key)).firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final d = widget.session;
    final ok = d.done.where((x) => x.ok && x.jpgPath != null).toList()
      ..sort((a, b) => a.frame.number != b.frame.number
          ? a.frame.number.compareTo(b.frame.number)
          : a.frame.roll != b.frame.roll
              ? a.frame.roll.compareTo(b.frame.roll)
              : a.frame.no.compareTo(b.frame.no));
    // by the roll's key (two rolls can have one number); its number, as shown, from its prints
    final byRoll = <(String, List<FrameDone>)>[];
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
      final (key, prints) = byRoll[_tab];
      final n = prints.first.frame.number;
      final r = u.c.roll(key);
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
            Seg<int>(items: [(i, u.c.roll(byRoll[i].$1)?.dirName ?? three(byRoll[i].$2.first.frame.number))], value: _tab, onChanged: (v) => setState(() => _tab = v)),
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
      if (d.timedOut) ...[const SizedBox(height: 8), Text(l.stoppedTimeout, style: T.muted)],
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
          if (!wide) return _phone(context, ok, byRoll, secs, allFiles);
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

  /// Lights on, on a phone (B6): the prints on the line, the contact sheet, what did not come out (with
  /// “Again”), “In the gallery”, “Share the sheet” and the next roll.
  Widget _phone(BuildContext context, List<FrameDone> ok, List<(String, List<FrameDone>)> byRoll, double secs, List<String> allFiles) {
    final u = Ui.of(context);
    final l = context.l10n;
    final d = widget.session;
    final first = byRoll.isEmpty ? null : byRoll[_tab.clamp(0, byRoll.length - 1)];
    final r = first == null ? null : u.c.roll(first.$1);
    final film = r == null ? null : u.c.films[u.c.selection.filmOf(r)];
    final next = _nextRoll();
    final nextFilm = next == null ? null : u.c.films[u.c.selection.filmOf(next)];
    final head = [
      if (r != null) l.roll(r.label),
      if (film != null) film.displayTitle.replaceFirst(RegExp(r'^\S+\s'), ''),
      if (byRoll.length > 1) l.rollCount(byRoll.length),
    ].join(' · ').toUpperCase();
    final failed = d.failures.toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFF1D6),
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Color(0xB3FFD99A), blurRadius: 12, spreadRadius: 2)],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(d.stopped ? l.stopped : l.lampOn, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                ]),
                const SizedBox(height: 18),
                if (head.isNotEmpty) Text(head, style: T.kicker),
                const SizedBox(height: 4),
                Text(
                  ok.isEmpty ? (d.stopped ? l.stoppedBeforeFirst : l.noNewPhotos) : l.printsInTime(ok.length, duration(l, secs)),
                  style: T.h(22),
                ),
              ]),
            ),
            const SizedBox(height: 8),
            SizedBox(height: 150, child: ClothesLine(prints: ok, safelight: false, scale: 2)),
            if (first != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _PhoneSheet(roll: first.$1, prints: first.$2, film: film?.displayTitle),
              ),
            if (byRoll.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < byRoll.length; i++)
                    Seg<int>(small: true, items: [(i, u.c.roll(byRoll[i].$1)?.dirName ?? three(byRoll[i].$2.first.frame.number))], value: _tab, onChanged: (v) => setState(() => _tab = v)),
                ]),
              ),
            for (final f in failed)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  decoration: BoxDecoration(color: const Color(0xFF2A2420), borderRadius: BorderRadius.circular(14)),
                  child: Row(children: [
                    Expanded(
                      child: Text(l.frameDidNotComeOut(f.frame.no, failureText(l, f)), style: const TextStyle(fontSize: 14, height: 1.45)),
                    ),
                    const SizedBox(width: 10),
                    OutlineButton(l.again, onTap: () {
                      final c = u.c;
                      final roll = c.roll(f.frame.roll);
                      if (roll != null) c.selection.of(roll).add(f.frame.name);
                      u.ui.touch();
                      startDeveloping(context);
                    }),
                  ]),
                ),
              ),
            if (d.infos.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: FailedList(d, infosOnly: true)),
            const SizedBox(height: 16),
          ]),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: PageButton(
                  key: const ValueKey('lit-gallery'),
                  onTap: allFiles.isEmpty ? null : () => openPrints(context, allFiles),
                  child: Text(l.inTheGallery),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PageButton(
                  key: const ValueKey('lit-share'),
                  onTap: first == null || _making ? null : () => _share(first.$1),
                  child: Text(_making ? l.sheetMaking : l.shareSheet),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            MainButton(
              next == null
                  ? l.developMore
                  : l.nextRoll(next.label, (nextFilm != null ? boxNameOf(nextFilm.name) : next.film).toUpperCase()),
              key: const ValueKey('lit-next'),
              onTap: () {
                if (next != null) {
                  u.ui.phoneRoll = next.key;
                  u.ui.focus = null;
                }
                _more();
              },
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _LitRoll extends StatelessWidget {
  /// The roll's key.
  final String n;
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
            Text(r?.dirName ?? three(prints.first.frame.number), style: T.b),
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

/// A film's name without its speed, as on the next roll's button ('T-MAX 400' -> 'T-MAX').
String boxNameOf(String name) {
  final w = name.replaceAll(RegExp(r'\s*\b\d{2,4}\b\s*'), ' ').trim();
  return w.isEmpty ? name : w;
}

/// The contact sheet on the dark lights-on screen: the roll's line in amber and its prints, three across.
class _PhoneSheet extends StatelessWidget {
  /// The roll's key.
  final String roll;
  final List<FrameDone> prints;
  final String? film;
  const _PhoneSheet({required this.roll, required this.prints, this.film});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final l = context.l10n;
    final r = u.c.roll(roll);
    final files = [for (final x in prints) x.jpgPath!];
    final head = [
      l.roll(three(prints.first.frame.number)).toUpperCase(),
      (film ?? r?.film ?? '').toUpperCase(),
      '${prints.length}/${r?.exposures ?? '?'}',
      if (r != null) day(l, r.loaded),
    ].where((s) => s.isNotEmpty).join(' · ');
    return Container(
      key: const ValueKey('contact-sheet'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFF0D0B0A), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(head, style: T.mono(10, color: C.amber, spacing: .6)),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          const cols = 3;
          final w = (c.maxWidth - (cols - 1) * 6) / cols;
          return Wrap(spacing: 6, runSpacing: 6, children: [
            for (var i = 0; i < prints.length; i++)
              GestureDetector(
                onTap: () => openPrints(context, files, initial: i, title: l.roll(three(prints.first.frame.number))),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(width: w, height: w * 2 / 3, child: PrintThumb(LocalFile(files[i]))),
                ),
              ),
          ]);
        }),
      ]),
    );
  }
}
