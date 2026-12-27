// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What is chosen to develop, as the desktop window keeps it (gui/app.js): frames per roll, each frame's EV,
// the rolls marked “Develop again”, and the list's two switches. Plain state; the controller notifies.
import '../storage/storage_tree.dart';
import 'develop_queue.dart';
import 'look.dart';
import 'models.dart';
import 'print_dirs.dart';

/// “To develop / All / Developed”
enum RollFilter { todo, all, developed }

/// “On the card / On the computer (here: On the phone) / All”
enum RollPlace { card, phone, all }

class Selection {
  /// Roll's key (its folder, [Roll.key]) -> chosen frame names. Not its number: two rolls can have one (the
  /// camera counts from 001 again on a new card).
  final Map<String, Set<String>> frames = {};

  /// Roll's key -> frame name -> stops brighter (+) or darker (−), in thirds and halves of a stop (kept in
  /// sixths), -3..3: each frame's own correction (there is no global exposure). Frames without one are
  /// absent.
  final Map<String, Map<String, double>> ev = {};

  /// Roll's key -> the whole roll's correction, in the same steps, -3..3; added to each frame's own (roll
  /// +1 and frame −½ develop at +½). Rolls without one are absent.
  final Map<String, double> rollEv = {};

  /// Rolls developed again (their keys), as [again] says.
  final Set<String> redo = {};

  /// Where frames already developed as the film go when they are developed again: into a new version, or in place
  /// of the old prints. For the next run only: after it, a new version again.
  PrintMode again = PrintMode.newVersion;

  /// Roll's key -> another film to develop it as (develop.py --film); the roll's own film if absent.
  final Map<String, String> film = {};

  /// [Roll.lookKey] -> the filter and the paper chosen for it, for all of it or frame by frame. They outlive the source and
  /// the app ([LookStore]), and a change of the film: what does not suit it is not used ([FilmCatalog.chosen]).
  final Map<String, RollLook> looks = {};

  RollLook look(Roll r) => looks.putIfAbsent(r.lookKey, RollLook.new);

  RollFilter filter = RollFilter.todo;
  RollPlace place = RollPlace.all;

  Set<String> of(Roll r) => frames.putIfAbsent(r.key, () => <String>{});

  /// A roll can be developed only as a film the darkroom knows.
  static bool developable(Roll r) => r.known && !r.broken;

  /// A roll can be developed: as its own film, or as another film chosen for it ([film]).
  bool canDevelop(Roll r) => !r.broken && (r.known || film.containsKey(r.key));

  /// The film key the roll will be developed as.
  String filmOf(Roll r) => film[r.key] ?? r.film;

  /// After a fresh scan: only the roll on the enlarger is chosen ([onEnlarger]: the newest with something to
  /// develop), not every new roll on the card; “To develop”, or “All” when there is nothing new (app.js setData). The
  /// filters and papers chosen before stay.
  void reset(List<Roll> rolls) {
    frames.clear();
    ev.clear();
    rollEv.clear();
    redo.clear();
    film.clear();
    again = PrintMode.newVersion;
    chooseOnly(onEnlarger(rolls));
    filter = rolls.any((r) => r.undeveloped.isNotEmpty) ? RollFilter.todo : RollFilter.all;
  }

  /// The roll a fresh scan puts on the enlarger: the newest with something to develop (of two with one number,
  /// the later one), else none.
  static Roll? onEnlarger(List<Roll> rolls) {
    final todo = rolls.where((r) => r.undeveloped.isNotEmpty && !r.broken).toList()
      ..sort((a, b) {
        final c = b.number.compareTo(a.number);
        return c != 0 ? c : b.loaded.compareTo(a.loaded);
      });
    return todo.isEmpty ? null : todo.first;
  }

  /// What is chosen follows the roll on the enlarger while one roll or none is chosen (app.js followsCur); with
  /// two rolls or more chosen by hand the choice is the user's and stays as it is.
  bool get followsEnlarger => frames.values.where((s) => s.isNotEmpty).length <= 1;

