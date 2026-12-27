// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What a roll is shot through, developed as and printed on, in the order of the darkroom: three low rows, the colour
// filter, the film, the paper, for the phone and the tablet; the one place in the app where a filter or a paper is chosen.
// Above them the switch, one choice for the whole roll or frame by frame, and whom the choice is for. The filter and the
// paper each put down a list under their row: a tap chooses at once and the frame on the enlarger shows it, always in
// sight. For the whole roll the list goes with the choice; frame by frame it stays, for the next frame. The film is the
// whole roll's and opens the choice of film. A colour film has no filter; a slide only its film.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/filters.dart';
import '../../domain/look.dart';
import '../../domain/models.dart';
import '../../domain/papers.dart';
import '../l10n.dart';
import '../media/paper_prints.dart';
import '../media/thumb.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/film_box.dart';
import '../widgets/filter_box.dart';
import '../widgets/icons.dart';
import '../widgets/paper_box.dart';
import '../widgets/similar_to.dart';
import 'film_sheet.dart';

/// Where a tap leaves an open list down: the rows, the frame on the enlarger and the roll's frames ([TapRegion]).
const lookTaps = 'look';

/// Whether [r]'s filter and paper can be chosen: it can be developed, and its film has papers (a slide has none).
bool lookOffered(Ui u, Roll r) => !r.broken && r.usable.isNotEmpty && u.c.selection.canDevelop(r) && u.c.papersOf(r).isNotEmpty;

/// What a list of rolls says of [r]'s choice: “frame by frame”, or another paper than the usual one. Never a filter.
List<String> lookSays(AppLocalizations l, Ui u, Roll r) => !lookOffered(u, r)
    ? const []
    : r.frameTags.isNotEmpty
        ? [l.lookByFrameShort]
        : [if (u.c.lookOf(r).paper case final paper?) l.onPaperLike(paper.name)];

class LookRows extends StatefulWidget {
  final Roll r;

  /// The frame on the enlarger.
  final Frame? f;

  /// The frame on the enlarger on this very page: it is kept in sight above an open list. Null: it is beside.
  final GlobalKey? above;

  /// The list's, on a phone two.
  final int columns;
  LookRows(this.r, this.f, {this.above, this.columns = 1}) : super(key: ValueKey('look-${r.key}'));

  @override
  State<LookRows> createState() => _LookRowsState();
}

class _LookRowsState extends State<LookRows> {
  /// The list that is down.
  LookPart? _open;
  PaperPrints? _prints;

  /// How high the open list may be; the least it is, a little more than two rows.
  double _room = _least;
  static const _least = 120.0;

  /// The page is too low for the frame, the three rows and the list of papers: the rows above the paper's step aside.
  bool _tight = false;
  final _list = GlobalKey();
  final _rows = {for (final p in LookPart.values) p: GlobalKey()};

  /// The choices in the open list, by their keys, and the one in use.
  final Map<String, GlobalKey> _items = {};
  String _now = '';

