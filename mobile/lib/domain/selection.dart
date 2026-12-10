// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What is chosen to develop, as the desktop window keeps it (gui/app.js): frames per roll, each frame's EV,
// the rolls marked “Develop again”, and the list's two switches. Plain state; the controller notifies.
import 'develop_queue.dart';
import 'models.dart';

/// “To develop / All / Developed”
enum RollFilter { todo, all, developed }

/// “On the card / On the computer (here: On the phone) / All”
enum RollPlace { card, phone, all }

class Selection {
  /// Roll number -> chosen frame names.
  final Map<int, Set<String>> frames = {};

  /// Roll number -> frame name -> stops brighter (+) or darker (−), in 0.3 steps, -3..3: what each frame is
  /// developed with (there is no global exposure). Frames without a correction are absent.
  final Map<int, Map<String, double>> ev = {};

  /// Rolls developed again: their chosen prints are replaced.
  final Set<int> redo = {};

  /// Roll number -> another film to develop it as (develop.py --film); the roll's own film if absent.
  final Map<int, String> film = {};

  RollFilter filter = RollFilter.todo;
  RollPlace place = RollPlace.all;

  Set<String> of(Roll r) => frames.putIfAbsent(r.number, () => <String>{});

  /// A roll can be developed only as a film the darkroom knows.
  static bool developable(Roll r) => r.known && !r.broken;

  /// A roll can be developed: as its own film, or as another film chosen for it ([film]).
  bool canDevelop(Roll r) => !r.broken && (r.known || film.containsKey(r.number));

  /// The film key the roll will be developed as.
  String filmOf(Roll r) => film[r.number] ?? r.film;

  /// After a fresh scan: each roll's undeveloped frames chosen; “To develop”, or “All” when there is
  /// nothing new (app.js setData).
  void reset(List<Roll> rolls) {
    frames.clear();
    ev.clear();
    redo.clear();
    film.clear();
    for (final r in rolls) {
      if (developable(r)) frames[r.number] = {for (final f in r.undeveloped) f.name};
    }
    filter = rolls.any((r) => r.undeveloped.isNotEmpty) ? RollFilter.todo : RollFilter.all;
  }

  /// After a rescan of the same source: what was chosen stays, frames that are gone drop out.
  void keep(List<Roll> rolls) {
    for (final r in rolls) {
      final names = {for (final f in r.usable) f.name};
      // a developed frame chosen on a roll not being redone was developed by the last run: no longer chosen
      final done = {for (final f in r.usable) if (f.developed) f.name};
      final again = redo.contains(r.number);
      frames[r.number] = of(r).where((n) => names.contains(n) && (again || !done.contains(n))).toSet();
    }
  }

  /// The chosen frames that will be developed: new ones, and developed ones only on a roll marked
  /// “Develop again” (app.js toDevelop).
  List<Frame> toDevelop(Roll r) {
    final s = of(r);
    return r.usable.where((f) => s.contains(f.name) && (!f.developed || redo.contains(r.number))).toList();
  }

  /// A roll is "developed again" exactly while a developed frame of it is chosen (app.js syncRedo).
  void _syncRedo(Roll r) {
    final s = of(r);
    if (r.usable.any((f) => f.developed && s.contains(f.name))) {
      redo.add(r.number);
    } else {
      redo.remove(r.number);
    }
  }

  /// Chooses or unchooses one frame (a developed one too: it is then developed again).
  void toggleFrame(Roll r, String name) {
    if (!canDevelop(r)) return;
    final s = of(r);
    if (!s.remove(name)) s.add(name);
    _syncRedo(r);
  }

  /// The roll's check: all usable frames, or none (app.js toggle-roll).
  void toggleRoll(Roll r) {
    if (!canDevelop(r)) return;
    final s = of(r);
    if (redo.contains(r.number) && s.isNotEmpty) {
      redo.remove(r.number);
      frames[r.number] = {};
      return;
    }
    frames[r.number] = s.length == r.usable.length ? {} : {for (final f in r.usable) f.name};
    _syncRedo(r);
  }

