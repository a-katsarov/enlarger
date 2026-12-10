// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The window's two drawers: “Develop” (what is chosen, the size, quality, exposure and extras) and
// “Settings” (the RAW copies, where the prints go, the rolls on the phone, the language). A drawer from
// the right on a tablet, a bottom sheet on a phone.
import 'package:material_ui/material_ui.dart';

import '../../domain/develop_queue.dart';
import '../../domain/enlarger_controller.dart';
import '../../domain/models.dart';
import '../../domain/settings.dart';
import '../format.dart';
import '../l10n.dart';
import '../rolls/actions.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../widgets/canister.dart';
import '../widgets/common.dart';
import 'dev_session.dart';

/// Opens a drawer: from the right on a tablet (.drawer, 440 wide), from the bottom on a phone.
Future<void> showPanel(BuildContext context, Widget Function(BuildContext context) panel) {
  final u = Ui.read(context);
  Widget wrapped(BuildContext ctx) => Ui(
        c: u.c,
        ui: u.ui,
        child: ListenableBuilder(listenable: Listenable.merge([u.c, u.ui]), builder: (ctx, _) => panel(ctx)),
      );
  if (isTablet(context)) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: context.l10n.close,
      barrierColor: const Color(0x8C080706),
      transitionDuration: const Duration(milliseconds: 280),
      transitionBuilder: (context, a, _, child) {
        final t = CurvedAnimation(parent: a, curve: const Cubic(.2, .8, .2, 1));
        return FadeTransition(
          opacity: t,
          child: SlideTransition(position: Tween(begin: const Offset(.09, 0), end: Offset.zero).animate(t), child: child),
        );
      },
      pageBuilder: (context, _, _) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: MediaQuery.sizeOf(context).width.clamp(0, 440).toDouble(),
          height: double.infinity,
          decoration: const BoxDecoration(color: C.drawer, border: Border(left: BorderSide(color: Color(0xFF2A2622)))),
          child: Material(type: MaterialType.transparency, child: SafeArea(left: false, child: wrapped(context))),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .92),
    builder: (context) => wrapped(context),
  );
}

/// The frame of a drawer: title with ×, body that scrolls, an optional foot.
class PanelFrame extends StatelessWidget {
  final String title;
  final List<Widget> body;
  final Widget? foot;
  const PanelFrame({super.key, required this.title, required this.body, this.foot});

  @override
  Widget build(BuildContext context) {
    final tablet = isTablet(context);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.fromLTRB(22, tablet ? 24 : 0, 12, 8),
        child: Row(children: [
          Expanded(child: Text(title, style: T.h(28))),
          IconButton(
            tooltip: context.l10n.close,
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, size: 20, color: C.muted),
          ),
        ]),
      ),
      Flexible(
        fit: tablet ? FlexFit.tight : FlexFit.loose,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
        ),
      ),
      if (foot != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFF221F1C)))),
          child: foot,
        ),
    ]);
  }
}

Widget _kick(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 10), child: Kicker(t));

// ---------------------------------------------------------------- develop

Future<void> openDevelop(BuildContext context) => showPanel(context, (context) => const DevelopPanel());

class DevelopPanel extends StatelessWidget {
  const DevelopPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final st = c.settings;
    final scan = c.scan;
    if (scan == null) return const SizedBox.shrink();
    final ch = c.selection.chosen(scan.rolls);
    final a = RollActions(context);
    final l = context.l10n;
    void set(EnlargerSettings Function(EnlargerSettings s) f) => c.updateSettings(f(st));
    return PanelFrame(
      title: l.developTitle,
      body: [
        _kick(l.rolls),
        for (final r in ch.rolls) _DevRoll(r, onFilm: () => a.pickFilm(r)),
        _kick(l.savesTo),
        FolderBtn(scan.outPath, onTap: () => u.ui.toast(l.photosGoToGallery(scan.outPath))),
        if (scan.freeBytes != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(l.freeSpace(bytes(scan.freeBytes)), style: T.small)),
        _kick(l.thePhoto),
        Opt(
          title: l.size,
          sub: st.half ? l.sizeHalfSub : l.sizeFullSub,
          control: Seg<bool>(
            items: [(false, l.sizeFull), (true, l.sizeHalf)],
            value: st.half,
            onChanged: (v) => set((s) => s.copyWith(half: v)),
          ),
        ),
        _SliderOpt(
          title: l.jpegQuality,
          sub: l.jpegQualitySub,
          value: st.quality.toDouble(),
          min: 70,
          max: 100,
          divisions: 30,
          label: '${st.quality}',
          onChanged: (v) => set((s) => s.copyWith(quality: v.round())),
          last: true,
        ),
        _kick(l.extras),
        Opt(
          title: l.dust,
          sub: l.dustSub,
          control: YesNo(value: st.dust, onChanged: (v) => set((s) => s.copyWith(dust: v))),
        ),
        Opt(
          title: l.border,
          sub: l.borderSub,
          control: YesNo(value: st.border, onChanged: (v) => set((s) => s.copyWith(border: v))),
        ),
        Opt(
          title: l.dateStamp,
          sub: l.dateStampSub,
          control: YesNo(value: st.date, onChanged: (v) => set((s) => s.copyWith(date: v))),
          last: true,
        ),
      ],
      foot: Row(children: [
        Expanded(child: Text(l.photosToDevelop(ch.todo), style: T.muted)),
        Btn(l.startDeveloping,
            icon: Icons.camera,
            onPressed: ch.todo == 0
                ? null
                : () {
                    Navigator.of(context).pop();
                    startDeveloping(context);
                  }),
      ]),
    );
  }
}