  // the page keeps its place by a name the list would share: this one keeps none
  final _within = ScrollController(keepScrollOffset: false);
  Size? _screen;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screen = MediaQuery.sizeOf(context);
    if (_open != null && _screen != screen) _makeRoom();
    _screen = screen;
  }

  @override
  void didUpdateWidget(LookRows old) {
    super.didUpdateWidget(old);
    if (_open != null && old.f?.name != widget.f?.name) _reveal();
  }

  @override
  void dispose() {
    _within.dispose();
    _prints?.dispose();
    super.dispose();
  }

  void _toggle(LookPart part) {
    setState(() {
      _open = _open == part ? null : part;
      _tight = false;
    });
    _dropPrints();
    if (_open != null) _makeRoom();
  }

  void _close() {
    if (!mounted || _open == null) return;
    setState(() => _open = null);
    _dropPrints();
  }

  void _dropPrints() {
    if (_open == LookPart.paper) return;
    _prints?.dispose();
    _prints = null;
  }

  /// The page goes up until the frame on the enlarger is at its top (where it is beside, until the row is), and the list
  /// is as high as what is left under its row. Where there is no room for both, the whole list is in sight.
  void _makeRoom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final page = mounted ? Scrollable.maybeOf(context) : null;
        final list = _list.currentContext?.findRenderObject(), row = _rows[_open]?.currentContext?.findRenderObject();
        if (page == null || list == null || row == null) return;
        final view = RenderAbstractViewport.of(list);
        double at(RenderObject o) => view.getOffsetToReveal(o, 0).offset;
        final frame = widget.above?.currentContext?.findRenderObject();
        final top = math.max(0.0, frame == null ? at(row) - 60 : at(frame) - 4), height = page.position.viewportDimension;
        final under = top + height - at(list) - 6;
        if (frame != null && under < _least && _open == LookPart.paper && !_tight) {
          setState(() => _tight = true);
          _makeRoom();
          return;
        }
        setState(() => _room = math.max(_least, under));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final box = _list.currentContext?.findRenderObject();
          if (!mounted || box is! RenderBox || !box.hasSize) return;
          final to = math.max(top, at(box) + box.size.height + 6 - height).clamp(0.0, page.position.maxScrollExtent);
          unawaited(page.position.animateTo(to, duration: const Duration(milliseconds: 220), curve: Curves.easeOut));
          _reveal();
        });
      });

  /// The choice in use, in sight inside the list.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final box = mounted && _open != null ? _items[_now]?.currentContext?.findRenderObject() : null;
        if (box == null || !_within.hasClients) return;
        final p = _within.position, view = RenderAbstractViewport.of(box);
        final low = view.getOffsetToReveal(box, 1).offset, high = view.getOffsetToReveal(box, 0).offset;
        if (p.pixels < low || p.pixels > high) p.jumpTo((p.pixels < low ? low : high).clamp(p.minScrollExtent, p.maxScrollExtent));
      });

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context), c = u.c, l = context.l10n, s = c.selection;
    final r = widget.r;
    if (r.broken || r.rawless) return const SizedBox.shrink();
    final film = c.films[s.filmOf(r)];
    if (!lookOffered(u, r)) return _filmRow(l, r, film, false);
    final look = s.look(r), byFrame = look.mode == LookMode.frame;
    // the frame the choice is for, and the one its pictures show
    final f = widget.f, on = !byFrame || (f != null && f.usable);
    final shown = f != null && f.usable ? f : r.usable.first;
    final now = c.lookOf(r, byFrame ? f?.name : null), paper = c.paperOf(r, byFrame ? f?.name : null)!;
    final filters = c.filtersOf(r);
    final open = !on || (_open == LookPart.filter && filters.isEmpty) ? null : _open;
    final tight = _tight && open == LookPart.paper;
    final ev = s.totalEv(r, shown.name), date = c.settings.date;

    // the frame stays on the enlarger, whatever is developed or not as it is chosen now
    void change(VoidCallback set) {
      if (f != null) u.ui.setFocus(r.key, f.name);
      set();
    }

    void choose(VoidCallback set) {
      change(set);
      // frame by frame the list stays down for the next frame
      if (!byFrame) _close();
    }

    // until the frame through a filter is developed: the camera's own picture, in the gelatin's hue
    Widget through(ColourFilter? k, {bool first = false}) => PreviewPicture(
        frame: shown,
        film: film!.key,
        ev: ev,
        filter: k?.key,
        paper: now.paper?.key,
        date: date,
        first: first,
        before: k == null ? const SizedBox.expand() : PrintThumb(shown.read));

    List<_Option> marked(List<_Option> options) {
      _now = options.where((o) => o.now).firstOrNull?.key ?? '';
      return options;
    }

    Widget dropping(LookPart part, Widget row, List<_Option> Function() options) => Column(
          key: ValueKey('look-part-${part.name}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(key: _rows[part], child: row),
            if (open == part) ...[
              const SizedBox(height: 4),
              _List(
                  key: _list,
                  label: part == LookPart.filter ? l.filter : l.paper,
                  columns: widget.columns,
                  room: _room,
                  scroll: _within,
                  options: marked(options()),
                  keyOf: (o) => _items.putIfAbsent(o.key, GlobalKey.new)),
            ],
          ],
        );

    final scope = !byFrame
        ? l.lookAll(r.usable.length)
        : filters.isEmpty
            ? l.lookOnlyFramePaper('${f?.no ?? '—'}')
            : l.lookOnlyFrame('${f?.no ?? '—'}');
    final under = look.canUndo
        ? _Under(l.lookApplied(r.usable.length), l.undo, () => change(() => c.undoLook(r)), key: const ValueKey('look-undo'))
        : byFrame
            ? _Under('', l.lookApply, r.frameTags.isNotEmpty && on ? () => change(() => c.applyLook(r, f!.name)) : null, key: const ValueKey('look-apply'))
            : null;
    return PopScope(
      canPop: open == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: _TapAway(
        away: open == null ? null : _close,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Switch(look.mode, (m) {
            _close();
            change(() => c.setLookMode(r, m));
          }),
          const SizedBox(height: 7),
          Semantics(
            liveRegion: true,
            label: '$scope: ${[if (filters.isNotEmpty) filterWords(l, now.filter), l.likeName(paper.displayTitle)].join(', ')}',
            excludeSemantics: true,
            child: Text(scope,
                key: const ValueKey('look-scope'),
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.3, color: Color(0xFFFFB3A6))),
          ),
          const SizedBox(height: 6),
          Opacity(
            opacity: on ? 1 : .4,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (filters.isNotEmpty && !tight) ...[
                dropping(
                  LookPart.filter,
                  _Row(
                    key: const ValueKey('look-filter'),
                    thumb: FilterBox(now.filter, small: true, picture: through(now.filter, first: true)),
                    over: Text(l.filter, style: _Row.small),
                    name: filterTitle(l, now.filter),
                    label: '${l.filter}: ${filterTitle(l, now.filter)}',
                    open: open == LookPart.filter,
                    onTap: on ? () => _toggle(LookPart.filter) : null,
                  ),
                  () => [
                    for (final k in [null, ...filters])
                      _Option(
                        key: 'filter-${k?.key ?? Look.noFilter}',
                        thumb: FilterBox(k, small: true, picture: through(k)),
                        name: filterTitle(l, k),
                        says: filterSays(l, k),
                        now: k?.key == now.filter?.key,
                        onTap: () => choose(() => c.setFilter(r, k?.key, frame: f?.name)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
              ],
            ]),
          ),
          if (!tight) ...[_filmRow(l, r, film, byFrame), const SizedBox(height: 6)],
          Opacity(
            opacity: on ? 1 : .4,
            child: dropping(
              LookPart.paper,
              _Row(
                key: const ValueKey('look-paper'),
                thumb: PaperBox(paper, small: true, picture: through(now.filter, first: true)),
                over: const SimilarTo(size: 11),
                name: paper.name,
                label: '${l.paper}: ${l.likeName(paper.displayTitle)}',
                open: open == LookPart.paper,
                onTap: on ? () => _toggle(LookPart.paper) : null,
              ),
              () {
                final prints = _prints ??= PaperPrints(c, u.ui.previews, width: (30 * MediaQuery.devicePixelRatioOf(context)).round().clamp(60, 160));
                unawaited(prints.show(shown, film!.key, ev, filter: now.filter?.key));
                return [
                  for (final p in c.papersOf(r))
                    _Option(
                      key: 'paper-${p.key}',
                      thumb: ListenableBuilder(listenable: prints, builder: (context, _) => _printed(p, prints)),
                      name: p.name,
                      label: l.likeName(p.displayTitle),
                      says: paperSays(l, p),
                      now: p.key == paper.key,
                      onTap: () => choose(() => c.setPaper(r, p.key, frame: f?.name)),
                    ),
                ];
              },
            ),
          ),
          ?under,
          if (look.kept > 0)
            Container(
              key: const ValueKey('look-kept'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(border: Border.all(color: C.line2), borderRadius: BorderRadius.circular(10)),
              child: Text(l.lookKept(look.kept), style: const TextStyle(fontSize: 12, height: 1.35, color: C.soft)),
            ),
        ]),
      ),
    );
  }

  Widget _filmRow(AppLocalizations l, Roll r, Film? film, bool byFrame) {
    final name = film == null ? r.film : (film.stock ? '${l.similarTo} ${shortTitle(film)}' : film.name);
    return _Row(
      key: const ValueKey('look-film'),
      wide: true,
      thumb: SizedBox(
        width: 224,
        child: FilmBox(film: film, filmKey: film?.key ?? r.film, top: (film?.brand ?? '').toUpperCase()),
      ),
      over: Text(l.loadRollFilm, style: _Row.small),
      name: name,
      under: byFrame ? l.lookFilmForRoll : '',
      label: [('${l.loadRollFilm}: ${film == null ? r.film : likeFilm(l, film)}'), if (byFrame) l.lookFilmForRoll].join(', '),
      change: l.change.toLowerCase(),
      onTap: r.usable.isEmpty
          ? null
          : () {
              _close();
              openFilmSheet(context, r);
            },
    );
  }

  Widget _printed(Paper p, PaperPrints prints) {
    final img = prints.on(p), t = prints.tones(p.key);
    return PaperBox(p,
        small: true,
        // the paper's bare white, by its tones
        white: t == null ? null : Color(t.colour(p.kind == PaperKind.mono ? 0xF3F3F3 : 0xEEEEEE)),
        picture: img == null ? null : RawImage(image: img, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium));
  }
}

