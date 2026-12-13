// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the screens keep besides the controller: which roll is open, the develop session, the toast, and
// the picture loaders. Reached through [Ui.of].
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../domain/cr2_header.dart';
import '../domain/enlarger_controller.dart';
import '../domain/models.dart';
import 'develop/dev_session.dart';
import 'media/loader.dart';
import 'platform/screen.dart';
import 'updates.dart';

class UiState extends ChangeNotifier {
  /// Phone: the roll whose screen is open, by its key ([Roll.key]; null: the list).
  String? phoneRoll;

  /// Tablet: the rolls opened with “Frames” (their prints in the tray), by their keys.
  final Set<String> open = {};

  /// The focused frame (one in the whole app): the one the roll's EV stepper corrects. Tapping a photo
  /// focuses it; it never changes what is chosen.
  ({String roll, String name})? focus;

  /// [roll]: the roll's key ([Roll.key]).
  void setFocus(String roll, String name) {
    if (focus?.roll == roll && focus?.name == name) return;
    focus = (roll: roll, name: name);
    notifyListeners();
  }

  /// The focused frame's name if it is on roll [roll].
  String? focusIn(String roll) => focus?.roll == roll ? focus!.name : null;

  /// What the store said about a new version (null: not asked, or no answer).
  StoreUpdate? update;

  /// Where new versions come from: 'play', or 'none' (F-Droid and the App Store update the app themselves).
  String updateStore = 'none';

  /// The move of the prints to their new folder was offered in this start of the app.
  bool moveOffered = false;

  /// Asking for the latest release now.
  bool updateChecking = false;

  /// The develop run shown (darkroom, then lights on), until “Develop more”.
  DevSession? get session => _session;
  DevSession? _session;
  bool _lit = false;

  /// Shows [s] (or, with null, goes back to the rolls); the window follows it into the light.
  void setSession(DevSession? s) {
    _session?.removeListener(_sessionChanged);
    _session?.dispose();
    _session = s;
    _lit = s?.lit ?? false;
    s?.addListener(_sessionChanged);
    _sessionChanged();
    notifyListeners();
  }

  void _sessionChanged() {
    // the screen stays on while the darkroom works: off once the run is done, stopped or failed
    final s = _session;
    KeepScreenOn.set(s != null && !s.finished);
    final lit = s?.lit ?? false;
    if (lit != _lit) {
      _lit = lit;
      notifyListeners();
    }
  }

  /// Thumbnails (the RAW's embedded JPEG, or a print), as cached files.
  final thumbs = LifoLoader<File>(concurrency: 3);

  /// Frames' shutter speed and ISO (the caption under each print), by the RAW's path.
  final shots = LifoLoader<ShotInfo>(concurrency: 2);

  /// Exposure previews (prints developed small with the roll's EV).
  final previews = LifoLoader<Uint8List>(concurrency: 1, maxCached: 48);

  String? _toast;
  int _toastSeq = 0;
  Timer? _toastTimer;

  /// The message at the bottom (app.js toast), or null.
  String? get toastText => _toast;
  int get toastSeq => _toastSeq;

  void toast(String msg, {Duration duration = const Duration(milliseconds: 3500)}) {
    _toast = msg;
    _toastSeq++;
    _toastTimer?.cancel();
    _toastTimer = Timer(duration, hideToast);
    notifyListeners();
  }

  void hideToast() {
    _toastTimer?.cancel();
    if (_toast == null) return;
    _toast = null;
    notifyListeners();
  }

  /// Something the screens show changed (the selection is plain state in the controller).
  void touch() => notifyListeners();

  static String thumbKey(FileRef f, int size) => '${f.path}|$size';

  /// A print was made again: its thumbnail is read anew.
  void printChanged(String jpg) => thumbs.evict((k) => k.startsWith('$jpg|'));

  @override
  void dispose() {
    _toastTimer?.cancel();
    _session?.removeListener(_sessionChanged);
    _session?.dispose();
    KeepScreenOn.set(false);
    super.dispose();
  }
}

/// The controller and the UI state, for every widget below; widgets that read them with [of] are built
/// again whenever either changes.
class Ui extends InheritedNotifier<Listenable> {
  final EnlargerController c;
  final UiState ui;
  Ui({super.key, required this.c, required this.ui, required super.child}) : super(notifier: Listenable.merge([c, ui]));

  /// In build: the controller and UI state, rebuilding the caller when they change.
  static Ui of(BuildContext context) {
    final u = context.dependOnInheritedWidgetOfExactType<Ui>();
    assert(u != null, 'no Ui above');
    return u!;
  }

  /// The controller and UI state if there are any above (film boxes drawn outside the app: tests).
  static Ui? maybeOf(BuildContext context) => context.getInheritedWidgetOfExactType<Ui>();

  /// Outside build (callbacks, lifecycle): the same, without depending on changes.
  static Ui read(BuildContext context) {
    final u = context.getInheritedWidgetOfExactType<Ui>();
    assert(u != null, 'no Ui above');
    return u!;
  }

  @override
  bool updateShouldNotify(Ui oldWidget) => true;
}

/// A tablet (the shorter side at least 600 points): the desktop window's arrangement, its sheets as dialogs.
bool isTablet(BuildContext context) => MediaQuery.sizeOf(context).shortestSide >= 600;