  /// “All” / “Not developed” / “None” in an open roll.
  void selectFrames(Roll r, {required bool all, bool onlyNew = false}) {
    if (!canDevelop(r)) return;
    frames[r.number] = !all ? {} : {for (final f in (onlyNew ? r.undeveloped : r.usable)) f.name};
    _syncRedo(r);
  }

  /// “Select all”: every roll's undeveloped frames (all frames on rolls marked “Develop again”).
  void selectAll(List<Roll> rolls) {
    for (final r in rolls) {
      if (canDevelop(r)) frames[r.number] = {for (final f in (redo.contains(r.number) ? r.usable : r.undeveloped)) f.name};
    }
  }

  /// “Clear”
  void clear() => frames.clear();

  /// “Develop again” on frames (or a roll's developed frames).
  void developAgain(Roll r, Iterable<String> names) {
    if (!canDevelop(r)) return;
    redo.add(r.number);
    of(r).addAll(names);
  }

  /// A frame's own correction (0 if none).
  double frameEv(Roll r, String name) => ev[r.number]?[name] ?? 0;

  /// How many frames of the roll have a correction.
  int corrected(Roll r) => ev[r.number]?.values.where((v) => v != 0).length ?? 0;

  /// The EV stepper on the focused frame: ±0.3, rounded to 0.1, within ±3. What is chosen does not change.
  void stepEv(Roll r, String name, double delta) {
    if (!canDevelop(r) || !r.usable.any((f) => f.name == name)) return;
    final v = ((((frameEv(r, name)) + delta) * 10).round() / 10).clamp(-3.0, 3.0);
    final m = ev.putIfAbsent(r.number, () => <String, double>{});
    if (v == 0) {
      m.remove(name);
    } else {
      m[name] = v;
    }
    if (m.isEmpty) ev.remove(r.number);
  }


  /// A frame was developed: its correction is used up.
  void clearEv(int roll, String name) {
    final m = ev[roll];
    m?.remove(name);
    if (m != null && m.isEmpty) ev.remove(roll);
  }

  /// The rolls the list shows, by the two switches (app.js rollsScreen).
  List<Roll> shown(List<Roll> rolls) => rolls.where((r) {
        final at = switch (place) {
          RollPlace.all => true,
          RollPlace.card => r.onCard,
          RollPlace.phone => !r.onCard || r.keptRoll,
        };
        if (!at) return false;
        return switch (filter) {
          RollFilter.all => true,
          RollFilter.todo => r.undeveloped.isNotEmpty,
          RollFilter.developed => r.usable.isNotEmpty && r.undeveloped.isEmpty,
        };
      }).toList();

  /// What is chosen: rolls, photos and how many will be developed (the dock: “2 rolls · 14 photos”).
  ({List<Roll> rolls, int photos, int todo}) chosen(List<Roll> all) {
    final list = all.where((r) => of(r).isNotEmpty && canDevelop(r)).toList();
    return (
      rolls: list,
      photos: list.fold(0, (a, r) => a + of(r).length),
      todo: list.fold(0, (a, r) => a + toDevelop(r).length),
    );
  }

  /// The develop jobs for what is chosen (app.js startDeveloping); rolls with nothing to develop drop out.
  /// Forced rolls are cleared from the selection, as the window does once it starts.
  List<DevelopJob> takeJobs(List<Roll> all) {
    final jobs = <DevelopJob>[];
    for (final r in chosen(all).rolls) {
      if (toDevelop(r).isEmpty) continue;
      final only = {...of(r)};
      jobs.add(DevelopJob(
          roll: r,
          only: only,
          film: film[r.number],
          frameEv: {for (final n in only) if (frameEv(r, n) != 0) n: frameEv(r, n)},
          force: redo.contains(r.number)));
    }
    for (final j in jobs) {
      if (j.force) {
        redo.remove(j.roll.number);
        frames[j.roll.number] = {};
      }
    }
    return jobs;
  }
}
