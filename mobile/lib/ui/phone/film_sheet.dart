// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// “Film for roll 002” (B4, another film for a roll): a warning that the camera shot
// with the settings for the roll's own film (white balance, speed, exposure), so another film will not look
// as true; a search among all the films and sections by kind; the films as their boxes, the roll's own
// marked “in the camera” and back with one tap; “Develop with Ektar 100”.
import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/profiles.dart';
import '../../domain/models.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/film_box.dart';
import '../widgets/icons.dart';
import 'profile_screen.dart';
import 'sheet.dart';

Future<void> openFilmSheet(BuildContext context, Roll r) =>
    showSheet<void>(context, (context) => FilmSheet(r.key), maxHeight: .95, width: 920);

/// The film choice for something that is not a roll yet (loading photos as a roll): the film picked, or null.
Future<String?> chooseFilm(BuildContext context, {required String title, String? initial}) =>
    showSheet<String>(context, (context) => FilmSheet(null, title: title, initial: initial), maxHeight: .95, width: 920);

class FilmSheet extends StatefulWidget {
  /// The roll whose film it is, by its key ([Roll.key]); null: only a film to choose (the sheet returns the
  /// film's key).
  final String? number;
  final String? title;
  final String? initial;
  const FilmSheet(this.number, {super.key, this.title, this.initial});

  @override
  State<FilmSheet> createState() => _FilmSheetState();
}

