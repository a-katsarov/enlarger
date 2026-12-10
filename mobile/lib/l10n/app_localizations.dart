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
  /// **'There are no rolls with copied RAW files on the phone yet.'**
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
  /// **'Found it'**
  String get foundIt;

  /// No description provided for @openingIt.
  ///
  /// In en, this message translates to:
  /// **'Opening it.'**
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
  /// **'Another source'**
  String get otherSource;

  /// No description provided for @foldersLike.
  ///
  /// In en, this message translates to:
  /// **'Folders like {name}'**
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

  /// No description provided for @willDevelopAs.
  ///
  /// In en, this message translates to:
  /// **'Roll {roll} will be developed as {film}.'**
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
  /// **'Colour is kept at full resolution (4:4:4). 95 is a good place to stop.'**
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
  /// **'The date in the lower right corner, in orange, as the camera prints it.'**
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

  /// No description provided for @developedReplaced.
  ///
  /// In en, this message translates to:
  /// **'(the developed ones are replaced)'**
  String get developedReplaced;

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