/// A tap anywhere but in [lookTaps] calls [away]; a finger that scrolls the page does not.
class _TapAway extends StatefulWidget {
  final VoidCallback? away;
  final Widget child;
  const _TapAway({required this.away, required this.child});

  @override
  State<_TapAway> createState() => _TapAwayState();
}

class _TapAwayState extends State<_TapAway> {
  Offset? _down;

  @override
  Widget build(BuildContext context) => TapRegion(
        groupId: lookTaps,
        onTapOutside: (e) => _down = e.position,
        onTapUpOutside: (e) {
          final from = _down;
          _down = null;
          if (from != null && (e.position - from).distance < kTouchSlop) widget.away?.call();
        },
        child: widget.child,
      );
}

/// “Whole roll | Frame by frame”.
class _Switch extends StatelessWidget {
  final LookMode mode;
  final ValueChanged<LookMode> onChanged;
  const _Switch(this.mode, this.onChanged);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    Widget half(LookMode m, String label) {
      final on = m == mode;
      return Expanded(
        child: Semantics(
          inMutuallyExclusiveGroup: true,
          checked: on,
          child: Material(
            color: on ? const Color(0xFF241110) : Colors.transparent,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9), side: BorderSide(color: on ? C.accent : Colors.transparent, width: 2)),
            child: InkWell(
              key: ValueKey('look-mode-${m.name}'),
              borderRadius: BorderRadius.circular(9),
              onTap: () => onChanged(m),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 11,
                      height: 11,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: on ? C.ink : C.soft, width: 1.5)),
                      child: on
                          ? const SizedBox(width: 5, height: 5, child: DecoratedBox(decoration: BoxDecoration(color: C.accent, shape: BoxShape.circle)))
                          : null,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(label,
                          style: TextStyle(fontSize: 14, height: 1.15, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? C.ink : C.soft)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: C.deep, border: Border.all(color: C.line2), borderRadius: BorderRadius.circular(12)),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          half(LookMode.roll, l.lookRoll),
          const SizedBox(width: 4),
          half(LookMode.frame, l.lookByFrame),
        ]),
      ),
    );
  }
}