  /// [r] alone chosen, with its frames not yet developed (none if it has nothing to develop) (app.js
  /// autoSelection).
  void chooseOnly(Roll? r) {
    frames.clear();
    redo.clear();
    if (r != null && canDevelop(r) && r.undeveloped.isNotEmpty) frames[r.key] = {for (final f in r.undeveloped) f.name};
  }

  /// [r] put on the enlarger: it is the one chosen, unless two rolls or more are chosen ([followsEnlarger]).
  void follow(Roll? r) {
    if (followsEnlarger) chooseOnly(r);
  }

  /// After a rescan of the same source: what was chosen stays, frames that are gone drop out.
  void keep(List<Roll> rolls) {
    for (final r in rolls) {
      final names = {for (final f in r.usable) f.name};
      // a developed frame chosen on a roll not being redone was developed by the last run: no longer chosen
      final done = {for (final f in r.usable) if (f.developed) f.name};
      final again = redo.contains(r.key);
      frames[r.key] = of(r).where((n) => names.contains(n) && (again || !done.contains(n))).toSet();
    }
  }

  /// The chosen frames that will be developed: new ones, and developed ones only on a roll marked
  /// “Develop again” (app.js toDevelop).
  List<Frame> toDevelop(Roll r) {
    final s = of(r);
    return r.usable.where((f) => s.contains(f.name) && (!f.developed || redo.contains(r.key))).toList();
  }

  /// A roll is "developed again" exactly while a developed frame of it is chosen (app.js syncRedo).
  void _syncRedo(Roll r) {
    final s = of(r);
    if (r.usable.any((f) => f.developed && s.contains(f.name))) {
      redo.add(r.key);
    } else {
      redo.remove(r.key);
    }
  }

  /// [r]'s frames are shown as another film's, through another filter or on another paper now (app.js afterDevAs). Frames
  /// chosen to be developed for the first time are done with when they have a print so already. With nothing chosen, the
  /// frames developed before but not so are; on a roll never developed, all of them.
  void filmChanged(Roll r) {
    final s = of(r);
    if (!redo.contains(r.key)) s.removeAll([for (final f in r.usable) if (f.developed) f.name]);
    if (s.isEmpty && canDevelop(r)) s.addAll([for (final f in r.undeveloped) if (r.untouched || r.printed(f)) f.name]);
    _syncRedo(r);
  }

  /// The frames [changed] of [r] have another filter or paper now (looks_ui.js afterLooks): one with no print so is chosen,
  /// one that has it is done with, unless the roll is developed again. [ticks]: what was chosen before, when the change is
  /// taken back.
  void lookChanged(Roll r, Set<String> changed, {Set<String>? ticks}) {
    if (changed.isEmpty || !canDevelop(r)) return;
    if (ticks == null && changed.length == r.usable.length) {
      filmChanged(r);
      return;
    }
    final s = of(r), again = redo.contains(r.key);
    for (final f in r.usable) {
      if (!changed.contains(f.name)) continue;
      if (ticks == null ? !f.developed : ticks.contains(f.name)) {
        s.add(f.name);
      } else if (ticks != null || !again) {
        s.remove(f.name);
      }
    }
    _syncRedo(r);
  }

  /// [name] once more after it did not come out, as it was asked for ([mode]).
  void retry(Roll r, String name, PrintMode mode) {
    of(r).add(name);
    _syncRedo(r);
    if (mode == PrintMode.replace) again = mode;
  }

  /// The frames that will be developed again: chosen, and already developed as the film.
  List<Frame> toDevelopAgain(Roll r) => toDevelop(r).where(r.hasOwnPrint).toList();

  /// The folders new versions of what is chosen on [r] go to ([PrintMode.newVersion]), by their own names: one, or one for
  /// each filter and paper among the frames developed again.
  Set<String> newVersionsOf(Roll r) {
    final byTag = <String, List<String>>{};
    for (final f in toDevelop(r)) {
      byTag.putIfAbsent(r.tagOf(f.name), () => []).add(f.name);
    }
    final again = {for (final f in toDevelopAgain(r)) r.tagOf(f.name)};
    return {
      for (final MapEntry(key: tag, value: names) in byTag.entries)
        if (again.contains(tag)) TreePath.name(planPrints(r.dirName, tag, r.prints, names, mode: PrintMode.newVersion).values.first),
    };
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
    if (redo.contains(r.key) && s.isNotEmpty) {
      redo.remove(r.key);
      frames[r.key] = {};
      return;
    }
    frames[r.key] = s.length == r.usable.length ? {} : {for (final f in r.usable) f.name};
    _syncRedo(r);
  }

