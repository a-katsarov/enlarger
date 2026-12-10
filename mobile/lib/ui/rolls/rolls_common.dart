// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Parts both layouts share: the source panel (app.js .side), the list's switches (.main-head) and the
// empty list.
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../domain/selection.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';

/// The open source: its name, what it is, and its numbers.
class SourcePanel extends StatelessWidget {
  final bool compact;
  const SourcePanel({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final scan = c.scan!;
    final kept = scan.source == ScanSource.library;
    final all = scan.rolls;
    final name = kept ? l.onThePhone : cardName(l, scan.name);
    final what = kept ? l.rawCopies : l.memoryCard;
    Widget stat(String n, String label) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: C.card2, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(n, style: T.h(24))),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(label.toUpperCase(),
                  maxLines: 1,
                  style: const TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 10.5, letterSpacing: 1.4, color: C.faint)),
            ),
          ]),
        );
    final stats = [
      stat('${all.length}', l.statRolls),
      stat('${scan.photoCount}', l.statPhotos),
      stat('${scan.undevelopedCount}', l.statToDevelop),
      stat(bytes(scan.rawBytes), l.statRawData),
    ];
    // two by two as in the window (.stats), each pair as tall as its taller tile
    Widget pair(int i, double gap) => IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: stats[i]),
            SizedBox(width: gap),
            Expanded(child: stats[i + 1]),
          ]),
        );
    final buttons = [
      if (c.cardOffered)
        for (final card in c.cardStatus.cards)
          Btn(l.toTheCard(cardName(l, card.displayName)), icon: Icons.sd_card_outlined, small: true, onPressed: () async {
            if (!await c.openCard(card) && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
          }),
      Btn(l.otherSource, icon: Icons.refresh, kind: BtnKind.ghost, small: true, onPressed: () => pickSource(context)),
    ];
    final head = [
      Container(
        width: 52,
        height: 52,
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(color: const Color(0xFF2E1614), borderRadius: BorderRadius.circular(14)),
        child: Icon(kept ? Icons.phone_android : Icons.sd_card_outlined, color: C.accent, size: 24),
      ),
      Text(name, style: T.h(24)),
      const SizedBox(height: 4),
      Text(what, style: T.muted.copyWith(fontSize: 13.5)),
    ];
    if (compact) {
      return Panel(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: const Color(0xFF2E1614), borderRadius: BorderRadius.circular(12)),
              child: Icon(kept ? Icons.phone_android : Icons.sd_card_outlined, color: C.accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: T.h(22), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(what, style: T.small),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          pair(0, 8),
          const SizedBox(height: 8),
          pair(2, 8),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: buttons),
          const SizedBox(height: 10),
          Text('${l.photosGoToPath(scan.outPath)}${scan.freeBytes != null ? ' · ${l.freeSpace(bytes(scan.freeBytes))}' : ''}', style: T.small),
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ...head,
          const SizedBox(height: 16),
          pair(0, 8),
          const SizedBox(height: 8),
          pair(2, 8),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: buttons),
        ]),
      ),
      const SizedBox(height: 16),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Kicker(l.photosGoTo),
          const SizedBox(height: 10),
          FolderBtn(scan.outPath, onTap: () => u.ui.toast(l.photosGoToGallery(scan.outPath))),
          const SizedBox(height: 8),
          if (scan.freeBytes != null) Text(l.freeSpace(bytes(scan.freeBytes)), style: T.small.copyWith(color: C.faint)),
          Text(l.foldersLike(all.isNotEmpty ? all.first.dirName : '001-2026-12-05'), style: T.small.copyWith(color: C.faint)),
        ]),
      ),
      const SizedBox(height: 16),
      Kicker(l.mfilmFilms(scan.mfilmVersion), padding: const EdgeInsets.symmetric(horizontal: 6)),
    ]);
  }
}

/// “Another source”: the system's folder picker for the card's (or USB drive's) root.
Future<void> pickSource(BuildContext context) async {
  final u = Ui.read(context);
  final l = context.l10n;
  if (!await u.c.pickCard() && u.c.error != null) u.ui.toast(sourceErrorText(l, u.c.error!));
}

/// The list's switches: where (only when both are there), which, and “Select all”.
class ListSwitches extends StatelessWidget {
  const ListSwitches({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final scan = c.scan!;
    final s = c.selection;
    final l = context.l10n;
    return Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (scan.hasBothPlaces)
        Seg<RollPlace>(
          items: [(RollPlace.card, l.onTheCard), (RollPlace.phone, l.onThePhone), (RollPlace.all, l.all)],
          value: s.place,
          onChanged: (v) {
            s.place = v;
            u.ui.touch();
          },
        ),
      Seg<RollFilter>(
        items: [(RollFilter.todo, l.toDevelop), (RollFilter.all, l.all), (RollFilter.developed, l.developedFilter)],
        value: s.filter,
        onChanged: (v) {
          s.filter = v;
          u.ui.touch();
        },
      ),
      LinkBtn(l.selectAll, onPressed: () {
        s.selectAll(scan.rolls);
        u.ui.touch();
      }),
    ]);
  }
}

/// No rolls to show (.empty).
class EmptyRolls extends StatelessWidget {
  const EmptyRolls({super.key});

  @override
  Widget build(BuildContext context) {
    final c = Ui.of(context).c;
    final todo = c.selection.filter == RollFilter.todo;
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 20),
      child: Column(children: [
        Text(todo ? l.allDeveloped : l.noRollsHere, style: T.h(26), textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          c.scan!.rolls.isNotEmpty ? l.seeAllHint : l.noMfilmRolls,
          style: T.muted,
          textAlign: TextAlign.center,
        ),
      ]),
    );
  }
}
