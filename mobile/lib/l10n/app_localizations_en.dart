// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get close => 'Close';

  @override
  String get back => 'Back';

  @override
  String get more => 'More';

  @override
  String get cancel => 'Cancel';

  @override
  String get yes => 'Yes';

  @override
  String get no => 'No';

  @override
  String get all => 'All';

  @override
  String get settings => 'Settings';

  @override
  String roll(String roll) {
    return 'Roll $roll';
  }

  @override
  String rollCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rolls',
      one: '1 roll',
    );
    return '$_temp0';
  }

  @override
  String photoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '1 photo',
    );
    return '$_temp0';
  }

  @override
  String get busy => 'Not while developing or copying.';

  @override
  String get onThePhone => 'On the phone';

  @override
  String get onTheCard => 'On the card';

  @override
  String get memoryCard => 'Memory card';

  @override
  String get cardName => 'Card';

  @override
  String get rawCopies => 'The RAW file copies';

  @override
  String get rollsOnPhone => 'The rolls on the phone';

  @override
  String freeSpace(String size) {
    return '$size free';
  }

  @override
  String get photosGoTo => 'Photos go to';

  @override
  String photosGoToPath(String path) {
    return 'Photos go to $path';
  }

  @override
  String photosGoToGallery(String path) {
    return 'Photos go to the gallery, in $path.';
  }

  @override
  String get shotAsJpeg => 'shot as JPEG, no RAW';

  @override
  String get rawNotOnCard => 'the RAW file is not on the card';

  @override
  String get cardGoneTip => 'The card is not in the phone';

  @override
  String get cardGoneToast => 'The card is not in the phone.';

  @override
  String get cardUnreadable => 'The card cannot be read.';

  @override
  String get monthsShort => 'JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC';

  @override
  String shortDate(String day, String month, String year) {
    return '$day $month $year';
  }

  @override
  String get errorPickedNoDcim =>
      'This folder has no DCIM: it is not a camera card.';

  @override
  String get errorNoDcim => 'There is no DCIM here: it is not a camera card.';

  @override
  String get errorNoKept =>
      'There are no rolls with copied RAW files on the phone yet.';

  @override
  String get errorUnreadable => 'The card could not be read.';

  @override
  String get errorUnreadableAgain => 'The card could not be read again.';

  @override
  String get brandBefore => 'FOR ';

  @override
  String get brandAfter => ' ROLLS';

  @override
  String get readCardAgain => 'Read the card again';

  @override
  String get cardReadAgain => 'The card was read again.';

  @override
  String get noCardShort => 'no card';

  @override
  String get rawCopiesOnPhone => 'The RAW file copies on the phone.';

  @override
  String get tapToOpenCard => 'Tap to open the card.';

  @override
  String get tapForOtherSource => 'Tap for another source.';

  @override
  String get cardInPhoneTapOther =>
      'The card is in the phone. Tap for another source.';

  @override
  String get chooseCard => 'Choose the card…';

  @override
  String get foundIt => 'Found it';

  @override
  String get openingIt => 'Opening it.';

  @override
  String get theCard => 'The card';

  @override
  String get readingRolls => 'Reading the rolls…';

  @override
  String get whichCard => 'Which card?';

  @override
  String get moreThanOneCard => 'There is more than one card in the phone.';

  @override
  String foundDrive(String drive) {
    return 'Found $drive';
  }

  @override
  String get aDrive => 'a drive';

  @override
  String needsAccess(String drive) {
    return 'Choose the main folder of $drive (the one with DCIM) to open it.';
  }

  @override
  String get theCardLower => 'the card';

  @override
  String get chooseMainFolder => 'Choose the main folder…';

  @override
  String get insertCard => 'Insert the card';

  @override
  String get cardAbsentLede =>
      'The card is not in the phone. Insert it (with a USB reader) and the rolls will open by themselves.';

  @override
  String get otherCard => 'Another card…';

  @override
  String get noCardLede =>
      'Insert the card from the camera into the phone (with a USB reader), or a flash drive with a copy of the card, and choose its main folder, the one with DCIM. After that the rolls will open by themselves.';

  @override
  String get pickerHelp =>
      'Android will show a folder picker: open the card (or the flash drive) and tap “Use this folder”. The choice is remembered.';

  @override
  String get otherFolder => 'Another folder…';

  @override
  String get rolls => 'Rolls';

  @override
  String get rollsBack => 'Rolls';

  @override
  String get frames => 'Frames';

  @override
  String get statRolls => 'rolls';

  @override
  String get statPhotos => 'photos';

  @override
  String get statToDevelop => 'to develop';

  @override
  String get statRawData => 'RAW data';

  @override
  String toTheCard(String name) {
    return 'To the card $name';
  }

  @override
  String get otherSource => 'Another source';

  @override
  String foldersLike(String name) {
    return 'Folders like $name';
  }

  @override
  String mfilmFilms(String version) {
    return 'M-Film films $version · full resolution';
  }

  @override
  String get toDevelop => 'To develop';

  @override
  String get developedFilter => 'Developed';

  @override
  String get selectAll => 'Select all';

  @override
  String get allDeveloped => 'Everything is developed';

  @override
  String get noRollsHere => 'No rolls here';

  @override
  String get seeAllHint => 'See “All” to develop a roll again.';

  @override
  String get noMfilmRolls =>
      'There are no M-Film rolls on the card (DCIM/*/ROLL_nnn.TXT).';

  @override
  String get cardInPhoneToCard =>
      'The card is in the phone: “To the card” opens it.';

  @override
  String copyingRawProgress(String roll, int done, int total) {
    return 'Roll $roll: copying the RAW files, $done of $total…';
  }

  @override
  String toDevelopCount(int count) {
    return '$count to develop';
  }

  @override
  String toDevelopAndDeveloped(int count, int done) {
    return '$count to develop, $done already developed';
  }

  @override
  String get clear => 'Clear';

  @override
  String get developEllipsis => 'Develop…';

  @override
  String framesOf(int count, int total) {
    return '$count of $total frames';
  }

  @override
  String get kindMono => 'B&W';

  @override
  String get kindCross => 'cross';

  @override
  String get kindSlide => 'slide';

  @override
  String get kindNegative => 'negative';

  @override
  String get rawFilesOnCard => 'The RAW files are on the card';

  @override
  String developedPhotosIn(int count, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count developed photos',
      one: '1 developed photo',
    );
    return '$_temp0 in $folder';
  }

  @override
  String rawCopiedIn(int count, int total, String folder) {
    return '$count of $total RAW files copied to $folder/RAW';
  }

  @override
  String get placeCard => 'Card';

  @override
  String get placeDeveloped => 'Developed';

  @override
  String placeDevelopedPart(int count, int total) {
    return 'Developed $count/$total';
  }

  @override
  String get placeRawCopy => 'RAW copy';

  @override
  String placeRawCopyPart(int count, int total) {
    return 'RAW copy $count/$total';
  }

  @override
  String get inCameraRewind => 'In the camera · rewind';

  @override
  String get rewindTip => 'Rewind the roll, as in the camera';

  @override
  String get unknownFilm => 'Unknown film';

  @override
  String asFilm(String film) {
    return 'as $film';
  }

  @override
  String get asOtherFilmTip => 'Developed as another film';

  @override
  String get wholeRoll => 'The whole roll';

  @override
  String get keepRawTip => 'Keep the RAW files on the phone';

  @override
  String keepRawTipPart(int count, int total) {
    return 'Keep the RAW files on the phone ($count of $total are already there)';
  }

  @override
  String get deleteFromPhoneTip => 'Delete from the phone';

  @override
  String get deleteFromCardTip => 'Delete from the card';

  @override
  String get stillInCameraTip =>
      'The roll is still in the camera: rewind it first (the “In the camera · rewind” button)';

  @override
  String selectedOf(int count, int total) {
    return '$count of $total selected';
  }

  @override
  String get notDeveloped => 'Not developed';

  @override
  String get none => 'None';

  @override
  String get sizeSmall => 'Small';

  @override
  String get sizeMedium => 'Medium';

  @override
  String get sizeLarge => 'Large';

  @override
  String selectFrame(int frame) {
    return 'Select frame $frame';
  }

  @override
  String get developedBadge => 'developed';

  @override
  String frameNo(String frame) {
    return 'Frame $frame';
  }

  @override
  String get frameDeveloped => 'developed';

  @override
  String get brokenLog =>
      'The roll\'s log is incomplete: it has no film and no list of frames.';

  @override
  String brokenRewound(String shot, String total) {
    return 'The camera only recorded that it was rewound after $shot of $total frames.';
  }

  @override
  String get nothingToDevelopHere => 'There is nothing to develop.';

  @override
  String evFrame(String frame, String ev) {
    return 'Frame $frame · EV $ev';
  }

  @override
  String get evOff => 'EV — choose a frame';

  @override
  String get evHint => 'Tap a photo to correct its exposure';

  @override
  String get evTip =>
      'This frame\'s exposure when developed: + lighter, − darker.';

  @override
  String get darker => 'Darker';

  @override
  String get lighter => 'Lighter';

  @override
  String get developAgain => 'Develop again';

  @override
  String get openFolder => 'Open the folder';

  @override
  String get keepRawMenu => 'Keep the RAW on the phone';

  @override
  String get deleteFromPhone => 'Delete from the phone…';

  @override
  String get rewindRoll => 'Rewind the roll';

  @override
  String get developAsOther => 'Develop as another film…';

  @override
  String get deleteFromCard => 'Delete from the card';

  @override
  String get showPhoto => 'Show the photo';

  @override
  String rollFrame(String roll, String frame) {
    return 'Roll $roll · frame $frame';
  }

  @override
  String get filmNotKnown => 'This version does not know this roll\'s film.';

  @override
  String get busyCardWrite =>
      'Nothing is written to the card while developing.';

  @override
  String get alreadyRewound => 'The roll is already rewound.';

  @override
  String rewindTitle(String roll) {
    return 'Rewind roll $roll';
  }

  @override
  String get rewindExplain =>
      'The same as “Rewind roll” in the camera: the roll counts as finished and the camera will not shoot on it any more. The next time it is switched on, it will wait for a new film.';

  @override
  String get framesShot => 'Frames shot';

  @override
  String shotOf(int shot, int total) {
    return '$shot of $total';
  }

  @override
  String get rewoundLine => '“rewound” line in the log';

  @override
  String get cameraNoRoll => 'Camera: no roll loaded';

  @override
  String unshotLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unshot frames are left: they will be lost',
      one: '1 unshot frame is left: it will be lost',
    );
    return '$_temp0, as with a real roll.';
  }

  @override
  String get rewindFinal =>
      'Rewinding cannot be undone. The photos stay on the card.';

  @override
  String rewindNotDone(String roll) {
    return 'Roll $roll was not rewound.';
  }

  @override
  String rewindNotDoneLog(String roll) {
    return 'Roll $roll was not rewound: the camera counts it as rewound, but the log could not be written.';
  }

  @override
  String rewound(String roll) {
    return 'Roll $roll is rewound.';
  }

  @override
  String get stillInCamera =>
      'The roll is still in the camera: rewind it first.';

  @override
  String get busyCardDelete =>
      'Nothing is deleted from the card while developing.';

  @override
  String get nothingToDelete =>
      'There is nothing to delete from the card for this roll.';

  @override
  String rawFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW files',
      one: '1 RAW file',
    );
    return '$_temp0';
  }

  @override
  String withCopyOnPhone(String count) {
    return '$count with a copy on the phone';
  }

  @override
  String get allLower => 'all';

  @override
  String jpegBeside(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count JPEGs beside the RAW files',
      one: '1 JPEG beside the RAW file',
    );
    return '$_temp0';
  }

  @override
  String cameraPrints(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count prints by the camera',
      one: '1 print by the camera',
    );
    return '$_temp0';
  }

  @override
  String get rollLog => 'The roll\'s log';

  @override
  String get rollLogs => 'The roll\'s logs';

  @override
  String deleteTitle(String roll) {
    return 'Delete roll $roll from the card';
  }

  @override
  String get deleteBrokenIntro =>
      'This roll\'s log is incomplete and it has no frames. This will be deleted from the card:';

  @override
  String get deleteIntro => 'This will be deleted from the card:';

  @override
  String deleteTotal(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return 'Total: $_temp0, $size. Deleting cannot be undone.';
  }

  @override
  String undevelopedLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count frames are not developed yet: they will be lost.',
      one: '1 frame is not developed yet: it will be lost.',
    );
    return '$_temp0';
  }

  @override
  String iUnderstand(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'I understand, these frames will be lost',
      one: 'I understand, the frame will be lost',
    );
    return '$_temp0';
  }

  @override
  String get notDeleted => 'The roll was not deleted.';

  @override
  String partlyDeleted(String roll, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files stayed',
      one: '1 file stayed',
    );
    return 'Roll $roll is only partly deleted: $_temp0 on the card.';
  }

  @override
  String deletedFromCard(String roll, String size) {
    return 'Roll $roll is deleted from the card: $size freed.';
  }

  @override
  String keepCopying(String roll) {
    return 'Roll $roll: copying the RAW files…';
  }

  @override
  String keepFailed(String roll) {
    return 'Roll $roll: the RAW files were not copied.';
  }

  @override
  String keepStopped(String roll) {
    return 'Roll $roll: copying stopped.';
  }

  @override
  String keepSomeFailed(String roll, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW files were not copied',
      one: '1 RAW file was not copied',
    );
    return 'Roll $roll: $_temp0.';
  }

  @override
  String keepDone(String roll, int count) {
    return 'Roll $roll: the RAW files are on the phone ($count).';
  }

  @override
  String get trashNoteGallery =>
      'The photos go to the gallery\'s trash and can be restored from there. The RAW copies are deleted for good. Nothing changes on the card.';

  @override
  String get trashNotePermanent =>
      'They are deleted for good. Nothing changes on the card.';

  @override
  String get trashNoteTrash =>
      'They go to the trash and can be restored from there. Nothing changes on the card.';

  @override
  String trashTitle(String roll) {
    return 'Roll $roll from the phone';
  }

  @override
  String inFolder(String folder) {
    return 'In $folder:';
  }

  @override
  String get onlyRawCopies => 'Only the RAW copies';

  @override
  String onlyRawCopiesSub(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW files',
      one: '1 RAW file',
    );
    return '$_temp0 and the log in RAW/. The photos stay.';
  }

  @override
  String get rollLeavesList => 'The roll disappears from this list.';

  @override
  String get noRawCopies => 'There are no RAW copies.';

  @override
  String rawCopyCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW copies',
      one: '1 RAW copy',
    );
    return '$_temp0';
  }

  @override
  String photosAndRawCopies(String photos, String raw) {
    return '$photos and $raw';
  }

  @override
  String wholeFolder(String what) {
    return '$what: the whole folder.';
  }

  @override
  String get moveToTrash => 'Move to trash';

  @override
  String trashDeclined(String roll) {
    return 'Roll $roll was not moved to the trash.';
  }

  @override
  String rawCopiesDeleted(String roll) {
    return 'The RAW copies of roll $roll are deleted.';
  }

  @override
  String rawCopiesTrashed(String roll) {
    return 'The RAW copies of roll $roll are in the trash.';
  }

  @override
  String rollTrashed(String roll) {
    return 'Roll $roll is in the trash.';
  }

  @override
  String filmForRoll(String roll) {
    return 'Film for roll $roll';
  }

  @override
  String get searchFilm => 'Search films';

  @override
  String get rollsOwnFilm => 'The roll\'s own film';

  @override
  String unknownToVersion(String film) {
    return '$film · unknown to this version';
  }

  @override
  String get noSuchFilm => 'No such film.';

  @override
  String willDevelopAs(String roll, String film) {
    return 'Roll $roll will be developed as $film.';
  }

  @override
  String get developTitle => 'Develop';

  @override
  String get savesTo => 'Saves to';

  @override
  String get thePhoto => 'The photo';

  @override
  String get size => 'Size';

  @override
  String get sizeHalfSub => '2592 × 1728, like the camera\'s Large';

  @override
  String get sizeFullSub => '5184 × 3456, every pixel of the RAW';

  @override
  String get sizeFull => 'Full';

  @override
  String get sizeHalf => 'Half';

  @override
  String get jpegQuality => 'JPEG quality';

  @override
  String get jpegQualitySub =>
      'Colour is kept at full resolution (4:4:4). 95 is a good place to stop.';

  @override
  String get extras => 'Extras';

  @override
  String get dust => 'Dust and hairs';

  @override
  String get dustSub =>
      'Specks of dust and hairs on the film, different on every frame.';

  @override
  String get border => 'Film border';

  @override
  String get borderSub =>
      'The black edge of the film around the photo, as when scanning.';

  @override
  String get dateStamp => 'Date stamp';

  @override
  String get dateStampSub =>
      'The date in the lower right corner, in orange, as the camera prints it.';

  @override
  String photosToDevelop(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '1 photo',
    );
    return '$_temp0 to develop';
  }

  @override
  String get startDeveloping => 'Start developing';

  @override
  String get nothingChosenToDevelop =>
      'Nothing to develop: the chosen frames are already developed.';

  @override
  String framesCorrected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count frames',
      one: '1 frame',
    );
    return '$_temp0 with a correction';
  }

  @override
  String get developedReplaced => '(the developed ones are replaced)';

  @override
  String get otherFilm => 'Another film';

  @override
  String get rawFilesKicker => 'RAW files';

  @override
  String get keepCopy => 'Keep a copy on the phone';

  @override
  String get keepCopySub =>
      'When developing, each RAW file and the roll\'s log are copied to the roll\'s folder, in RAW/ (about 25 MB per frame). The roll can then be developed again without the card, and the card can be erased without worry. Only what is developed is copied. The copies are in the app\'s storage and are deleted with it.';

  @override
  String photosInGallery(String path) {
    return 'The photos are in the gallery, in $path.';
  }

  @override
  String get galleryNote =>
      'They show in the phone\'s gallery. Folders like 001-2026-12-05, one for each roll.';

  @override
  String get withoutCard => 'Without the card';

  @override
  String get rollsOnPhoneSub =>
      'Rolls whose RAW files were copied open and develop again without the card.';

  @override
  String get open => 'Open';

  @override
  String get otherCardOrDrive => 'Another card or flash drive';

  @override
  String get otherCardOrDriveSub =>
      'Choose the card\'s main folder (the one with DCIM). A USB flash drive with a copy of the card works too. The choice is remembered and the card opens by itself whenever it is in the phone.';

  @override
  String get choose => 'Choose…';

  @override
  String get language => 'Language';

  @override
  String get languageSub => '“System” follows the phone\'s language.';

  @override
  String get languageSystem => 'System';

  @override
  String get developerLabel => 'DEVELOPER';

  @override
  String get phaseStopping => 'Stopping…';

  @override
  String get phaseGettingReady => 'Getting ready';

  @override
  String get phaseDone => 'Done';

  @override
  String get developing => 'Developing';

  @override
  String frameInDeveloper(String frame) {
    return 'Frame $frame is in the developer';
  }

  @override
  String get copyingRawFile => 'copying the RAW file';

  @override
  String get drying => 'Drying…';

  @override
  String get findingFrames => 'Finding the frames…';

  @override
  String get statDeveloped => 'developed';

  @override
  String get statLeft => 'left';

  @override
  String get statAtATime => 'at a time';

  @override
  String get stop => 'Stop';

  @override
  String frameOfRoll(int frame, int frames, int roll, int rolls) {
    return 'Frame $frame of $frames · roll $roll of $rolls';
  }

  @override
  String get inTheDeveloper => ' in the developer';

  @override
  String get seconds => 'SECONDS';

  @override
  String get developingPreview => 'Developing the preview';

  @override
  String failedFrames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'FAILED FRAMES',
      one: 'FAILED FRAME',
    );
    return '$_temp0';
  }

  @override
  String get unknownError => 'unknown error';

  @override
  String errorDetail(String detail) {
    return 'Error: $detail';
  }

  @override
  String frameError(int frame, String detail) {
    return 'Error: frame $frame: $detail';
  }

  @override
  String infoBrokenLog(String roll) {
    return 'Roll $roll: the log has no film and no frames, there is nothing to develop.';
  }

  @override
  String infoUnknownFilm(String roll, String film) {
    return 'Roll $roll: this version does not know the film $film, the roll was skipped.';
  }

  @override
  String infoNoRaw(int frame, String why, String name) {
    return 'Frame $frame: $why ($name).';
  }

  @override
  String infoLogNotCopied(String roll, String detail) {
    return 'Roll $roll: the log was not copied ($detail).';
  }

  @override
  String get stoppedBeforeFirst => 'Stopped before the first photo';

  @override
  String get noNewPhotos => 'No new photos';

  @override
  String get alreadyDeveloped => 'The chosen frames are already developed.';

  @override
  String contactSheetHead(
    String roll,
    String film,
    String count,
    String total,
    String loaded,
  ) {
    return 'ROLL $roll   $film   $count/$total EXP   LOADED $loaded';
  }

  @override
  String get stopped => 'Stopped';

  @override
  String get developed => 'Developed';

  @override
  String get nothingToDevelop => 'Nothing to develop';

  @override
  String get lightsOn => 'Lights on';

  @override
  String photosInTime(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos',
      one: '1 photo',
    );
    return '$_temp0 in $time';
  }

  @override
  String failedCount(int count) {
    return '$count failed';
  }

  @override
  String photosAlsoInGallery(String path) {
    return 'The photos are also in the gallery, in $path.';
  }

  @override
  String get showPhotos => 'Show the photos';

  @override
  String get developMore => 'Develop more';

  @override
  String get photoDidNotOpen => 'The photo did not open.';

  @override
  String get licences => 'Licences';

  @override
  String get licencesLegalese =>
      'GPL-3.0-or-later. Not part of M-Film and not made by its authors.';
}
