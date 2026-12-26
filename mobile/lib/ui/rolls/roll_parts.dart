// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the screens need to know of a roll (RollView), and where its files are (PlaceTags).

import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/models.dart';
import '../../domain/selection.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';
import '../widgets/paint.dart';

/// What a roll card needs to know, worked out once per build.
class RollView {
  final Roll r;

  /// The roll's own film, if the darkroom knows it.
  final Film? own;

  /// The film it will be developed as (own or chosen), if known.
  final Film? film;

  /// Another film was chosen for it.
  final bool overridden;
  final Set<String> sel;
  final bool redo;
  final bool canDevelop;

  /// The focused frame's name, if it is on this roll.
  final String? focus;
  final Selection _s;

  RollView._(this.r, this.own, this.film, this.overridden, this.sel, this.redo, this.canDevelop, this.focus, this._s);

  /// A frame's own exposure correction.
  double frameEv(String name) => _s.frameEv(r, name);

  /// What a frame is developed with (the roll's correction and its own); 0 when it cannot be developed.
  double effectiveEv(String name) => canDevelop && film != null ? _s.totalEv(r, name) : 0;

  /// The focused frame, if it is one of this roll's usable frames.
  Frame? get focused => focus == null ? null : r.usable.where((f) => f.name == focus).firstOrNull;

  factory RollView.of(BuildContext context, Roll r) {
    final u = Ui.of(context);
    final c = u.c;
    final s = c.selection;
    final own = c.films[r.film];
    final film = c.films[s.filmOf(r)];
    final can = s.canDevelop(r);
    return RollView._(
      r,
      own,
      film,
      s.film.containsKey(r.key),
      s.of(r),
      s.redo.contains(r.key),
      can,
      u.ui.focusIn(r.key),
      s,
    );
  }

  int get usable => r.usable.length;
  CheckState get check => sel.isEmpty ? CheckState.off : (sel.length >= usable ? CheckState.on : CheckState.some);

  /// The roll's check is shown unless all is developed (and it is not being developed again).
  bool get showCheck => !(r.fullyDeveloped && !redo);

  String get title => own?.displayTitle ?? r.film;

  /// "12 of 36 frames · 300 MB · negative · ISO 400"
  String meta(AppLocalizations l) => [
    l.framesOf(r.frames.length, r.exposures),
    bytes(r.bytes),
    own != null ? filmKind(l, own!) : '',
    own != null ? 'ISO ${own!.iso}' : r.film,
  ].where((s) => s.isNotEmpty).join(' · ');
}

/// The labels by the roll's number: Card, Developed (n/m), RAW copy (n/m) (app.js placeTags).
class PlaceTags extends StatelessWidget {
  final Roll r;
  final bool cardGone;
  const PlaceTags(this.r, {super.key, this.cardGone = false});

  @override
  Widget build(BuildContext context) {
    final tags = r.places;
    if (tags.isEmpty) return const SizedBox.shrink();
    final l = context.l10n;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final t in tags)
          Tooltip(
            message: switch (t.kind) {
              PlaceKind.card => cardGone ? l.cardGoneTip : l.rawFilesOnCard,
              PlaceKind.developed => l.developedPhotosIn(t.count, r.printsDir),
              PlaceKind.rawCopy => l.rawCopiedIn(t.count, t.of, r.dirName),
            },
            child: _Place(t, cardGone: cardGone),
          ),
      ],
    );
  }
}

class _Place extends StatelessWidget {
  final PlaceTag t;
  final bool cardGone;
  const _Place(this.t, {required this.cardGone});

  @override
  Widget build(BuildContext context) {
    var border = const Color(0xFF4A433B), fg = const Color(0xFFB9AFA2);
    var dashed = t.partial;
    if (t.kind == PlaceKind.card) {
      if (cardGone) {
        fg = C.faint;
        dashed = true;
      } else {
        border = const Color(0x735CC46A);
        fg = const Color(0xFF8FD99A);
      }
    } else if (t.kind == PlaceKind.rawCopy) {
      border = const Color(0x73E9E2D6);
      fg = const Color(0xFFE9E2D6);
    }
    return CustomPaint(
      painter: OutlinePainter(color: border, radius: 6, dashed: dashed),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 1, 8, 2),
        child: Text(
          placeLabel(context.l10n, t).toUpperCase(),
          style: TextStyle(
            fontFamily: F.sans,
            fontWeight: FontWeight.w600,
            fontSize: 10,
            letterSpacing: 1.4,
            height: 1.5,
            color: fg,
          ),
        ),
      ),
    );
  }
}
