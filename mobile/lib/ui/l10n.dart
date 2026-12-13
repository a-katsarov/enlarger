// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The app's language: English, or Bulgarian when chosen or when the phone speaks it. The words are in
// lib/l10n/app_*.arb (gen-l10n); here the language is worked out, and what the domain reports as codes
// (errors, a film's kind, a roll's places, a develop run's notes) is put in words.
import 'package:material_ui/material_ui.dart';

import '../domain/develop_queue.dart';
import '../domain/enlarger_controller.dart';
import '../domain/films.dart';
import '../domain/models.dart';
import '../l10n/app_localizations.dart';

export '../l10n/app_localizations.dart';

extension L10nOf on BuildContext {
  /// The app's words in the language shown.
  AppLocalizations get l10n => AppLocalizations.of(this);
}

/// The languages the app speaks; English first (the fallback).
const supportedLocales = [Locale('en'), Locale('bg')];

/// The language chosen in the settings as a locale: null for 'system' (the phone's).
Locale? localeOfSetting(String language) => switch (language) {
      'en' => const Locale('en'),
      'bg' => const Locale('bg'),
      _ => null,
    };

/// The language to show for the phone's [preferred] locales (or the one chosen, which the app passes as
/// the only one): Bulgarian if the first is Bulgarian, English otherwise.
Locale resolveLocale(List<Locale>? preferred) =>
    preferred != null && preferred.isNotEmpty && preferred.first.languageCode == 'bg' ? const Locale('bg') : const Locale('en');

/// The settings' language choices, each language named in its own language.
List<(String, String)> languageChoices(AppLocalizations l) => [('system', l.languageSystem), ('bg', 'Български'), ('en', 'English')];

/// Why a source could not be opened.
String sourceErrorText(AppLocalizations l, SourceError e) => switch (e) {
      SourceError.pickedNoDcim => l.errorPickedNoDcim,
      SourceError.noDcim => l.errorNoDcim,
      SourceError.noKept => l.errorNoKept,
      SourceError.unreadable => l.errorUnreadable,
      SourceError.unreadableAgain => l.errorUnreadableAgain,
      SourceError.cameraRefused => l.errorCameraRefused,
    };

/// The open source's name: the card's, the camera's, or “On the phone”.
String sourceName(AppLocalizations l, EnlargerController c) {
  final scan = c.scan;
  if (scan == null) return '';
  if (scan.source == ScanSource.library) return l.onThePhone;
  return cardName(l, scan.name);
}

/// A card's name, or “Card” when the system gave none.
String cardName(AppLocalizations l, String name) => name.isEmpty ? l.cardName : name;

/// The kind of film: B&W, cross, slide, negative.
String filmKind(AppLocalizations l, Film f) => switch (f.kind) {
      FilmKind.mono => l.kindMono,
      FilmKind.cross => l.kindCross,
      FilmKind.slide => l.kindSlide,
      FilmKind.negative => l.kindNegative,
    };

/// A roll's place label: Card, Developed 3/12, RAW copy.
String placeLabel(AppLocalizations l, PlaceTag t) => switch (t.kind) {
      PlaceKind.card => l.placeCard,
      PlaceKind.developed => t.partial ? l.placeDevelopedPart(t.count, t.of) : l.placeDeveloped,
      PlaceKind.rawCopy => t.partial ? l.placeRawCopyPart(t.count, t.of) : l.placeRawCopy,
    };

/// The tray's print sizes ('s', 'm', 'l').
String thumbSizeLabel(AppLocalizations l, String key) => switch (key) {
      'm' => l.sizeMedium,
      'l' => l.sizeLarge,
      _ => l.sizeSmall,
    };

/// A develop run's note, as develop.py's info lines.
String developInfoText(AppLocalizations l, DevelopInfo i) => switch (i.kind) {
      DevelopInfoKind.brokenLog => l.infoBrokenLog(i.rollLabel),
      DevelopInfoKind.unknownFilm => l.infoUnknownFilm(i.rollLabel, i.film),
      DevelopInfoKind.jpegOnly => l.infoNoRaw(i.frameNo, l.shotAsJpeg, i.name),
      DevelopInfoKind.rawMissing => l.infoNoRaw(i.frameNo, l.rawNotOnCard, i.name),
      DevelopInfoKind.logNotCopied => l.infoLogNotCopied(i.rollLabel, i.detail),
      DevelopInfoKind.frameFailed => l.frameError(i.frameNo, i.detail),
      DevelopInfoKind.error => l.errorDetail(i.detail),
    };
