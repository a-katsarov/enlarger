// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// “On which paper?”: the photographic paper a roll is printed on. The frame on the enlarger, large, on the paper
// picked; what the paper is like (its contrast, how deep its black, the colour of its greys and of its white) and a
// test strip; and the papers of the film's kind as their boxes, the frame printed on each. Black-and-white films and
// colour negatives have papers of their own; a slide has none, so it is never offered there. And the paper on the
// enlarger, beside the timer.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../domain/papers.dart';
import '../l10n.dart';
import '../media/paper_prints.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/paper_box.dart';
import '../widgets/similar_to.dart';
import 'enlarger_screen.dart' show frameOnEnlarger;
import 'sheet.dart';

Future<void> openPaperSheet(BuildContext context, Roll r) =>
    showSheet<void>(context, (context) => PaperSheet(r.key), maxHeight: .95, width: 1040);

/// Whether the paper of [r] can be chosen: it can be developed, and its film has papers (a slide has none).
bool paperOffered(Ui u, Roll r) => !r.broken && r.usable.isNotEmpty && u.c.selection.canDevelop(r) && u.c.papersOf(r).isNotEmpty;

// the test strip: ten tones of a print on Multigrade IV RC, a stop or so apart; ten colours of one on Portra Endura
const _greys = [8, 13, 28, 55, 85, 119, 157, 190, 230, 243];
const _colours = [0x100F11, 0xB22C34, 0xDE7830, 0xE8BA3E, 0x608C3E, 0x268696, 0x2C54A0, 0x964682, 0xD6AC90, 0xECECEC];

class PaperSheet extends StatefulWidget {
  /// The roll's key ([Roll.key]).
  final String roll;
  const PaperSheet(this.roll, {super.key});

  @override
  State<PaperSheet> createState() => _PaperSheetState();
}

class _PaperSheetState extends State<PaperSheet> {
  String? _picked;
  PaperPrints? _prints;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_prints != null) return;
    final u = Ui.read(context);
    final r = u.c.roll(widget.roll);
    final film = r == null ? null : u.c.films[u.c.selection.filmOf(r)];
    if (r == null || film == null) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final p = _prints = PaperPrints(u.c, u.ui.previews,
        smallWidth: (110 * dpr).round().clamp(160, 420), largeWidth: (420 * dpr).round().clamp(480, 1296));
    var f = frameOnEnlarger(u, r);
    if (f != null && !f.usable) f = r.usable.firstOrNull;
    p.load(f, film.key, f == null ? 0 : u.c.selection.totalEv(r, f.name));
  }

  @override
  void dispose() {
    _prints?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final r = c.roll(widget.roll);
    final papers = r == null ? const <Paper>[] : c.papersOf(r);
    final prints = _prints;
    if (r == null || papers.isEmpty || prints == null) return const SizedBox(height: 120);
    final film = c.films[c.selection.filmOf(r)]!;
    final now = c.paperOf(r)!;
    final picked = papers.where((p) => p.key == _picked).firstOrNull ?? now;
    void apply() {
      if (picked.key != now.key) {
        c.setPaper(r, picked.key);
        if (!picked.reference) u.ui.toast(l.willDevelopAs(r.label, developedAs(l, film, picked)));
        u.ui.touch();
      }
      Navigator.of(context).maybePop();
    }

    final head = SheetHead(
      title: l.paperSheetTitle,
      kicker: Padding(
        padding: const EdgeInsets.only(bottom: 3),
        child: Text('${l.roll(r.label)} · ${likeFilm(l, film)}'.toUpperCase(), style: T.kicker),
      ),
    );
    final note = Text(picked.kind == PaperKind.mono ? l.papersForMono : l.papersForColour, style: T.small);
    final button = MainButton(l.chooseLike(picked.name), key: const ValueKey('paper-apply'), onTap: apply);
    Widget boxes(double width) => _Boxes(papers, picked: picked, prints: prints, width: width, onPick: (p) => setState(() => _picked = p.key));

    return ListenableBuilder(
      listenable: prints,
      builder: (context, _) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: LayoutBuilder(builder: (context, cons) {
            if (isTablet(context) && cons.maxWidth >= 700) {
              // as the desktop window: the print on the left, the boxes on the right
              final left = (cons.maxWidth * .36).clamp(280.0, 380.0);
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                head,
                const SizedBox(height: 14),
                Flexible(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: left,
                      child: SingleChildScrollView(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          _Print(picked, prints),
                          const SizedBox(height: 14),
                          _Name(picked),
                          const SizedBox(height: 12),
                          _Facts(picked, prints),
                          const SizedBox(height: 12),
                          Text(l.paperHint, style: T.small),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(child: SingleChildScrollView(child: boxes(cons.maxWidth - left - 20))),
                  ]),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: note),
                  const SizedBox(width: 16),
                  ConstrainedBox(constraints: const BoxConstraints(minWidth: 220, maxWidth: 400), child: IntrinsicWidth(child: button)),
                ]),
              ]);
            }
            final tail = [
              _Facts(picked, prints),
              const SizedBox(height: 14),
              boxes(cons.maxWidth),
              const SizedBox(height: 14),
              Text(l.paperHint, style: T.small),
              const SizedBox(height: 6),
              note,
            ];
            // the print stays in sight while the boxes scroll, when the screen has the height for it
            final pinned = cons.maxHeight >= 600 && MediaQuery.textScalerOf(context).scale(10) <= 13;
            final top = [
              _Print(picked, prints, maxHeight: pinned ? cons.maxHeight * .32 : cons.maxHeight * .7),
              const SizedBox(height: 10),
              _Name(picked),
              const SizedBox(height: 10),
            ];
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              head,
              const SizedBox(height: 12),
              if (pinned) ...top,
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('paper-scroll'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (!pinned) ...top, ...tail]),
                ),
              ),
              const SizedBox(height: 12),
              button,
            ]);
          }),
        ),
      ),
    );
  }
}

