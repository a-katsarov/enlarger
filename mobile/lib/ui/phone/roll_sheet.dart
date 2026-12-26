// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What a roll can do (B8, the ⋯ beside its box): keep its RAW files on the phone, open its folder, develop
// again, another film, another paper, rewind, delete from the phone, delete from the card. What it cannot do now stays in
// the list, pale, with why. The confirmations are those of the desktop window (actions.dart).
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../format.dart';
import '../l10n.dart';
import '../rolls/actions.dart';
import '../theme.dart';
import '../ui_state.dart';
import 'film_sheet.dart';
import 'paper_sheet.dart';
import 'sheet.dart';
import '../widgets/similar_to.dart';

Future<void> openRollSheet(BuildContext context, Roll r) => showSheet<void>(context, (context) => RollSheet(r.key), width: 560);

class RollSheet extends StatelessWidget {
  /// The roll's key ([Roll.key]).
  final String number;
  const RollSheet(this.number, {super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final r = c.roll(number);
    if (r == null) return const SizedBox(height: 120);
    final a = RollActions(context);
    final nav = Navigator.of(context);
    final s = c.selection;
    final own = c.films[r.film];
    final film = c.films[s.filmOf(r)];
    final done = r.usable.where((f) => f.developed).toList();
    final prints = r.frames.where((f) => f.developed).length;
    final ro = c.readOnly;
    void run(VoidCallback f) {
      // the sheet closes first (at once: an action may open a sheet or a dialog of its own)
      if (nav.canPop()) nav.pop();
      f();
    }

    final toKeep = r.usable.where((f) => !f.kept).length;
    final items = <_Item>[
      if (r.manual)
        _Item(l.unloadRoll, l.unloadRollSub, () => run(() async {
              await c.unloadRoll(r);
              u.ui.toast(l.unloadedRoll(r.label));
            })),
      if (r.onCard && !r.broken && !r.manual)
        _Item(
          l.keepRawMenu,
          r.canKeep ? l.keepRawSub(toKeep, bytes(r.bytes)) : (r.keptCount > 0 ? l.keepRawAlready : l.nothingToKeep),
          r.canKeep ? () => run(() => a.keepRaw(r)) : null,
        ),
      _Item(
        l.openFolder,
        prints == 0 ? l.noPrintsYet : '${c.library.displayPath}/${r.printsDir} · ${l.developedCount(prints)}',
        prints == 0 ? null : () => run(() => a.openFolder(r)),
      ),
      if (!r.broken)
        _Item(
          l.developAgain,
          r.rawless ? l.noRawToDevelop : (done.isEmpty ? l.noPrintsYet : l.developAgainSub),
          done.isNotEmpty && s.canDevelop(r) ? () => run(() => a.developAgain(r, done.map((f) => f.name))) : null,
        ),
      if (!r.broken && r.usable.isNotEmpty)
        _Item(
          l.otherFilmMenu,
          s.film.containsKey(r.key) && film != null
              ? l.filmNowAndOwn(likeFilm(l, film), own == null ? r.film : likeFilm(l, own))
              : l.filmOwn(own == null ? r.film : likeFilm(l, own)),
          () => run(() => openFilmSheet(a.context, r)),
        ),
      if (paperOffered(u, r)) _Item(l.paperSheetTitle, l.likeName(c.paperOf(r)!.displayTitle), () => run(() => openPaperSheet(a.context, r))),
      if (r.onCard && !r.broken && !r.manual)
        _Item(
          l.rewindRoll,
          ro ? l.onlyOnCard : (r.inCamera ? l.rewindSub : l.alreadyRewoundShort),
          r.inCamera && !ro ? () => run(() => a.rewind(r)) : null,
        ),
      if (r.onCard && !r.broken && !r.manual)
        _Item(
          l.reopenMenu,
          a.reopenWhyText(r) ?? l.reopenSub,
          a.reopenWhyText(r) == null ? () => run(() => a.reopen(r)) : null,
        ),
      if (r.hasLocal || !r.onCard)
        _Item(l.deleteFromPhone, l.deleteFromPhoneSub, r.hasLocal || !r.onCard ? () => run(() => a.trashFromPhone(r)) : null, danger: true),
      if (r.onCard && !r.manual)
        _Item(
          '${l.deleteFromCard}…',
          ro ? l.onlyOnCard : (r.canDeleteFromCard ? l.deleteFromCardSub : l.stillInCameraShort),
          r.canDeleteFromCard && !ro ? () => run(() => a.deleteFromCard(r)) : null,
          danger: true,
        ),
    ];
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SheetHandle(),
          const SizedBox(height: 14),
          Text('${l.roll(r.label)} · ${dayMonth(l, r.loaded)}'.toUpperCase(), style: T.kicker),
          const SizedBox(height: 2),
          if (own != null && own.stock) const SimilarTo(size: 13.5),
          Text(own?.displayTitle ?? r.film, style: T.h(22)),
          const SizedBox(height: 10),
          for (final it in items)
            Semantics(
              button: true,
              enabled: it.onTap != null,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: it.onTap,
                child: Opacity(
                  opacity: it.onTap == null ? .45 : 1,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(it.title,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: it.danger ? C.accentHi : C.ink, height: 1.35)),
                      Text(it.sub, style: const TextStyle(fontSize: 12.5, color: C.muted, height: 1.4)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Item {
  final String title;
  final String sub;
  final VoidCallback? onTap;
  final bool danger;
  const _Item(this.title, this.sub, this.onTap, {this.danger = false});
}
