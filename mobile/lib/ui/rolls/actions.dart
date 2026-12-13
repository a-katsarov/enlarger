// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What a roll and a frame can do, as the window's buttons and right-click menu (app.js contextMenu,
// rewindModal, deleteModal, computerDeleteModal, keepRoll), with the same confirmations and messages.
import 'package:material_ui/material_ui.dart';

import '../../domain/card_ops.dart';
import '../../domain/enlarger_controller.dart';
import '../../domain/films.dart';
import '../../domain/models.dart';
import '../dialogs/modal.dart';
import '../format.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import '../viewer/print_viewer.dart';
import '../widgets/canister.dart';
import '../widgets/common.dart';

class RollActions {
  /// The widget that asked (for the menu's position and the layout).
  final BuildContext origin;
  final Ui _u;

  /// The navigator's context: dialogs opened after an await do not depend on the roll card still being
  /// there (a rescan may have rebuilt it).
  final BuildContext _nav;

  /// The words, taken when asked (a toast after an await may outlive the widget that asked).
  final AppLocalizations _l;

  RollActions(BuildContext context)
      : origin = context,
        _u = Ui.read(context),
        _nav = Navigator.of(context).context,
        _l = AppLocalizations.of(context);

  BuildContext get context => _nav.mounted ? _nav : origin;

  EnlargerController get _c => _u.c;
  UiState get _ui => _u.ui;
  void _toast(String m, [int ms = 3500]) => _ui.toast(m, duration: Duration(milliseconds: ms));

  /// The film the roll is developed as (another one if chosen), or null if the darkroom does not know it.
  Film? filmOf(Roll r) => _c.films[_c.selection.filmOf(r)];

  // ---------------------------------------------------------------- the menus

  /// The roll's menu (app.js contextMenu on a roll).
  List<MenuAction> rollMenu(Roll r) {
    final done = r.usable.where((f) => f.developed).toList();
    final canDev = _c.selection.canDevelop(r);
    return [
      if (done.isNotEmpty && canDev)
        MenuAction(_l.developAgain, () => developAgain(r, done.map((f) => f.name)), icon: Icons.replay),
      if (done.isNotEmpty) MenuAction(_l.openFolder, () => openFolder(r), icon: Icons.photo_library_outlined),
      if (r.canKeep) MenuAction(_l.keepRawMenu, () => keepRaw(r), icon: Icons.download),
      if (r.hasLocal) MenuAction(_l.deleteFromPhone, () => trashFromPhone(r), icon: Icons.phone_android),
      if (r.inCamera) MenuAction(_l.rewindRoll, () => rewind(r), icon: Icons.rotate_left),
      if (_c.reopenWhy(r) == null) MenuAction(_l.reopenMenu, () => reopen(r), icon: Icons.replay_circle_filled_outlined),
      if (!r.broken && r.usable.isNotEmpty) MenuAction(_l.developAsOther, () => pickFilm(r), icon: Icons.camera_roll_outlined),
      if (r.canDeleteFromCard) MenuAction(_l.deleteFromCard, () => deleteFromCard(r), danger: true, icon: Icons.delete_outline),
    ];
  }

  /// A frame's menu (app.js contextMenu on a frame).
  List<MenuAction> frameMenu(Roll r, Frame f) => [
        if (f.developed && _c.selection.canDevelop(r)) MenuAction(_l.developAgain, () => developAgain(r, [f.name]), icon: Icons.replay),
        if (f.developed) MenuAction(_l.showPhoto, () => showPrint(r, f), icon: Icons.image_outlined),
      ];

  Future<void> showRollMenu(Roll r, {Offset? at}) =>
      showActionMenu(origin, title: _l.roll(r.label), items: rollMenu(r), at: at);

  Future<void> showFrameMenu(Roll r, Frame f, {Offset? at}) =>
      showActionMenu(origin, title: _l.rollFrame(r.label, two(f.no)), items: frameMenu(r, f), at: at);

  // ---------------------------------------------------------------- choosing

