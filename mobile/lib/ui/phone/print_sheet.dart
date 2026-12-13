// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// “Size, pace, extras” (B3's link above “Expose”): the paper (full or half sheet), the JPEG quality, how
// hard the phone works, dust, the film's border, the date, the contact sheet as a file; and where the
// prints go.
import 'package:material_ui/material_ui.dart';

import '../../domain/settings.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/common.dart';
import 'sheet.dart';

Future<void> openPrintSheet(BuildContext context) => showSheet<void>(context, (context) => const PrintSheet());

class PrintSheet extends StatelessWidget {
  const PrintSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final st = c.settings;
    final l = context.l10n;
    void set(EnlargerSettings Function(EnlargerSettings s) f) => c.updateSettings(f(st));
    final free = c.scan?.freeBytes;
    Widget kick(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 4), child: Text(t.toUpperCase(), style: T.kicker));
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetHead(title: l.printSheetTitle),
          kick(l.thePhoto),
          Opt(
            title: l.size,
            sub: st.half ? l.sizeHalfSub : l.sizeFullSub,
            control: Seg<bool>(
              small: true,
              items: [(false, l.sizeFull), (true, l.sizeHalf)],
              value: st.half,
              onChanged: (v) => set((s) => s.copyWith(half: v)),
            ),
          ),
          Opt(
            title: l.jpegQuality,
            sub: l.jpegQualitySub,
            last: true,
            control: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                width: 120,
                child: Slider(
                  value: st.quality.toDouble().clamp(70, 100),
                  min: 70,
                  max: 100,
                  divisions: 30,
                  onChanged: (v) => set((s) => s.copyWith(quality: v.round())),
                ),
              ),
              SizedBox(width: 32, child: Text('${st.quality}', textAlign: TextAlign.right, style: T.mono(14, color: C.accentHi, weight: FontWeight.w700))),
            ]),
          ),
          kick(l.pace),
          Seg<String>(
            key: const ValueKey('speed'),
            items: [('light', l.speedLight), ('medium', l.speedMedium), ('fast', l.speedFast)],
            value: st.speed,
            onChanged: (v) => set((s) => s.copyWith(speed: v)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(switch (st.speed) { 'light' => l.speedLightSub, 'medium' => l.speedMediumSub, _ => l.speedFastSub },
                style: T.small),
          ),
          kick(l.extras),
          Opt(title: l.dust, sub: l.dustSub, control: YesNo(value: st.dust, onChanged: (v) => set((s) => s.copyWith(dust: v)))),
          Opt(title: l.border, sub: l.borderSub, control: YesNo(value: st.border, onChanged: (v) => set((s) => s.copyWith(border: v)))),
          Opt(title: l.dateStamp, sub: l.dateStampSub, control: YesNo(value: st.date, onChanged: (v) => set((s) => s.copyWith(date: v)))),
          Opt(
            title: l.contactSheet,
            sub: l.contactSheetSub,
            last: true,
            control: YesNo(value: st.contactSheet, onChanged: (v) => set((s) => s.copyWith(contactSheet: v))),
          ),
          kick(l.savesTo),
          Text(l.photosInGallery(c.library.displayPath), style: const TextStyle(fontSize: 14, color: C.ink)),
          if (free != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l.freeSpace(bytes(free)), style: T.small)),
        ]),
      ),
    );
  }
}
