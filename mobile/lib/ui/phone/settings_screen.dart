// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The settings (B7), in the mobile app's own words: the RAW copies on the phone, where the photos are, the
// rolls without the card, another card or flash drive, the language; then a new version, a camera on the
// cable (“What does the phone see?”) and the licences. A page of its own, on a phone and on a tablet.
import 'package:material_ui/material_ui.dart';

import '../../domain/models.dart';
import '../l10n.dart';
import '../platform/system.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../updates.dart';
import '../widgets/icons.dart';
import '../widgets/similar_to.dart';
import 'move_prints.dart';
import 'profile_screen.dart';
import 'sheet.dart';

Future<void> openSettings(BuildContext context) {
  if (isTablet(context)) {
    return showSheet<void>(
      context,
      (context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SheetHead(title: context.l10n.settings),
          const SizedBox(height: 16),
          const Flexible(child: SingleChildScrollView(child: SettingsBody())),
        ]),
      ),
      width: 980,
    );
  }
  final u = Ui.read(context);
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Ui(
      c: u.c,
      ui: u.ui,
      child: ListenableBuilder(listenable: Listenable.merge([u.c, u.ui]), builder: (_, _) => const SettingsScreen()),
    ),
  ));
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      backgroundColor: C.bg,
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: C.rule))),
            child: Row(children: [
              IconButton(tooltip: l.back, onPressed: () => Navigator.of(context).maybePop(), icon: backIcon()),
              const SizedBox(width: 4),
              Text(l.settings, style: T.h(22)),
            ]),
          ),
          const Expanded(child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(14, 14, 14, 30), child: SettingsBody())),
        ]),
      ),
    );
  }
}

