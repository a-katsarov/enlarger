// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the UI shows: the rolls (on the card and in the phone's library), their frames and where each is.
// The same data gui_api.scan gives the desktop window.
import '../storage/storage_tree.dart';
import 'films.dart';
import 'print_dirs.dart';

/// A file the domain points at: on the card (a path in the card's tree) or a local file.
sealed class FileRef {
  const FileRef();

  /// A path to show or compare by.
  String get path;
}

/// A file on the card, as a path relative to the card's root ('DCIM/100CANON/IMG_8893.CR2').
final class CardFile extends FileRef {
  @override
  final String path;
  const CardFile(this.path);

  @override
  bool operator ==(Object other) => other is CardFile && other.path == path;
  @override
  int get hashCode => Object.hash('card', path);
  @override
  String toString() => 'card:$path';
}

/// A local file (absolute path): a RAW copy in the library, a print.
final class LocalFile extends FileRef {
  @override
  final String path;
  const LocalFile(this.path);

  @override
  bool operator ==(Object other) => other is LocalFile && other.path == path;
  @override
  int get hashCode => Object.hash('local', path);
  @override
  String toString() => 'local:$path';
}

/// Whether a frame can be developed.
enum FrameState {
  /// The RAW is there (on the card or copied to the phone).
  ok,

  /// Shot as JPEG: there is no RAW (shown as “shot as JPEG, no RAW”).
  jpeg,

  /// The RAW is not on the card (deleted in the camera) and not copied (shown as “the RAW file is not on the card”).
  missing,
}

class Frame {
  /// The frame's number on the roll (1..exposures).
  final int no;

  /// The RAW's name without suffix ('IMG_8893'); the print is named after it ('IMG_8893.jpg').
  final String name;

  /// What to read for thumbnails, previews and developing: the RAW copy on the phone if there is one,
  /// else the RAW on the card (gui_api's 'cr2').
  final FileRef read;

  /// The RAW where the roll's log names it: on the card, or in the library's RAW/ for a roll read from
  /// the library (gui_api's 'card').
  final FileRef source;

  /// "2026-12-05 18:17:06", from the log.
  final String when;

  /// "5.6", or ''.
  final String fstop;

  final FrameState state;

  /// Where the print is (or will be), as the film the roll is shown as ([Roll.shownAs]):
  /// NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-portra400/IMG_8893.jpg in the library.
  final String jpgPath;

  /// The print is there.
  final bool developed;

  /// The RAW has a copy on the phone (NNN-YYYY-MM-DD/RAW/).
  final bool kept;

  const Frame({
    required this.no,
    required this.name,
    required this.read,
    required this.source,
    required this.when,
    required this.fstop,
    required this.state,
    required this.jpgPath,
    required this.developed,
    required this.kept,
  });

  Frame withPrint(String jpgPath, {required bool developed}) => Frame(
        no: no,
        name: name,
        read: read,
        source: source,
        when: when,
        fstop: fstop,
        state: state,
        jpgPath: jpgPath,
        developed: developed,
        kept: kept,
      );

  /// Can be developed (app.js usable).
  bool get usable => state == FrameState.ok;

  /// "18:17" from [when].
  String get time {
    final parts = when.split(' ');
    final t = parts.length > 1 ? parts[1] : '';
    return t.length > 5 ? t.substring(0, 5) : t;
  }
}

/// Where a roll was read from.
enum RollOrigin {
  /// Its log is on the card.
  card,

  /// Its log is a copy in the library's RAW/ (the roll is no longer on the card, or the library itself
  /// is being looked at).
  library,
}

class Roll {
  final int number;

  /// The film key from the log ('portra800').
  final String film;

  /// The darkroom knows this film; an unknown one cannot be developed as itself.
  final bool known;
  final int exposures;

  /// "2026-12-05 18:16:26"
  final String loaded;
  final bool rewound;

  /// Its log lost the header and frames: nothing to develop, it can only be deleted from the card.
  final bool broken;

  /// The camera's "rewound … after N of M frames" line.
  final String note;

  /// NNN-YYYY-MM-DD; for a [rawless] roll the folder of the one version of its prints it is, as a path in the
  /// library: NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-portra400.
  final String dirName;

  /// The roll's folder in the library.
  final String dirPath;

  /// Bytes of the RAWs on the card.
  final int bytes;
  final List<Frame> frames;

  /// The roll is on the card being looked at.
  final bool onCard;
  final RollOrigin origin;

  /// The roll's folder has RAW copies (NNN-YYYY-MM-DD/RAW/).
  final bool keptRoll;

  /// The log files the roll was read from (paths in the card's or the library's tree).
  final List<String> logs;

