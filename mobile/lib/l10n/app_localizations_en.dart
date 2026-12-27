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
  String get errorNoKept => 'There are no rolls on the phone yet.';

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
  String get foundIt => 'The card is in';

  @override
  String get openingIt => 'Reading its rolls.';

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
  String get otherSource => 'Change the source…';

  @override
  String foldersLike(String name) {
    return 'A folder for each roll: $name';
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
  String get selectNone => 'Select none';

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
  String get similarTo => 'similar to';

  @override
  String likeName(String name) {
    return 'like $name';
  }

  @override
  String onPaperLike(String paper) {
    return 'on a paper like $paper';
  }

  @override
  String chooseLike(String name) {
    return 'Choose “like $name”';
  }

  @override
  String developLike(String film) {
    return 'Develop like $film';
  }

  @override
  String get makersNote =>
      'Enlarger’s films and papers are its own profiles, made to look similar to the products they name. They are not copies of them. Enlarger is not affiliated with their makers, and the names are trade marks of their owners.';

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
  String onlyThisVersion(String what) {
    return '$what; the other versions in the folder stay.';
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
    return 'Roll $roll will be developed $film.';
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
      'Colour at full resolution (4:4:4). Above 95 the file grows and the difference hardly shows.';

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
      'The date as the camera puts it on the film: small, in white with an orange glow, all white on black and white film. It turns with the frame.';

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

  @override
  String get again => 'Again';

  @override
  String get alreadyRewoundShort => 'already rewound';

  @override
  String backToOwnProfile(String film) {
    return '$film again';
  }

  @override
  String backToOwnFilm(String film) {
    return 'Like $film again';
  }

  @override
  String get backToZero => 'Back to ±0';

  @override
  String get boxKindCinema => 'Cinema';

  @override
  String get boxKindCross => 'Slide · cross';

  @override
  String get boxKindMono => 'Black and white';

  @override
  String get boxKindNegative => 'Colour negative';

  @override
  String get boxKindSlide => 'Slide';

  @override
  String get busySource =>
      'While developing or copying, the source does not change.';

  @override
  String get camera => 'Camera';

  @override
  String cameraByCable(String name) {
    return '$name on the cable';
  }

  @override
  String get cameraKicker => 'Camera on a cable';

  @override
  String get cameraSettingSub =>
      'Connect the camera with a USB cable (OTG): it shows up among the sources and its rolls are only read. Rewinding and deleting stay with the card.';

  @override
  String cardNamed(String name) {
    return 'Card $name';
  }

  @override
  String get chooseAFilm => 'Choose a film';

  @override
  String get chooseShort => 'Choose';

  @override
  String get chooseSourceTip => 'Where the rolls come from';

  @override
  String chosenOf(int count, int total) {
    return '$count of $total';
  }

  @override
  String get contactSheet => 'Contact sheet';

  @override
  String get contactSheetSub =>
      'After developing, one JPEG with all the roll\'s prints, their numbers, the film and the date, beside the prints.';

  @override
  String darkerBy(String stops) {
    return 'Darker, $stops stop';
  }

  @override
  String get decimalMark => '.';

  @override
  String get deleteFromCardSub =>
      'The RAW files and the log · cannot be undone';

  @override
  String get deleteFromPhoneSub => 'Only the RAW copies, or the whole folder';

  @override
  String get developAgainSub => 'as a new version, or in place of the old one';

  @override
  String get againTitle => 'Already developed frames';

  @override
  String get againNew => 'New version';

  @override
  String get againReplace => 'Replace the old';

  @override
  String againNewHint(String dir) {
    return 'The old photos stay. The new ones go to $dir';
  }

  @override
  String get againNewHintMany =>
      'The old photos stay. The new ones go to new folders.';

  @override
  String get againReplaceHint => 'The old photos of these frames will be lost.';

  @override
  String developWith(String film) {
    return 'Develop with $film';
  }

  @override
  String developedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count developed photos',
      one: '1 developed photo',
    );
    return '$_temp0';
  }

  @override
  String get developingNow => 'Developing';

  @override
  String get errorCameraRefused =>
      'The camera did not open: allow the access, or it does not speak PTP.';

  @override
  String exposeFrames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Expose $count frames',
      one: 'Expose 1 frame',
    );
    return '$_temp0';
  }

  @override
  String get extraBorder => 'border';

  @override
  String get extraDate => 'date';

  @override
  String get extraDust => 'dust';

  @override
  String get extraSheet => 'contact sheet';

  @override
  String filmNowAndOwn(String now, String own) {
    return 'now $now · on the roll: $own';
  }

  @override
  String filmOwn(String film) {
    return 'the roll\'s: $film';
  }

  @override
  String filmUnknownWarning(String film) {
    return 'This version does not know the roll\'s film ($film): choose what to develop it as.';
  }

  @override
  String get filmWarningBefore =>
      'The camera shot with the settings for a film like ';

  @override
  String get filmWarningBeforeOwn => 'The roll was loaded with ';

  @override
  String get filmWarningAfter =>
      '. With another film the result will not look as true.';

  @override
  String get folderOfChoice => 'Folder of your choice…';

  @override
  String get folderOfChoiceSub => 'A copy of a card, or a folder with DCIM';

  @override
  String frameCaption(String frame, String format, String size) {
    return 'FRAME $frame · $format · $size';
  }

  @override
  String frameCaptionNumber(String frame) {
    return 'FRAME $frame';
  }

  @override
  String frameDidNotComeOut(int frame, String why) {
    return 'Frame $frame did not come out: $why.';
  }

  @override
  String frameStops(String stops) {
    return '$stops stop';
  }

  @override
  String get framesKicker => 'Frames';

  @override
  String get goBack => 'Back';

  @override
  String get groupCinema => 'Cinema';

  @override
  String get groupColour => 'Colour';

  @override
  String get groupSlide => 'Slide';

  @override
  String get inCameraShort => 'in the camera';

  @override
  String get inTheCamera => 'in the camera';

  @override
  String get inTheGallery => 'In the gallery';

  @override
  String get keepRawAlready => 'already on the phone';

  @override
  String keepRawSub(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0, $size · then the roll opens without the card';
  }

  @override
  String get lampLooking => 'the red lamp is on · looking for a card';

  @override
  String get lampOn => 'The lamp is on';

  @override
  String get lampReading => 'the red lamp is on · reading the card';

  @override
  String get needsAccessShort => 'Choose its main folder (the one with DCIM)';

  @override
  String get newVersionKicker => 'New version';

  @override
  String nextRoll(String roll, String film) {
    return 'Next roll: $roll $film';
  }

  @override
  String get noPrintsYet => 'nothing developed yet';

  @override
  String get noRollInEnlarger => 'No roll in the enlarger';

  @override
  String get noRollLede =>
      'Connect the camera with a cable or put the card in a reader on the phone. The rolls show up by themselves.';

  @override
  String get noRollsOnPhoneYet => 'none yet';

  @override
  String get nothingChosen => 'No frames ticked';

  @override
  String get nothingToKeep => 'nothing to copy';

  @override
  String get nowOpen => 'now';

  @override
  String get onlyOnCard => 'only with a card';

  @override
  String get openStaysOpen =>
      'What is open stays open until you choose something else.';

  @override
  String get otherFilmMenu => 'Another film…';

  @override
  String get otherFilmTag => 'other film';

  @override
  String get pace => 'Pace';

  @override
  String get paperFull => 'Full sheet';

  @override
  String get paperHalf => 'Half sheet';

  @override
  String get photosInGalleryBefore => 'The photos are in the gallery, in ';

  @override
  String get photosKicker => 'The photos';

  @override
  String get printSettingsLink => 'Size, pace, extras';

  @override
  String get printSheetTitle => 'The print';

  @override
  String printsInTime(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count prints in $time',
      one: '1 print in $time',
    );
    return '$_temp0';
  }

  @override
  String get readOnlyShort => 'read only';

  @override
  String get rewindSub => 'as “Rewind roll” in the camera';

  @override
  String rollBoxLabel(String roll, String film, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rolls',
      one: '1 roll',
    );
    return 'Roll $roll, $film. Change the roll ($_temp0)';
  }

  @override
  String get rollEvExplain =>
      'Added to each frame\'s own correction: roll +1 and frame −½ develop at +½.';

  @override
  String get rollMoreTip =>
      'More for the roll: keep the RAW files, open the folder, rewind, delete';

  @override
  String rollStops(String stops) {
    return 'roll $stops';
  }

  @override
  String rollTime(String secs) {
    return 'roll $secs s';
  }

  @override
  String rollsWithRawCopies(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rolls',
      one: '1 roll',
    );
    return '$_temp0';
  }

  @override
  String get screenStaysOn =>
      'The screen stays on while developing: on iPhone developing goes on only while the app is in front.';

  @override
  String get sdCardLabel => 'A card from the camera going into the reader';

  @override
  String searchAmongFilms(int count) {
    return 'Search among $count films';
  }

  @override
  String secondsShort(String secs) {
    return '$secs s';
  }

  @override
  String get shareSheet => 'Share the sheet';

  @override
  String get sheetMaking => 'Making the sheet…';

  @override
  String get sheetNotMade => 'The contact sheet was not made.';

  @override
  String sheetSavedAt(String path) {
    return 'The contact sheet is in $path.';
  }

  @override
  String get sourceLabel => 'Source';

  @override
  String get speedFast => 'Fast';

  @override
  String get speedFastLower => 'fast';

  @override
  String get speedFastSub => 'All the cores: the fastest; the phone gets warm.';

  @override
  String get speedLight => 'Light';

  @override
  String get speedLightLower => 'light';

  @override
  String get speedLightSub =>
      'A quarter of the cores: slower; the phone stays cool and the battery lasts longer.';

  @override
  String get speedMedium => 'Moderate';

  @override
  String get speedMediumLower => 'moderate';

  @override
  String get speedMediumSub => 'Half the cores.';

  @override
  String get statReady => 'ready';

  @override
  String get stateDeveloped => 'developed';

  @override
  String get stateJpeg => 'JPEG only';

  @override
  String get stateNoRaw => 'no RAW';

  @override
  String get stillInCameraShort =>
      'the roll is still in the camera: rewind it first';

  @override
  String get stopAfterFrame => 'Stop after this frame';

  @override
  String get stopNow => 'Stop now';

  @override
  String get swipeFramesHint => 'Swipe for the next or the previous frame';

  @override
  String timerLabel(String secs, String stops) {
    return 'Timer: $secs seconds, $stops stop';
  }

  @override
  String get updateCheckFailed => 'Google Play did not answer.';

  @override
  String get updateCheckNow => 'Look now';

  @override
  String get updateChecking => 'Looking…';

  @override
  String get updateInstall => 'Update';

  @override
  String get updatesOnOpen => 'Look when the app opens';

  @override
  String get updatesOnOpenSub =>
      'Asks Google Play when the app opens; Play downloads the new version and installs it when you restart the app.';

  @override
  String get usbHelp =>
      'A camera shows up as a still image device (PTP). If it is not here, check the cable (it must carry data) and the camera\'s USB mode.';

  @override
  String get usbNothing => 'Nothing on the USB port.';

  @override
  String get usbOtg => 'USB OTG';

  @override
  String get whatPhoneSees => 'What does the phone see?';

  @override
  String get whereFrom => 'Where do we load from?';

  @override
  String get whereFromLede => 'Choose where the rolls are.';

  @override
  String get withoutTheCard => 'without the card';

  @override
  String lighterBy(String stops) {
    return 'Lighter, $stops stop';
  }

  @override
  String minutesSeconds(int min, int sec) {
    return '$min min $sec s';
  }

  @override
  String minutesOnly(int min) {
    return '$min min';
  }

  @override
  String get rawlessNote =>
      'Only the developed photos are here: without the RAW files the roll cannot be developed again.';

  @override
  String get noRawToDevelop => 'no RAW files on the phone';

  @override
  String get finishingFrame =>
      'Finishing the frame in the developer; no new one is started.';

  @override
  String get reopenMenu => 'Put back in the camera to finish…';

  @override
  String get reopenSub => 'to shoot the frames left';

  @override
  String get reopenWhyCard => 'only for a roll on the card';

  @override
  String get reopenNotLast =>
      'Only the last roll on the card can go back in the camera.';

  @override
  String get reopenFull =>
      'Every frame of the roll is shot: there is nothing left to finish.';

  @override
  String get reopenOpen => 'The roll is still in the camera.';

  @override
  String get reopenNoCfg =>
      'The card has no camera settings (ML/SETTINGS/FILMOS.CFG).';

  @override
  String reopenSpan(int count, int a, int b) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'frames $a–$b',
      one: 'frame $a',
    );
    return '$_temp0';
  }

  @override
  String reopenTitle(String roll) {
    return 'Roll $roll back in the camera';
  }

  @override
  String frameCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count frames',
      one: '1 frame',
    );
    return '$_temp0';
  }

  @override
  String reopenText(int from, String left) {
    return 'The camera goes on with the roll from frame $from, so the remaining $left can be shot.';
  }

  @override
  String reopenShotNow(int n) {
    return ' (the camera counts $n)';
  }

  @override
  String reopenRemoved(String span) {
    return 'Taken out of the roll\'s log: $span';
  }

  @override
  String get reopenNotOnCard => 'not on the card';

  @override
  String get reopenRemoveRewound => 'Taken out: the “rewound” line';

  @override
  String get reopenLoaded => 'The camera: the roll is loaded';

  @override
  String reopenWarn(int count, String span) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$span were counted by the camera with no photos for them: the camera counts every file made while the roll is loaded (a test shot with the roll inside, for example).',
      one:
          '$span was counted by the camera with no photo for it: the camera counts every file made while the roll is loaded (a test shot with the roll inside, for example).',
    );
    return '$_temp0';
  }

  @override
  String get reopenFinal =>
      'Put the card in the camera while it is switched off. The photos on the card are not touched.';

  @override
  String get reopenGo => 'Put back in the camera';

  @override
  String reopenFailed(String roll) {
    return 'Roll $roll was not put back.';
  }

  @override
  String reopenFailedCfg(String roll) {
    return 'Roll $roll was not put back: the log is fixed, but the camera\'s settings could not be written.';
  }

  @override
  String reopenDone(String roll, int from) {
    return 'Roll $roll is back in the camera: it goes on from frame $from.';
  }

  @override
  String get updateAvailableShort => 'There is a new version in Google Play.';

  @override
  String get updateNoneShort => 'This is the latest version.';

  @override
  String get updateDownloaded =>
      'The new version is downloaded: it is installed when the app restarts.';

  @override
  String get updateRestart => 'Restart with the new version';

  @override
  String noticeTitle(int done, int total) {
    return 'Developing: $done of $total';
  }

  @override
  String get noticeText => 'Enlarger goes on with the screen locked.';

  @override
  String get noticeTimeout =>
      'Android lets an app develop in the background for 6 hours a day, and they are up: Enlarger stops after the frame in the developer. Open it to develop the rest.';

  @override
  String get timeoutFinishing =>
      'Android\'s 6 hours a day for developing in the background are up: finishing the frame in the developer; no new one is started.';

  @override
  String get stoppedTimeout =>
      'Stopped: Android lets an app develop in the background for 6 hours a day. With Enlarger open, the rest can be developed now.';

  @override
  String get goesOnLocked =>
      'Developing goes on with the screen locked and in another app; the notification says how far it is.';

  @override
  String moveTitle(String path) {
    return 'The photos move to $path';
  }

  @override
  String moveBody(int count, String old, String path) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rolls are',
      one: '1 roll is',
    );
    return '$_temp0 still in $old. Move them to $path? Nothing is copied and nothing is lost; the gallery shows them there.';
  }

  @override
  String get notNow => 'Not now';

  @override
  String get moveGo => 'Move';

  @override
  String moveProgress(int done, int total) {
    return 'Moving the photos: roll $done of $total…';
  }

  @override
  String moveDone(int count, String path) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rolls are',
      one: '1 roll is',
    );
    return '$_temp0 in $path now.';
  }

  @override
  String moveLeft(int rolls, int count, String old) {
    String _temp0 = intl.Intl.pluralLogic(
      rolls,
      locale: localeName,
      other: '$rolls rolls moved',
      one: '1 roll moved',
    );
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos stayed',
      one: '1 photo stayed',
    );
    return '$_temp0; $_temp1 in $old (its name is taken, or it may not be moved).';
  }

  @override
  String moveDeclined(String old) {
    return 'Nothing moved: the photos stay in $old. Asked again the next time.';
  }

  @override
  String get moveFailed => 'The photos could not be moved.';

  @override
  String moveStill(int count, String old) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count rolls are',
      one: '1 roll is',
    );
    return '$_temp0 still in $old.';
  }

  @override
  String get boxKindOwn => 'Own';

  @override
  String get groupOwn => 'Own';

  @override
  String get newProfile => 'New profile…';

  @override
  String chooseThisFilm(String film) {
    return 'Choose $film';
  }

  @override
  String get lutErrOpen => 'The file could not be read.';

  @override
  String get lutErrTooBig => 'The table is too big.';

  @override
  String get lutErrInput => 'The input encoding is not known.';

  @override
  String get lutErrFormat => 'This is not a .cube file the darkroom can use.';

  @override
  String lutErrLine(String why, int line) {
    return '$why (line $line)';
  }

  @override
  String lutTooBigForPhone(String size) {
    return 'This LUT needs about $size of memory, more than the phone has free now. Choose a smaller one (33 or 65 points a side).';
  }

  @override
  String lutTight(String size) {
    return 'This LUT needs about $size of memory: close to what the phone has free. Developing may stop if other apps take memory.';
  }

  @override
  String get profileNeedsName => 'Give the profile a name.';

  @override
  String profileSaved(String name) {
    return 'The profile “$name” is saved.';
  }

  @override
  String profileDeleteTitle(String name) {
    return 'Take away “$name”';
  }

  @override
  String get profileDeleteBody =>
      'The profile and its LUT leave the app. Rolls set to it go back to their own film; photos developed with it stay.';

  @override
  String get profileDelete => 'Take the profile away';

  @override
  String get newProfileName => 'My film';

  @override
  String get newProfileTitle => 'New profile';

  @override
  String get profileTitle => 'Profile';

  @override
  String get save => 'Save';

  @override
  String get profileName => 'Name';

  @override
  String get profileBase => 'Base film';

  @override
  String get profileBaseSub =>
      'The stock film it starts from: its grain (from scans of real film), halation, softness and white balance. The stock film itself never changes.';

  @override
  String get change => 'Change';

  @override
  String get profileLut => 'Own LUT';

  @override
  String get profileLutSub =>
      'A .cube file in place of the base film\'s colours; the grain and the rest stay the base\'s.';

  @override
  String get profileNoLut => 'No LUT: the base film\'s colours';

  @override
  String get profileNoLutSub => 'Choose a .cube file…';

  @override
  String profileLutSize(int size, String memory) {
    return '$size points a side · about $memory of memory';
  }

  @override
  String get profileRemoveLut => 'No LUT';

  @override
  String get profileBox => 'The box';

  @override
  String get profileLook => 'Against the base';

  @override
  String get profileLookSub => '×1 is the base film as it is.';

  @override
  String get noGrain => 'No grain';

  @override
  String get grainSize => 'Grain size';

  @override
  String get grainAmount => 'Grain strength';

  @override
  String get halation => 'Halation';

  @override
  String get softness => 'Softness';

  @override
  String get whiteBalanceAsBase => 'White balance as the base';

  @override
  String get whiteBalance => 'White balance';

  @override
  String get profileNoIso =>
      'The speed (ISO) is only the label on the box: the darkroom measures each frame\'s noise.';

  @override
  String get lutLinear => 'Linear';

  @override
  String get ownProfiles => 'Own profiles';

  @override
  String get ownProfilesSub =>
      'Your own looks on a stock film: a LUT, the grain, halation, softness, white balance. They are in the film choice, under “Own”.';

  @override
  String unrolledTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos without a roll',
      one: '1 photo without a roll',
    );
    return '$_temp0';
  }

  @override
  String get unrolledSub => 'From a camera without M-Film: load them as a roll';

  @override
  String get loadRollTitle => 'Load a roll';

  @override
  String get loadRollLede =>
      'Choose the film and up to 36 photos; they are developed in the order they were shot, with the film\'s white balance. Nothing on the card changes.';

  @override
  String get loadRollFilm => 'Film';

  @override
  String loadRollPhotos(int count, int max) {
    return '$count of $max photos';
  }

  @override
  String loadRollGo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Load $count photos as a roll',
      one: 'Load 1 photo as a roll',
      zero: 'Choose photos',
    );
    return '$_temp0';
  }

  @override
  String loadRollDone(String roll) {
    return 'Roll $roll is loaded.';
  }

  @override
  String get loadRollFailed => 'The roll was not loaded.';

  @override
  String get loadRollMax => 'At most 36 photos.';

  @override
  String get unloadRoll => 'Take the roll away';

  @override
  String get unloadRollSub => 'loaded by hand · the photos and prints stay';

  @override
  String unloadedRoll(String roll) {
    return 'Roll $roll is taken away; its photos and prints stay.';
  }

  @override
  String get manualShort => 'loaded by hand';

  @override
  String tabletTimer(String no) {
    return 'Timer · frame $no';
  }

  @override
  String fromRolls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'from $count rolls',
      one: 'from 1 roll',
    );
    return '$_temp0';
  }

  @override
  String get keepRawShort => 'Keep RAW';

  @override
  String get deleteShort => 'Delete…';

  @override
  String get paper => 'Paper';

  @override
  String get paperBandMono => 'Black-and-white paper';

  @override
  String get paperBandColour => 'Colour paper';

  @override
  String filmOnPaper(String film, String paper) {
    return '$film on a paper like $paper';
  }

  @override
  String get saysMultigradeIvRc => 'Normal, neutral';

  @override
  String get saysMultigradeFbClassic => 'Contrasty, with more grain';

  @override
  String get saysMultigradeFbWarmtone => 'Warm tone, deep black';

  @override
  String get saysMultigradeRcCooltone => 'Slightly cool tone, more contrast';

  @override
  String get saysPolymaxFineArt => 'The deepest black';

  @override
  String get saysAzo => 'Gentle highlights, a lighter black';

  @override
  String get saysEktalure => 'Cream paper, brownish black';

  @override
  String get saysMulticontrastClassic => 'The most contrast, deep black';

  @override
  String get saysFomabromVariant => 'Soft shadows, a lighter black';

  @override
  String get saysPortraEndura => 'Soft, for portraits';

  @override
  String get saysSupraEndura => 'A little more saturated';

  @override
  String get saysEnduraPremier => 'Contrasty, the most saturated';

  @override
  String get saysEktacolorEdge => 'Saturated, a lighter black';

  @override
  String get saysFujiflex => 'Contrasty, mirror gloss';

  @override
  String get filter => 'Filter';

  @override
  String get lookRoll => 'Whole roll';

  @override
  String get lookByFrame => 'Frame by frame';

  @override
  String get lookByFrameShort => 'frame by frame';

  @override
  String lookAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'One choice for all $count frames',
      one: 'One choice for the 1 frame',
    );
    return '$_temp0';
  }

  @override
  String lookOnlyFrame(String no) {
    return 'Filter and paper: frame $no only';
  }

  @override
  String lookOnlyFramePaper(String no) {
    return 'Paper: frame $no only';
  }

  @override
  String get lookFilmForRoll => 'for the whole roll';

  @override
  String get lookApply => 'Apply to the whole roll';

  @override
  String lookApplied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Applied to all $count frames',
      one: 'Applied to the 1 frame',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Undo';

  @override
  String lookKept(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count frames',
      one: '1 frame',
    );
    return 'The frame-by-frame choice is kept ($_temp0), but not used now.';
  }

  @override
  String get rollExposure => 'Roll exposure';

  @override
  String get filterNone => 'no filter';

  @override
  String get filterYellow => 'yellow';

  @override
  String get filterDeepYellow => 'deep yellow';

  @override
  String get filterOrange => 'orange';

  @override
  String get filterRed => 'red';

  @override
  String get filterYellowGreen => 'yellow-green';

  @override
  String get filterGreen => 'green';

  @override
  String get filterBlue => 'blue';

  @override
  String get filterCollodion => 'like wet collodion';

  @override
  String filterNamed(String colour) {
    return '$colour filter';
  }

  @override
  String get saysFilterNone => 'The picture as it is now.';

  @override
  String get saysFilterYellow => 'A darker sky, clouds stand out.';

  @override
  String get saysFilterDeepYellow => 'A darker sky still.';

  @override
  String get saysFilterOrange => 'Dark sky, lighter skin.';

  @override
  String get saysFilterRed => 'Very dark sky, light skin.';

  @override
  String get saysFilterYellowGreen => 'Lighter leaves, a slightly darker sky.';

  @override
  String get saysFilterGreen => 'Light leaves, dark reds.';

  @override
  String get saysFilterBlue => 'Pale sky, dark leaves.';

  @override
  String get saysFilterCollodion => 'Like wet collodion.';

  @override
  String get filterBoxTop => 'Colour filter';

  @override
  String get filterBoxBand => 'For B&W film';

  @override
  String get filterBoxNone1 => 'No';

  @override
  String get filterBoxNone2 => 'Filter';

  @override
  String get filterBoxCollodion1 => 'Wet';

  @override
  String get filterBoxCollodion2 => 'Plate';
}
