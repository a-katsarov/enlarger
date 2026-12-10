// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Bulgarian (`bg`).
class AppLocalizationsBg extends AppLocalizations {
  AppLocalizationsBg([String locale = 'bg']) : super(locale);

  @override
  String get close => 'Затвори';

  @override
  String get back => 'Назад';

  @override
  String get more => 'Още';

  @override
  String get cancel => 'Отказ';

  @override
  String get yes => 'Да';

  @override
  String get no => 'Не';

  @override
  String get all => 'Всички';

  @override
  String get settings => 'Настройки';

  @override
  String roll(String roll) {
    return 'Лента $roll';
  }

  @override
  String rollCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ленти',
      one: '1 лента',
    );
    return '$_temp0';
  }

  @override
  String photoCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count снимки',
      one: '1 снимка',
    );
    return '$_temp0';
  }

  @override
  String get busy => 'Докато се проявява или копира, не може.';

  @override
  String get onThePhone => 'На телефона';

  @override
  String get onTheCard => 'На картата';

  @override
  String get memoryCard => 'Карта с памет';

  @override
  String get cardName => 'Карта';

  @override
  String get rawCopies => 'Копията на RAW файловете';

  @override
  String get rollsOnPhone => 'Лентите на телефона';

  @override
  String freeSpace(String size) {
    return '$size свободни';
  }

  @override
  String get photosGoTo => 'Снимките отиват в';

  @override
  String photosGoToPath(String path) {
    return 'Снимките отиват в $path';
  }

  @override
  String photosGoToGallery(String path) {
    return 'Снимките отиват в галерията, в $path.';
  }

  @override
  String get shotAsJpeg => 'заснет като JPEG, няма RAW';

  @override
  String get rawNotOnCard => 'RAW файлът го няма на картата';

  @override
  String get cardGoneTip => 'Картата я няма в телефона';

  @override
  String get cardGoneToast => 'Картата я няма в телефона.';

  @override
  String get cardUnreadable => 'Картата не може да се прочете.';

  @override
  String get monthsShort => 'ЯНУ ФЕВ МАР АПР МАЙ ЮНИ ЮЛИ АВГ СЕП ОКТ НОЕ ДЕК';

  @override
  String shortDate(String day, String month, String year) {
    return '$day $month $year';
  }

  @override
  String get errorPickedNoDcim =>
      'В тази папка няма DCIM: не е карта от камерата.';

  @override
  String get errorNoDcim => 'Тук няма DCIM: не е карта от камерата.';

  @override
  String get errorNoKept =>
      'На телефона още няма ленти с копирани RAW файлове.';

  @override
  String get errorUnreadable => 'Картата не се прочете.';

  @override
  String get errorUnreadableAgain => 'Картата не се прочете отново.';

  @override
  String get brandBefore => 'ЗА ЛЕНТИ ОТ ';

  @override
  String get brandAfter => '';

  @override
  String get readCardAgain => 'Прочети картата отново';

  @override
  String get cardReadAgain => 'Картата е прочетена отново.';

  @override
  String get noCardShort => 'картата я няма';

  @override
  String get rawCopiesOnPhone => 'Копията на RAW файловете на телефона.';

  @override
  String get tapToOpenCard => 'Докоснете, за да отворите картата.';

  @override
  String get tapForOtherSource => 'Докоснете за друг източник.';

  @override
  String get cardInPhoneTapOther =>
      'Картата е в телефона. Докоснете за друг източник.';

  @override
  String get chooseCard => 'Избери картата…';

  @override
  String get foundIt => 'Намерих я';

  @override
  String get openingIt => 'Отварям я.';

  @override
  String get theCard => 'Картата';

  @override
  String get readingRolls => 'Чета лентите…';

  @override
  String get whichCard => 'Коя карта?';

  @override
  String get moreThanOneCard => 'В телефона има повече от една карта.';

  @override
  String foundDrive(String drive) {
    return 'Намерих $drive';
  }

  @override
  String get aDrive => 'устройство';

  @override
  String needsAccess(String drive) {
    return 'Изберете главната папка на $drive (тази с DCIM), за да я отворите.';
  }

  @override
  String get theCardLower => 'картата';

  @override
  String get chooseMainFolder => 'Избери главната папка…';

  @override
  String get insertCard => 'Сложете картата';

  @override
  String get cardAbsentLede =>
      'Картата я няма в телефона. Сложете я (с четец през USB) и лентите ще се отворят сами.';

  @override
  String get otherCard => 'Друга карта…';

  @override
  String get noCardLede =>
      'Сложете картата от камерата в телефона (с четец през USB) или флашка с копие на картата и изберете главната ѝ папка, тази с DCIM. После лентите ще се отварят сами.';

  @override
  String get pickerHelp =>
      'Android ще покаже избор на папка: отворете картата (или флашката) и натиснете „Използване на тази папка“. Изборът се запомня.';

  @override
  String get otherFolder => 'Друга папка…';

  @override
  String get rolls => 'Ленти';

  @override
  String get rollsBack => 'Лентите';

  @override
  String get frames => 'Кадри';

  @override
  String get statRolls => 'ленти';

  @override
  String get statPhotos => 'снимки';

  @override
  String get statToDevelop => 'за проявяване';

  @override
  String get statRawData => 'RAW данни';

  @override
  String toTheCard(String name) {
    return 'Към картата $name';
  }

  @override
  String get otherSource => 'Друг източник';

  @override
  String foldersLike(String name) {
    return 'Папки като $name';
  }

  @override
  String mfilmFilms(String version) {
    return 'Филми на M-Film $version · пълна резолюция';
  }

  @override
  String get toDevelop => 'За проявяване';

  @override
  String get developedFilter => 'Проявени';

  @override
  String get selectAll => 'Избери всички';

  @override
  String get allDeveloped => 'Всичко е проявено';

  @override
  String get noRollsHere => 'Няма ленти тук';

  @override
  String get seeAllHint => 'Вижте „Всички“, за да проявите лента отново.';

  @override
  String get noMfilmRolls =>
      'На картата няма ленти на M-Film (DCIM/*/ROLL_nnn.TXT).';

  @override
  String get cardInPhoneToCard =>
      'Картата е в телефона: „Към картата“ я отваря.';

  @override
  String copyingRawProgress(String roll, int done, int total) {
    return 'Лента $roll: копирам RAW файловете, $done от $total…';
  }

  @override
  String toDevelopCount(int count) {
    return '$count за проявяване';
  }

  @override
  String toDevelopAndDeveloped(int count, int done) {
    return '$count за проявяване, $done вече проявени';
  }

  @override
  String get clear => 'Изчисти';

  @override
  String get developEllipsis => 'Прояви…';

  @override
  String framesOf(int count, int total) {
    return '$count от $total кадъра';
  }

  @override
  String get kindMono => 'Ч/Б';

  @override
  String get kindCross => 'крос';

  @override
  String get kindSlide => 'слайд';

  @override
  String get kindNegative => 'негатив';

  @override
  String get rawFilesOnCard => 'RAW файловете са на картата';

  @override
  String developedPhotosIn(int count, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count проявени снимки',
      one: '1 проявена снимка',
    );
    return '$_temp0 в $folder';
  }

  @override
  String rawCopiedIn(int count, int total, String folder) {
    return '$count от $total RAW файла са копирани в $folder/RAW';
  }

  @override
  String get placeCard => 'Карта';

  @override
  String get placeDeveloped => 'Проявена';

  @override
  String placeDevelopedPart(int count, int total) {
    return 'Проявена $count/$total';
  }

  @override
  String get placeRawCopy => 'RAW копие';

  @override
  String placeRawCopyPart(int count, int total) {
    return 'RAW копие $count/$total';
  }

  @override
  String get inCameraRewind => 'В камерата · навий';

  @override
  String get rewindTip => 'Навий лентата, както в камерата';

  @override
  String get unknownFilm => 'Непознат филм';

  @override
  String asFilm(String film) {
    return 'като $film';
  }

  @override
  String get asOtherFilmTip => 'Проявява се като друг филм';

  @override
  String get wholeRoll => 'Цялата лента';

  @override
  String get keepRawTip => 'Запази RAW файловете на телефона';

  @override
  String keepRawTipPart(int count, int total) {
    return 'Запази RAW файловете на телефона ($count от $total вече са там)';
  }

  @override
  String get deleteFromPhoneTip => 'Изтриване от телефона';

  @override
  String get deleteFromCardTip => 'Изтриване от картата';

  @override
  String get stillInCameraTip =>
      'Лентата е още в камерата: първо я навийте (бутона „В камерата · навий“)';

  @override
  String selectedOf(int count, int total) {
    return '$count от $total избрани';
  }

  @override
  String get notDeveloped => 'Непроявени';

  @override
  String get none => 'Нито един';

  @override
  String get sizeSmall => 'Малки';

  @override
  String get sizeMedium => 'Средни';

  @override
  String get sizeLarge => 'Големи';

  @override
  String selectFrame(int frame) {
    return 'Избери кадър $frame';
  }

  @override
  String get developedBadge => 'проявена';

  @override
  String frameNo(String frame) {
    return 'Кадър $frame';
  }

  @override
  String get frameDeveloped => 'проявен';

  @override
  String get brokenLog =>
      'Дневникът на лентата е непълен: в него няма филм и няма списък с кадрите.';

  @override
  String brokenRewound(String shot, String total) {
    return 'Камерата е записала само, че е навита след $shot от $total кадъра.';
  }

  @override
  String get nothingToDevelopHere => 'Няма какво да се прояви.';

  @override
  String evFrame(String frame, String ev) {
    return 'Кадър $frame · EV $ev';
  }

  @override
  String get evOff => 'EV — изберете кадър';

  @override
  String get evHint => 'Докоснете снимка, за да коригирате експозицията ѝ';

  @override
  String get evTip =>
      'Експозицията на този кадър при проявяването: + по-светъл, − по-тъмен.';

  @override
  String get darker => 'По-тъмно';

  @override
  String get lighter => 'По-светло';

  @override
  String get developAgain => 'Прояви отново';

  @override
  String get openFolder => 'Отвори папката';

  @override
  String get keepRawMenu => 'Запази RAW на телефона';

  @override
  String get deleteFromPhone => 'Изтрий от телефона…';

  @override
  String get rewindRoll => 'Навий лентата';

  @override
  String get developAsOther => 'Прояви като друг филм…';

  @override
  String get deleteFromCard => 'Изтрий от картата';

  @override
  String get showPhoto => 'Покажи снимката';

  @override
  String rollFrame(String roll, String frame) {
    return 'Лента $roll · кадър $frame';
  }

  @override
  String get filmNotKnown => 'Филмът на тази лента не е познат на тази версия.';

  @override
  String get busyCardWrite => 'Докато се проявява, на картата не се пише нищо.';

  @override
  String get alreadyRewound => 'Лентата вече е навита.';

  @override
  String rewindTitle(String roll) {
    return 'Навиване на лента $roll';
  }

  @override
  String get rewindExplain =>
      'Същото като „Rewind roll“ в камерата: лентата се смята за приключена и камерата няма да снима повече в нея. При следващото включване ще чака нов филм.';

  @override
  String get framesShot => 'Заснети кадри';

  @override
  String shotOf(int shot, int total) {
    return '$shot от $total';
  }

  @override
  String get rewoundLine => 'Ред „rewound“ в дневника';

  @override
  String get cameraNoRoll => 'Камерата: няма заредена лента';

  @override
  String unshotLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Остават $count незаснети кадъра: ще се загубят',
      one: 'Остава 1 незаснет кадър: ще се загуби',
    );
    return '$_temp0, както при истинска лента.';
  }

  @override
  String get rewindFinal =>
      'Навиването не може да се отмени. Снимките остават на картата.';

  @override
  String rewindNotDone(String roll) {
    return 'Лента $roll не беше навита.';
  }

  @override
  String rewindNotDoneLog(String roll) {
    return 'Лента $roll не беше навита: камерата я смята за навита, но дневникът не можа да се запише.';
  }

  @override
  String rewound(String roll) {
    return 'Лента $roll е навита.';
  }

  @override
  String get stillInCamera => 'Лентата е още в камерата: първо я навийте.';

  @override
  String get busyCardDelete =>
      'Докато се проявява, от картата не се изтрива нищо.';

  @override
  String get nothingToDelete =>
      'За тази лента няма какво да се изтрие от картата.';

  @override
  String rawFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW файла',
      one: '1 RAW файл',
    );
    return '$_temp0';
  }

  @override
  String withCopyOnPhone(String count) {
    return '$count с копие на телефона';
  }

  @override
  String get allLower => 'всички';

  @override
  String jpegBeside(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count JPEG до RAW файловете',
      one: '1 JPEG до RAW файла',
    );
    return '$_temp0';
  }

  @override
  String cameraPrints(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count отпечатъка на камерата',
      one: '1 отпечатък на камерата',
    );
    return '$_temp0';
  }

  @override
  String get rollLog => 'Дневникът на лентата';

  @override
  String get rollLogs => 'Дневниците на лентата';

  @override
  String deleteTitle(String roll) {
    return 'Изтриване на лента $roll от картата';
  }

  @override
  String get deleteBrokenIntro =>
      'Дневникът на тази лента е непълен и в нея няма кадри. От картата ще се изтрие:';

  @override
  String get deleteIntro => 'От картата ще се изтрие:';

  @override
  String deleteTotal(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count файла',
      one: '1 файл',
    );
    return 'Общо $_temp0, $size. Изтриването не може да се отмени.';
  }

  @override
  String undevelopedLost(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count кадъра още не са проявени: ще се загубят.',
      one: '1 кадър още не е проявен: ще се загуби.',
    );
    return '$_temp0';
  }

  @override
  String iUnderstand(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Разбирам, тези кадри ще се загубят',
      one: 'Разбирам, кадърът ще се загуби',
    );
    return '$_temp0';
  }

  @override
  String get notDeleted => 'Лентата не беше изтрита.';

  @override
  String partlyDeleted(String roll, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count файла останаха',
      one: '1 файл остана',
    );
    return 'Лента $roll е изтрита само отчасти: $_temp0 на картата.';
  }

  @override
  String deletedFromCard(String roll, String size) {
    return 'Лента $roll е изтрита от картата: освободени са $size.';
  }

  @override
  String keepCopying(String roll) {
    return 'Лента $roll: копирам RAW файловете…';
  }

  @override
  String keepFailed(String roll) {
    return 'Лента $roll: RAW файловете не се копираха.';
  }

  @override
  String keepStopped(String roll) {
    return 'Лента $roll: копирането е спряно.';
  }

  @override
  String keepSomeFailed(String roll, int count) {
    return 'Лента $roll: $count RAW файла не се копираха.';
  }

  @override
  String keepDone(String roll, int count) {
    return 'Лента $roll: RAW файловете са на телефона ($count).';
  }

  @override
  String get trashNoteGallery =>
      'Снимките отиват в кошчето на галерията и могат да се върнат оттам. RAW копията се изтриват завинаги. На картата нищо не се променя.';

  @override
  String get trashNotePermanent =>
      'Изтриват се завинаги. На картата нищо не се променя.';

  @override
  String get trashNoteTrash =>
      'Отиват в кошчето и могат да се върнат оттам. На картата нищо не се променя.';

  @override
  String trashTitle(String roll) {
    return 'Лента $roll от телефона';
  }

  @override
  String inFolder(String folder) {
    return 'В $folder:';
  }

  @override
  String get onlyRawCopies => 'Само RAW копията';

  @override
  String onlyRawCopiesSub(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW файла',
      one: '1 RAW файл',
    );
    return '$_temp0 и дневникът в RAW/. Снимките остават.';
  }

  @override
  String get rollLeavesList => 'Лентата изчезва от този списък.';

  @override
  String get noRawCopies => 'Няма RAW копия.';

  @override
  String rawCopyCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count RAW копия',
      one: '1 RAW копие',
    );
    return '$_temp0';
  }

  @override
  String photosAndRawCopies(String photos, String raw) {
    return '$photos и $raw';
  }

  @override
  String wholeFolder(String what) {
    return '$what: цялата папка.';
  }

  @override
  String get moveToTrash => 'В кошчето';

  @override
  String trashDeclined(String roll) {
    return 'Лента $roll не беше преместена в кошчето.';
  }

  @override
  String rawCopiesDeleted(String roll) {
    return 'RAW копията на лента $roll са изтрити.';
  }

  @override
  String rawCopiesTrashed(String roll) {
    return 'RAW копията на лента $roll са в кошчето.';
  }

  @override
  String rollTrashed(String roll) {
    return 'Лента $roll е в кошчето.';
  }

  @override
  String filmForRoll(String roll) {
    return 'Филм за лента $roll';
  }

  @override
  String get searchFilm => 'Търси филм';

  @override
  String get rollsOwnFilm => 'Филмът на лентата';

  @override
  String unknownToVersion(String film) {
    return '$film · непознат на тази версия';
  }

  @override
  String get noSuchFilm => 'Няма такъв филм.';

  @override
  String willDevelopAs(String roll, String film) {
    return 'Лента $roll ще се прояви като $film.';
  }

  @override
  String get developTitle => 'Проявяване';

  @override
  String get savesTo => 'Записва в';

  @override
  String get thePhoto => 'Снимката';

  @override
  String get size => 'Размер';

  @override
  String get sizeHalfSub => '2592 × 1728, като Large на камерата';

  @override
  String get sizeFullSub => '5184 × 3456, всеки пиксел на RAW';

  @override
  String get sizeFull => 'Пълен';

  @override
  String get sizeHalf => 'Половин';

  @override
  String get jpegQuality => 'Качество на JPEG';

  @override
  String get jpegQualitySub =>
      'Цветът е в пълна резолюция (4:4:4). 95 е добро място да спрете.';

  @override
  String get extras => 'Добавки';

  @override
  String get dust => 'Прах и косми';

  @override
  String get dustSub => 'Прашинки и косми по филма, всеки кадър свои.';

  @override
  String get border => 'Рамка на кадъра';

  @override
  String get borderSub =>
      'Черният ръб на лентата около снимката, като при сканиране.';

  @override
  String get dateStamp => 'Дата в ъгъла';

  @override
  String get dateStampSub =>
      'Датата долу вдясно, оранжева, както я отпечатва камерата.';

  @override
  String photosToDevelop(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count снимки',
      one: '1 снимка',
    );
    return '$_temp0 за проявяване';
  }

  @override
  String get startDeveloping => 'Започни проявяването';

  @override
  String get nothingChosenToDevelop =>
      'Няма какво да се проявява: избраните кадри вече са проявени.';

  @override
  String framesCorrected(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count кадъра',
      one: '1 кадър',
    );
    return '$_temp0 с корекция';
  }

  @override
  String get developedReplaced => '(проявените се заменят)';

  @override
  String get otherFilm => 'Друг филм';

  @override
  String get rawFilesKicker => 'RAW файловете';

  @override
  String get keepCopy => 'Копие на телефона';

  @override
  String get keepCopySub =>
      'При проявяване всеки RAW файл и дневникът на лентата се копират в папката на лентата, в RAW/ (около 25 MB на кадър). Така лентата може да се прояви отново и без картата, а картата да се изтрие спокойно. Копира се само това, което се проявява. Копията са в паметта на приложението и се изтриват с него.';

  @override
  String photosInGallery(String path) {
    return 'Снимките са в галерията, в $path.';
  }

  @override
  String get galleryNote =>
      'Виждат се в галерията на телефона. Папки като 001-2026-12-05, по една за всяка лента.';

  @override
  String get withoutCard => 'Без картата';

  @override
  String get rollsOnPhoneSub =>
      'Ленти, чиито RAW файлове са копирани, се отварят и проявяват отново без картата.';

  @override
  String get open => 'Отвори';

  @override
  String get otherCardOrDrive => 'Друга карта или флашка';

  @override
  String get otherCardOrDriveSub =>
      'Изберете главната папка на картата (тази с DCIM). Може и USB флашка с копие на картата. Изборът се запомня и картата се отваря сама, щом е в телефона.';

  @override
  String get choose => 'Избери…';

  @override
  String get language => 'Език';

  @override
  String get languageSub => '„Системен“ следва езика на телефона.';

  @override
  String get languageSystem => 'Системен';

  @override
  String get developerLabel => 'ПРОЯВИТЕЛ';

  @override
  String get phaseStopping => 'Спиране…';

  @override
  String get phaseGettingReady => 'Подготовка';

  @override
  String get phaseDone => 'Готово';

  @override
  String get developing => 'Проявяване';

  @override
  String frameInDeveloper(String frame) {
    return 'Кадър $frame е в проявителя';
  }

  @override
  String get copyingRawFile => 'копирам RAW файла';

  @override
  String get drying => 'Сушене…';

  @override
  String get findingFrames => 'Търся кадрите…';

  @override
  String get statDeveloped => 'проявени';

  @override
  String get statLeft => 'остават';

  @override
  String get statAtATime => 'наведнъж';

  @override
  String get stop => 'Спри';

  @override
  String frameOfRoll(int frame, int frames, int roll, int rolls) {
    return 'Кадър $frame от $frames · лента $roll от $rolls';
  }

  @override
  String get inTheDeveloper => ' в проявителя';

  @override
  String get seconds => 'СЕКУНДИ';

  @override
  String get developingPreview => 'Проявявам пробата';

  @override
  String failedFrames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'НЕУСПЕШНИ КАДРИ',
      one: 'НЕУСПЕШЕН КАДЪР',
    );
    return '$_temp0';
  }

  @override
  String get unknownError => 'неизвестна грешка';

  @override
  String errorDetail(String detail) {
    return 'Грешка: $detail';
  }

  @override
  String frameError(int frame, String detail) {
    return 'Грешка: кадър $frame: $detail';
  }

  @override
  String infoBrokenLog(String roll) {
    return 'Лента $roll: дневникът е без филм и без кадри, няма какво да се прояви.';
  }

  @override
  String infoUnknownFilm(String roll, String film) {
    return 'Лента $roll: филмът $film не е познат на тази версия, лентата е пропусната.';
  }

  @override
  String infoNoRaw(int frame, String why, String name) {
    return 'Кадър $frame: $why ($name).';
  }

  @override
  String infoLogNotCopied(String roll, String detail) {
    return 'Лента $roll: дневникът не се копира ($detail).';
  }

  @override
  String get stoppedBeforeFirst => 'Спряно преди първата снимка';

  @override
  String get noNewPhotos => 'Няма нови снимки';

  @override
  String get alreadyDeveloped => 'Избраните кадри вече са проявени.';

  @override
  String contactSheetHead(
    String roll,
    String film,
    String count,
    String total,
    String loaded,
  ) {
    return 'ЛЕНТА $roll   $film   $count/$total EXP   ЗАРЕДЕНА $loaded';
  }

  @override
  String get stopped => 'Спряно';

  @override
  String get developed => 'Проявено';

  @override
  String get nothingToDevelop => 'Нищо за проявяване';

  @override
  String get lightsOn => 'Лампите светват';

  @override
  String photosInTime(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count снимки',
      one: '1 снимка',
    );
    return '$_temp0 за $time';
  }

  @override
  String failedCount(int count) {
    return '$count неуспешни';
  }

  @override
  String photosAlsoInGallery(String path) {
    return 'Снимките са и в галерията, в $path.';
  }

  @override
  String get showPhotos => 'Покажи снимките';

  @override
  String get developMore => 'Прояви още';

  @override
  String get photoDidNotOpen => 'Снимката не се отвори.';

  @override
  String get licences => 'Лицензи';

  @override
  String get licencesLegalese =>
      'GPL-3.0-or-later. Не е част от M-Film и не е направено от неговите автори.';
}