class _FilmSheetState extends State<FilmSheet> {
  String _query = '';
  FilmGroup _group = FilmGroup.all;
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final choose = widget.number == null;
    final r = choose ? null : c.roll(widget.number!);
    if (!choose && r == null) return const SizedBox(height: 120);
    final s = c.selection;
    final own = r == null ? null : c.films[r.film];
    final picked = _picked ?? (r == null ? widget.initial ?? '' : s.filmOf(r));
    final q = _query.trim().toLowerCase();
    bool matches(Film f) =>
        q.isEmpty || '${f.brand} ${f.name} ${f.iso} ${boxKind(l, f)} ${boxProcess(l, f)}'.toLowerCase().contains(q);
    final films = [
      ?own,
      ...c.films.films.where((f) => f.key != own?.key),
      // the own profiles, in their own section
      for (final p in c.profiles) ?c.films[p.key],
    ].where((f) => (_group == FilmGroup.own || !FilmProfile.isProfile(f.key)) && inGroup(f, _group) && matches(f)).toList();
    final pickedFilm = c.films[picked];
    final back = r != null && picked == r.film;
    final groups = [
      (FilmGroup.all, l.all),
      (FilmGroup.colour, l.groupColour),
      (FilmGroup.slide, l.groupSlide),
      (FilmGroup.mono, l.kindMono),
      (FilmGroup.cinema, l.groupCinema),
      (FilmGroup.own, l.groupOwn),
    ];
    void apply() {
      if (pickedFilm == null) return;
      if (r == null) {
        Navigator.of(context).pop(picked);
        return;
      }
      if (back) {
        s.film.remove(r.key);
        if (!r.known) s.frames[r.key] = {};
      } else if (picked != s.filmOf(r) || !s.film.containsKey(r.key)) {
        final wasDevelopable = s.canDevelop(r);
        s.film[r.key] = picked;
        // a roll that could not be developed before: its new frames chosen, as after reading the card
        if (!wasDevelopable && s.of(r).isEmpty) s.frames[r.key] = {for (final f in r.undeveloped) f.name};
        u.ui.toast(l.willDevelopAs(r.label, pickedFilm.displayTitle));
      }
      u.ui.touch();
      Navigator.of(context).maybePop();
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetHead(title: widget.title ?? l.filmForRoll(r!.label)),
          if (r != null) ...[
          const SizedBox(height: 12),
          Container(
            key: const ValueKey('film-warning'),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: C.note, borderRadius: BorderRadius.circular(14)),
            child: Text.rich(
              own == null
                  ? TextSpan(text: l.filmUnknownWarning(r.film))
                  : TextSpan(children: [
                      TextSpan(text: l.filmWarningBefore),
                      TextSpan(text: own.displayTitle.replaceFirst(RegExp(r'^\S+\s'), ''), style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: l.filmWarningAfter),
                    ]),
              style: const TextStyle(fontSize: 13, height: 1.5, color: C.noteInk),
            ),
          ),
          ],
          const SizedBox(height: 12),
          Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: C.bg, border: Border.all(color: C.line2), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              searchIcon(),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const ValueKey('film-search'),
                  onChanged: (v) => setState(() => _query = v),
                  style: const TextStyle(fontSize: 14, color: C.ink),
                  cursorColor: C.accent,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    hintText: l.searchAmongFilms(c.films.films.length),
                    hintStyle: const TextStyle(fontSize: 14, color: C.faint),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final (g, label) in groups)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _Chip(label, on: g == _group, onTap: () => setState(() => _group = g)),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          if (_group == FilmGroup.own) ...[
            PageButton(
              key: const ValueKey('new-profile'),
              onTap: () => openProfile(context, null),
              child: Text(l.newProfile),
            ),
            const SizedBox(height: 10),
          ],
          Flexible(
            child: films.isEmpty && _group != FilmGroup.own
                ? Padding(padding: const EdgeInsets.all(24), child: Text(l.noSuchFilm, textAlign: TextAlign.center, style: const TextStyle(color: C.soft)))
                : _FilmList(
                    count: films.length,
                    item: (context, i) {
                      final f = films[i];
                      return FilmBox(
                        key: ValueKey('film-${f.key}'),
                        film: f,
                        filmKey: f.key,
                        top: FilmProfile.isProfile(f.key) ? l.boxKindOwn.toUpperCase() : f.brand.toUpperCase(),
                        chosen: f.key == picked,
                        tags: [
                          if (f.key == r?.film) BoxChip(l.inTheCamera, filmKey: f.key, filled: true),
                          BoxChip(boxProcess(l, f), filmKey: f.key),
                        ],
                        semanticLabel: '${f.displayTitle}${f.key == r?.film ? ', ${l.inTheCamera}' : ''}',
                        onTap: () => setState(() => _picked = f.key),
                        onLongPress: FilmProfile.isProfile(f.key) ? () => openProfile(context, c.profile(f.key)) : null,
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          MainButton(
            pickedFilm == null
                ? l.chooseAFilm
                : r == null
                    ? l.chooseThisFilm(shortTitle(pickedFilm))
                    : (back && s.film.containsKey(r.key) ? l.backToOwnFilm(pickedFilm.displayTitle) : l.developWith(shortTitle(pickedFilm))),
            key: const ValueKey('film-apply'),
            onTap: pickedFilm == null ? null : apply,
          ),
        ]),
      ),
    );
  }
}

/// The films: one under the other on a phone, four in a row on a tablet (the desktop's B4).
class _FilmList extends StatelessWidget {
  final int count;
  final Widget Function(BuildContext context, int i) item;
  const _FilmList({required this.count, required this.item});

  @override
  Widget build(BuildContext context) {
    if (isTablet(context)) {
      return GridView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.all(4),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 230, mainAxisExtent: 106, crossAxisSpacing: 10, mainAxisSpacing: 10),
        itemCount: count,
        itemBuilder: item,
      );
    }
    return ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.all(4),
      itemCount: count,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: item,
    );
  }
}

/// A film's name without its maker ('Kodak Ektar 100' -> 'Ektar 100'); an own profile's as it is.
String shortTitle(Film f) => f.brand.isEmpty ? f.name : f.displayTitle.replaceFirst(RegExp(r'^\S+\s'), '');

class _Chip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback onTap;
  const _Chip(this.label, {required this.on, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: on,
        child: Material(
          color: on ? C.accent : Colors.transparent,
          shape: StadiumBorder(side: on ? BorderSide.none : const BorderSide(color: C.line)),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              child: Text(label, style: TextStyle(fontSize: 13, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? C.accentInk : C.ink)),
            ),
          ),
        ),
      );
}
