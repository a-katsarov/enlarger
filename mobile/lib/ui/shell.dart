// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The window: the header, the screen of the moment (connect, rolls, darkroom, lights on) and the toast; it
// also says when the card comes and goes, as the window's poll does.
import 'package:material_ui/material_ui.dart';

import '../domain/enlarger_controller.dart';
import '../domain/models.dart';
import 'develop/darkroom_screen.dart';
import 'develop/lit_screen.dart';
import 'format.dart';
import 'header.dart';
import 'l10n.dart';
import 'phone/enlarger_screen.dart';
import 'phone/move_prints.dart';
import 'phone/start_screen.dart';
import 'tablet/tablet_screen.dart';
import 'theme.dart';
import 'ui_state.dart';
import 'updates.dart';
import 'widgets/common.dart';

class Shell extends StatefulWidget {
  final EnlargerController controller;
  final UiState ui;
  const Shell({super.key, required this.controller, required this.ui});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  EnlargerController get c => widget.controller;
  UiState get ui => widget.ui;

  bool _gone = false;
  bool _offered = false;
  String? _sourceId;
  SourceError? _lastError;
  int? _keepDone;

  @override
  void initState() {
    super.initState();
    // the source already read (the scan may be done before the shell is built): not a change of source, so
    // the first notification must not close what is open
    _sourceId = c.scan?.sourceId;
    c.addListener(_watch);
    // a new version, once, when the app opens (if the settings say so; only the Play build asks)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final u = Ui.read(context), l = context.l10n;
      // the prints' older folder: offered to be moved, once per start
      if (c.legacyRolls.isNotEmpty) offerMove(context);
      if (c.settings.updates) {
        checkForUpdate(u, l);
      } else {
        StoreUpdates.store().then((s) {
          u.ui.updateStore = s;
          u.ui.touch();
        });
      }
    });
  }

  @override
  void dispose() {
    c.removeListener(_watch);
    super.dispose();
  }

  /// The card's comings and goings, copying progress, errors: told as toasts (app.js poll, onKeep).
  void _watch() {
    if (!mounted) return;
    // the older folder found after the first frame (the controller looks when it starts)
    if (c.legacyRolls.isNotEmpty && !ui.moveOffered && ui.session == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) offerMove(context);
      });
    }
    final l = context.l10n;
    final scan = c.scan;
    if (scan?.sourceId != _sourceId) {
      _sourceId = scan?.sourceId;
      _gone = false;
      ui.open.clear();
      ui.phoneRoll = null;
      ui.focus = null;
      ui.thumbs.clearFailures();
    }
    if (scan != null && scan.source == ScanSource.card) {
      final here = c.cardHere;
      if (!here && !_gone) ui.toast(l.cardGoneToast);
      _gone = !here;
    }
    if (scan != null && scan.source == ScanSource.library) {
      if (c.cardOffered && !_offered) {
        _offered = true;
        ui.toast(l.cardInPhoneToCard, duration: const Duration(seconds: 5));
      }
      if (!c.cardOffered) _offered = false;
    }
    final kp = c.keepProgress;
    if (kp != null && kp.done != _keepDone) {
      _keepDone = kp.done;
      ui.toast(l.copyingRawProgress(three(kp.roll), kp.done, kp.total), duration: const Duration(seconds: 60));
    }
    if (kp == null) _keepDone = null;
    final e = c.error;
    if (e != null && e != _lastError && scan == null && !c.loading) ui.toast(sourceErrorText(l, e));
    _lastError = e;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
        listenable: Listenable.merge([c, ui]),
        builder: (context, _) {
          final s = ui.session;
          final dark = s != null && !s.lit;
          Widget screen;
          if (s != null) {
            screen = s.lit ? LitScreen(s, key: const ValueKey('lit')) : DarkroomScreen(s, key: const ValueKey('dark'));
          } else if (c.scan == null) {
            screen = const StartScreen(key: ValueKey('start'));
          } else {
            screen = isTablet(context) ? const TabletScreen(key: ValueKey('tablet')) : const EnlargerScreen(key: ValueKey('enlarger'));
          }
          // on a phone the darkroom and the lights-on screens have their own heads (B5, B6); a tablet keeps the bar
          final head = s == null || isTablet(context);
          return Scaffold(
            backgroundColor: C.bg,
            body: AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              decoration: dark ? safelightGlow : pageGlow,
              child: Stack(children: [
                SafeArea(
                  bottom: false,
                  child: Column(children: [
                    if (head) TopBar(safelight: dark),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 350),
                        transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(position: Tween(begin: const Offset(0, .01), end: Offset.zero).animate(a), child: child),
                        ),
                        child: screen,
                      ),
                    ),
                  ]),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  // on the phone's enlarger, above the bottom bar: “Expose” stays free to tap
                  bottom: c.scan != null && s == null && !isTablet(context) ? 128 : 28,
                  child: SafeArea(
                    top: false,
                    child: IgnorePointer(
                      ignoring: ui.toastText == null,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: ui.toastText == null
                              ? const SizedBox.shrink()
                              : GestureDetector(
                                  key: ValueKey(ui.toastSeq),
                                  onTap: ui.hideToast,
                                  child: ToastView(ui.toastText!),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
    );
  }
}
