// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The prints' new place (the owner's decision of 12.12.2026): Pictures/Enlarger. Rolls still in the older
// Pictures/M-Film are offered to be moved on the first start after the update, with the user's yes; moved
// through MediaStore (nothing is copied, nothing is lost), with how far it is. A “Not now” asks again the next
// time the app starts, and the settings offer it too.
import 'package:material_ui/material_ui.dart';

import '../../domain/enlarger_controller.dart';
import '../dialogs/modal.dart';
import '../l10n.dart';
import '../ui_state.dart';
import '../widgets/common.dart';

/// Asks to move the older folder's rolls (once per start of the app).
Future<void> offerMove(BuildContext context) async {
  final u = Ui.read(context);
  if (u.ui.moveOffered || u.c.legacyRolls.isEmpty) return;
  u.ui.moveOffered = true;
  final l = context.l10n;
  final n = u.c.legacyRolls.length;
  final go = await showModal<bool>(
    context,
    title: l.moveTitle(u.c.library.displayPath),
    body: (context, _) => Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(l.moveBody(n, u.c.library.legacyDisplayPath, u.c.library.displayPath)),
    ),
    actions: (context, _) => [
      Btn(l.notNow, kind: BtnKind.ghost, small: true, onPressed: () => Navigator.of(context).pop(false)),
      Btn(l.moveGo, small: true, onPressed: () => Navigator.of(context).pop(true)),
    ],
  );
  if (go == true) await movePrints(u, l);
}

/// Moves them, telling how far it is, then what moved and what stayed.
Future<void> movePrints(Ui u, AppLocalizations l) async {
  void progress() {
    final p = u.c.moveProgress;
    if (p != null) u.ui.toast(l.moveProgress(p.$1 + 1, p.$2), duration: const Duration(seconds: 60));
  }

  u.c.addListener(progress);
  try {
    final r = await u.c.moveLegacy();
    if (r == null) {
      u.ui.toast(l.moveDeclined(u.c.library.legacyDisplayPath), duration: const Duration(seconds: 6));
    } else if (r.left > 0) {
      u.ui.toast(l.moveLeft(r.rolls, r.left, u.c.library.legacyDisplayPath), duration: const Duration(seconds: 8));
    } else {
      u.ui.toast(l.moveDone(r.rolls, u.c.library.displayPath), duration: const Duration(seconds: 5));
    }
  } on BusyException {
    u.ui.toast(l.busy);
  } catch (_) {
    u.ui.toast(l.moveFailed);
  } finally {
    u.c.removeListener(progress);
  }
}