  /// Only its prints are on the phone: no RAW copy and no log, so the roll can be looked at without the card.
  /// Its frames are the prints, looked at, never developed again; its number and date come from the
  /// folder's name, its film from the prints' EXIF description. Each version of its prints is a roll of its own.
  final bool rawless;

  /// A [rawless] roll's prints right in the roll's folder, with other versions in folders beside them.
  final bool beside;

  /// The versions of its prints, as every film it was developed as, the oldest first (none for a [rawless] one).
  final List<PrintDir> prints;

  /// The film (and filter and paper) chosen for it, as its prints' folders name it ([printTag]); null: none chosen, its
  /// own.
  final String? shownTag;

  /// The frames whose filter or paper is another than the roll's now, by their names: their [shownTag].
  final Map<String, String?> frameTags;

  /// Loaded by hand (another make's photos, no roll log): kept in the app's files, developed with the film's
  /// white balance, never rewound, put back or deleted from the card from here.
  final bool manual;

  const Roll({
    required this.number,
    required this.film,
    required this.known,
    required this.exposures,
    required this.loaded,
    required this.rewound,
    required this.broken,
    required this.note,
    required this.dirName,
    required this.dirPath,
    required this.bytes,
    required this.frames,
    required this.onCard,
    required this.origin,
    required this.keptRoll,
    this.logs = const [],
    this.rawless = false,
    this.beside = false,
    this.prints = const [],
    this.shownTag,
    this.frameTags = const {},
    this.manual = false,
  });

  /// The key its choice of filter and paper is kept by ([LookStore]): its number and when it was loaded, the same whatever
  /// folder it gets.
  String get lookKey => '$label $loaded';

  /// The roll with its frames' prints as the film, filter and paper chosen for it, [tag] ([printTag]), or for a frame,
  /// [frameTags]. With none chosen (null): each frame's newest print as the roll's own film, else the one made last as any
  /// film (gui_api.scan, app.js).
  Roll shownAs(String? tag, [Map<String, String?> frameTags = const {}]) => rawless
      ? this
      : Roll(
          number: number,
          film: film,
          known: known,
          exposures: exposures,
          loaded: loaded,
          rewound: rewound,
          broken: broken,
          note: note,
          dirName: dirName,
          dirPath: dirPath,
          bytes: bytes,
          frames: [for (final f in frames) _shownAs(f, frameTags.containsKey(f.name) ? frameTags[f.name] : tag)],
          onCard: onCard,
          origin: origin,
          keptRoll: keptRoll,
          logs: logs,
          prints: prints,
          shownTag: tag,
          frameTags: frameTags,
          manual: manual,
        );

  Frame _shownAs(Frame f, String? tag) {
    final at = framePrint(prints, tag ?? film, f.name, anyFilm: tag == null);
    final dir = at ?? TreePath.join(dirName, printDirName(dirName, tag ?? film, 1));
    return f.withPrint('$dirPath${dir.substring(dirName.length)}/${f.name}.jpg', developed: at != null);
  }

  /// What the print of frame [name] is developed as, as its folder names it.
  String tagOf(String name) => (frameTags.containsKey(name) ? frameTags[name] : shownTag) ?? film;

  /// [f] has a print as the very film, filter and paper it will be developed as (not only as others).
  bool hasOwnPrint(Frame f) => framePrint(prints, tagOf(f.name), f.name) != null;

  /// [f] has a print, as any film.
  bool printed(Frame f) => rawless ? f.developed : prints.any((v) => v.has(f.name));

  /// Its prints on the phone, of every version.
  int get printCount => rawless ? developedCount : prints.fold(0, (a, v) => a + v.prints.length);

  /// The folder the prints shown are in: their version's, or the roll's when they are in more than one.
  String get printsDir {
    final dirs = {for (final f in frames) if (f.developed) TreePath.parent(f.jpgPath)};
    return dirs.length == 1 && dirs.single.startsWith(dirPath) ? '$dirName${dirs.single.substring(dirPath.length)}' : dirName;
  }

  /// "001"
  String get label => number.toString().padLeft(3, '0');

  /// What tells it from every other roll: its folder ([dirName]). Not its number: the camera counts from 001 again
  /// on a new card, so two rolls can have one.
  String get key => dirName;

  /// The frames that can be developed.
  List<Frame> get usable => frames.where((f) => f.usable).toList();

  /// Usable frames without a print yet.
  List<Frame> get undeveloped => frames.where((f) => f.usable && !f.developed).toList();

  int get developedCount => frames.where((f) => f.developed).length;
  int get keptCount => frames.where((f) => f.kept).length;

