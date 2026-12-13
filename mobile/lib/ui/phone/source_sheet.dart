// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// “Where do we load from?” (B2, the Darkrooms PRD point 1): every card in the phone, the one open now
// marked; a camera on the cable; the rolls on the phone; a folder of your choice (always there, a card in
// or not). “Back” returns to what is open without reading anything again. A card put in or taken out
// while it is open comes and goes in the list; nothing opens by itself. Nothing changes the source while
// developing or copying.
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../../storage/card_access.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/icons.dart';
import 'sheet.dart';

Future<void> openSources(BuildContext context) => showSheet<void>(context, (context) => const SourceSheet());

class SourceSheet extends StatelessWidget {
  const SourceSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final l = context.l10n;
    final scan = c.scan;
    final busy = c.busy != null;
    final st = c.cardStatus;
    final nav = Navigator.of(context);

    Future<void> go(Future<bool> Function() open) async {
      if (busy) return;
      final ok = await open();
      if (ok) {
        if (nav.mounted && nav.canPop()) nav.pop();
      } else if (c.error != null) {
        u.ui.toast(sourceErrorText(l, c.error!));
      }
    }

    final rows = <Widget>[];
    for (final t in st.cards) {
      final now = scan != null && scan.source == ScanSource.card && scan.sourceId == t.id;
      final reading = c.loading && c.loadingId == t.id;
      rows.add(SheetRow(
        rowKey: ValueKey('source-card-${t.id}'),
        icon: const SourceIcon(SourceKind.card, size: 32),
        title: l.cardNamed(cardName(l, t.displayName)),
        sub: reading
            ? l.readingRolls
            : (now ? '${l.rollCount(scan.rolls.length)} · ${l.toDevelopCount(scan.undevelopedCount)}' : l.memoryCard),
        below: reading ? const ThinBar() : null,
        current: now,
        trailing: now ? NowPill(l.nowOpen) : null,
        // the card open now: back to it as it is (as “Back”)
        onTap: busy || reading ? null : (now ? () => nav.maybePop() : () => go(() => c.openCard(t))),
      ));
    }
    if (st.presence == CardPresence.needsAccess) {
      rows.add(SheetRow(
        icon: const SourceIcon(SourceKind.card, size: 32),
        title: l.foundDrive(st.pendingVolume ?? l.aDrive),
        sub: l.needsAccessShort,
        onTap: busy ? null : () => go(c.pickCard),
      ));
    }
    for (final cam in c.cameras) {
      final id = 'camera:${cam.id}';
      final now = scan != null && scan.sourceId == id;
      final reading = c.loading && c.loadingId == id;
      rows.add(SheetRow(
        icon: const SourceIcon(SourceKind.camera, size: 32),
        title: l.cameraByCable(cam.name.isEmpty ? l.camera : cam.name),
        sub: reading
            ? l.readingRolls
            : [l.usbOtg, if (now) l.rollCount(scan.rolls.length), l.readOnlyShort].join(' · '),
        below: reading ? const ThinBar() : null,
        current: now,
        trailing: now ? NowPill(l.nowOpen) : null,
        onTap: busy || reading ? null : (now ? () => nav.maybePop() : () => go(() => c.openCamera(cam))),
      ));
    }
    final libNow = scan?.source == ScanSource.library;
    final libReading = c.loading && c.loadingId == c.library.raws.id;
    final kept = c.phoneRolls;
    rows.add(SheetRow(
      rowKey: const ValueKey('source-phone'),
      icon: const SourceIcon(SourceKind.phone, size: 32),
      title: l.rollsOnPhone,
      sub: libReading
          ? l.readingRolls
          : (kept == null || kept == 0 ? l.noRollsOnPhoneYet : '${l.rollsWithRawCopies(kept)} · ${l.withoutTheCard}'),
      current: libNow,
      trailing: libNow ? NowPill(l.nowOpen) : null,
      onTap: busy || libReading ? null : (libNow ? () => nav.maybePop() : () => go(c.openLibrary)),
    ));
    rows.add(SheetRow(
      rowKey: const ValueKey('source-folder'),
      icon: const SourceIcon(SourceKind.folder, size: 32),
      title: l.folderOfChoice,
      sub: l.folderOfChoiceSub,
      dashed: true,
      onTap: busy ? null : () => go(c.pickCard),
    ));

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetHead(title: l.whereFrom, backLabel: scan != null ? l.goBack : null),
          const SizedBox(height: 10),
          Text(busy ? l.busySource : (scan != null ? l.openStaysOpen : l.whereFromLede),
              style: const TextStyle(fontSize: 14, height: 1.5, color: C.soft)),
          const SizedBox(height: 14),
          for (final r in rows) Padding(padding: const EdgeInsets.only(bottom: 10), child: r),
          if (scan != null && scan.source == ScanSource.card && c.cardHere && !busy)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () async {
                  await c.rescan();
                  u.ui.thumbs.clearFailures();
                  final e = c.error;
                  u.ui.toast(e != null ? sourceErrorText(l, e) : l.cardReadAgain);
                },
                child: Text(l.readCardAgain, style: const TextStyle(color: C.accentHi, fontSize: 14, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      ),
    );
  }
}