/// The frame printed on [paper], with the paper's white around it.
class _Print extends StatelessWidget {
  final Paper paper;
  final PaperPrints prints;
  final double maxHeight;
  const _Print(this.paper, this.prints, {this.maxHeight = double.infinity});

  @override
  Widget build(BuildContext context) {
    final img = prints.on(paper, large: true) ?? prints.on(paper);
    const rim = 10.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: math.max(120, maxHeight)),
        child: AspectRatio(
          aspectRatio: 1.46,
          child: Container(
            key: const ValueKey('paper-print'),
            padding: const EdgeInsets.all(rim),
            decoration: BoxDecoration(
              color: _whiteOf(paper, prints),
              borderRadius: BorderRadius.circular(2),
              boxShadow: const [BoxShadow(color: Color(0x8C000000), blurRadius: 22, offset: Offset(0, 10))],
            ),
            child: img == null
                ? Align(
                    alignment: Alignment.bottomRight,
                    child: !prints.waiting
                        ? null
                        : Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0xC70A0505), borderRadius: BorderRadius.circular(999)),
                            child: Text(context.l10n.developingPreview, style: const TextStyle(fontSize: 11, color: Colors.white)),
                          ),
                  )
                : RawImage(image: img, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium),
          ),
        ),
      ),
    );
  }
}

/// The paper's bare white, by its tones.
Color _whiteOf(Paper p, PaperPrints prints) {
  final t = prints.tones(p.key);
  return t == null ? paperWhiteOf(p) : Color(t.colour(p.kind == PaperKind.mono ? 0xF3F3F3 : 0xEEEEEE));
}

class _Name extends StatelessWidget {
  final Paper paper;
  const _Name(this.paper);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SimilarTo(size: 13),
      Text(paper.displayTitle, key: const ValueKey('paper-name'), style: T.h(20)),
      const SizedBox(height: 2),
      Text([paperSays(l, paper), paperSurface(l, paper)].where((s) => s.isNotEmpty).join(' · '),
          style: const TextStyle(fontSize: 13.5, height: 1.35, color: C.soft)),
    ]);
  }
}

/// What the paper is like, and its test strip.
class _Facts extends StatelessWidget {
  final Paper paper;
  final PaperPrints prints;
  const _Facts(this.paper, this.prints);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = paper;
    final t = prints.tones(p.key);
    Color grey(int v) => t == null ? Color(0xFF000000 | v * 0x010101) : Color(t.colour(v * 0x010101));
    final strip = p.kind == PaperKind.mono ? [for (final v in _greys) grey(v)] : [for (final c in _colours) t == null ? Color(0xFF000000 | c) : Color(t.colour(c))];
    Widget dots(int n) => Semantics(
          label: l.paperScaleOf(n),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 1; i <= 5; i++)
              Container(
                width: 18,
                height: 6,
                margin: EdgeInsets.only(left: i == 1 ? 0 : 4),
                decoration: BoxDecoration(color: i <= n ? C.accentHi : C.line2, borderRadius: BorderRadius.circular(3)),
              ),
          ]),
        );
    Widget swatch(Color c, String word) => Row(children: [
          Container(
            width: 15,
            height: 15,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: const Color(0x2EFFFFFF))),
          ),
          const SizedBox(width: 7),
          Flexible(child: Text(word, style: const TextStyle(fontSize: 13, height: 1.3, color: C.ink))),
        ]);
    final rows = [
      (l.paperContrast, dots(p.contrast)),
      (l.paperBlack, dots(p.black)),
      if (paperToneWord(l, p).isNotEmpty) (l.paperTone, swatch(grey(119), paperToneWord(l, p))),
      if (paperWhiteWord(l, p).isNotEmpty) (l.paperWhite, swatch(_whiteOf(p, prints), paperWhiteWord(l, p))),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, (k, v)) in rows.indexed)
        MergeSemantics(
          child: Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
            child: Row(children: [
              Expanded(flex: 5, child: Text(k, style: const TextStyle(fontSize: 13, height: 1.3, color: C.muted))),
              const SizedBox(width: 10),
              Expanded(flex: 6, child: Align(alignment: Alignment.centerLeft, child: v)),
            ]),
          ),
        ),
      const SizedBox(height: 10),
      ExcludeSemantics(
        child: Container(
          key: const ValueKey('paper-strip'),
          height: 22,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: _whiteOf(p, prints), borderRadius: BorderRadius.circular(2)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final c in strip) Expanded(child: ColoredBox(color: c))]),
        ),
      ),
    ]);
  }
}

