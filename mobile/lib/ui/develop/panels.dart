// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Starting a develop run: “Expose N frames” takes what is ticked into the darkroom.
import 'package:material_ui/material_ui.dart';

import '../../domain/develop_queue.dart';
import '../../domain/enlarger_controller.dart';
import '../l10n.dart';
import '../ui_state.dart';
import 'dev_session.dart';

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