/// A low row: a small package, what it is, its name, and that it can be changed.
class _Row extends StatelessWidget {
  final Widget thumb;

  /// The film's box, which lies on its side.
  final bool wide;
  final Widget over;
  final String name, under, label;

  /// The word for what a tap does; without one, a list drops under the row.
  final String? change;
  final bool open;
  final VoidCallback? onTap;
  const _Row(
      {super.key,
      required this.thumb,
      this.wide = false,
      required this.over,
      required this.name,
      this.under = '',
      required this.label,
      this.change,
      this.open = false,
      required this.onTap});

  static const small = TextStyle(fontSize: 11, height: 1.25, color: C.muted);

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: onTap != null,
        expanded: change == null ? open : null,
        label: label,
        onTap: onTap,
        excludeSemantics: true,
        child: Material(
          color: C.card2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: open ? C.accent : C.line2)),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 12, 4),
                child: Row(children: [
                  _Thumb(thumb, width: 46, inner: wide ? 46 : 29, box: wide),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      over,
                      Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, height: 1.2, color: C.ink)),
                      if (under.isNotEmpty) Text(under, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, height: 1.3, color: C.ink)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  if (onTap != null)
                    Text(change ?? '▾',
                        style: change == null
                            ? const TextStyle(fontSize: 16, height: 1, color: C.accentHi)
                            : const TextStyle(fontSize: 12.5, color: C.accentHi, decoration: TextDecoration.underline, decorationColor: C.accentHi)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// A package drawn small in a place [width] wide.
class _Thumb extends StatelessWidget {
  final Widget child;
  final double width, inner;

  /// A film's box: drawn at its own size and shrunk.
  final bool box;
  const _Thumb(this.child, {required this.width, required this.inner, this.box = false});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: IgnorePointer(
          child: SizedBox(
            width: width,
            child: Center(
              heightFactor: 1,
              child: SizedBox(width: inner, child: box ? FittedBox(child: MediaQuery.withNoTextScaling(child: child)) : child),
            ),
          ),
        ),
      );
}