  void developAgain(Roll r, Iterable<String> names) {
    _c.selection.developAgain(r, names);
    _ui.touch();
  }

  void toggleFrame(Roll r, Frame f) {
    if (!_c.selection.canDevelop(r)) {
      _toast(_l.filmNotKnown);
      return;
    }
    _c.selection.toggleFrame(r, f.name);
    _ui.touch();
  }

  void toggleRoll(Roll r) {
    _c.selection.toggleRoll(r);
    _ui.touch();
  }

  // ---------------------------------------------------------------- pictures

  void showPrint(Roll r, Frame f) {
    final prints = r.frames.where((x) => x.developed).toList();
    openPrints(context, [for (final x in prints) x.jpgPath], initial: prints.indexOf(f), title: _l.roll(r.label));
  }

  void openFolder(Roll r) {
    final prints = r.frames.where((x) => x.developed).map((x) => x.jpgPath).toList();
    openPrints(context, prints, title: r.dirName);
  }

  // ---------------------------------------------------------------- the card

  /// “In the camera · rewind”: what the camera's "Rewind roll" does, written to the card for it.
  Future<void> rewind(Roll r) async {
    final l = _l;
    final RewindResult dry;
    try {
      dry = await _c.rewindPlan(r);
    } on BusyException {
      _toast(l.busyCardWrite);
      return;
    } catch (_) {
      _toast(l.cardUnreadable);
      return;
    }
    if (dry.error != null) {
      _toast(dry.error == 'already' ? l.alreadyRewound : l.cardUnreadable);
      return;
    }
    if (!context.mounted) return;
    final left = dry.exposures - dry.shot;
    final go = await showModal<bool>(
      context,
      title: l.rewindTitle(r.label),
      body: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10),
          child: Text(l.rewindExplain),
        ),
        DelList([
          (l.framesShot, l.shotOf(dry.shot, dry.exposures)),
          (l.rewoundLine, baseName(dry.log ?? '')),
          if (dry.cfg != null) (l.cameraNoRoll, 'ML/SETTINGS/${baseName(dry.cfg!)}'),
        ]),
        if (left > 0) DelWarn(l.unshotLost(left)),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(l.rewindFinal, style: const TextStyle(fontSize: 14)),
        ),
      ]),
      actions: (context, _) => [
        Btn(l.cancel, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop(false)),
        Btn(l.rewindRoll, small: true, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (go != true) return;
    try {
      final res = await _c.rewind(r);
      if (!res.rewound) {
        _toast(res.error == 'log_failed' ? l.rewindNotDoneLog(r.label) : l.rewindNotDone(r.label), 6000);
      } else {
        _toast(l.rewound(r.label), 4000);
      }
    } on BusyException {
      _toast(l.busyCardWrite);
    } catch (_) {
      _toast(l.rewindNotDone(r.label), 6000);
    }
  }

  /// Why the roll cannot go back in the camera, in words (null: it can).
  String? reopenWhyText(Roll r) => switch (_c.reopenWhy(r)) {
        null => null,
        'not_last' => _l.reopenNotLast,
        'full' => _l.reopenFull,
        'open' => _l.reopenOpen,
        _ => _l.reopenWhyCard,
      };

  /// “Put back in the camera to finish…”: the card's last roll goes back in the camera to shoot the frames
  /// left (app.js reopenModal), with what will be written and, for frames counted with no photo, a warning.
  Future<void> reopen(Roll r) async {
    final l = _l;
    final ReopenResult dry;
    try {
      dry = await _c.reopenPlan(r);
    } on BusyException {
      _toast(l.busyCardWrite);
      return;
    } catch (_) {
      _toast(l.cardUnreadable);
      return;
    }
    if (dry.error != null) {
      _toast(
          switch (dry.error) {
            'not_last' => l.reopenNotLast,
            'full' => l.reopenFull,
            'open' => l.reopenOpen,
            'no_cfg' => l.reopenNoCfg,
            _ => l.cardUnreadable,
          },
          5000);
      return;
    }
    if (!context.mounted) return;
    final gone = dry.removed.length;
    final span = gone > 0 ? l.reopenSpan(gone, dry.shot + 1, dry.shot + gone) : '';
    final go = await showModal<bool>(
      context,
      title: l.reopenTitle(r.label),
      body: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10),
          child: Text(l.reopenText(dry.shot + 1, l.frameCount(dry.left))),
        ),
        DelList([
          (l.framesShot, '${l.shotOf(dry.shot, dry.exposures)}${dry.shotNow != dry.shot ? l.reopenShotNow(dry.shotNow) : ''}'),
          if (gone > 0) (l.reopenRemoved(span), l.reopenNotOnCard),
          if (dry.wasRewound) (l.reopenRemoveRewound, baseName(dry.log ?? '')),
          (l.reopenLoaded, 'ML/SETTINGS/${baseName(dry.cfg ?? '')}'),
        ]),
        if (gone > 0) DelWarn(l.reopenWarn(gone, '${span[0].toUpperCase()}${span.substring(1)}')),
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(l.reopenFinal, style: const TextStyle(fontSize: 14)),
        ),
      ]),
      actions: (context, _) => [
        Btn(l.cancel, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop(false)),
        Btn(l.reopenGo, small: true, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (go != true) return;
    try {
      final res = await _c.reopen(r);
      if (!res.reopened) {
        _toast(res.error == 'cfg_failed' ? l.reopenFailedCfg(r.label) : l.reopenFailed(r.label), 6000);
      } else {
        _toast(l.reopenDone(r.label, res.shot + 1), 5000);
      }
    } on BusyException {
      _toast(l.busyCardWrite);
    } catch (_) {
      _toast(l.reopenFailed(r.label), 6000);
    }
  }

  /// The trash on a roll on the card: what and how much will go, and an explicit “I understand” when frames
  /// would be lost.
  Future<void> deleteFromCard(Roll r) async {
    final l = _l;
    if (!r.canDeleteFromCard) {
      _toast(l.stillInCamera);
      return;
    }
    final DeletePlan p;
    try {
      p = await _c.deletePlan(r);
    } on BusyException {
      _toast(l.busyCardDelete);
      return;
    } catch (_) {
      _toast(l.cardUnreadable);
      return;
    }
    if (!p.ok) {
      _toast(p.error == 'in_camera' ? l.stillInCamera : l.cardUnreadable);
      return;
    }
    if (p.files.isEmpty) {
      _toast(l.nothingToDelete);
      return;
    }
    if (!context.mounted) return;
    final logs = p.logNames;
    final rows = <(String, String)>[
      if (p.raw > 0)
        (
          l.rawFileCount(p.raw),
          '${kb(p.rawBytes)}${p.kept > 0 ? ' · ${l.withCopyOnPhone(p.kept == p.raw ? l.allLower : '${p.kept}')}' : ''}'
        ),
      if (p.jpegs > 0) (l.jpegBeside(p.jpegs), 'RAW+JPEG'),
      if (p.prints > 0) (l.cameraPrints(p.prints), p.printFolders.join(', ')),
      (logs.length > 1 ? l.rollLogs : l.rollLog, logs.isEmpty ? '—' : logs.join(', ')),
    ];
    final u = p.undeveloped;
    var ok = false;
    final go = await showModal<bool>(
      context,
      title: l.deleteTitle(r.label),
      body: (context, setState) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10),
          child: Text(r.broken ? l.deleteBrokenIntro : l.deleteIntro),
        ),
        DelList(rows),
        Text(l.deleteTotal(p.files.length, kb(p.bytes)), style: const TextStyle(fontSize: 14)),
        if (u > 0)
          DelWarn(
            l.undevelopedLost(u),
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: InkWell(
                onTap: () => setState(() => ok = !ok),
                child: Row(children: [
                  Checkbox(value: ok, onChanged: (v) => setState(() => ok = v ?? false)),
                  Expanded(
                    child: Text(l.iUnderstand(u),
                        style: const TextStyle(color: Color(0xFFFFC7B8), fontWeight: FontWeight.w500)),
                  ),
                ]),
              ),
            ),
          ),
      ]),
      actions: (context, setState) => [
        Btn(l.cancel, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop(false)),
        Btn(l.deleteFromCard,
            icon: Icons.delete_outline,
            kind: BtnKind.danger,
            small: true,
            onPressed: u > 0 && !ok ? null : () => Navigator.of(context).pop(true)),
      ],
    );
    if (go != true) return;
    try {
      final res = await _c.deleteFromCard(r, loseUndeveloped: ok);
      final d = res.rolls.isEmpty ? null : res.rolls.first;
      if (!res.deleted || d == null) {
        _toast(l.notDeleted);
      } else if (d.error != null) {
        _toast(l.partlyDeleted(r.label, d.failed.length), 6000);
      } else {
        _toast(l.deletedFromCard(r.label, kb(d.bytes)), 5000);
      }
    } on BusyException {
      _toast(l.busyCardDelete);
    } catch (_) {
      _toast(l.notDeleted);
    }
  }

  /// The arrow beside the trash: the roll's RAWs copied to the phone without developing it again.
  Future<void> keepRaw(Roll r) async {
    final l = _l;
    _toast(l.keepCopying(r.label), 60000);
    try {
      final res = await _c.keepRaw(r);
      if (res.error != null) {
        _toast(l.keepFailed(r.label), 6000);
      } else if (res.stopped) {
        _toast(l.keepStopped(r.label), 4000);
      } else {
        _toast(res.failed > 0 ? l.keepSomeFailed(r.label, res.failed) : l.keepDone(r.label, res.total), 5000);
      }
    } on BusyException {
      _toast(l.busy);
    } catch (_) {
      _toast(l.keepFailed(r.label), 6000);
    }
  }

  // ---------------------------------------------------------------- the phone

  /// “Delete from the phone…”: the RAW copies only, or the whole roll folder. Nothing on the card changes.
  Future<void> trashFromPhone(Roll r) async {
    final l = _l;
    final kept = r.usable.where((f) => f.kept).length, prints = r.frames.where((f) => f.developed).length;
    final fromKept = !r.onCard;
    var rawOnly = kept > 0;
    final lib = _c.library;
    final note = lib.rawDeleteIsPermanent
        ? (lib.printsInGallery ? l.trashNoteGallery : l.trashNotePermanent)
        : l.trashNoteTrash;
    Widget choice(StateSetter set, bool value, String title, String sub, bool off) {
      final on = rawOnly == value;
      return Opacity(
        opacity: off ? .45 : 1,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: on && !off ? const Color(0x0FE5483A) : null,
            border: Border.all(color: on && !off ? const Color(0x8CE5483A) : C.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: off ? null : () => set(() => rawOnly = value),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 14, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                IgnorePointer(
                  child: Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, color: on ? C.accent : C.muted, size: 20)
                      .padded(),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: T.b),
                    Text(sub, style: T.small),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    final go = await showModal<bool>(
      context,
      title: l.trashTitle(r.label),
      body: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 4, bottom: 6), child: Text(l.inFolder(r.dirName))),
        choice(
            set,
            true,
            l.onlyRawCopies,
            kept > 0 ? [l.onlyRawCopiesSub(kept), if (fromKept) l.rollLeavesList].join(' ') : l.noRawCopies,
            kept == 0),
        choice(
            set,
            false,
            l.wholeRoll,
            l.wholeFolder(kept > 0 ? l.photosAndRawCopies(l.photoCount(prints), l.rawCopyCount(kept)) : l.photoCount(prints)),
            false),
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(note, style: const TextStyle(fontSize: 14))),
      ]),
      actions: (context, _) => [
        Btn(l.cancel, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop(false)),
        Btn(l.moveToTrash, icon: Icons.delete_outline, kind: BtnKind.danger, small: true, onPressed: () => Navigator.of(context).pop(true)),
      ],
    );
    if (go != true) return;
    try {
      final res = await _c.trashFromPhone(r, rawOnly: rawOnly);
      if (res.declined) {
        _toast(l.trashDeclined(r.label), 5000);
      } else {
        _toast(
            rawOnly
                ? (lib.rawDeleteIsPermanent ? l.rawCopiesDeleted(r.label) : l.rawCopiesTrashed(r.label))
                : l.rollTrashed(r.label),
            5000);
      }
    } on BusyException {
      _toast(l.busy);
    } catch (_) {
      _toast(l.trashDeclined(r.label), 5000);
    }
  }

  // ---------------------------------------------------------------- the film

  /// Develop the roll as another film (develop.py --film), or as its own again.
  Future<void> pickFilm(Roll r) async {
    final l = _l;
    final films = _c.films.films;
    final current = _c.selection.filmOf(r);
    var query = '';
    final key = await showModal<String>(
      context,
      title: l.filmForRoll(r.label),
      body: (context, set) {
        final q = query.toLowerCase();
        final shown = films
            .where((f) => q.isEmpty || '${f.brand} ${f.name} ${f.iso} ${filmKind(l, f)}'.toLowerCase().contains(q))
            .toList();
        final own = _c.films[r.film];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            autofocus: false,
            onChanged: (v) => set(() => query = v),
            style: T.body,
            decoration: InputDecoration(
              hintText: l.searchFilm,
              hintStyle: T.muted,
              filled: true,
              fillColor: const Color(0xFF12100F),
              prefixIcon: const Icon(Icons.search, color: C.muted),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0x99E5483A))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.accent)),
            ),
          ),
          const SizedBox(height: 10),
          _FilmRow(
            look: CanisterLook.of(own, r.film),
            title: l.rollsOwnFilm,
            sub: own == null ? l.unknownToVersion(r.film) : '${own.displayTitle} · ${filmKind(l, own)} · ISO ${own.iso}',
            on: !_c.selection.film.containsKey(r.key),
            onTap: own == null ? null : () => Navigator.of(context).pop(''),
          ),
          for (final f in shown)
            _FilmRow(
              look: CanisterLook.of(f, f.key),
              title: f.displayTitle,
              sub: '${filmKind(l, f)} · ISO ${f.iso}',
              on: _c.selection.film.containsKey(r.key) && f.key == current,
              onTap: () => Navigator.of(context).pop(f.key),
            ),
          if (shown.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(l.noSuchFilm, textAlign: TextAlign.center)),
        ]);
      },
      actions: (context, _) => [Btn(l.cancel, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop())],
    );
    if (key == null) return;
    final s = _c.selection;
    if (key.isEmpty || key == r.film) {
      s.film.remove(r.key);
      if (!r.known) s.frames[r.key] = {};
    } else {
      final wasDevelopable = s.canDevelop(r);
      s.film[r.key] = key;
      // a roll that could not be developed before: its new frames chosen, as after reading the card
      if (!wasDevelopable && s.of(r).isEmpty) s.frames[r.key] = {for (final f in r.undeveloped) f.name};
      _toast(l.willDevelopAs(r.label, _c.films[key]?.displayTitle ?? key));
    }
    _ui.touch();
  }
}

class _FilmRow extends StatelessWidget {
  final CanisterLook look;
  final String title;
  final String sub;
  final bool on;
  final VoidCallback? onTap;
  const _FilmRow({required this.look, required this.title, required this.sub, required this.on, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: on ? const Color(0x0FE5483A) : C.card,
        border: Border.all(color: on ? const Color(0x8CE5483A) : C.line),
        borderRadius: BorderRadius.circular(14),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Canister(look, leader: false, height: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: T.b),
                Text(sub, style: T.small),
              ]),
            ),
            if (on) const Icon(Icons.check, color: C.accent, size: 20),
          ]),
        ),
      ),
    );
  }
}

extension on Widget {
  Widget padded() => Padding(padding: const EdgeInsets.fromLTRB(8, 1, 10, 0), child: this);
}
