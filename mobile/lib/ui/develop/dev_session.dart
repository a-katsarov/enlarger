// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A develop run as the darkroom shows it (app.js S.dev): the frames found, those done, the one in the
// developer and how far it is, the times, and the end.
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/develop_queue.dart';

class DevSession extends ChangeNotifier {
  final DevelopRun run;

  /// Something to tell (an info line, a frame that failed, the run's error): the shell puts it in words
  /// and shows it as a toast.
  final void Function(DevelopInfo info)? onMessage;

  /// A print was made (its thumbnail must be read again).
  final void Function(String jpg)? onPrint;

  late final StreamSubscription<DevelopEvent> _sub;

  DevSession(this.run, {this.onMessage, this.onPrint}) {
    _sub = run.events.listen(
      _on,
      onError: (Object e) => onMessage?.call(DevelopInfo(DevelopInfoKind.error, detail: '$e')),
      onDone: () {
        // a run whose stream ends without its DevelopFinished (it failed) is over all the same
        if (!finished) {
          _finish(true);
          notifyListeners();
        }
      },
    );
  }

  final DateTime t0 = DateTime.now();
  DateTime? t1;

  /// The frames the run develops, in order (empty until it has looked).
  List<PlannedFrame> planned = const [];
  bool started = false;

  /// Frames done, in order (ok or failed).
  final List<FrameDone> done = [];

  /// The frame in the developer, its share done (0..1) and step.
  PlannedFrame? current;
  double fraction = 0;
  String stage = '';
  DateTime? currentAt;

  /// When [fraction] was last reported (the dial runs down from there until the next report).
  DateTime? progressAt;

  /// Seconds each frame took.
  final List<double> secs = [];
  int failed = 0;
  final List<DevelopInfo> infos = [];

  bool finished = false;
  bool stopped = false;
  bool stopping = false;

  /// Lights on (shown a moment after the run is over).
  bool lit = false;
  Timer? _litTimer;

  /// The frames that failed, with why (the desktop's error list).
  Iterable<FrameDone> get failures => done.where((d) => !d.ok);

  int get total => planned.length;
  int get developed => done.where((d) => d.ok).length;

  /// The rolls of the run (their keys), in order.
  List<String> get rollOrder {
    final out = <String>[];
    for (final f in planned) {
      if (!out.contains(f.roll)) out.add(f.roll);
    }
    return out;
  }

  /// Average seconds a frame takes (17 before the first, as the window guesses).
  double get avgSecs => secs.isEmpty ? 17 : secs.reduce((a, b) => a + b) / secs.length;

  /// Seconds left for the whole run.
  double get secondsLeft {
    final left = total - done.length;
    if (left <= 0) return 0;
    return (left - fraction.clamp(0, 1)) * avgSecs;
  }

  void _on(DevelopEvent e) {
    switch (e) {
      case DevelopStarted(:final frames):
        planned = frames;
        started = true;
      case DevelopInfo():
        debugPrint('develop: $e');
        infos.add(e);
        onMessage?.call(e);
      case FrameStarted(:final frame):
        current = frame;
        fraction = 0;
        stage = '';
        currentAt = DateTime.now();
        progressAt = currentAt;
      case FrameProgress(:final frame, fraction: final f, stage: final s):
        if (current == null || current!.name == frame.name && current!.roll == frame.roll) {
          current = frame;
          fraction = f;
          stage = s;
          progressAt = DateTime.now();
        }
      case FrameDone():
        done.add(e);
        secs.add(e.took.inMilliseconds / 1000);
        if (!e.ok) {
          failed++;
          debugPrint('develop: frame ${e.frame.no} (${e.frame.name}, roll ${e.frame.roll}) failed: ${e.error}');
          onMessage?.call(DevelopInfo(DevelopInfoKind.frameFailed,
              roll: e.frame.number, frameNo: e.frame.no, name: e.frame.name, detail: e.error ?? ''));
        } else if (e.jpgPath != null) {
          onPrint?.call(e.jpgPath!);
        }
        current = null;
        fraction = 0;
      case DevelopFinished(stopped: final s):
        _finish(s);
    }
    notifyListeners();
  }

  void _finish(bool s) {
    finished = true;
    stopped = s;
    t1 = DateTime.now();
    current = null;
    _litTimer = Timer(Duration(milliseconds: s ? 200 : 1200), () {
      lit = true;
      notifyListeners();
    });
  }

  /// “Stop after this frame” asked: the frame in the developer is finished, nothing after it is started.
  bool finishing = false;

  /// The first press of the button by the tray (the owner's decision of 12.12.2026): the frames in the
  /// developer are finished, no new one is started. A second press ([stop]) stops at once.
  void stopAfterCurrent() {
    if (finished || stopping || finishing) return;
    finishing = true;
    run.stopAfterCurrent();
    notifyListeners();
  }

  /// Android's time for developing in the background is up (Android 15+, 6 hours in 24): stopped after the
  /// frame in the developer, as [stopAfterCurrent], and the page says why.
  bool timedOut = false;

  void stopForTimeout() {
    if (finished) return;
    timedOut = true;
    stopAfterCurrent();
    notifyListeners();
  }

  /// “Stop”
  void stop() {
    if (finished || stopping) return;
    stopping = true;
    run.cancel();
    notifyListeners();
  }

  @override
  void dispose() {
    _sub.cancel();
    _litTimer?.cancel();
    super.dispose();
  }
}
