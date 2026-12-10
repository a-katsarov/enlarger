// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The app: the window's dark theme, the controller and the UI state for every screen and dialog, the
// system's font size within reason, and the language (the settings' choice, or the phone's).
import 'package:material_ui/material_ui.dart';

import '../domain/enlarger_controller.dart';
import '../ui/l10n.dart';
import '../ui/shell.dart';
import '../ui/theme.dart';
import '../ui/ui_state.dart';

class EnlargerApp extends StatefulWidget {
  final EnlargerController controller;
  final UiState? ui;
  const EnlargerApp({super.key, required this.controller, this.ui});

  @override
  State<EnlargerApp> createState() => _EnlargerAppState();
}

class _EnlargerAppState extends State<EnlargerApp> {
  late final UiState _ui = widget.ui ?? UiState();

  /// The settings' language ('system', 'en', 'bg'): the app is built again when it changes.
  late String _language = widget.controller.settings.language;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
  }

  void _onController() {
    final l = widget.controller.settings.language;
    if (l != _language) setState(() => _language = l);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    if (widget.ui == null) _ui.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Enlarger',
      debugShowCheckedModeBanner: false,
      theme: enlargerTheme(),
      darkTheme: enlargerTheme(),
      themeMode: ThemeMode.dark,
      // 'system': null, and the phone's locales go through [resolveLocale]; a language chosen is passed
      // to it as the only one
      locale: localeOfSetting(_language),
      supportedLocales: supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      localeListResolutionCallback: (preferred, _) => resolveLocale(preferred),
      builder: (context, child) => Ui(
        c: widget.controller,
        ui: _ui,
        // the system's font size, up to a point the layouts still hold
        child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child ?? const SizedBox.shrink()),
      ),
      home: Shell(controller: widget.controller, ui: _ui),
    );
  }
}
