import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_bg.dart';
import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('bg'),
    Locale('en'),
  ];

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get more;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @yes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get yes;

  /// No description provided for @no.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get no;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// A roll by its number ('009').
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}'**
  String roll(String roll);

  /// No description provided for @rollCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 roll} other{{count} rolls}}'**
  String rollCount(int count);

  /// No description provided for @photoCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo} other{{count} photos}}'**
  String photoCount(int count);

  /// No description provided for @busy.
  ///
  /// In en, this message translates to:
  /// **'Not while developing or copying.'**
  String get busy;

  /// No description provided for @onThePhone.
  ///
  /// In en, this message translates to:
  /// **'On the phone'**
  String get onThePhone;

  /// No description provided for @onTheCard.
  ///
  /// In en, this message translates to:
  /// **'On the card'**
  String get onTheCard;

  /// No description provided for @memoryCard.
  ///
  /// In en, this message translates to:
  /// **'Memory card'**
  String get memoryCard;

  /// A card the system gave no name.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get cardName;

  /// No description provided for @rawCopies.
  ///
  /// In en, this message translates to:
  /// **'The RAW file copies'**
  String get rawCopies;

  /// No description provided for @rollsOnPhone.
  ///
  /// In en, this message translates to:
  /// **'The rolls on the phone'**
  String get rollsOnPhone;

  /// No description provided for @freeSpace.
  ///
  /// In en, this message translates to:
  /// **'{size} free'**
  String freeSpace(String size);

  /// No description provided for @photosGoTo.
  ///
  /// In en, this message translates to:
  /// **'Photos go to'**
  String get photosGoTo;

  /// No description provided for @photosGoToPath.
  ///
  /// In en, this message translates to:
  /// **'Photos go to {path}'**
  String photosGoToPath(String path);

  /// No description provided for @photosGoToGallery.
  ///
  /// In en, this message translates to:
  /// **'Photos go to the gallery, in {path}.'**
  String photosGoToGallery(String path);

  /// No description provided for @shotAsJpeg.
  ///
  /// In en, this message translates to:
  /// **'shot as JPEG, no RAW'**
  String get shotAsJpeg;

  /// No description provided for @rawNotOnCard.
  ///
  /// In en, this message translates to:
  /// **'the RAW file is not on the card'**
  String get rawNotOnCard;

  /// No description provided for @cardGoneTip.
  ///
  /// In en, this message translates to:
  /// **'The card is not in the phone'**
  String get cardGoneTip;

  /// No description provided for @cardGoneToast.
  ///
  /// In en, this message translates to:
  /// **'The card is not in the phone.'**
  String get cardGoneToast;

  /// No description provided for @cardUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The card cannot be read.'**
  String get cardUnreadable;

  /// The months' short names, in capitals, separated by single spaces.
  ///
  /// In en, this message translates to:
  /// **'JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC'**
  String get monthsShort;

  /// A roll's day: '5 DEC 2026'.
  ///
  /// In en, this message translates to:
  /// **'{day} {month} {year}'**
  String shortDate(String day, String month, String year);

  /// No description provided for @errorPickedNoDcim.
  ///
  /// In en, this message translates to:
  /// **'This folder has no DCIM: it is not a camera card.'**
  String get errorPickedNoDcim;

  /// No description provided for @errorNoDcim.
  ///
  /// In en, this message translates to:
  /// **'There is no DCIM here: it is not a camera card.'**
  String get errorNoDcim;

  /// No description provided for @errorNoKept.
  ///
  /// In en, this message translates to:
  /// **'There are no rolls on the phone yet.'**
  String get errorNoKept;

  /// No description provided for @errorUnreadable.
  ///
  /// In en, this message translates to:
  /// **'The card could not be read.'**
  String get errorUnreadable;

  /// No description provided for @errorUnreadableAgain.
  ///
  /// In en, this message translates to:
  /// **'The card could not be read again.'**
  String get errorUnreadableAgain;

  /// The header's line around M-FILM: the part before it.
  ///
  /// In en, this message translates to:
  /// **'FOR '**
  String get brandBefore;

  /// The header's line around M-FILM: the part after it.
  ///
  /// In en, this message translates to:
  /// **' ROLLS'**
  String get brandAfter;

  /// No description provided for @readCardAgain.
  ///
  /// In en, this message translates to:
  /// **'Read the card again'**
  String get readCardAgain;

  /// No description provided for @cardReadAgain.
  ///
  /// In en, this message translates to:
  /// **'The card was read again.'**
  String get cardReadAgain;

  /// After the count of rolls when the card is out: '12 rolls · no card'.
  ///
  /// In en, this message translates to:
  /// **'no card'**
  String get noCardShort;

  /// No description provided for @rawCopiesOnPhone.
  ///
  /// In en, this message translates to:
  /// **'The RAW file copies on the phone.'**
  String get rawCopiesOnPhone;

  /// No description provided for @tapToOpenCard.
  ///
  /// In en, this message translates to:
  /// **'Tap to open the card.'**
  String get tapToOpenCard;

  /// No description provided for @tapForOtherSource.
  ///
  /// In en, this message translates to:
  /// **'Tap for another source.'**
  String get tapForOtherSource;

  /// No description provided for @cardInPhoneTapOther.
  ///
  /// In en, this message translates to:
  /// **'The card is in the phone. Tap for another source.'**
  String get cardInPhoneTapOther;

  /// No description provided for @chooseCard.
  ///
  /// In en, this message translates to:
  /// **'Choose the card…'**
  String get chooseCard;

  /// No description provided for @foundIt.
  ///
  /// In en, this message translates to:
  /// **'The card is in'**
  String get foundIt;

  /// No description provided for @openingIt.
  ///
  /// In en, this message translates to:
  /// **'Reading its rolls.'**
  String get openingIt;

  /// No description provided for @theCard.
  ///
  /// In en, this message translates to:
  /// **'The card'**
  String get theCard;

  /// No description provided for @readingRolls.
  ///
  /// In en, this message translates to:
  /// **'Reading the rolls…'**
  String get readingRolls;

  /// No description provided for @whichCard.
  ///
  /// In en, this message translates to:
  /// **'Which card?'**
  String get whichCard;

  /// No description provided for @moreThanOneCard.
  ///
  /// In en, this message translates to:
  /// **'There is more than one card in the phone.'**
  String get moreThanOneCard;

  /// The drive as the system names it ('USB drive').
  ///
  /// In en, this message translates to:
  /// **'Found {drive}'**
  String foundDrive(String drive);

  /// No description provided for @aDrive.
  ///
  /// In en, this message translates to:
  /// **'a drive'**
  String get aDrive;

  /// No description provided for @needsAccess.
  ///
  /// In en, this message translates to:
  /// **'Choose the main folder of {drive} (the one with DCIM) to open it.'**
  String needsAccess(String drive);

  /// No description provided for @theCardLower.
  ///
  /// In en, this message translates to:
  /// **'the card'**
  String get theCardLower;

  /// No description provided for @chooseMainFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose the main folder…'**
  String get chooseMainFolder;

  /// No description provided for @insertCard.
  ///
  /// In en, this message translates to:
  /// **'Insert the card'**
  String get insertCard;

  /// No description provided for @cardAbsentLede.
  ///
  /// In en, this message translates to:
  /// **'The card is not in the phone. Insert it (with a USB reader) and the rolls will open by themselves.'**
  String get cardAbsentLede;

  /// No description provided for @otherCard.
  ///
  /// In en, this message translates to:
  /// **'Another card…'**
  String get otherCard;

  /// No description provided for @noCardLede.
  ///
  /// In en, this message translates to:
  /// **'Insert the card from the camera into the phone (with a USB reader), or a flash drive with a copy of the card, and choose its main folder, the one with DCIM. After that the rolls will open by themselves.'**
  String get noCardLede;

  /// No description provided for @pickerHelp.
  ///
  /// In en, this message translates to:
  /// **'Android will show a folder picker: open the card (or the flash drive) and tap “Use this folder”. The choice is remembered.'**
  String get pickerHelp;

  /// No description provided for @otherFolder.
  ///
  /// In en, this message translates to:
  /// **'Another folder…'**
  String get otherFolder;

  /// No description provided for @rolls.
  ///
  /// In en, this message translates to:
  /// **'Rolls'**
  String get rolls;

  /// The back button's tooltip on a roll's screen (phone).
  ///
  /// In en, this message translates to:
  /// **'Rolls'**
  String get rollsBack;

  /// The button that opens a roll's prints (tablet).
  ///
  /// In en, this message translates to:
  /// **'Frames'**
  String get frames;

  /// No description provided for @statRolls.
  ///
  /// In en, this message translates to:
  /// **'rolls'**
  String get statRolls;

  /// No description provided for @statPhotos.
  ///
  /// In en, this message translates to:
  /// **'photos'**
  String get statPhotos;

  /// No description provided for @statToDevelop.
  ///
  /// In en, this message translates to:
  /// **'to develop'**
  String get statToDevelop;

  /// No description provided for @statRawData.
  ///
  /// In en, this message translates to:
  /// **'RAW data'**
  String get statRawData;

  /// No description provided for @toTheCard.
  ///
  /// In en, this message translates to:
  /// **'To the card {name}'**
  String toTheCard(String name);

  /// No description provided for @otherSource.
  ///
  /// In en, this message translates to:
  /// **'Change the source…'**
  String get otherSource;

  /// No description provided for @foldersLike.
  ///
  /// In en, this message translates to:
  /// **'A folder for each roll: {name}'**
  String foldersLike(String name);

  /// No description provided for @mfilmFilms.
  ///
  /// In en, this message translates to:
  /// **'M-Film films {version} · full resolution'**
  String mfilmFilms(String version);

  /// No description provided for @toDevelop.
  ///
  /// In en, this message translates to:
  /// **'To develop'**
  String get toDevelop;

  /// No description provided for @developedFilter.
  ///
  /// In en, this message translates to:
  /// **'Developed'**
  String get developedFilter;

  /// No description provided for @selectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get selectAll;

  /// No description provided for @selectNone.
  ///
  /// In en, this message translates to:
  /// **'Select none'**
  String get selectNone;

  /// No description provided for @allDeveloped.
  ///
  /// In en, this message translates to:
  /// **'Everything is developed'**
  String get allDeveloped;

  /// No description provided for @noRollsHere.
  ///
  /// In en, this message translates to:
  /// **'No rolls here'**
  String get noRollsHere;

  /// No description provided for @seeAllHint.
  ///
  /// In en, this message translates to:
  /// **'See “All” to develop a roll again.'**
  String get seeAllHint;

  /// No description provided for @noMfilmRolls.
  ///
  /// In en, this message translates to:
  /// **'There are no M-Film rolls on the card (DCIM/*/ROLL_nnn.TXT).'**
  String get noMfilmRolls;

  /// No description provided for @cardInPhoneToCard.
  ///
  /// In en, this message translates to:
  /// **'The card is in the phone: “To the card” opens it.'**
  String get cardInPhoneToCard;

  /// No description provided for @copyingRawProgress.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: copying the RAW files, {done} of {total}…'**
  String copyingRawProgress(String roll, int done, int total);

  /// No description provided for @toDevelopCount.
  ///
  /// In en, this message translates to:
  /// **'{count} to develop'**
  String toDevelopCount(int count);

  /// No description provided for @toDevelopAndDeveloped.
  ///
  /// In en, this message translates to:
  /// **'{count} to develop, {done} already developed'**
  String toDevelopAndDeveloped(int count, int done);

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @developEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Develop…'**
  String get developEllipsis;

  /// No description provided for @framesOf.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} frames'**
  String framesOf(int count, int total);

  /// No description provided for @kindMono.
  ///
  /// In en, this message translates to:
  /// **'B&W'**
  String get kindMono;

  /// No description provided for @kindCross.
  ///
  /// In en, this message translates to:
  /// **'cross'**
  String get kindCross;

  /// No description provided for @kindSlide.
  ///
  /// In en, this message translates to:
  /// **'slide'**
  String get kindSlide;

  /// No description provided for @kindNegative.
  ///
  /// In en, this message translates to:
  /// **'negative'**
  String get kindNegative;

  /// No description provided for @rawFilesOnCard.
  ///
  /// In en, this message translates to:
  /// **'The RAW files are on the card'**
  String get rawFilesOnCard;

  /// No description provided for @developedPhotosIn.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 developed photo} other{{count} developed photos}} in {folder}'**
  String developedPhotosIn(int count, String folder);

  /// No description provided for @rawCopiedIn.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} RAW files copied to {folder}/RAW'**
  String rawCopiedIn(int count, int total, String folder);

  /// No description provided for @placeCard.
  ///
  /// In en, this message translates to:
  /// **'Card'**
  String get placeCard;

  /// No description provided for @placeDeveloped.
  ///
  /// In en, this message translates to:
  /// **'Developed'**
  String get placeDeveloped;

  /// No description provided for @placeDevelopedPart.
  ///
  /// In en, this message translates to:
  /// **'Developed {count}/{total}'**
  String placeDevelopedPart(int count, int total);

  /// No description provided for @placeRawCopy.
  ///
  /// In en, this message translates to:
  /// **'RAW copy'**
  String get placeRawCopy;

  /// No description provided for @placeRawCopyPart.
  ///
  /// In en, this message translates to:
  /// **'RAW copy {count}/{total}'**
  String placeRawCopyPart(int count, int total);

  /// No description provided for @inCameraRewind.
  ///
  /// In en, this message translates to:
  /// **'In the camera · rewind'**
  String get inCameraRewind;

  /// No description provided for @rewindTip.
  ///
  /// In en, this message translates to:
  /// **'Rewind the roll, as in the camera'**
  String get rewindTip;

  /// No description provided for @unknownFilm.
  ///
  /// In en, this message translates to:
  /// **'Unknown film'**
  String get unknownFilm;

  /// A small caption of its own above the maker and the name of a film or a paper: the profile looks similar to it.
  ///
  /// In en, this message translates to:
  /// **'similar to'**
  String get similarTo;

  /// No description provided for @likeName.
  ///
  /// In en, this message translates to:
  /// **'like {name}'**
  String likeName(String name);

  /// No description provided for @onPaperLike.
  ///
  /// In en, this message translates to:
  /// **'on a paper like {paper}'**
  String onPaperLike(String paper);

  /// No description provided for @chooseLike.
  ///
  /// In en, this message translates to:
  /// **'Choose “like {name}”'**
  String chooseLike(String name);

  /// No description provided for @developLike.
  ///
  /// In en, this message translates to:
  /// **'Develop like {film}'**
  String developLike(String film);

  /// No description provided for @makersNote.
  ///
  /// In en, this message translates to:
  /// **'Enlarger’s films and papers are its own profiles, made to look similar to the products they name. They are not copies of them. Enlarger is not affiliated with their makers, and the names are trade marks of their owners.'**
  String get makersNote;

  /// No description provided for @asFilm.
  ///
  /// In en, this message translates to:
  /// **'as {film}'**
  String asFilm(String film);

  /// No description provided for @asOtherFilmTip.
  ///
  /// In en, this message translates to:
  /// **'Developed as another film'**
  String get asOtherFilmTip;

  /// No description provided for @wholeRoll.
  ///
  /// In en, this message translates to:
  /// **'The whole roll'**
  String get wholeRoll;

  /// No description provided for @keepRawTip.
  ///
  /// In en, this message translates to:
  /// **'Keep the RAW files on the phone'**
  String get keepRawTip;

  /// No description provided for @keepRawTipPart.
  ///
  /// In en, this message translates to:
  /// **'Keep the RAW files on the phone ({count} of {total} are already there)'**
  String keepRawTipPart(int count, int total);

  /// No description provided for @deleteFromPhoneTip.
  ///
  /// In en, this message translates to:
  /// **'Delete from the phone'**
  String get deleteFromPhoneTip;

  /// No description provided for @deleteFromCardTip.
  ///
  /// In en, this message translates to:
  /// **'Delete from the card'**
  String get deleteFromCardTip;

  /// No description provided for @stillInCameraTip.
  ///
  /// In en, this message translates to:
  /// **'The roll is still in the camera: rewind it first (the “In the camera · rewind” button)'**
  String get stillInCameraTip;

  /// No description provided for @selectedOf.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} selected'**
  String selectedOf(int count, int total);

  /// No description provided for @notDeveloped.
  ///
  /// In en, this message translates to:
  /// **'Not developed'**
  String get notDeveloped;

  /// No description provided for @none.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get none;

  /// No description provided for @sizeSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get sizeSmall;

  /// No description provided for @sizeMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get sizeMedium;

  /// No description provided for @sizeLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get sizeLarge;

  /// No description provided for @selectFrame.
  ///
  /// In en, this message translates to:
  /// **'Select frame {frame}'**
  String selectFrame(int frame);

  /// Under a developed print, beside its tick.
  ///
  /// In en, this message translates to:
  /// **'developed'**
  String get developedBadge;

  /// No description provided for @frameNo.
  ///
  /// In en, this message translates to:
  /// **'Frame {frame}'**
  String frameNo(String frame);

  /// A frame's state, read out after its number: 'Frame 7, developed'.
  ///
  /// In en, this message translates to:
  /// **'developed'**
  String get frameDeveloped;

  /// No description provided for @brokenLog.
  ///
  /// In en, this message translates to:
  /// **'The roll\'s log is incomplete: it has no film and no list of frames.'**
  String get brokenLog;

  /// No description provided for @brokenRewound.
  ///
  /// In en, this message translates to:
  /// **'The camera only recorded that it was rewound after {shot} of {total} frames.'**
  String brokenRewound(String shot, String total);

  /// No description provided for @nothingToDevelopHere.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to develop.'**
  String get nothingToDevelopHere;

  /// No description provided for @evFrame.
  ///
  /// In en, this message translates to:
  /// **'Frame {frame} · EV {ev}'**
  String evFrame(String frame, String ev);

  /// No description provided for @evOff.
  ///
  /// In en, this message translates to:
  /// **'EV — choose a frame'**
  String get evOff;

  /// No description provided for @evHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a photo to correct its exposure'**
  String get evHint;

  /// No description provided for @evTip.
  ///
  /// In en, this message translates to:
  /// **'This frame\'s exposure when developed: + lighter, − darker.'**
  String get evTip;

  /// No description provided for @darker.
  ///
  /// In en, this message translates to:
  /// **'Darker'**
  String get darker;

  /// No description provided for @lighter.
  ///
  /// In en, this message translates to:
  /// **'Lighter'**
  String get lighter;

  /// No description provided for @developAgain.
  ///
  /// In en, this message translates to:
  /// **'Develop again'**
  String get developAgain;

  /// No description provided for @openFolder.
  ///
  /// In en, this message translates to:
  /// **'Open the folder'**
  String get openFolder;

  /// No description provided for @keepRawMenu.
  ///
  /// In en, this message translates to:
  /// **'Keep the RAW on the phone'**
  String get keepRawMenu;

  /// No description provided for @deleteFromPhone.
  ///
  /// In en, this message translates to:
  /// **'Delete from the phone…'**
  String get deleteFromPhone;

  /// No description provided for @rewindRoll.
  ///
  /// In en, this message translates to:
  /// **'Rewind the roll'**
  String get rewindRoll;

  /// No description provided for @developAsOther.
  ///
  /// In en, this message translates to:
  /// **'Develop as another film…'**
  String get developAsOther;

  /// No description provided for @deleteFromCard.
  ///
  /// In en, this message translates to:
  /// **'Delete from the card'**
  String get deleteFromCard;

  /// No description provided for @showPhoto.
  ///
  /// In en, this message translates to:
  /// **'Show the photo'**
  String get showPhoto;

  /// No description provided for @rollFrame.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} · frame {frame}'**
  String rollFrame(String roll, String frame);

  /// No description provided for @filmNotKnown.
  ///
  /// In en, this message translates to:
  /// **'This version does not know this roll\'s film.'**
  String get filmNotKnown;

  /// No description provided for @busyCardWrite.
  ///
  /// In en, this message translates to:
  /// **'Nothing is written to the card while developing.'**
  String get busyCardWrite;

  /// No description provided for @alreadyRewound.
  ///
  /// In en, this message translates to:
  /// **'The roll is already rewound.'**
  String get alreadyRewound;

  /// No description provided for @rewindTitle.
  ///
  /// In en, this message translates to:
  /// **'Rewind roll {roll}'**
  String rewindTitle(String roll);

  /// No description provided for @rewindExplain.
  ///
  /// In en, this message translates to:
  /// **'The same as “Rewind roll” in the camera: the roll counts as finished and the camera will not shoot on it any more. The next time it is switched on, it will wait for a new film.'**
  String get rewindExplain;

  /// No description provided for @framesShot.
  ///
  /// In en, this message translates to:
  /// **'Frames shot'**
  String get framesShot;

  /// No description provided for @shotOf.
  ///
  /// In en, this message translates to:
  /// **'{shot} of {total}'**
  String shotOf(int shot, int total);

  /// No description provided for @rewoundLine.
  ///
  /// In en, this message translates to:
  /// **'“rewound” line in the log'**
  String get rewoundLine;

  /// No description provided for @cameraNoRoll.
  ///
  /// In en, this message translates to:
  /// **'Camera: no roll loaded'**
  String get cameraNoRoll;

  /// No description provided for @unshotLost.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unshot frame is left: it will be lost} other{{count} unshot frames are left: they will be lost}}, as with a real roll.'**
  String unshotLost(int count);

  /// No description provided for @rewindFinal.
  ///
  /// In en, this message translates to:
  /// **'Rewinding cannot be undone. The photos stay on the card.'**
  String get rewindFinal;

  /// No description provided for @rewindNotDone.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} was not rewound.'**
  String rewindNotDone(String roll);

  /// No description provided for @rewindNotDoneLog.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} was not rewound: the camera counts it as rewound, but the log could not be written.'**
  String rewindNotDoneLog(String roll);

  /// No description provided for @rewound.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is rewound.'**
  String rewound(String roll);

  /// No description provided for @stillInCamera.
  ///
  /// In en, this message translates to:
  /// **'The roll is still in the camera: rewind it first.'**
  String get stillInCamera;

  /// No description provided for @busyCardDelete.
  ///
  /// In en, this message translates to:
  /// **'Nothing is deleted from the card while developing.'**
  String get busyCardDelete;

  /// No description provided for @nothingToDelete.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to delete from the card for this roll.'**
  String get nothingToDelete;

  /// No description provided for @rawFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 RAW file} other{{count} RAW files}}'**
  String rawFileCount(int count);

  /// '3', or allLower when all of them are.
  ///
  /// In en, this message translates to:
  /// **'{count} with a copy on the phone'**
  String withCopyOnPhone(String count);

  /// No description provided for @allLower.
  ///
  /// In en, this message translates to:
  /// **'all'**
  String get allLower;

  /// No description provided for @jpegBeside.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 JPEG beside the RAW file} other{{count} JPEGs beside the RAW files}}'**
  String jpegBeside(int count);

  /// No description provided for @cameraPrints.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 print by the camera} other{{count} prints by the camera}}'**
  String cameraPrints(int count);

  /// No description provided for @rollLog.
  ///
  /// In en, this message translates to:
  /// **'The roll\'s log'**
  String get rollLog;

  /// No description provided for @rollLogs.
  ///
  /// In en, this message translates to:
  /// **'The roll\'s logs'**
  String get rollLogs;

  /// No description provided for @deleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete roll {roll} from the card'**
  String deleteTitle(String roll);

  /// No description provided for @deleteBrokenIntro.
  ///
  /// In en, this message translates to:
  /// **'This roll\'s log is incomplete and it has no frames. This will be deleted from the card:'**
  String get deleteBrokenIntro;

  /// No description provided for @deleteIntro.
  ///
  /// In en, this message translates to:
  /// **'This will be deleted from the card:'**
  String get deleteIntro;

  /// No description provided for @deleteTotal.
  ///
  /// In en, this message translates to:
  /// **'Total: {count, plural, =1{1 file} other{{count} files}}, {size}. Deleting cannot be undone.'**
  String deleteTotal(int count, String size);

  /// No description provided for @undevelopedLost.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 frame is not developed yet: it will be lost.} other{{count} frames are not developed yet: they will be lost.}}'**
  String undevelopedLost(int count);

  /// No description provided for @iUnderstand.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{I understand, the frame will be lost} other{I understand, these frames will be lost}}'**
  String iUnderstand(int count);

  /// No description provided for @notDeleted.
  ///
  /// In en, this message translates to:
  /// **'The roll was not deleted.'**
  String get notDeleted;

  /// No description provided for @partlyDeleted.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is only partly deleted: {count, plural, =1{1 file stayed} other{{count} files stayed}} on the card.'**
  String partlyDeleted(String roll, int count);

  /// No description provided for @deletedFromCard.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is deleted from the card: {size} freed.'**
  String deletedFromCard(String roll, String size);

  /// No description provided for @keepCopying.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: copying the RAW files…'**
  String keepCopying(String roll);

  /// No description provided for @keepFailed.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: the RAW files were not copied.'**
  String keepFailed(String roll);

  /// No description provided for @keepStopped.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: copying stopped.'**
  String keepStopped(String roll);

  /// No description provided for @keepSomeFailed.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: {count, plural, =1{1 RAW file was not copied} other{{count} RAW files were not copied}}.'**
  String keepSomeFailed(String roll, int count);

  /// No description provided for @keepDone.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: the RAW files are on the phone ({count}).'**
  String keepDone(String roll, int count);

  /// No description provided for @trashNoteGallery.
  ///
  /// In en, this message translates to:
  /// **'The photos go to the gallery\'s trash and can be restored from there. The RAW copies are deleted for good. Nothing changes on the card.'**
  String get trashNoteGallery;

  /// No description provided for @trashNotePermanent.
  ///
  /// In en, this message translates to:
  /// **'They are deleted for good. Nothing changes on the card.'**
  String get trashNotePermanent;

  /// No description provided for @trashNoteTrash.
  ///
  /// In en, this message translates to:
  /// **'They go to the trash and can be restored from there. Nothing changes on the card.'**
  String get trashNoteTrash;

  /// No description provided for @trashTitle.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} from the phone'**
  String trashTitle(String roll);

  /// No description provided for @inFolder.
  ///
  /// In en, this message translates to:
  /// **'In {folder}:'**
  String inFolder(String folder);

  /// No description provided for @onlyRawCopies.
  ///
  /// In en, this message translates to:
  /// **'Only the RAW copies'**
  String get onlyRawCopies;

  /// No description provided for @onlyRawCopiesSub.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 RAW file} other{{count} RAW files}} and the log in RAW/. The photos stay.'**
  String onlyRawCopiesSub(int count);

  /// No description provided for @rollLeavesList.
  ///
  /// In en, this message translates to:
  /// **'The roll disappears from this list.'**
  String get rollLeavesList;

  /// No description provided for @noRawCopies.
  ///
  /// In en, this message translates to:
  /// **'There are no RAW copies.'**
  String get noRawCopies;

  /// No description provided for @rawCopyCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 RAW copy} other{{count} RAW copies}}'**
  String rawCopyCount(int count);

  /// No description provided for @photosAndRawCopies.
  ///
  /// In en, this message translates to:
  /// **'{photos} and {raw}'**
  String photosAndRawCopies(String photos, String raw);

  /// No description provided for @wholeFolder.
  ///
  /// In en, this message translates to:
  /// **'{what}: the whole folder.'**
  String wholeFolder(String what);

  /// Deleting from the phone: the prints right in the roll's folder, with other versions in folders beside them
  ///
  /// In en, this message translates to:
  /// **'{what}; the other versions in the folder stay.'**
  String onlyThisVersion(String what);

  /// No description provided for @moveToTrash.
  ///
  /// In en, this message translates to:
  /// **'Move to trash'**
  String get moveToTrash;

  /// No description provided for @trashDeclined.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} was not moved to the trash.'**
  String trashDeclined(String roll);

  /// No description provided for @rawCopiesDeleted.
  ///
  /// In en, this message translates to:
  /// **'The RAW copies of roll {roll} are deleted.'**
  String rawCopiesDeleted(String roll);

  /// No description provided for @rawCopiesTrashed.
  ///
  /// In en, this message translates to:
  /// **'The RAW copies of roll {roll} are in the trash.'**
  String rawCopiesTrashed(String roll);

  /// No description provided for @rollTrashed.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is in the trash.'**
  String rollTrashed(String roll);

  /// No description provided for @filmForRoll.
  ///
  /// In en, this message translates to:
  /// **'Film for roll {roll}'**
  String filmForRoll(String roll);

  /// No description provided for @searchFilm.
  ///
  /// In en, this message translates to:
  /// **'Search films'**
  String get searchFilm;

  /// No description provided for @rollsOwnFilm.
  ///
  /// In en, this message translates to:
  /// **'The roll\'s own film'**
  String get rollsOwnFilm;

  /// No description provided for @unknownToVersion.
  ///
  /// In en, this message translates to:
  /// **'{film} · unknown to this version'**
  String unknownToVersion(String film);

  /// No description provided for @noSuchFilm.
  ///
  /// In en, this message translates to:
  /// **'No such film.'**
  String get noSuchFilm;

  /// film: “like Kodak Portra 400”, or “as My film” for an own profile
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} will be developed {film}.'**
  String willDevelopAs(String roll, String film);

  /// The develop drawer's title.
  ///
  /// In en, this message translates to:
  /// **'Develop'**
  String get developTitle;

  /// No description provided for @savesTo.
  ///
  /// In en, this message translates to:
  /// **'Saves to'**
  String get savesTo;

  /// No description provided for @thePhoto.
  ///
  /// In en, this message translates to:
  /// **'The photo'**
  String get thePhoto;

  /// No description provided for @size.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get size;

  /// No description provided for @sizeHalfSub.
  ///
  /// In en, this message translates to:
  /// **'2592 × 1728, like the camera\'s Large'**
  String get sizeHalfSub;

  /// No description provided for @sizeFullSub.
  ///
  /// In en, this message translates to:
  /// **'5184 × 3456, every pixel of the RAW'**
  String get sizeFullSub;

  /// No description provided for @sizeFull.
  ///
  /// In en, this message translates to:
  /// **'Full'**
  String get sizeFull;

  /// No description provided for @sizeHalf.
  ///
  /// In en, this message translates to:
  /// **'Half'**
  String get sizeHalf;

  /// No description provided for @jpegQuality.
  ///
  /// In en, this message translates to:
  /// **'JPEG quality'**
  String get jpegQuality;

  /// No description provided for @jpegQualitySub.
  ///
  /// In en, this message translates to:
  /// **'Colour at full resolution (4:4:4). Above 95 the file grows and the difference hardly shows.'**
  String get jpegQualitySub;

  /// No description provided for @extras.
  ///
  /// In en, this message translates to:
  /// **'Extras'**
  String get extras;

  /// No description provided for @dust.
  ///
  /// In en, this message translates to:
  /// **'Dust and hairs'**
  String get dust;

  /// No description provided for @dustSub.
  ///
  /// In en, this message translates to:
  /// **'Specks of dust and hairs on the film, different on every frame.'**
  String get dustSub;

  /// No description provided for @border.
  ///
  /// In en, this message translates to:
  /// **'Film border'**
  String get border;

  /// No description provided for @borderSub.
  ///
  /// In en, this message translates to:
  /// **'The black edge of the film around the photo, as when scanning.'**
  String get borderSub;

  /// No description provided for @dateStamp.
  ///
  /// In en, this message translates to:
  /// **'Date stamp'**
  String get dateStamp;

  /// No description provided for @dateStampSub.
  ///
  /// In en, this message translates to:
  /// **'The date as the camera puts it on the film: small, in white with an orange glow, all white on black and white film. It turns with the frame.'**
  String get dateStampSub;

  /// No description provided for @photosToDevelop.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo} other{{count} photos}} to develop'**
  String photosToDevelop(int count);

  /// No description provided for @startDeveloping.
  ///
  /// In en, this message translates to:
  /// **'Start developing'**
  String get startDeveloping;

  /// No description provided for @nothingChosenToDevelop.
  ///
  /// In en, this message translates to:
  /// **'Nothing to develop: the chosen frames are already developed.'**
  String get nothingChosenToDevelop;

  /// No description provided for @framesCorrected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 frame} other{{count} frames}} with a correction'**
  String framesCorrected(int count);

  /// No description provided for @otherFilm.
  ///
  /// In en, this message translates to:
  /// **'Another film'**
  String get otherFilm;

  /// No description provided for @rawFilesKicker.
  ///
  /// In en, this message translates to:
  /// **'RAW files'**
  String get rawFilesKicker;

  /// No description provided for @keepCopy.
  ///
  /// In en, this message translates to:
  /// **'Keep a copy on the phone'**
  String get keepCopy;

  /// No description provided for @keepCopySub.
  ///
  /// In en, this message translates to:
  /// **'When developing, each RAW file and the roll\'s log are copied to the roll\'s folder, in RAW/ (about 25 MB per frame). The roll can then be developed again without the card, and the card can be erased without worry. Only what is developed is copied. The copies are in the app\'s storage and are deleted with it.'**
  String get keepCopySub;

  /// No description provided for @photosInGallery.
  ///
  /// In en, this message translates to:
  /// **'The photos are in the gallery, in {path}.'**
  String photosInGallery(String path);

  /// No description provided for @galleryNote.
  ///
  /// In en, this message translates to:
  /// **'They show in the phone\'s gallery. Folders like 001-2026-12-05, one for each roll.'**
  String get galleryNote;

  /// No description provided for @withoutCard.
  ///
  /// In en, this message translates to:
  /// **'Without the card'**
  String get withoutCard;

  /// No description provided for @rollsOnPhoneSub.
  ///
  /// In en, this message translates to:
  /// **'Rolls whose RAW files were copied open and develop again without the card.'**
  String get rollsOnPhoneSub;

  /// No description provided for @open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @otherCardOrDrive.
  ///
  /// In en, this message translates to:
  /// **'Another card or flash drive'**
  String get otherCardOrDrive;

  /// No description provided for @otherCardOrDriveSub.
  ///
  /// In en, this message translates to:
  /// **'Choose the card\'s main folder (the one with DCIM). A USB flash drive with a copy of the card works too. The choice is remembered and the card opens by itself whenever it is in the phone.'**
  String get otherCardOrDriveSub;

  /// No description provided for @choose.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get choose;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSub.
  ///
  /// In en, this message translates to:
  /// **'“System” follows the phone\'s language.'**
  String get languageSub;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// Written on the developer's tray.
  ///
  /// In en, this message translates to:
  /// **'DEVELOPER'**
  String get developerLabel;

  /// No description provided for @phaseStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping…'**
  String get phaseStopping;

  /// No description provided for @phaseGettingReady.
  ///
  /// In en, this message translates to:
  /// **'Getting ready'**
  String get phaseGettingReady;

  /// No description provided for @phaseDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get phaseDone;

  /// No description provided for @developing.
  ///
  /// In en, this message translates to:
  /// **'Developing'**
  String get developing;

  /// No description provided for @frameInDeveloper.
  ///
  /// In en, this message translates to:
  /// **'Frame {frame} is in the developer'**
  String frameInDeveloper(String frame);

  /// No description provided for @copyingRawFile.
  ///
  /// In en, this message translates to:
  /// **'copying the RAW file'**
  String get copyingRawFile;

  /// No description provided for @drying.
  ///
  /// In en, this message translates to:
  /// **'Drying…'**
  String get drying;

  /// No description provided for @findingFrames.
  ///
  /// In en, this message translates to:
  /// **'Finding the frames…'**
  String get findingFrames;

  /// No description provided for @statDeveloped.
  ///
  /// In en, this message translates to:
  /// **'developed'**
  String get statDeveloped;

  /// No description provided for @statLeft.
  ///
  /// In en, this message translates to:
  /// **'left'**
  String get statLeft;

  /// No description provided for @statAtATime.
  ///
  /// In en, this message translates to:
  /// **'at a time'**
  String get statAtATime;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @frameOfRoll.
  ///
  /// In en, this message translates to:
  /// **'Frame {frame} of {frames} · roll {roll} of {rolls}'**
  String frameOfRoll(int frame, int frames, int roll, int rolls);

  /// After the frame's number on the darkroom's chip: '№ 07 in the developer'.
  ///
  /// In en, this message translates to:
  /// **' in the developer'**
  String get inTheDeveloper;

  /// On the timer's dial.
  ///
  /// In en, this message translates to:
  /// **'SECONDS'**
  String get seconds;

  /// No description provided for @developingPreview.
  ///
  /// In en, this message translates to:
  /// **'Developing the preview'**
  String get developingPreview;

  /// No description provided for @failedFrames.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{FAILED FRAME} other{FAILED FRAMES}}'**
  String failedFrames(int count);

  /// No description provided for @unknownError.
  ///
  /// In en, this message translates to:
  /// **'unknown error'**
  String get unknownError;

  /// No description provided for @errorDetail.
  ///
  /// In en, this message translates to:
  /// **'Error: {detail}'**
  String errorDetail(String detail);

  /// No description provided for @frameError.
  ///
  /// In en, this message translates to:
  /// **'Error: frame {frame}: {detail}'**
  String frameError(int frame, String detail);

  /// No description provided for @infoBrokenLog.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: the log has no film and no frames, there is nothing to develop.'**
  String infoBrokenLog(String roll);

  /// No description provided for @infoUnknownFilm.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: this version does not know the film {film}, the roll was skipped.'**
  String infoUnknownFilm(String roll, String film);

  /// No description provided for @infoNoRaw.
  ///
  /// In en, this message translates to:
  /// **'Frame {frame}: {why} ({name}).'**
  String infoNoRaw(int frame, String why, String name);

  /// No description provided for @infoLogNotCopied.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}: the log was not copied ({detail}).'**
  String infoLogNotCopied(String roll, String detail);

  /// No description provided for @stoppedBeforeFirst.
  ///
  /// In en, this message translates to:
  /// **'Stopped before the first photo'**
  String get stoppedBeforeFirst;

  /// No description provided for @noNewPhotos.
  ///
  /// In en, this message translates to:
  /// **'No new photos'**
  String get noNewPhotos;

  /// No description provided for @alreadyDeveloped.
  ///
  /// In en, this message translates to:
  /// **'The chosen frames are already developed.'**
  String get alreadyDeveloped;

  /// The contact sheet's edge, as printed on film.
  ///
  /// In en, this message translates to:
  /// **'ROLL {roll}   {film}   {count}/{total} EXP   LOADED {loaded}'**
  String contactSheetHead(
    String roll,
    String film,
    String count,
    String total,
    String loaded,
  );

  /// No description provided for @stopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get stopped;

  /// No description provided for @developed.
  ///
  /// In en, this message translates to:
  /// **'Developed'**
  String get developed;

  /// No description provided for @nothingToDevelop.
  ///
  /// In en, this message translates to:
  /// **'Nothing to develop'**
  String get nothingToDevelop;

  /// No description provided for @lightsOn.
  ///
  /// In en, this message translates to:
  /// **'Lights on'**
  String get lightsOn;

  /// No description provided for @photosInTime.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo} other{{count} photos}} in {time}'**
  String photosInTime(int count, String time);

  /// No description provided for @failedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} failed'**
  String failedCount(int count);

  /// No description provided for @photosAlsoInGallery.
  ///
  /// In en, this message translates to:
  /// **'The photos are also in the gallery, in {path}.'**
  String photosAlsoInGallery(String path);

  /// No description provided for @showPhotos.
  ///
  /// In en, this message translates to:
  /// **'Show the photos'**
  String get showPhotos;

  /// No description provided for @developMore.
  ///
  /// In en, this message translates to:
  /// **'Develop more'**
  String get developMore;

  /// No description provided for @photoDidNotOpen.
  ///
  /// In en, this message translates to:
  /// **'The photo did not open.'**
  String get photoDidNotOpen;

  /// Settings: the link to the licence page.
  ///
  /// In en, this message translates to:
  /// **'Licences'**
  String get licences;

  /// Under the app's name on the licence page.
  ///
  /// In en, this message translates to:
  /// **'GPL-3.0-or-later. Not part of M-Film and not made by its authors.'**
  String get licencesLegalese;

  /// No description provided for @again.
  ///
  /// In en, this message translates to:
  /// **'Again'**
  String get again;

  /// No description provided for @alreadyRewoundShort.
  ///
  /// In en, this message translates to:
  /// **'already rewound'**
  String get alreadyRewoundShort;

  /// No description provided for @backToOwnProfile.
  ///
  /// In en, this message translates to:
  /// **'{film} again'**
  String backToOwnProfile(String film);

  /// No description provided for @backToOwnFilm.
  ///
  /// In en, this message translates to:
  /// **'Like {film} again'**
  String backToOwnFilm(String film);

  /// No description provided for @backToZero.
  ///
  /// In en, this message translates to:
  /// **'Back to ±0'**
  String get backToZero;

  /// No description provided for @boxKindCinema.
  ///
  /// In en, this message translates to:
  /// **'Cinema'**
  String get boxKindCinema;

  /// No description provided for @boxKindCross.
  ///
  /// In en, this message translates to:
  /// **'Slide · cross'**
  String get boxKindCross;

  /// No description provided for @boxKindMono.
  ///
  /// In en, this message translates to:
  /// **'Black and white'**
  String get boxKindMono;

  /// No description provided for @boxKindNegative.
  ///
  /// In en, this message translates to:
  /// **'Colour negative'**
  String get boxKindNegative;

  /// No description provided for @boxKindSlide.
  ///
  /// In en, this message translates to:
  /// **'Slide'**
  String get boxKindSlide;

  /// No description provided for @busySource.
  ///
  /// In en, this message translates to:
  /// **'While developing or copying, the source does not change.'**
  String get busySource;

  /// No description provided for @camera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get camera;

  /// No description provided for @cameraByCable.
  ///
  /// In en, this message translates to:
  /// **'{name} on the cable'**
  String cameraByCable(String name);

  /// No description provided for @cameraKicker.
  ///
  /// In en, this message translates to:
  /// **'Camera on a cable'**
  String get cameraKicker;

  /// No description provided for @cameraSettingSub.
  ///
  /// In en, this message translates to:
  /// **'Connect the camera with a USB cable (OTG): it shows up among the sources and its rolls are only read. Rewinding and deleting stay with the card.'**
  String get cameraSettingSub;

  /// No description provided for @cardNamed.
  ///
  /// In en, this message translates to:
  /// **'Card {name}'**
  String cardNamed(String name);

  /// No description provided for @chooseAFilm.
  ///
  /// In en, this message translates to:
  /// **'Choose a film'**
  String get chooseAFilm;

  /// No description provided for @chooseShort.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get chooseShort;

  /// No description provided for @chooseSourceTip.
  ///
  /// In en, this message translates to:
  /// **'Where the rolls come from'**
  String get chooseSourceTip;

  /// No description provided for @chosenOf.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total}'**
  String chosenOf(int count, int total);

  /// No description provided for @contactSheet.
  ///
  /// In en, this message translates to:
  /// **'Contact sheet'**
  String get contactSheet;

  /// No description provided for @contactSheetSub.
  ///
  /// In en, this message translates to:
  /// **'After developing, one JPEG with all the roll\'s prints, their numbers, the film and the date, beside the prints.'**
  String get contactSheetSub;

  /// No description provided for @darkerBy.
  ///
  /// In en, this message translates to:
  /// **'Darker, {stops} stop'**
  String darkerBy(String stops);

  /// No description provided for @decimalMark.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get decimalMark;

  /// No description provided for @deleteFromCardSub.
  ///
  /// In en, this message translates to:
  /// **'The RAW files and the log · cannot be undone'**
  String get deleteFromCardSub;

  /// No description provided for @deleteFromPhoneSub.
  ///
  /// In en, this message translates to:
  /// **'Only the RAW copies, or the whole folder'**
  String get deleteFromPhoneSub;

  /// No description provided for @developAgainSub.
  ///
  /// In en, this message translates to:
  /// **'as a new version, or in place of the old one'**
  String get developAgainSub;

  /// By “Expose N frames”, when some of them have a print as the film already: a new version, or in place of the old prints
  ///
  /// In en, this message translates to:
  /// **'Already developed frames'**
  String get againTitle;

  /// No description provided for @againNew.
  ///
  /// In en, this message translates to:
  /// **'New version'**
  String get againNew;

  /// No description provided for @againReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace the old'**
  String get againReplace;

  /// No description provided for @againNewHint.
  ///
  /// In en, this message translates to:
  /// **'The old photos stay. The new ones go to {dir}'**
  String againNewHint(String dir);

  /// No description provided for @againNewHintMany.
  ///
  /// In en, this message translates to:
  /// **'The old photos stay. The new ones go to new folders.'**
  String get againNewHintMany;

  /// No description provided for @againReplaceHint.
  ///
  /// In en, this message translates to:
  /// **'The old photos of these frames will be lost.'**
  String get againReplaceHint;

  /// No description provided for @developWith.
  ///
  /// In en, this message translates to:
  /// **'Develop with {film}'**
  String developWith(String film);

  /// No description provided for @developedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 developed photo} other{{count} developed photos}}'**
  String developedCount(int count);

  /// No description provided for @developingNow.
  ///
  /// In en, this message translates to:
  /// **'Developing'**
  String get developingNow;

  /// No description provided for @errorCameraRefused.
  ///
  /// In en, this message translates to:
  /// **'The camera did not open: allow the access, or it does not speak PTP.'**
  String get errorCameraRefused;

  /// No description provided for @exposeFrames.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Expose 1 frame} other{Expose {count} frames}}'**
  String exposeFrames(int count);

  /// No description provided for @extraBorder.
  ///
  /// In en, this message translates to:
  /// **'border'**
  String get extraBorder;

  /// No description provided for @extraDate.
  ///
  /// In en, this message translates to:
  /// **'date'**
  String get extraDate;

  /// No description provided for @extraDust.
  ///
  /// In en, this message translates to:
  /// **'dust'**
  String get extraDust;

  /// No description provided for @extraSheet.
  ///
  /// In en, this message translates to:
  /// **'contact sheet'**
  String get extraSheet;

  /// No description provided for @filmNowAndOwn.
  ///
  /// In en, this message translates to:
  /// **'now {now} · on the roll: {own}'**
  String filmNowAndOwn(String now, String own);

  /// No description provided for @filmOwn.
  ///
  /// In en, this message translates to:
  /// **'the roll\'s: {film}'**
  String filmOwn(String film);

  /// No description provided for @filmUnknownWarning.
  ///
  /// In en, this message translates to:
  /// **'This version does not know the roll\'s film ({film}): choose what to develop it as.'**
  String filmUnknownWarning(String film);

  /// No description provided for @filmWarningBefore.
  ///
  /// In en, this message translates to:
  /// **'The camera shot with the settings for a film like '**
  String get filmWarningBefore;

  /// No description provided for @filmWarningBeforeOwn.
  ///
  /// In en, this message translates to:
  /// **'The roll was loaded with '**
  String get filmWarningBeforeOwn;

  /// No description provided for @filmWarningAfter.
  ///
  /// In en, this message translates to:
  /// **'. With another film the result will not look as true.'**
  String get filmWarningAfter;

  /// No description provided for @folderOfChoice.
  ///
  /// In en, this message translates to:
  /// **'Folder of your choice…'**
  String get folderOfChoice;

  /// No description provided for @folderOfChoiceSub.
  ///
  /// In en, this message translates to:
  /// **'A copy of a card, or a folder with DCIM'**
  String get folderOfChoiceSub;

  /// Under the frame on the enlarger: the print's format (3:2) and size in pixels (5184 × 3456) as it will come out.
  ///
  /// In en, this message translates to:
  /// **'FRAME {frame} · {format} · {size}'**
  String frameCaption(String frame, String format, String size);

  /// Under the frame on the enlarger until its print's size is known.
  ///
  /// In en, this message translates to:
  /// **'FRAME {frame}'**
  String frameCaptionNumber(String frame);

  /// No description provided for @frameDidNotComeOut.
  ///
  /// In en, this message translates to:
  /// **'Frame {frame} did not come out: {why}.'**
  String frameDidNotComeOut(int frame, String why);

  /// No description provided for @frameStops.
  ///
  /// In en, this message translates to:
  /// **'{stops} stop'**
  String frameStops(String stops);

  /// No description provided for @framesKicker.
  ///
  /// In en, this message translates to:
  /// **'Frames'**
  String get framesKicker;

  /// No description provided for @goBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get goBack;

  /// No description provided for @groupCinema.
  ///
  /// In en, this message translates to:
  /// **'Cinema'**
  String get groupCinema;

  /// No description provided for @groupColour.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get groupColour;

  /// No description provided for @groupSlide.
  ///
  /// In en, this message translates to:
  /// **'Slide'**
  String get groupSlide;

  /// No description provided for @inCameraShort.
  ///
  /// In en, this message translates to:
  /// **'in the camera'**
  String get inCameraShort;

  /// No description provided for @inTheCamera.
  ///
  /// In en, this message translates to:
  /// **'in the camera'**
  String get inTheCamera;

  /// No description provided for @inTheGallery.
  ///
  /// In en, this message translates to:
  /// **'In the gallery'**
  String get inTheGallery;

  /// No description provided for @keepRawAlready.
  ///
  /// In en, this message translates to:
  /// **'already on the phone'**
  String get keepRawAlready;

  /// No description provided for @keepRawSub.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}, {size} · then the roll opens without the card'**
  String keepRawSub(int count, String size);

  /// No description provided for @lampLooking.
  ///
  /// In en, this message translates to:
  /// **'the red lamp is on · looking for a card'**
  String get lampLooking;

  /// No description provided for @lampOn.
  ///
  /// In en, this message translates to:
  /// **'The lamp is on'**
  String get lampOn;

  /// No description provided for @lampReading.
  ///
  /// In en, this message translates to:
  /// **'the red lamp is on · reading the card'**
  String get lampReading;

  /// No description provided for @needsAccessShort.
  ///
  /// In en, this message translates to:
  /// **'Choose its main folder (the one with DCIM)'**
  String get needsAccessShort;

  /// No description provided for @newVersionKicker.
  ///
  /// In en, this message translates to:
  /// **'New version'**
  String get newVersionKicker;

  /// No description provided for @nextRoll.
  ///
  /// In en, this message translates to:
  /// **'Next roll: {roll} {film}'**
  String nextRoll(String roll, String film);

  /// No description provided for @noPrintsYet.
  ///
  /// In en, this message translates to:
  /// **'nothing developed yet'**
  String get noPrintsYet;

  /// No description provided for @noRollInEnlarger.
  ///
  /// In en, this message translates to:
  /// **'No roll in the enlarger'**
  String get noRollInEnlarger;

  /// No description provided for @noRollLede.
  ///
  /// In en, this message translates to:
  /// **'Connect the camera with a cable or put the card in a reader on the phone. The rolls show up by themselves.'**
  String get noRollLede;

  /// No description provided for @noRollsOnPhoneYet.
  ///
  /// In en, this message translates to:
  /// **'none yet'**
  String get noRollsOnPhoneYet;

  /// No description provided for @nothingChosen.
  ///
  /// In en, this message translates to:
  /// **'No frames ticked'**
  String get nothingChosen;

  /// No description provided for @nothingToKeep.
  ///
  /// In en, this message translates to:
  /// **'nothing to copy'**
  String get nothingToKeep;

  /// No description provided for @nowOpen.
  ///
  /// In en, this message translates to:
  /// **'now'**
  String get nowOpen;

  /// No description provided for @onlyOnCard.
  ///
  /// In en, this message translates to:
  /// **'only with a card'**
  String get onlyOnCard;

  /// No description provided for @openStaysOpen.
  ///
  /// In en, this message translates to:
  /// **'What is open stays open until you choose something else.'**
  String get openStaysOpen;

  /// No description provided for @otherFilmMenu.
  ///
  /// In en, this message translates to:
  /// **'Another film…'**
  String get otherFilmMenu;

  /// No description provided for @otherFilmTag.
  ///
  /// In en, this message translates to:
  /// **'other film'**
  String get otherFilmTag;

  /// No description provided for @pace.
  ///
  /// In en, this message translates to:
  /// **'Pace'**
  String get pace;

  /// No description provided for @paperFull.
  ///
  /// In en, this message translates to:
  /// **'Full sheet'**
  String get paperFull;

  /// No description provided for @paperHalf.
  ///
  /// In en, this message translates to:
  /// **'Half sheet'**
  String get paperHalf;

  /// No description provided for @photosInGalleryBefore.
  ///
  /// In en, this message translates to:
  /// **'The photos are in the gallery, in '**
  String get photosInGalleryBefore;

  /// No description provided for @photosKicker.
  ///
  /// In en, this message translates to:
  /// **'The photos'**
  String get photosKicker;

  /// No description provided for @printSettingsLink.
  ///
  /// In en, this message translates to:
  /// **'Size, pace, extras'**
  String get printSettingsLink;

  /// No description provided for @printSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'The print'**
  String get printSheetTitle;

  /// No description provided for @printsInTime.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 print in {time}} other{{count} prints in {time}}}'**
  String printsInTime(int count, String time);

  /// No description provided for @readOnlyShort.
  ///
  /// In en, this message translates to:
  /// **'read only'**
  String get readOnlyShort;

  /// No description provided for @rewindSub.
  ///
  /// In en, this message translates to:
  /// **'as “Rewind roll” in the camera'**
  String get rewindSub;

  /// No description provided for @rollBoxLabel.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll}, {film}. Change the roll ({count, plural, =1{1 roll} other{{count} rolls}})'**
  String rollBoxLabel(String roll, String film, int count);

  /// No description provided for @rollEvExplain.
  ///
  /// In en, this message translates to:
  /// **'Added to each frame\'s own correction: roll +1 and frame −½ develop at +½.'**
  String get rollEvExplain;

  /// No description provided for @rollMoreTip.
  ///
  /// In en, this message translates to:
  /// **'More for the roll: keep the RAW files, open the folder, rewind, delete'**
  String get rollMoreTip;

  /// No description provided for @rollStops.
  ///
  /// In en, this message translates to:
  /// **'roll {stops}'**
  String rollStops(String stops);

  /// No description provided for @rollTime.
  ///
  /// In en, this message translates to:
  /// **'roll {secs} s'**
  String rollTime(String secs);

  /// No description provided for @rollsWithRawCopies.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 roll} other{{count} rolls}}'**
  String rollsWithRawCopies(int count);

  /// No description provided for @screenStaysOn.
  ///
  /// In en, this message translates to:
  /// **'The screen stays on while developing: on iPhone developing goes on only while the app is in front.'**
  String get screenStaysOn;

  /// No description provided for @sdCardLabel.
  ///
  /// In en, this message translates to:
  /// **'A card from the camera going into the reader'**
  String get sdCardLabel;

  /// No description provided for @searchAmongFilms.
  ///
  /// In en, this message translates to:
  /// **'Search among {count} films'**
  String searchAmongFilms(int count);

  /// No description provided for @secondsShort.
  ///
  /// In en, this message translates to:
  /// **'{secs} s'**
  String secondsShort(String secs);

  /// No description provided for @shareSheet.
  ///
  /// In en, this message translates to:
  /// **'Share the sheet'**
  String get shareSheet;

  /// No description provided for @sheetMaking.
  ///
  /// In en, this message translates to:
  /// **'Making the sheet…'**
  String get sheetMaking;

  /// No description provided for @sheetNotMade.
  ///
  /// In en, this message translates to:
  /// **'The contact sheet was not made.'**
  String get sheetNotMade;

  /// No description provided for @sheetSavedAt.
  ///
  /// In en, this message translates to:
  /// **'The contact sheet is in {path}.'**
  String sheetSavedAt(String path);

  /// No description provided for @sourceLabel.
  ///
  /// In en, this message translates to:
  /// **'Source'**
  String get sourceLabel;

  /// No description provided for @speedFast.
  ///
  /// In en, this message translates to:
  /// **'Fast'**
  String get speedFast;

  /// No description provided for @speedFastLower.
  ///
  /// In en, this message translates to:
  /// **'fast'**
  String get speedFastLower;

  /// No description provided for @speedFastSub.
  ///
  /// In en, this message translates to:
  /// **'All the cores: the fastest; the phone gets warm.'**
  String get speedFastSub;

  /// No description provided for @speedLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get speedLight;

  /// No description provided for @speedLightLower.
  ///
  /// In en, this message translates to:
  /// **'light'**
  String get speedLightLower;

  /// No description provided for @speedLightSub.
  ///
  /// In en, this message translates to:
  /// **'A quarter of the cores: slower; the phone stays cool and the battery lasts longer.'**
  String get speedLightSub;

  /// No description provided for @speedMedium.
  ///
  /// In en, this message translates to:
  /// **'Moderate'**
  String get speedMedium;

  /// No description provided for @speedMediumLower.
  ///
  /// In en, this message translates to:
  /// **'moderate'**
  String get speedMediumLower;

  /// No description provided for @speedMediumSub.
  ///
  /// In en, this message translates to:
  /// **'Half the cores.'**
  String get speedMediumSub;

  /// No description provided for @statReady.
  ///
  /// In en, this message translates to:
  /// **'ready'**
  String get statReady;

  /// No description provided for @stateDeveloped.
  ///
  /// In en, this message translates to:
  /// **'developed'**
  String get stateDeveloped;

  /// No description provided for @stateJpeg.
  ///
  /// In en, this message translates to:
  /// **'JPEG only'**
  String get stateJpeg;

  /// No description provided for @stateNoRaw.
  ///
  /// In en, this message translates to:
  /// **'no RAW'**
  String get stateNoRaw;

  /// No description provided for @stillInCameraShort.
  ///
  /// In en, this message translates to:
  /// **'the roll is still in the camera: rewind it first'**
  String get stillInCameraShort;

  /// No description provided for @stopAfterFrame.
  ///
  /// In en, this message translates to:
  /// **'Stop after this frame'**
  String get stopAfterFrame;

  /// No description provided for @stopNow.
  ///
  /// In en, this message translates to:
  /// **'Stop now'**
  String get stopNow;

  /// No description provided for @swipeFramesHint.
  ///
  /// In en, this message translates to:
  /// **'Swipe for the next or the previous frame'**
  String get swipeFramesHint;

  /// No description provided for @timerLabel.
  ///
  /// In en, this message translates to:
  /// **'Timer: {secs} seconds, {stops} stop'**
  String timerLabel(String secs, String stops);

  /// No description provided for @updateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Google Play did not answer.'**
  String get updateCheckFailed;

  /// No description provided for @updateCheckNow.
  ///
  /// In en, this message translates to:
  /// **'Look now'**
  String get updateCheckNow;

  /// No description provided for @updateChecking.
  ///
  /// In en, this message translates to:
  /// **'Looking…'**
  String get updateChecking;

  /// No description provided for @updateInstall.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get updateInstall;

  /// No description provided for @updatesOnOpen.
  ///
  /// In en, this message translates to:
  /// **'Look when the app opens'**
  String get updatesOnOpen;

  /// No description provided for @updatesOnOpenSub.
  ///
  /// In en, this message translates to:
  /// **'Asks Google Play when the app opens; Play downloads the new version and installs it when you restart the app.'**
  String get updatesOnOpenSub;

  /// No description provided for @usbHelp.
  ///
  /// In en, this message translates to:
  /// **'A camera shows up as a still image device (PTP). If it is not here, check the cable (it must carry data) and the camera\'s USB mode.'**
  String get usbHelp;

  /// No description provided for @usbNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing on the USB port.'**
  String get usbNothing;

  /// No description provided for @usbOtg.
  ///
  /// In en, this message translates to:
  /// **'USB OTG'**
  String get usbOtg;

  /// No description provided for @whatPhoneSees.
  ///
  /// In en, this message translates to:
  /// **'What does the phone see?'**
  String get whatPhoneSees;

  /// No description provided for @whereFrom.
  ///
  /// In en, this message translates to:
  /// **'Where do we load from?'**
  String get whereFrom;

  /// No description provided for @whereFromLede.
  ///
  /// In en, this message translates to:
  /// **'Choose where the rolls are.'**
  String get whereFromLede;

  /// No description provided for @withoutTheCard.
  ///
  /// In en, this message translates to:
  /// **'without the card'**
  String get withoutTheCard;

  /// No description provided for @lighterBy.
  ///
  /// In en, this message translates to:
  /// **'Lighter, {stops} stop'**
  String lighterBy(String stops);

  /// No description provided for @minutesSeconds.
  ///
  /// In en, this message translates to:
  /// **'{min} min {sec} s'**
  String minutesSeconds(int min, int sec);

  /// No description provided for @minutesOnly.
  ///
  /// In en, this message translates to:
  /// **'{min} min'**
  String minutesOnly(int min);

  /// No description provided for @rawlessNote.
  ///
  /// In en, this message translates to:
  /// **'Only the developed photos are here: without the RAW files the roll cannot be developed again.'**
  String get rawlessNote;

  /// No description provided for @noRawToDevelop.
  ///
  /// In en, this message translates to:
  /// **'no RAW files on the phone'**
  String get noRawToDevelop;

  /// No description provided for @finishingFrame.
  ///
  /// In en, this message translates to:
  /// **'Finishing the frame in the developer; no new one is started.'**
  String get finishingFrame;

  /// No description provided for @reopenMenu.
  ///
  /// In en, this message translates to:
  /// **'Put back in the camera to finish…'**
  String get reopenMenu;

  /// No description provided for @reopenSub.
  ///
  /// In en, this message translates to:
  /// **'to shoot the frames left'**
  String get reopenSub;

  /// No description provided for @reopenWhyCard.
  ///
  /// In en, this message translates to:
  /// **'only for a roll on the card'**
  String get reopenWhyCard;

  /// No description provided for @reopenNotLast.
  ///
  /// In en, this message translates to:
  /// **'Only the last roll on the card can go back in the camera.'**
  String get reopenNotLast;

  /// No description provided for @reopenFull.
  ///
  /// In en, this message translates to:
  /// **'Every frame of the roll is shot: there is nothing left to finish.'**
  String get reopenFull;

  /// No description provided for @reopenOpen.
  ///
  /// In en, this message translates to:
  /// **'The roll is still in the camera.'**
  String get reopenOpen;

  /// No description provided for @reopenNoCfg.
  ///
  /// In en, this message translates to:
  /// **'The card has no camera settings (ML/SETTINGS/FILMOS.CFG).'**
  String get reopenNoCfg;

  /// No description provided for @reopenSpan.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{frame {a}} other{frames {a}–{b}}}'**
  String reopenSpan(int count, int a, int b);

  /// No description provided for @reopenTitle.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} back in the camera'**
  String reopenTitle(String roll);

  /// No description provided for @frameCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 frame} other{{count} frames}}'**
  String frameCount(int count);

  /// No description provided for @reopenText.
  ///
  /// In en, this message translates to:
  /// **'The camera goes on with the roll from frame {from}, so the remaining {left} can be shot.'**
  String reopenText(int from, String left);

  /// No description provided for @reopenShotNow.
  ///
  /// In en, this message translates to:
  /// **' (the camera counts {n})'**
  String reopenShotNow(int n);

  /// No description provided for @reopenRemoved.
  ///
  /// In en, this message translates to:
  /// **'Taken out of the roll\'s log: {span}'**
  String reopenRemoved(String span);

  /// No description provided for @reopenNotOnCard.
  ///
  /// In en, this message translates to:
  /// **'not on the card'**
  String get reopenNotOnCard;

  /// No description provided for @reopenRemoveRewound.
  ///
  /// In en, this message translates to:
  /// **'Taken out: the “rewound” line'**
  String get reopenRemoveRewound;

  /// No description provided for @reopenLoaded.
  ///
  /// In en, this message translates to:
  /// **'The camera: the roll is loaded'**
  String get reopenLoaded;

  /// No description provided for @reopenWarn.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{span} was counted by the camera with no photo for it: the camera counts every file made while the roll is loaded (a test shot with the roll inside, for example).} other{{span} were counted by the camera with no photos for them: the camera counts every file made while the roll is loaded (a test shot with the roll inside, for example).}}'**
  String reopenWarn(int count, String span);

  /// No description provided for @reopenFinal.
  ///
  /// In en, this message translates to:
  /// **'Put the card in the camera while it is switched off. The photos on the card are not touched.'**
  String get reopenFinal;

  /// No description provided for @reopenGo.
  ///
  /// In en, this message translates to:
  /// **'Put back in the camera'**
  String get reopenGo;

  /// No description provided for @reopenFailed.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} was not put back.'**
  String reopenFailed(String roll);

  /// No description provided for @reopenFailedCfg.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} was not put back: the log is fixed, but the camera\'s settings could not be written.'**
  String reopenFailedCfg(String roll);

  /// No description provided for @reopenDone.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is back in the camera: it goes on from frame {from}.'**
  String reopenDone(String roll, int from);

  /// No description provided for @updateAvailableShort.
  ///
  /// In en, this message translates to:
  /// **'There is a new version in Google Play.'**
  String get updateAvailableShort;

  /// No description provided for @updateNoneShort.
  ///
  /// In en, this message translates to:
  /// **'This is the latest version.'**
  String get updateNoneShort;

  /// No description provided for @updateDownloaded.
  ///
  /// In en, this message translates to:
  /// **'The new version is downloaded: it is installed when the app restarts.'**
  String get updateDownloaded;

  /// No description provided for @updateRestart.
  ///
  /// In en, this message translates to:
  /// **'Restart with the new version'**
  String get updateRestart;

  /// No description provided for @noticeTitle.
  ///
  /// In en, this message translates to:
  /// **'Developing: {done} of {total}'**
  String noticeTitle(int done, int total);

  /// No description provided for @noticeText.
  ///
  /// In en, this message translates to:
  /// **'Enlarger goes on with the screen locked.'**
  String get noticeText;

  /// No description provided for @noticeTimeout.
  ///
  /// In en, this message translates to:
  /// **'Android lets an app develop in the background for 6 hours a day, and they are up: Enlarger stops after the frame in the developer. Open it to develop the rest.'**
  String get noticeTimeout;

  /// No description provided for @timeoutFinishing.
  ///
  /// In en, this message translates to:
  /// **'Android\'s 6 hours a day for developing in the background are up: finishing the frame in the developer; no new one is started.'**
  String get timeoutFinishing;

  /// No description provided for @stoppedTimeout.
  ///
  /// In en, this message translates to:
  /// **'Stopped: Android lets an app develop in the background for 6 hours a day. With Enlarger open, the rest can be developed now.'**
  String get stoppedTimeout;

  /// No description provided for @goesOnLocked.
  ///
  /// In en, this message translates to:
  /// **'Developing goes on with the screen locked and in another app; the notification says how far it is.'**
  String get goesOnLocked;

  /// No description provided for @moveTitle.
  ///
  /// In en, this message translates to:
  /// **'The photos move to {path}'**
  String moveTitle(String path);

  /// No description provided for @moveBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 roll is} other{{count} rolls are}} still in {old}. Move them to {path}? Nothing is copied and nothing is lost; the gallery shows them there.'**
  String moveBody(int count, String old, String path);

  /// No description provided for @notNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get notNow;

  /// No description provided for @moveGo.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get moveGo;

  /// No description provided for @moveProgress.
  ///
  /// In en, this message translates to:
  /// **'Moving the photos: roll {done} of {total}…'**
  String moveProgress(int done, int total);

  /// No description provided for @moveDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 roll is} other{{count} rolls are}} in {path} now.'**
  String moveDone(int count, String path);

  /// No description provided for @moveLeft.
  ///
  /// In en, this message translates to:
  /// **'{rolls, plural, =1{1 roll moved} other{{rolls} rolls moved}}; {count, plural, =1{1 photo stayed} other{{count} photos stayed}} in {old} (its name is taken, or it may not be moved).'**
  String moveLeft(int rolls, int count, String old);

  /// No description provided for @moveDeclined.
  ///
  /// In en, this message translates to:
  /// **'Nothing moved: the photos stay in {old}. Asked again the next time.'**
  String moveDeclined(String old);

  /// No description provided for @moveFailed.
  ///
  /// In en, this message translates to:
  /// **'The photos could not be moved.'**
  String get moveFailed;

  /// No description provided for @moveStill.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 roll is} other{{count} rolls are}} still in {old}.'**
  String moveStill(int count, String old);

  /// No description provided for @boxKindOwn.
  ///
  /// In en, this message translates to:
  /// **'Own'**
  String get boxKindOwn;

  /// No description provided for @groupOwn.
  ///
  /// In en, this message translates to:
  /// **'Own'**
  String get groupOwn;

  /// No description provided for @newProfile.
  ///
  /// In en, this message translates to:
  /// **'New profile…'**
  String get newProfile;

  /// No description provided for @chooseThisFilm.
  ///
  /// In en, this message translates to:
  /// **'Choose {film}'**
  String chooseThisFilm(String film);

  /// No description provided for @lutErrOpen.
  ///
  /// In en, this message translates to:
  /// **'The file could not be read.'**
  String get lutErrOpen;

  /// No description provided for @lutErrTooBig.
  ///
  /// In en, this message translates to:
  /// **'The table is too big.'**
  String get lutErrTooBig;

  /// No description provided for @lutErrInput.
  ///
  /// In en, this message translates to:
  /// **'The input encoding is not known.'**
  String get lutErrInput;

  /// No description provided for @lutErrFormat.
  ///
  /// In en, this message translates to:
  /// **'This is not a .cube file the darkroom can use.'**
  String get lutErrFormat;

  /// No description provided for @lutErrLine.
  ///
  /// In en, this message translates to:
  /// **'{why} (line {line})'**
  String lutErrLine(String why, int line);

  /// No description provided for @lutTooBigForPhone.
  ///
  /// In en, this message translates to:
  /// **'This LUT needs about {size} of memory, more than the phone has free now. Choose a smaller one (33 or 65 points a side).'**
  String lutTooBigForPhone(String size);

  /// No description provided for @lutTight.
  ///
  /// In en, this message translates to:
  /// **'This LUT needs about {size} of memory: close to what the phone has free. Developing may stop if other apps take memory.'**
  String lutTight(String size);

  /// No description provided for @profileNeedsName.
  ///
  /// In en, this message translates to:
  /// **'Give the profile a name.'**
  String get profileNeedsName;

  /// No description provided for @profileSaved.
  ///
  /// In en, this message translates to:
  /// **'The profile “{name}” is saved.'**
  String profileSaved(String name);

  /// No description provided for @profileDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Take away “{name}”'**
  String profileDeleteTitle(String name);

  /// No description provided for @profileDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'The profile and its LUT leave the app. Rolls set to it go back to their own film; photos developed with it stay.'**
  String get profileDeleteBody;

  /// No description provided for @profileDelete.
  ///
  /// In en, this message translates to:
  /// **'Take the profile away'**
  String get profileDelete;

  /// No description provided for @newProfileName.
  ///
  /// In en, this message translates to:
  /// **'My film'**
  String get newProfileName;

  /// No description provided for @newProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'New profile'**
  String get newProfileTitle;

  /// No description provided for @profileTitle.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @profileName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get profileName;

  /// No description provided for @profileBase.
  ///
  /// In en, this message translates to:
  /// **'Base film'**
  String get profileBase;

  /// No description provided for @profileBaseSub.
  ///
  /// In en, this message translates to:
  /// **'The stock film it starts from: its grain (from scans of real film), halation, softness and white balance. The stock film itself never changes.'**
  String get profileBaseSub;

  /// No description provided for @change.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get change;

  /// No description provided for @profileLut.
  ///
  /// In en, this message translates to:
  /// **'Own LUT'**
  String get profileLut;

  /// No description provided for @profileLutSub.
  ///
  /// In en, this message translates to:
  /// **'A .cube file in place of the base film\'s colours; the grain and the rest stay the base\'s.'**
  String get profileLutSub;

  /// No description provided for @profileNoLut.
  ///
  /// In en, this message translates to:
  /// **'No LUT: the base film\'s colours'**
  String get profileNoLut;

  /// No description provided for @profileNoLutSub.
  ///
  /// In en, this message translates to:
  /// **'Choose a .cube file…'**
  String get profileNoLutSub;

  /// No description provided for @profileLutSize.
  ///
  /// In en, this message translates to:
  /// **'{size} points a side · about {memory} of memory'**
  String profileLutSize(int size, String memory);

  /// No description provided for @profileRemoveLut.
  ///
  /// In en, this message translates to:
  /// **'No LUT'**
  String get profileRemoveLut;

  /// No description provided for @profileBox.
  ///
  /// In en, this message translates to:
  /// **'The box'**
  String get profileBox;

  /// No description provided for @profileLook.
  ///
  /// In en, this message translates to:
  /// **'Against the base'**
  String get profileLook;

  /// No description provided for @profileLookSub.
  ///
  /// In en, this message translates to:
  /// **'×1 is the base film as it is.'**
  String get profileLookSub;

  /// No description provided for @noGrain.
  ///
  /// In en, this message translates to:
  /// **'No grain'**
  String get noGrain;

  /// No description provided for @grainSize.
  ///
  /// In en, this message translates to:
  /// **'Grain size'**
  String get grainSize;

  /// No description provided for @grainAmount.
  ///
  /// In en, this message translates to:
  /// **'Grain strength'**
  String get grainAmount;

  /// No description provided for @halation.
  ///
  /// In en, this message translates to:
  /// **'Halation'**
  String get halation;

  /// No description provided for @softness.
  ///
  /// In en, this message translates to:
  /// **'Softness'**
  String get softness;

  /// No description provided for @whiteBalanceAsBase.
  ///
  /// In en, this message translates to:
  /// **'White balance as the base'**
  String get whiteBalanceAsBase;

  /// No description provided for @whiteBalance.
  ///
  /// In en, this message translates to:
  /// **'White balance'**
  String get whiteBalance;

  /// No description provided for @profileNoIso.
  ///
  /// In en, this message translates to:
  /// **'The speed (ISO) is only the label on the box: the darkroom measures each frame\'s noise.'**
  String get profileNoIso;

  /// No description provided for @lutLinear.
  ///
  /// In en, this message translates to:
  /// **'Linear'**
  String get lutLinear;

  /// No description provided for @ownProfiles.
  ///
  /// In en, this message translates to:
  /// **'Own profiles'**
  String get ownProfiles;

  /// No description provided for @ownProfilesSub.
  ///
  /// In en, this message translates to:
  /// **'Your own looks on a stock film: a LUT, the grain, halation, softness, white balance. They are in the film choice, under “Own”.'**
  String get ownProfilesSub;

  /// No description provided for @unrolledTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo without a roll} other{{count} photos without a roll}}'**
  String unrolledTitle(int count);

  /// No description provided for @unrolledSub.
  ///
  /// In en, this message translates to:
  /// **'From a camera without M-Film: load them as a roll'**
  String get unrolledSub;

  /// No description provided for @loadRollTitle.
  ///
  /// In en, this message translates to:
  /// **'Load a roll'**
  String get loadRollTitle;

  /// No description provided for @loadRollLede.
  ///
  /// In en, this message translates to:
  /// **'Choose the film and up to 36 photos; they are developed in the order they were shot, with the film\'s white balance. Nothing on the card changes.'**
  String get loadRollLede;

  /// No description provided for @loadRollFilm.
  ///
  /// In en, this message translates to:
  /// **'Film'**
  String get loadRollFilm;

  /// No description provided for @loadRollPhotos.
  ///
  /// In en, this message translates to:
  /// **'{count} of {max} photos'**
  String loadRollPhotos(int count, int max);

  /// No description provided for @loadRollGo.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Choose photos} =1{Load 1 photo as a roll} other{Load {count} photos as a roll}}'**
  String loadRollGo(int count);

  /// No description provided for @loadRollDone.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is loaded.'**
  String loadRollDone(String roll);

  /// No description provided for @loadRollFailed.
  ///
  /// In en, this message translates to:
  /// **'The roll was not loaded.'**
  String get loadRollFailed;

  /// No description provided for @loadRollMax.
  ///
  /// In en, this message translates to:
  /// **'At most 36 photos.'**
  String get loadRollMax;

  /// No description provided for @unloadRoll.
  ///
  /// In en, this message translates to:
  /// **'Take the roll away'**
  String get unloadRoll;

  /// No description provided for @unloadRollSub.
  ///
  /// In en, this message translates to:
  /// **'loaded by hand · the photos and prints stay'**
  String get unloadRollSub;

  /// No description provided for @unloadedRoll.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} is taken away; its photos and prints stay.'**
  String unloadedRoll(String roll);

  /// No description provided for @manualShort.
  ///
  /// In en, this message translates to:
  /// **'loaded by hand'**
  String get manualShort;

  /// The tablet's timer panel, its kicker
  ///
  /// In en, this message translates to:
  /// **'Timer · frame {no}'**
  String tabletTimer(String no);

  /// Under “Expose N frames” on a tablet
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{from 1 roll} other{from {count} rolls}}'**
  String fromRolls(int count);

  /// The tablet's button above the frame: keep the roll's RAW files on the device
  ///
  /// In en, this message translates to:
  /// **'Keep RAW'**
  String get keepRawShort;

  /// The tablet's button above the frame: delete the roll from the card
  ///
  /// In en, this message translates to:
  /// **'Delete…'**
  String get deleteShort;

  /// The photographic paper the roll is printed on
  ///
  /// In en, this message translates to:
  /// **'Paper'**
  String get paper;

  /// No description provided for @paperBandMono.
  ///
  /// In en, this message translates to:
  /// **'Black-and-white paper'**
  String get paperBandMono;

  /// No description provided for @paperBandColour.
  ///
  /// In en, this message translates to:
  /// **'Colour paper'**
  String get paperBandColour;

  /// A film printed on another paper than the standard one
  ///
  /// In en, this message translates to:
  /// **'{film} on a paper like {paper}'**
  String filmOnPaper(String film, String paper);

  /// No description provided for @saysMultigradeIvRc.
  ///
  /// In en, this message translates to:
  /// **'Normal, neutral'**
  String get saysMultigradeIvRc;

  /// No description provided for @saysMultigradeFbClassic.
  ///
  /// In en, this message translates to:
  /// **'Contrasty, with more grain'**
  String get saysMultigradeFbClassic;

  /// No description provided for @saysMultigradeFbWarmtone.
  ///
  /// In en, this message translates to:
  /// **'Warm tone, deep black'**
  String get saysMultigradeFbWarmtone;

  /// No description provided for @saysMultigradeRcCooltone.
  ///
  /// In en, this message translates to:
  /// **'Slightly cool tone, more contrast'**
  String get saysMultigradeRcCooltone;

  /// No description provided for @saysPolymaxFineArt.
  ///
  /// In en, this message translates to:
  /// **'The deepest black'**
  String get saysPolymaxFineArt;

  /// No description provided for @saysAzo.
  ///
  /// In en, this message translates to:
  /// **'Gentle highlights, a lighter black'**
  String get saysAzo;

  /// No description provided for @saysEktalure.
  ///
  /// In en, this message translates to:
  /// **'Cream paper, brownish black'**
  String get saysEktalure;

  /// No description provided for @saysMulticontrastClassic.
  ///
  /// In en, this message translates to:
  /// **'The most contrast, deep black'**
  String get saysMulticontrastClassic;

  /// No description provided for @saysFomabromVariant.
  ///
  /// In en, this message translates to:
  /// **'Soft shadows, a lighter black'**
  String get saysFomabromVariant;

  /// No description provided for @saysPortraEndura.
  ///
  /// In en, this message translates to:
  /// **'Soft, for portraits'**
  String get saysPortraEndura;

  /// No description provided for @saysSupraEndura.
  ///
  /// In en, this message translates to:
  /// **'A little more saturated'**
  String get saysSupraEndura;

  /// No description provided for @saysEnduraPremier.
  ///
  /// In en, this message translates to:
  /// **'Contrasty, the most saturated'**
  String get saysEnduraPremier;

  /// No description provided for @saysEktacolorEdge.
  ///
  /// In en, this message translates to:
  /// **'Saturated, a lighter black'**
  String get saysEktacolorEdge;

  /// No description provided for @saysFujiflex.
  ///
  /// In en, this message translates to:
  /// **'Contrasty, mirror gloss'**
  String get saysFujiflex;

  /// No description provided for @filter.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filter;

  /// No description provided for @lookRoll.
  ///
  /// In en, this message translates to:
  /// **'Whole roll'**
  String get lookRoll;

  /// No description provided for @lookByFrame.
  ///
  /// In en, this message translates to:
  /// **'Frame by frame'**
  String get lookByFrame;

  /// No description provided for @lookByFrameShort.
  ///
  /// In en, this message translates to:
  /// **'frame by frame'**
  String get lookByFrameShort;

  /// No description provided for @lookAll.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One choice for the 1 frame} other{One choice for all {count} frames}}'**
  String lookAll(int count);

  /// No description provided for @lookOnlyFrame.
  ///
  /// In en, this message translates to:
  /// **'Filter and paper: frame {no} only'**
  String lookOnlyFrame(String no);

  /// No description provided for @lookOnlyFramePaper.
  ///
  /// In en, this message translates to:
  /// **'Paper: frame {no} only'**
  String lookOnlyFramePaper(String no);

  /// No description provided for @lookFilmForRoll.
  ///
  /// In en, this message translates to:
  /// **'for the whole roll'**
  String get lookFilmForRoll;

  /// No description provided for @lookApply.
  ///
  /// In en, this message translates to:
  /// **'Apply to the whole roll'**
  String get lookApply;

  /// No description provided for @lookApplied.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Applied to the 1 frame} other{Applied to all {count} frames}}'**
  String lookApplied(int count);

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @lookKept.
  ///
  /// In en, this message translates to:
  /// **'The frame-by-frame choice is kept ({count, plural, =1{1 frame} other{{count} frames}}), but not used now.'**
  String lookKept(int count);

  /// No description provided for @rollExposure.
  ///
  /// In en, this message translates to:
  /// **'Roll exposure'**
  String get rollExposure;

  /// No description provided for @filterNone.
  ///
  /// In en, this message translates to:
  /// **'no filter'**
  String get filterNone;

  /// No description provided for @filterYellow.
  ///
  /// In en, this message translates to:
  /// **'yellow'**
  String get filterYellow;

  /// No description provided for @filterDeepYellow.
  ///
  /// In en, this message translates to:
  /// **'deep yellow'**
  String get filterDeepYellow;

  /// No description provided for @filterOrange.
  ///
  /// In en, this message translates to:
  /// **'orange'**
  String get filterOrange;

  /// No description provided for @filterRed.
  ///
  /// In en, this message translates to:
  /// **'red'**
  String get filterRed;

  /// No description provided for @filterYellowGreen.
  ///
  /// In en, this message translates to:
  /// **'yellow-green'**
  String get filterYellowGreen;

  /// No description provided for @filterGreen.
  ///
  /// In en, this message translates to:
  /// **'green'**
  String get filterGreen;

  /// No description provided for @filterBlue.
  ///
  /// In en, this message translates to:
  /// **'blue'**
  String get filterBlue;

  /// No description provided for @filterCollodion.
  ///
  /// In en, this message translates to:
  /// **'like wet collodion'**
  String get filterCollodion;

  /// No description provided for @filterNamed.
  ///
  /// In en, this message translates to:
  /// **'{colour} filter'**
  String filterNamed(String colour);

  /// No description provided for @saysFilterNone.
  ///
  /// In en, this message translates to:
  /// **'The picture as it is now.'**
  String get saysFilterNone;

  /// No description provided for @saysFilterYellow.
  ///
  /// In en, this message translates to:
  /// **'A darker sky, clouds stand out.'**
  String get saysFilterYellow;

  /// No description provided for @saysFilterDeepYellow.
  ///
  /// In en, this message translates to:
  /// **'A darker sky still.'**
  String get saysFilterDeepYellow;

  /// No description provided for @saysFilterOrange.
  ///
  /// In en, this message translates to:
  /// **'Dark sky, lighter skin.'**
  String get saysFilterOrange;

  /// No description provided for @saysFilterRed.
  ///
  /// In en, this message translates to:
  /// **'Very dark sky, light skin.'**
  String get saysFilterRed;

  /// No description provided for @saysFilterYellowGreen.
  ///
  /// In en, this message translates to:
  /// **'Lighter leaves, a slightly darker sky.'**
  String get saysFilterYellowGreen;

  /// No description provided for @saysFilterGreen.
  ///
  /// In en, this message translates to:
  /// **'Light leaves, dark reds.'**
  String get saysFilterGreen;

  /// No description provided for @saysFilterBlue.
  ///
  /// In en, this message translates to:
  /// **'Pale sky, dark leaves.'**
  String get saysFilterBlue;

  /// No description provided for @saysFilterCollodion.
  ///
  /// In en, this message translates to:
  /// **'Like wet collodion.'**
  String get saysFilterCollodion;

  /// No description provided for @filterBoxTop.
  ///
  /// In en, this message translates to:
  /// **'Colour filter'**
  String get filterBoxTop;

  /// No description provided for @filterBoxBand.
  ///
  /// In en, this message translates to:
  /// **'For B&W film'**
  String get filterBoxBand;

  /// No description provided for @filterBoxNone1.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get filterBoxNone1;

  /// No description provided for @filterBoxNone2.
  ///
  /// In en, this message translates to:
  /// **'Filter'**
  String get filterBoxNone2;

  /// No description provided for @filterBoxCollodion1.
  ///
  /// In en, this message translates to:
  /// **'Wet'**
  String get filterBoxCollodion1;

  /// No description provided for @filterBoxCollodion2.
  ///
  /// In en, this message translates to:
  /// **'Plate'**
  String get filterBoxCollodion2;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['bg', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'bg':
      return AppLocalizationsBg();
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