  /// No frame developed yet: a roll never put through the enlarger. Only such a roll is chosen by itself.
  bool get untouched => !usable.any((f) => f.developed || printed(f));

  /// Every usable frame has its print.
  bool get fullyDeveloped => usable.isNotEmpty && undeveloped.isEmpty;

  /// Still in the camera (M-Film's Realistic mode): can be rewound, cannot be deleted.
  bool get inCamera => onCard && !rewound && !broken;

  /// The camera is done with it: it can be deleted from the card.
  bool get canDeleteFromCard => onCard && (rewound || broken) && !manual;

  /// Its RAWs can be copied to the phone without developing (the arrow beside the trash).
  bool get canKeep => onCard && !broken && !manual && usable.any((f) => !f.kept);

  /// It has something on the phone to take away (“Delete from the computer…”).
  bool get hasLocal => printCount > 0 || frames.any((f) => f.usable && f.kept);

  /// Where the roll is, as the window's labels by its number: Card, Developed (x/y), RAW copy (x/y).
  List<PlaceTag> get places {
    final t = <PlaceTag>[];
    if (onCard) t.add(const PlaceTag(PlaceKind.card, 0, 0));
    final u = usable.length, prints = developedCount, kept = keptCount, n = frames.length;
    if (prints > 0) t.add(PlaceTag(PlaceKind.developed, prints, u));
    if (kept > 0) t.add(PlaceTag(PlaceKind.rawCopy, kept, n));
    return t;
  }
}

enum PlaceKind { card, developed, rawCopy }

/// One of a roll's place labels. [count] of [of] (both 0 for the card).
class PlaceTag {
  final PlaceKind kind;
  final int count;
  final int of;
  const PlaceTag(this.kind, this.count, this.of);

  /// Not all of the roll's frames (the label then carries count/of: “Developed 3/12”).
  bool get partial => kind != PlaceKind.card && count < of;
}

/// What is being looked at.
enum ScanSource {
  /// A card (a tree with DCIM).
  card,

  /// The library's RAW copies, without the card (“The rolls on the computer”, here on the phone).
  library,
}

class ScanResult {
  final FilmCatalog films;
  final ScanSource source;

  /// The card's name to show; empty for the library (the UI names it).
  final String name;

  /// The tree's id (the card's SAF tree URI, or a folder path).
  final String sourceId;
  final List<Roll> rolls;

  /// Free space where the prints go, if known.
  final int? freeBytes;

  /// RAW photos on the card that no roll's log names and no roll loaded by hand holds (other makes'):
  /// paths in the card's tree, with their size and time.
  final List<UnrolledPhoto> unrolled;

  /// Where the prints go, to show (“Photos go to”).
  final String outPath;

  const ScanResult({
    required this.films,
    required this.source,
    required this.name,
    required this.sourceId,
    required this.rolls,
    required this.outPath,
    this.freeBytes,
    this.unrolled = const [],
  });

  String get mfilmVersion => films.mfilmVersion;

  /// The rolls, newest on top (as the window sorts them); of two with one number (a new card counts from 001
  /// again), the later one.
  List<Roll> get newestFirst => [...rolls]
    ..sort((a, b) {
      final c = b.number.compareTo(a.number);
      return c != 0 ? c : b.loaded.compareTo(a.loaded);
    });

  /// Both card rolls and rolls only on the phone are there: the “On the card / On the computer / All”
  /// switch makes sense.
  bool get hasBothPlaces => source == ScanSource.card && rolls.any((r) => !r.onCard || r.keptRoll);

  /// The same with other [rolls] (their prints shown as other films).
  ScanResult withRolls(List<Roll> rolls) => ScanResult(
        films: films,
        source: source,
        name: name,
        sourceId: sourceId,
        rolls: rolls,
        outPath: outPath,
        freeBytes: freeBytes,
        unrolled: unrolled,
      );

  int get photoCount => rolls.fold(0, (a, r) => a + r.frames.length);
  int get undevelopedCount => rolls.fold(0, (a, r) => a + r.undeveloped.length);
  int get rawBytes => rolls.fold(0, (a, r) => a + r.bytes);
}

/// A RAW photo on the card without a roll (desktop/sources.py unrolled).
class UnrolledPhoto {
  final String path;
  final int size;
  final DateTime? modified;
  const UnrolledPhoto(this.path, this.size, this.modified);

  String get name => path.split('/').last;
}

/// Why a source could not be read.
class ScanException implements Exception {
  /// 'no_dcim': not a card and no kept rolls; 'unavailable': the card cannot be read now.
  final String code;
  final String? detail;
  const ScanException(this.code, [this.detail]);

  @override
  String toString() => 'ScanException($code${detail != null ? ': $detail' : ''})';
}
