// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// How the app names a film or a paper. Every one is Enlarger's own profile, made to look similar to the product it
// names, and says so: a small caption of its own above the name where the name is a title, “like …” in a sentence. An
// own profile has a name of its own and neither.
import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/papers.dart';
import '../l10n.dart';
import '../theme.dart';

/// “similar to”, above a maker and a name.
class SimilarTo extends StatelessWidget {
  final double size;
  final Color color;
  final EdgeInsets padding;
  const SimilarTo({super.key, this.size = 12, this.color = C.muted, this.padding = const EdgeInsets.only(bottom: 1)});

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        // beside two marks on a narrow lid it is written a little smaller, never cut
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(context.l10n.similarTo,
              maxLines: 1, softWrap: false, style: TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w400, fontSize: size, height: 1.15, color: color)),
        ),
      );
}

/// A film's name without its maker ('Kodak Ektar 100' -> 'Ektar 100'); an own profile's as it is.
String shortTitle(Film f) => f.stock ? f.displayTitle.replaceFirst(RegExp(r'^\S+\s'), '') : f.name;

/// “like Kodak Ektar 100”; an own profile: its name.
String likeFilm(AppLocalizations l, Film f, {bool short = false}) => f.stock ? l.likeName(short ? shortTitle(f) : f.displayTitle) : f.name;

/// How a roll is developed: “like Kodak Ektar 100”, “as My film”, “… on a paper like Kodak Ektalure”.
String developedAs(AppLocalizations l, Film f, [Paper? paper]) {
  final film = f.stock ? l.likeName(f.displayTitle) : l.asFilm(f.name);
  return paper == null ? film : l.filmOnPaper(film, paper.displayTitle);
}
