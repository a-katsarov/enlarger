// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Lights on when it is done (app.js litScreen): the prints on the line, a contact sheet per roll, what was
// made and how long it took, the prints (in the gallery too) and “Develop more”.
import 'package:material_ui/material_ui.dart';

import '../../domain/develop_queue.dart';
import '../../domain/enlarger_controller.dart';
import '../../domain/films.dart';
import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../viewer/print_viewer.dart';
import '../widgets/common.dart';
import '../widgets/filter_box.dart' show filterWords;
import '../widgets/similar_to.dart';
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

  /// Each roll's contact sheet as a file, once made (roll -> path): of the folder most of its prints went to, when
  /// they went to more than one.
  final Map<String, String> _sheets = {};          // by the roll's key
  bool _making = false;

  void _more() {
    Ui.read(context).ui.setSession(null);
  }

  @override
  void initState() {
    super.initState();
    // with “Contact sheet” on, a sheet for every roll of the run, beside its prints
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
        // one for each folder the run put its prints in, the one with the most prints last; one for the whole roll when
        // its frames have filters or papers of their own
        final dirs = <String, int>{};
        for (final x in _ok) {
          if (x.frame.roll == n) dirs[x.frame.dir] = (dirs[x.frame.dir] ?? 0) + 1;
        }
        final into = r.frameTags.isNotEmpty ? [r.dirName] : (dirs.keys.toList()..sort((a, b) => dirs[a]!.compareTo(dirs[b]!)));
        for (final dir in into) {
          try {
            final p = await makeContactSheet(u.c, r, dir, l, filmTitle: _title(l, film, r, u.c), made: made);
            if (p != null) _sheets[n] = p;
          } catch (e) {
            debugPrint('contact sheet: $e');
          }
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _more();
      },
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment(0, -.4), radius: 1, colors: [Color(0xFF2A241E), Color(0x002A241E)], stops: [0, .7]),
        ),
        child: LayoutBuilder(builder: (context, cons) => _phone(context, ok, byRoll, secs, allFiles, wide: cons.maxWidth >= 760)),
      ),
    );
  }

  /// Lights on (B6): the prints on the line, the contact sheet, what did not come out (with “Again”), “In the
  /// gallery”, “Share the sheet” and the next roll. On a phone one under the other; on a tablet as the desktop
  /// window: the line and what failed on the left, the sheet and the buttons on the right.
  Widget _phone(BuildContext context, List<FrameDone> ok, List<(String, List<FrameDone>)> byRoll, double secs, List<String> allFiles,
      {bool wide = false}) {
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
      if (film != null) likeFilm(l, film, short: true),
      if (byRoll.length > 1) l.rollCount(byRoll.length),
    ].join(' · ').toUpperCase();
    final failed = d.failures.toList();
    final headPart = <Widget>[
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
    ];
    final sheetPart = <Widget>[
            if (first != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: _PhoneSheet(roll: first.$1, prints: first.$2, film: _title(l, film, r, u.c)),
              ),
            if (byRoll.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < byRoll.length; i++)
                    Seg<int>(small: true, items: [(i, u.c.roll(byRoll[i].$1)?.dirName ?? three(byRoll[i].$2.first.frame.number))], value: _tab, onChanged: (v) => setState(() => _tab = v)),
                ]),
              ),
    ];
    final failPart = <Widget>[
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
                      if (roll != null) c.selection.retry(roll, f.frame.name, f.frame.mode);
                      u.ui.touch();
                      startDeveloping(context);
                    }),
                  ]),
                ),
              ),
            if (d.infos.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: FailedList(d, infosOnly: true)),
    ];
    final buttons = Padding(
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
                  : l.nextRoll(next.label, nextFilm != null && nextFilm.stock ? l.likeName(boxNameOf(nextFilm.name).toUpperCase()) : (nextFilm != null ? boxNameOf(nextFilm.name) : next.film).toUpperCase()),
              key: const ValueKey('lit-next'),
              onTap: () {
                if (next != null) {
                  u.ui.phoneRoll = next.key;
                  u.ui.focus = null;
                  u.c.selection.follow(next);
                }
                _more();
              },
            ),
          ]),
        ),
      );
    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            flex: 14,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ...headPart,
                const SizedBox(height: 16),
                SizedBox(height: 260, child: ClothesLine(prints: ok, safelight: false, scale: 3.4)),
                ...failPart,
                const SizedBox(height: 16),
              ]),
            ),
          ),
          const SizedBox(width: 24),
          Expanded(
            flex: 9,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const SizedBox(height: 16),
                    ...sheetPart,
                    if (ok.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        child: Text(l.photosAlsoInGallery(u.c.library.displayPath), style: T.small),
                      ),
                  ]),
                ),
              ),
              buttons,
            ]),
          ),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ...headPart,
            const SizedBox(height: 8),
            SizedBox(height: 150, child: ClothesLine(prints: ok, safelight: false, scale: 2)),
            ...sheetPart,
            ...failPart,
            const SizedBox(height: 16),
          ]),
        ),
      ),
      buttons,
    ]);
  }
}

/// What a roll was developed as, for its contact sheet: the film, the filter if there is one, and the paper when it is
/// another than the usual one; of a roll with a choice frame by frame, what all its frames have.
String? _title(AppLocalizations l, Film? film, Roll? r, EnlargerController c) {
  if (film == null || r == null) return film == null ? null : likeFilm(l, film);
  final looks = [for (final f in r.usable) c.lookOf(r, f.name)];
  final filters = {for (final k in looks) k.filter}, papers = {for (final k in looks) k.paper};
  final filter = filters.length == 1 ? filters.single : null, paper = papers.length == 1 ? papers.single : null;
  if (filter == null) return paper == null ? likeFilm(l, film) : l.filmOnPaper(likeFilm(l, film), paper.displayTitle);
  return [likeFilm(l, film), filterWords(l, filter), if (paper != null) l.onPaperLike(paper.displayTitle)].join(' · ');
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
