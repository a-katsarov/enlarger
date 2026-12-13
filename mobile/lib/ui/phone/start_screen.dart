// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Before anything is open (B1): the SD card going into its slot, “No roll in the enlarger”, and the ways
// in: a folder of your choice and the rolls on the phone (always, whatever the RAW copies setting). A
// single card that comes in opens by itself; with two, both are listed; a drive the app has no permission
// for yet asks for its main folder (Android's folder picker, once). A camera on the cable is listed too.
import 'package:material_ui/material_ui.dart';

import '../../storage/card_access.dart';
import '../../storage/storage_tree.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/icons.dart';
import '../widgets/sd_card.dart';
import 'sheet.dart';

class StartScreen extends StatelessWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final st = c.cardStatus;
    final loading = c.loading;
    final l = context.l10n;
    var title = l.noRollInEnlarger;
    var lede = l.noRollLede;
    final list = <Widget>[];
    var lamp = l.lampLooking;
    switch (st.presence) {
      case _ when loading:
        title = st.card != null ? cardName(l, st.card!.displayName) : l.theCard;
        lede = l.readingRolls;
        lamp = l.lampReading;
      case CardPresence.present when st.cards.length > 1:
        title = l.whichCard;
        lede = l.moreThanOneCard;
        for (final t in st.cards) {
          list.add(SheetRow(
            icon: const SourceIcon(SourceKind.card, size: 32),
            title: l.cardNamed(cardName(l, t.displayName)),
            sub: l.memoryCard,
            onTap: () => _open(context, t),
          ));
        }
      case CardPresence.needsAccess:
        title = l.foundDrive(st.pendingVolume ?? l.aDrive);
        lede = l.needsAccess(st.pendingVolume ?? l.theCardLower);
        list.add(MainButton(l.chooseMainFolder, onTap: () => _pick(context)));
        list.add(Text(l.pickerHelp, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, color: C.muted, height: 1.45)));
      case CardPresence.absent:
        lede = l.cardAbsentLede;
      case CardPresence.present:
        title = st.card != null ? cardName(l, st.card!.displayName) : l.theCard;
        lede = l.readingRolls;
        lamp = l.lampReading;
      case CardPresence.none:
        break;
    }
    for (final cam in c.cameras) {
      list.add(SheetRow(
        icon: const SourceIcon(SourceKind.camera, size: 32),
        title: l.cameraByCable(cam.name.isEmpty ? l.camera : cam.name),
        sub: '${l.usbOtg} · ${l.readOnlyShort}',
        onTap: loading
            ? null
            : () async {
                if (!await c.openCamera(cam) && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
              },
      ));
    }
    final size = MediaQuery.sizeOf(context);
    final short = size.height < 600;
    final kept = c.phoneRolls;
    final folderButton = PageButton(
          key: const ValueKey('start-folder'),
          onTap: loading ? null : () => _pick(context),
          child: Text(l.folderOfChoice),
        );
    final phoneButton = PageButton(
          key: const ValueKey('start-phone'),
          onTap: loading
              ? null
              : () async {
                  if (!await c.openLibrary() && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
                },
          child: Text.rich(TextSpan(children: [
            TextSpan(text: l.rollsOnPhone),
            if (kept != null)
              TextSpan(text: ' · $kept', style: const TextStyle(fontFamily: F.mono, color: C.muted, fontWeight: FontWeight.w500)),
          ])),
        );
    final lampLine = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              color: Color(0xFFFF3B2B),
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: Color(0x99FF3B2B), blurRadius: 10, spreadRadius: 2)],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(child: Text(lamp, style: const TextStyle(fontSize: 12, color: C.muted))),
        ]);
    // a tablet: the two buttons side by side under the words, the lamp at the bottom (the desktop's B1)
    final tablet = isTablet(context);
    final bottom = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!tablet) ...[folderButton, const SizedBox(height: 10), phoneButton, const SizedBox(height: 14)],
        lampLine,
      ]),
    );
    return LayoutBuilder(builder: (context, cons) {
      final main = Column(mainAxisSize: MainAxisSize.min, children: [
        SdCard(width: short ? 150 : 240, inside: loading, label: l.sdCardLabel),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: T.h(28)),
        const SizedBox(height: 18),
        Text(lede, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.55, color: C.soft)),
        for (final w in list) Padding(padding: const EdgeInsets.only(top: 12), child: w),
        if (tablet)
          Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              SizedBox(width: 230, child: folderButton),
              const SizedBox(width: 12),
              SizedBox(width: 230, child: phoneButton),
            ]),
          ),
      ]);
      return SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: cons.maxHeight),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: tablet ? 620 : 520),
              child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Padding(padding: const EdgeInsets.fromLTRB(24, 24, 24, 0), child: main),
                bottom,
              ]),
            ),
          ),
        ),
      );
    });
  }

  static Future<void> _pick(BuildContext context) async {
    final u = Ui.read(context);
    final l = context.l10n;
    if (!await u.c.pickCard() && u.c.error != null) u.ui.toast(sourceErrorText(l, u.c.error!));
  }

  static Future<void> _open(BuildContext context, StorageTree t) async {
    final u = Ui.read(context);
    final l = context.l10n;
    if (!await u.c.openCard(t) && u.c.error != null) u.ui.toast(sourceErrorText(l, u.c.error!));
  }
}
