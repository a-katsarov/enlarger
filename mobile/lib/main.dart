// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Enlarger for M-Film rolls, on the phone: the desktop window's app (gui/) for a card in a USB reader.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // the licences of the app, its fonts and the code inside the native core, for the licence page (Settings)
  LicenseRegistry.addLicense(() async* {
    for (final (packages, asset) in const [
      (['Enlarger'], 'assets/licenses/Enlarger-LICENSE.txt'),
      (['Sofia Sans', 'Sofia Sans Condensed'], 'assets/fonts/OFL-SofiaSans.txt'),
      (['Overpass Mono'], 'assets/fonts/OFL-OverpassMono.txt'),
      (['Oswald'], 'assets/fonts/OFL-Oswald.txt'),
      (['LibRaw'], 'assets/licenses/LibRaw-COPYRIGHT.txt'),
      (['LibRaw'], 'assets/licenses/LibRaw-LICENSE.LGPL.txt'),
      (['libjpeg-turbo'], 'assets/licenses/libjpeg-turbo-LICENSE.md'),
      (['NumPy'], 'assets/licenses/NumPy-LICENSE.txt'),
      (['Pillow'], 'assets/licenses/Pillow-LICENSE.txt'),
      (['rawpy'], 'assets/licenses/rawpy-LICENSE.txt'),
      (['Film colour tables'], 'assets/data/tables/TABLES-NOTICE.txt'),
      (['Film colour tables'], 'assets/data/tables/TABLES.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks(packages, await rootBundle.loadString(asset));
    }
  });
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: C.bg,
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  final controller = await createController();
  runApp(EnlargerApp(controller: controller));
}