  /// “All” / “Not developed” / “None” in an open roll.
  void selectFrames(Roll r, {required bool all, bool onlyNew = false}) {
    if (!canDevelop(r)) return;
    frames[r.key] = !all ? {} : {for (final f in (onlyNew ? r.undeveloped : r.usable)) f.name};
    _syncRedo(r);
  }

  /// “Select all”: every roll's undeveloped frames (all frames on rolls marked “Develop again”).
  void selectAll(List<Roll> rolls) {
    for (final r in rolls) {
      if (canDevelop(r)) frames[r.key] = {for (final f in (redo.contains(r.key) ? r.usable : r.undeveloped)) f.name};
    }
  }

  /// “Clear” / “Select none”
  void clear() {
    frames.clear();
    redo.clear();
  }

  /// “Develop again” on frames (or a roll's developed frames).
  void developAgain(Roll r, Iterable<String> names) {
    if (!canDevelop(r)) return;
    redo.add(r.key);
    of(r).addAll(names);
  }

  /// A frame's own correction (0 if none).
  double frameEv(Roll r, String name) => ev[r.key]?[name] ?? 0;

  /// How many frames of the roll have a correction.
  int corrected(Roll r) => ev[r.key]?.values.where((v) => v != 0).length ?? 0;

  /// A step of exposure in sixths of a stop (thirds and halves both land on it), within ±3.
  static double snapEv(double v) => ((v * 6).round() / 6).clamp(-3.0, 3.0);

  /// The EV stepper on the focused frame: [delta] stops (a third, a half), within ±3. What is chosen does
  /// not change.
  void stepEv(Roll r, String name, double delta) {
    if (!canDevelop(r) || !r.usable.any((f) => f.name == name)) return;
    final v = snapEv(frameEv(r, name) + delta);
    final m = ev.putIfAbsent(r.key, () => <String, double>{});
    if (v == 0) {
      m.remove(name);
    } else {
      m[name] = v;
    }
    if (m.isEmpty) ev.remove(r.key);
  }

  /// The whole roll's correction (0 if none).
  double rollEvOf(Roll r) => rollEv[r.key] ?? 0;

  /// “The whole roll” stepper: [delta] stops for every frame of the roll, on top of each frame's own.
  void stepRollEv(Roll r, double delta) {
    if (!canDevelop(r)) return;
    final v = snapEv(rollEvOf(r) + delta);
    if (v == 0) {
      rollEv.remove(r.key);
    } else {
      rollEv[r.key] = v;
    }
  }

  /// What a frame is developed with: the roll's correction and its own, added.
  double totalEv(Roll r, String name) => rollEvOf(r) + frameEv(r, name);

  /// A frame was developed: its correction is used up.
  void clearEv(String roll, String name) {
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
  /// Rolls developed again are cleared from the selection, as the window does once it starts.
  List<DevelopJob> takeJobs(List<Roll> all) {
    final jobs = <DevelopJob>[];
    for (final r in chosen(all).rolls) {
      if (toDevelop(r).isEmpty) continue;
      final only = {...of(r)};
      jobs.add(DevelopJob(
          roll: r,
          only: only,
          film: film[r.key],
          look: look(r).copy(),
          frameEv: {for (final n in only) if (totalEv(r, n) != 0) n: totalEv(r, n)},
          mode: redo.contains(r.key) ? again : PrintMode.skip));
    }
    for (final j in jobs) {
      if (j.mode != PrintMode.skip) {
        redo.remove(j.roll.key);
        frames[j.roll.key] = {};
      }
    }
    if (jobs.isNotEmpty) again = PrintMode.newVersion;
    return jobs;
  }
}