/// “Start developing”: the run goes into the darkroom.
void startDeveloping(BuildContext context) {
  final u = Ui.read(context);
  // the words for the run's messages, taken now: the drawer that asked is gone by then
  final l = context.l10n;
  final DevelopRun? run;
  try {
    run = u.c.developChosen();
  } on BusyException {
    u.ui.toast(l.busy);
    return;
  }
  if (run == null) {
    u.ui.toast(l.nothingChosenToDevelop);
    return;
  }
  u.ui.session?.dispose();
  u.ui.setSession(DevSession(run,
      onMessage: (i) => u.ui.toast(developInfoText(l, i), duration: const Duration(seconds: 6)), onPrint: u.ui.printChanged));
}

class _DevRoll extends StatelessWidget {
  final Roll r;
  final VoidCallback onFilm;
  const _DevRoll(this.r, {required this.onFilm});

  @override
  Widget build(BuildContext context) {
    final c = Ui.of(context).c;
    final s = c.selection;
    final f = c.films[s.filmOf(r)];
    final todo = s.toDevelop(r);
    final n = todo.length;
    final fixed = todo.where((f) => s.frameEv(r, f.name) != 0).length;
    final l = context.l10n;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.line), borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onFilm,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Canister(CanisterLook.of(f, r.film), leader: false, height: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(f?.displayTitle ?? r.film, style: T.b),
                Text(
                  '${l.roll(r.label)} · ${l.photoCount(n)}'
                  '${fixed > 0 ? ' · ${l.framesCorrected(fixed)}' : ''}'
                  '${s.redo.contains(r.number) ? ' ${l.developedReplaced}' : ''} → ${r.dirName}',
                  style: T.small,
                ),
              ]),
            ),
            Tooltip(message: l.otherFilm, child: const Icon(Icons.swap_horiz, color: C.faint, size: 20)),
          ]),
        ),
      ),
    );
  }
}

class _SliderOpt extends StatelessWidget {
  final String title;
  final String sub;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String label;
  final ValueChanged<double> onChanged;
  final bool last;
  const _SliderOpt({
    required this.title,
    required this.sub,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.label,
    required this.onChanged,
    this.last = false,
  });

  @override
  Widget build(BuildContext context) {
    return Opt(
      title: title,
      sub: sub,
      last: last,
      control: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 130,
          child: Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged),
        ),
        SizedBox(
          width: 36,
          child: Text(label, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700, color: C.accent)),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- settings

Future<void> openSettings(BuildContext context) => showPanel(context, (context) => const SettingsPanel());

class SettingsPanel extends StatelessWidget {
  const SettingsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final u = Ui.of(context);
    final c = u.c;
    final st = c.settings;
    final scan = c.scan;
    final l = context.l10n;
    return PanelFrame(title: l.settings, body: [
      _kick(l.rawFilesKicker),
      Opt(
        title: l.keepCopy,
        sub: l.keepCopySub,
        control: YesNo(value: st.keepRaw, onChanged: (v) => c.updateSettings(st.copyWith(keepRaw: v))),
        last: true,
      ),
      _kick(l.photosGoTo),
      FolderBtn(c.library.displayPath, onTap: () => u.ui.toast(l.photosInGallery(c.library.displayPath))),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(l.galleryNote, style: T.small),
      ),
      if (scan == null || scan.source == ScanSource.card) ...[
        _kick(l.withoutCard),
        Opt(
          title: l.rollsOnPhone,
          sub: l.rollsOnPhoneSub,
          control: Btn(l.open, icon: Icons.folder_outlined, kind: BtnKind.ghost, small: true, onPressed: () async {
            Navigator.of(context).pop();
            if (!await c.openLibrary() && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
          }),
          last: true,
        ),
      ],
      _kick(l.theCard),
      Opt(
        title: l.otherCardOrDrive,
        sub: l.otherCardOrDriveSub,
        control: Btn(l.choose, icon: Icons.sd_card_outlined, kind: BtnKind.ghost, small: true, onPressed: () async {
          Navigator.of(context).pop();
          if (!await c.pickCard() && c.error != null) u.ui.toast(sourceErrorText(l, c.error!));
        }),
        last: true,
      ),
      // as where the prints go: the switch on its own line (three choices need the width), a note under it
      _kick(l.language),
      Align(
        alignment: Alignment.centerLeft,
        child: Seg<String>(
          key: const ValueKey('language'),
          items: languageChoices(l),
          value: st.language,
          onChanged: (v) => c.updateSettings(st.copyWith(language: v)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(l.languageSub, style: T.small),
      ),
      // the app's licence and those of the code and data inside it (main.dart LicenseRegistry)
      Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Align(
          alignment: Alignment.centerLeft,
          child: LinkBtn(l.licences, icon: Icons.description_outlined, onPressed: () => showLicensePage(
                context: context,
                applicationName: 'Enlarger',
                applicationLegalese: l.licencesLegalese,
              )),
        ),
      ),
    ]);
  }
}