/// The papers as their boxes, in rows of equal cells.
class _Boxes extends StatelessWidget {
  final List<Paper> papers;
  final Paper picked;
  final PaperPrints prints;
  final double width;
  final ValueChanged<Paper> onPick;
  const _Boxes(this.papers, {required this.picked, required this.prints, required this.width, required this.onPick});

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context) {
    // wide enough for the names under the boxes: at least 96, more with larger text
    final cell = (isTablet(context) ? 112.0 : 96.0) * MediaQuery.textScalerOf(context).scale(12) / 12;
    final n = ((width + _gap) / (math.min(cell, 160) + _gap)).floor().clamp(2, 5);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < papers.length; i += n)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : _gap),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var j = i; j < i + n; j++) ...[
                if (j > i) const SizedBox(width: _gap),
                Expanded(child: j < papers.length ? _cellOf(context, papers[j]) : const SizedBox.shrink()),
              ],
            ]),
          ),
        ),
    ]);
  }

  Widget _cellOf(BuildContext context, Paper p) {
    final l = context.l10n;
    final on = p.key == picked.key;
    final img = prints.on(p);
    final says = paperSays(l, p);
    return Semantics(
      button: true,
      selected: on,
      label: [l.likeName(p.displayTitle), says, if (p.reference) l.paperStandard].where((s) => s.isNotEmpty).join(', '),
      child: Material(
        color: on ? C.card2 : C.card,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? C.accent : C.line, width: on ? 2 : 1)),
        child: InkWell(
          key: ValueKey('paper-${p.key}'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => onPick(p),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(9, 9, 9, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PaperBox(p,
                    white: _whiteOf(p, prints),
                    picture: img == null ? null : RawImage(image: img, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium)),
                const SizedBox(height: 8),
                const SimilarTo(size: 11),
                Text(p.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.2, color: C.ink)),
                if (says.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(says, style: const TextStyle(fontSize: 11.5, height: 1.25, color: C.muted)),
                ],
                if (p.reference) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFF3A1712), borderRadius: BorderRadius.circular(999)),
                    child: Text(l.paperStandard, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, height: 1.3, color: Color(0xFFFFB3A6))),
                  ),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The paper [r] is printed on, on the enlarger: its box with the frame printed on it, its name, and what it is like; a
/// tap opens the choice. [upright]: beside the phone's dial, else a card as wide as it can be.
class PaperCard extends StatelessWidget {
  final Roll r;
  final Frame? f;
  final bool upright;
  const PaperCard(this.r, this.f, {super.key, this.upright = false});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final paper = c.paperOf(r);
    if (paper == null) return const SizedBox.shrink();
    final f = this.f;
    final film = c.selection.filmOf(r);
    Widget box(double width) => SizedBox(
      width: width,
      child: PaperBox(paper,
          small: true,
          picture: f == null || !f.usable
              ? null
              : PreviewPicture(frame: f, film: film, ev: c.selection.totalEv(r, f.name), paper: c.otherPaperOf(r)?.key, date: c.settings.date)),
    );
    final change = Text(l.change.toLowerCase(),
        style: const TextStyle(fontSize: 12, height: 1.3, color: C.accentHi, decoration: TextDecoration.underline, decorationColor: C.accentHi));
    final says = paperSays(l, paper);
    final words = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SimilarTo(size: 11.5),
      Text(paper.name,
          maxLines: upright ? 3 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: upright ? 13 : 13.5, fontWeight: FontWeight.w700, height: 1.2, color: C.ink)),
      if (!upright && says.isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 2), child: Text(says, style: const TextStyle(fontSize: 12, height: 1.3, color: C.muted))),
      if (upright) Padding(padding: const EdgeInsets.only(top: 5), child: change),
    ]);
    return Semantics(
      button: true,
      label: '${l.paper}: ${l.likeName(paper.displayTitle)}',
      child: Material(
        color: upright ? Colors.transparent : C.card2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: C.line2)),
        child: InkWell(
          key: const ValueKey('paper-card'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => openPaperSheet(context, r),
          child: ExcludeSemantics(
            child: LayoutBuilder(builder: (context, cons) {
              // beside the dial of a narrow phone the box makes room for the name
              final small = upright && cons.maxWidth < 180;
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: small ? 8 : 10, vertical: upright ? 12 : 9),
                child: Row(children: [
                  box(small ? 38 : upright ? 56 : 46),
                  SizedBox(width: small ? 8 : 11),
                  Expanded(child: words),
                  if (!upright) ...[const SizedBox(width: 8), change],
                ]),
              );
            }),
          ),
        ),
      ),
    );
  }
}