class _Option {
  final String key, name, label, says;
  final Widget thumb;
  final bool now;
  final VoidCallback onTap;
  const _Option({required this.key, required this.thumb, required this.name, String? label, required this.says, required this.now, required this.onTap})
      : label = label ?? name;
}

/// The list under a row: small packages with their names, the one in use marked; in one column it says in a few words what
/// that one does. No more than [room] high, the rest scrolls.
class _List extends StatelessWidget {
  final String label;
  final int columns;
  final double room;
  final ScrollController scroll;
  final List<_Option> options;

  /// What each is found by.
  final GlobalKey Function(_Option o) keyOf;
  const _List({super.key, required this.label, required this.columns, required this.room, required this.scroll, required this.options, required this.keyOf});

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        explicitChildNodes: true,
        label: label,
        child: Container(
          key: const ValueKey('look-list'),
          constraints: BoxConstraints(maxHeight: room),
          decoration: BoxDecoration(color: C.sheet, border: Border.all(color: C.line2), borderRadius: BorderRadius.circular(10)),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            controller: scroll,
            padding: const EdgeInsets.all(4),
            child: LayoutBuilder(builder: (context, cons) {
              // two only while a name fits beside its package
              final wide = MediaQuery.textScalerOf(context).scale(13) / 13 * 130;
              final n = math.max(1, math.min(columns, cons.maxWidth ~/ wide));
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < options.length; i += n)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 2),
                    child: n == 1
                        ? _item(options[i], narrow: false)
                        : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            for (var j = i; j < i + n; j++) ...[
                              if (j > i) const SizedBox(width: 2),
                              Expanded(child: j < options.length ? _item(options[j], narrow: true) : const SizedBox.shrink()),
                            ],
                          ]),
                  ),
              ]);
            }),
          ),
        ),
      );

  Widget _item(_Option o, {required bool narrow}) => KeyedSubtree(
        key: keyOf(o),
        child: Semantics(
          button: true,
          inMutuallyExclusiveGroup: true,
          selected: o.now,
          label: [o.label, if (o.now && !narrow) o.says].where((s) => s.isNotEmpty).join('. '),
          onTap: o.onTap,
          excludeSemantics: true,
          child: Material(
            color: o.now ? const Color(0xFF241110) : Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7), side: BorderSide(color: o.now ? C.accent : Colors.transparent)),
            child: InkWell(
              key: ValueKey(o.key),
              borderRadius: BorderRadius.circular(7),
              onTap: o.onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(2, 4, narrow ? 4 : 8, 4),
                  child: Row(children: [
                    _Thumb(o.thumb, width: narrow ? 34 : 46, inner: 26),
                    SizedBox(width: narrow ? 6 : 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(o.name, style: TextStyle(fontSize: narrow ? 13 : 13.5, fontWeight: FontWeight.w600, height: 1.2, color: C.ink)),
                        if (o.now && !narrow && o.says.isNotEmpty) Text(o.says, style: const TextStyle(fontSize: 11.5, height: 1.25, color: C.muted)),
                      ]),
                    ),
                    if (o.now) Padding(padding: const EdgeInsets.only(left: 4), child: tickIcon(color: C.accentHi, size: 10)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Under the rows: what was done, and a text button.
class _Under extends StatelessWidget {
  final String said, button;
  final VoidCallback? onTap;
  const _Under(this.said, this.button, this.onTap, {super.key});

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    final link = Semantics(
      button: true,
      enabled: on,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(button,
                style: TextStyle(
                    fontSize: 13.5,
                    color: on ? C.accentHi : C.faint,
                    decoration: on ? TextDecoration.underline : null,
                    decorationColor: C.accentHi)),
          ),
        ),
      ),
    );
    if (said.isEmpty) return Align(alignment: Alignment.centerLeft, heightFactor: 1, child: link);
    return Row(children: [
      Expanded(child: Semantics(liveRegion: true, child: Text(said, style: const TextStyle(fontSize: 12.5, height: 1.3, color: C.soft)))),
      const SizedBox(width: 12),
      link,
    ]);
  }
}