class SettingsBody extends StatelessWidget {
  const SettingsBody({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final st = c.settings;
    final l = context.l10n;
    final scan = c.scan;
    final nav = Navigator.of(context);
    void leave() {
      if (nav.canPop()) nav.pop();
    }

    final update = u.ui.update;
    final cards = <Widget>[
      if (update != null && update.available)
        _Card(
          kicker: l.newVersionKicker,
          children: [
            Text(update.downloaded ? l.updateDownloaded : l.updateAvailableShort, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlineButton(update.downloaded ? l.updateRestart : l.updateInstall, filled: true, onTap: () => installUpdate(u, l)),
            ),
          ],
        ),
      _Card(kicker: l.rawFilesKicker, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.keepCopy, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 2),
              Text(l.keepCopySub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
            ]),
          ),
          const SizedBox(width: 12),
          _Switch(value: st.keepRaw, label: l.keepCopy, onChanged: (v) => c.updateSettings(st.copyWith(keepRaw: v))),
        ]),
      ]),
      _Card(kicker: l.photosKicker, children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: l.photosInGalleryBefore),
            TextSpan(text: c.library.displayPath, style: const TextStyle(fontFamily: F.mono, fontSize: 13.5)),
            const TextSpan(text: '.'),
          ]),
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
        ),
        const SizedBox(height: 6),
        Text(l.galleryNote, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
        if (c.legacyRolls.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(l.moveStill(c.legacyRolls.length, c.library.legacyDisplayPath), style: const TextStyle(fontSize: 13, color: C.noteInk, height: 1.45)),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlineButton(l.moveGo, key: const ValueKey('move-prints'), onTap: c.busy != null ? null : () => movePrints(u, l)),
          ),
        ],
      ]),
      if (scan == null || scan.source != ScanSource.library)
        _Card(kicker: l.withoutCard, children: [
          Text(l.rollsOnPhoneSub, style: const TextStyle(fontSize: 14, color: C.soft, height: 1.45)),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlineButton(l.open, onTap: () async {
              leave();
              if (!await c.openLibrary() && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
            }),
          ),
        ]),
      _Card(children: [
        Text(l.otherCardOrDrive, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
        const SizedBox(height: 4),
        Text(l.otherCardOrDriveSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlineButton(l.chooseShort, onTap: () async {
            leave();
            if (!await c.pickCard() && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
          }),
        ),
      ]),
      _Card(kicker: l.ownProfiles, children: [
        Text(l.ownProfilesSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
        const SizedBox(height: 10),
        for (final p in c.profiles)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SheetRow(
              rowKey: ValueKey('profile-${p.id}'),
              title: p.name,
              sub: [
                if (c.films.byKey[p.base] case final base?) likeFilm(l, base) else p.base,
                if (p.lut != null) 'LUT ${p.lut!.split('/').last}',
              ].join(' · '),
              trailing: Text(l.change, style: const TextStyle(color: C.accentHi, fontSize: 13)),
              onTap: () => openProfile(context, p),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlineButton(l.newProfile, key: const ValueKey('settings-new-profile'), onTap: () => openProfile(context, null)),
        ),
      ]),
      _Card(kicker: l.language, children: [
        _LangSeg(
          key: const ValueKey('language'),
          items: languageChoices(l),
          value: st.language,
          onChanged: (v) => c.updateSettings(st.copyWith(language: v)),
        ),
        const SizedBox(height: 8),
        Text(l.languageSub, style: const TextStyle(fontSize: 12.5, color: C.muted)),
      ]),
      // only the Play build asks: F-Droid and the App Store update the app themselves
      if (u.ui.updateStore == 'play')
        _Card(kicker: l.newVersionKicker, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(l.updatesOnOpen, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                const SizedBox(height: 2),
                Text(l.updatesOnOpenSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
              ]),
            ),
            const SizedBox(width: 12),
            _Switch(value: st.updates, label: l.updatesOnOpen, onChanged: (v) => c.updateSettings(st.copyWith(updates: v))),
          ]),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlineButton(u.ui.updateChecking ? l.updateChecking : l.updateCheckNow,
                onTap: u.ui.updateChecking ? null : () => checkForUpdate(u, l, manual: true)),
          ),
        ]),
      _Card(kicker: l.cameraKicker, children: [
        Text(l.cameraSettingSub, style: const TextStyle(fontSize: 13, color: C.soft, height: 1.45)),
        const SizedBox(height: 12),
        Align(alignment: Alignment.centerLeft, child: OutlineButton(l.whatPhoneSees, onTap: () => _usbDiag(context))),
      ]),
      // the app's licence and those of the code, data and fonts inside it (main.dart LicenseRegistry)
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'Enlarger', applicationLegalese: l.licencesLegalese),
            child: Text(l.licences, style: const TextStyle(color: C.accentHi, fontWeight: FontWeight.w600)),
          ),
        ),
      ),
      Padding(
        key: const ValueKey('makers-note'),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Text(l.makersNote, style: const TextStyle(fontSize: 12.5, color: C.muted, height: 1.45)),
      ),
    ];
    if (!isTablet(context)) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards);
    // a tablet: two columns, as the desktop's settings (B7)
    final half = (cards.length + 1) ~/ 2;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards.sublist(0, half))),
      const SizedBox(width: 14),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: cards.sublist(half))),
    ]);
  }

  static Future<void> _usbDiag(BuildContext context) async {
    final l = context.l10n;
    final devices = await SystemBridge.usbDevices();
    if (!context.mounted) return;
    await showSheet<void>(
      context,
      (context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SheetHead(title: l.whatPhoneSees),
            const SizedBox(height: 12),
            if (devices.isEmpty) Text(l.usbNothing, style: const TextStyle(fontSize: 14, color: C.soft, height: 1.5)),
            for (final d in devices)
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(d, style: T.mono(12.5, color: C.ink))),
            const SizedBox(height: 10),
            Text(l.usbHelp, style: const TextStyle(fontSize: 12.5, color: C.muted, height: 1.45)),
          ]),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final String? kicker;
  final List<Widget> children;
  const _Card({this.kicker, required this.children});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.line), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (kicker != null) ...[Text(kicker!.toUpperCase(), style: T.kicker), const SizedBox(height: 10)],
          ...children,
        ]),
      );
}

/// The red switch of B7.
class _Switch extends StatelessWidget {
  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;
  const _Switch({required this.value, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: value,
        label: label,
        child: Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: C.bg,
          activeTrackColor: C.accent,
          inactiveThumbColor: C.muted,
          inactiveTrackColor: C.card2,
          trackOutlineColor: const WidgetStatePropertyAll(C.line2),
        ),
      );
}

/// The language as three equal parts of one bar.
class _LangSeg extends StatelessWidget {
  final List<(String, String)> items;
  final String value;
  final ValueChanged<String> onChanged;
  const _LangSeg({super.key, required this.items, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: C.deep, border: Border.all(color: C.line), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          for (final (v, label) in items)
            Expanded(
              child: Semantics(
                button: true,
                selected: v == value,
                child: Material(
                  color: v == value ? C.note : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => onChanged(v),
                    child: Container(
                      height: 38,
                      alignment: Alignment.center,
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: v == value ? FontWeight.w700 : FontWeight.w500, color: v == value ? C.ink : C.muted)),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );
}
