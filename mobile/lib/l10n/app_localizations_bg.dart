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
  String get errorNoKept => 'На телефона още няма ленти.';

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
  String get foundIt => 'Картата е тук';

  @override
  String get openingIt => 'Чета лентите ѝ.';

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
  String get otherSource => 'Смени източника…';

  @override
  String foldersLike(String name) {
    return 'Папка за всяка лента: $name';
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
  String get selectNone => 'Без избор';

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
  String get similarTo => 'подобно на';

  @override
  String likeName(String name) {
    return 'като $name';
  }

  @override
  String onPaperLike(String paper) {
    return 'на хартия като $paper';
  }

  @override
  String chooseLike(String name) {
    return 'Избери „като $name“';
  }

  @override
  String developLike(String film) {
    return 'Проявявай като $film';
  }

  @override
  String get makersNote =>
      'Филмите и хартиите в Enlarger са наши профили, подобни на продуктите, които назовават. Те не са тяхно копие. Enlarger няма връзка с производителите им, а имената са търговски марки на притежателите си.';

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
  String onlyThisVersion(String what) {
    return '$what; другите версии в папката остават.';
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
    return 'Лента $roll ще се прояви $film.';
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
      'Цветът е в пълна резолюция (4:4:4). Над 95 файлът расте, а разликата почти не се вижда.';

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
      'Датата, както я оставя камерата върху филма: дребна, бяла с оранжево сияние, на черно-бял филм само бяла. Завърта се с кадъра.';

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

  @override
  String get again => 'Пак';

  @override
  String get alreadyRewoundShort => 'вече е навита';

  @override
  String backToOwnProfile(String film) {
    return 'Отново $film';
  }

  @override
  String backToOwnFilm(String film) {
    return 'Отново като $film';
  }

  @override
  String get backToZero => 'Обратно на ±0';

  @override
  String get boxKindCinema => 'Кино';

  @override
  String get boxKindCross => 'Слайд · крос';

  @override
  String get boxKindMono => 'Черно-бял';

  @override
  String get boxKindNegative => 'Цветен негатив';

  @override
  String get boxKindSlide => 'Слайд';

  @override
  String get busySource =>
      'Докато се проявява или копира, източникът не се сменя.';

  @override
  String get camera => 'Апарат';

  @override
  String cameraByCable(String name) {
    return '$name по кабел';
  }

  @override
  String get cameraKicker => 'Апарат по кабел';

  @override
  String get cameraSettingSub =>
      'Свържете апарата с USB кабел (OTG): появява се сред източниците и лентите му само се четат. Навиването и изтриването остават за картата.';

  @override
  String cardNamed(String name) {
    return 'Карта $name';
  }

  @override
  String get chooseAFilm => 'Изберете филм';

  @override
  String get chooseShort => 'Избери';

  @override
  String get chooseSourceTip => 'Откъде са лентите';

  @override
  String chosenOf(int count, int total) {
    return '$count от $total';
  }

  @override
  String get contactSheet => 'Контактен лист';

  @override
  String get contactSheetSub =>
      'След проявяване един JPEG с всички отпечатъци на лентата, номерата им, филма и датата, до отпечатъците.';

  @override
  String darkerBy(String stops) {
    return 'По-тъмно, $stops стоп';
  }

  @override
  String get decimalMark => ',';

  @override
  String get deleteFromCardSub =>
      'RAW файловете и дневникът · не може да се отмени';

  @override
  String get deleteFromPhoneSub => 'Само RAW копията или цялата папка';

  @override
  String get developAgainSub => 'като нова версия или на мястото на старата';

  @override
  String get againTitle => 'Вече проявени кадри';

  @override
  String get againNew => 'Нова версия';

  @override
  String get againReplace => 'Замени старите';

  @override
  String againNewHint(String dir) {
    return 'Старите снимки остават. Новите отиват в $dir';
  }

  @override
  String get againNewHintMany =>
      'Старите снимки остават. Новите отиват в нови папки.';

  @override
  String get againReplaceHint => 'Старите снимки на тези кадри ще се загубят.';

  @override
  String developWith(String film) {
    return 'Проявявай с $film';
  }

  @override
  String developedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count проявени снимки',
      one: '1 проявена снимка',
    );
    return '$_temp0';
  }

  @override
  String get developingNow => 'Проявява се';

  @override
  String get errorCameraRefused =>
      'Апаратът не се отвори: разрешете достъпа или той не поддържа PTP.';

  @override
  String exposeFrames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Експонирай $count кадъра',
      one: 'Експонирай 1 кадър',
    );
    return '$_temp0';
  }

  @override
  String get extraBorder => 'рамка';

  @override
  String get extraDate => 'дата';

  @override
  String get extraDust => 'прах';

  @override
  String get extraSheet => 'контактен лист';

  @override
  String filmNowAndOwn(String now, String own) {
    return 'сега $now · на лентата: $own';
  }

  @override
  String filmOwn(String film) {
    return 'на лентата: $film';
  }

  @override
  String filmUnknownWarning(String film) {
    return 'Тази версия не познава филма на лентата ($film): изберете с какъв да се прояви.';
  }

  @override
  String get filmWarningBefore =>
      'Апаратът е снимал с настройките за филм като ';

  @override
  String get filmWarningBeforeOwn => 'Лентата е заредена с ';

  @override
  String get filmWarningAfter =>
      '. С друг филм резултатът няма да е толкова истински.';

  @override
  String get folderOfChoice => 'Папка по избор…';

  @override
  String get folderOfChoiceSub => 'Копие на карта или папка с DCIM';

  @override
  String frameCaption(String frame, String format, String size) {
    return 'КАДЪР $frame · $format · $size';
  }

  @override
  String frameCaptionNumber(String frame) {
    return 'КАДЪР $frame';
  }

  @override
  String frameDidNotComeOut(int frame, String why) {
    return 'Кадър $frame не излезе: $why.';
  }

  @override
  String frameStops(String stops) {
    return '$stops стоп';
  }

  @override
  String get framesKicker => 'Кадрите';

  @override
  String get goBack => 'Обратно';

  @override
  String get groupCinema => 'Кино';

  @override
  String get groupColour => 'Цветен';

  @override
  String get groupSlide => 'Слайд';

  @override
  String get inCameraShort => 'в апарата';

  @override
  String get inTheCamera => 'в апарата';

  @override
  String get inTheGallery => 'В галерията';

  @override
  String get keepRawAlready => 'вече са на телефона';

  @override
  String keepRawSub(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count файла',
      one: '1 файл',
    );
    return '$_temp0, $size · после лентата се отваря без картата';
  }

  @override
  String get lampLooking => 'червената лампа свети · търси карта';

  @override
  String get lampOn => 'Лампата светна';

  @override
  String get lampReading => 'червената лампа свети · чете картата';

  @override
  String get needsAccessShort => 'Изберете главната папка (тази с DCIM)';

  @override
  String get newVersionKicker => 'Нова версия';

  @override
  String nextRoll(String roll, String film) {
    return 'Следващата лента: $roll $film';
  }

  @override
  String get noPrintsYet => 'още няма проявени';

  @override
  String get noRollInEnlarger => 'Няма лента в увеличителя';

  @override
  String get noRollLede =>
      'Свържете апарата с кабел или сложете картата в четец към телефона. Лентите се появяват сами.';

  @override
  String get noRollsOnPhoneYet => 'още няма';

  @override
  String get nothingChosen => 'Няма отметнати кадри';

  @override
  String get nothingToKeep => 'няма какво да се копира';

  @override
  String get nowOpen => 'сега';

  @override
  String get onlyOnCard => 'само с карта';

  @override
  String get openStaysOpen => 'Отвореното остава, докато не изберете друго.';

  @override
  String get otherFilmMenu => 'Друг филм…';

  @override
  String get otherFilmTag => 'друг филм';

  @override
  String get pace => 'Темпо';

  @override
  String get paperFull => 'Пълен лист';

  @override
  String get paperHalf => 'Половин лист';

  @override
  String get photosInGalleryBefore => 'Снимките са в галерията, в ';

  @override
  String get photosKicker => 'Снимките';

  @override
  String get printSettingsLink => 'Размер, темпо, добавки';

  @override
  String get printSheetTitle => 'Отпечатъкът';

  @override
  String printsInTime(int count, String time) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count отпечатъка за $time',
      one: '1 отпечатък за $time',
    );
    return '$_temp0';
  }

  @override
  String get readOnlyShort => 'само за четене';

  @override
  String get rewindSub => 'като „Rewind roll“ в апарата';

  @override
  String rollBoxLabel(String roll, String film, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ленти',
      one: '1 лента',
    );
    return 'Лента $roll, $film. Смени лентата ($_temp0)';
  }

  @override
  String get rollEvExplain =>
      'Добавя се към корекцията на всеки кадър: лента +1 и кадър −½ дават +½.';

  @override
  String get rollMoreTip =>
      'Още за лентата: запази RAW, отвори папката, навий, изтрий';

  @override
  String rollStops(String stops) {
    return 'лентата $stops';
  }

  @override
  String rollTime(String secs) {
    return 'лентата $secs с';
  }

  @override
  String rollsWithRawCopies(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ленти',
      one: '1 лента',
    );
    return '$_temp0';
  }

  @override
  String get screenStaysOn =>
      'Екранът остава включен, докато се проявява: на iPhone проявяването върви само докато приложението е отпред.';

  @override
  String get sdCardLabel => 'Карта от апарата, която влиза в четеца';

  @override
  String searchAmongFilms(int count) {
    return 'Търси сред $count филма';
  }

  @override
  String secondsShort(String secs) {
    return '$secs с';
  }

  @override
  String get shareSheet => 'Сподели листа';

  @override
  String get sheetMaking => 'Правя листа…';

  @override
  String get sheetNotMade => 'Контактният лист не се направи.';

  @override
  String sheetSavedAt(String path) {
    return 'Контактният лист е в $path.';
  }

  @override
  String get sourceLabel => 'Източник';

  @override
  String get speedFast => 'Бързо';

  @override
  String get speedFastLower => 'бързо';

  @override
  String get speedFastSub => 'Всички ядра: най-бързо; телефонът се затопля.';

  @override
  String get speedLight => 'Леко';

  @override
  String get speedLightLower => 'леко';

  @override
  String get speedLightSub =>
      'Четвърт от ядрата: по-бавно; телефонът остава хладен и батерията издържа по-дълго.';

  @override
  String get speedMedium => 'Умерено';

  @override
  String get speedMediumLower => 'умерено';

  @override
  String get speedMediumSub => 'Половината ядра.';

  @override
  String get statReady => 'готови';

  @override
  String get stateDeveloped => 'проявен';

  @override
  String get stateJpeg => 'само JPEG';

  @override
  String get stateNoRaw => 'няма RAW';

  @override
  String get stillInCameraShort => 'лентата е още в апарата: първо я навийте';

  @override
  String get stopAfterFrame => 'Спри след този кадър';

  @override
  String get stopNow => 'Спри веднага';

  @override
  String get swipeFramesHint => 'Плъзнете за следващия или предишния кадър';

  @override
  String timerLabel(String secs, String stops) {
    return 'Таймер: $secs секунди, $stops стоп';
  }

  @override
  String get updateCheckFailed => 'Google Play не отговори.';

  @override
  String get updateCheckNow => 'Провери сега';

  @override
  String get updateChecking => 'Проверявам…';

  @override
  String get updateInstall => 'Обнови';

  @override
  String get updatesOnOpen => 'Проверявай при отваряне';

  @override
  String get updatesOnOpenSub =>
      'Пита Google Play при отваряне; Play сваля новата версия и я инсталира, когато рестартирате приложението.';

  @override
  String get usbHelp =>
      'Апаратът се вижда като устройство за снимки (PTP). Ако го няма тук, проверете кабела (трябва да пренася данни) и USB режима на апарата.';

  @override
  String get usbNothing => 'На USB порта няма нищо.';

  @override
  String get usbOtg => 'USB OTG';

  @override
  String get whatPhoneSees => 'Какво вижда телефонът?';

  @override
  String get whereFrom => 'Откъде да заредим?';

  @override
  String get whereFromLede => 'Изберете къде са лентите.';

  @override
  String get withoutTheCard => 'без картата';

  @override
  String lighterBy(String stops) {
    return 'По-светло, $stops стоп';
  }

  @override
  String minutesSeconds(int min, int sec) {
    return '$min мин $sec с';
  }

  @override
  String minutesOnly(int min) {
    return '$min мин';
  }

  @override
  String get rawlessNote =>
      'Тук са само проявените снимки: без RAW файловете лентата не може да се прояви отново.';

  @override
  String get noRawToDevelop => 'на телефона няма RAW файлове';

  @override
  String get finishingFrame => 'Довършва кадъра в проявителя; нов не започва.';

  @override
  String get reopenMenu => 'Върни в апарата, за да доснимате…';

  @override
  String get reopenSub => 'за да доснимате останалите кадри';

  @override
  String get reopenWhyCard => 'само за лента на картата';

  @override
  String get reopenNotLast =>
      'В апарата може да се върне само последната лента на картата.';

  @override
  String get reopenFull =>
      'Всички кадри на лентата са заснети: няма какво да се доснима.';

  @override
  String get reopenOpen => 'Лентата е още в апарата.';

  @override
  String get reopenNoCfg =>
      'На картата няма настройки на апарата (ML/SETTINGS/FILMOS.CFG).';

  @override
  String reopenSpan(int count, int a, int b) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'кадри $a–$b',
      one: 'кадър $a',
    );
    return '$_temp0';
  }

  @override
  String reopenTitle(String roll) {
    return 'Лента $roll обратно в апарата';
  }

  @override
  String frameCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count кадъра',
      one: '1 кадър',
    );
    return '$_temp0';
  }

  @override
  String reopenText(int from, String left) {
    return 'Апаратът продължава лентата от кадър $from, за да доснимате останалите $left.';
  }

  @override
  String reopenShotNow(int n) {
    return ' (апаратът брои $n)';
  }

  @override
  String reopenRemoved(String span) {
    return 'Махат се от дневника: $span';
  }

  @override
  String get reopenNotOnCard => 'не са на картата';

  @override
  String get reopenRemoveRewound => 'Маха се: редът „rewound“';

  @override
  String get reopenLoaded => 'Апаратът: лентата е заредена';

  @override
  String reopenWarn(int count, String span) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$span са броени от апарата, без да има снимки за тях: апаратът брои всеки файл, направен, докато лентата е заредена (например пробна снимка с лентата вътре).',
      one:
          '$span е броен от апарата, без да има снимка за него: апаратът брои всеки файл, направен, докато лентата е заредена (например пробна снимка с лентата вътре).',
    );
    return '$_temp0';
  }

  @override
  String get reopenFinal =>
      'Сложете картата в апарата, докато е изключен. Снимките на картата не се пипат.';

  @override
  String get reopenGo => 'Върни в апарата';

  @override
  String reopenFailed(String roll) {
    return 'Лента $roll не се върна.';
  }

  @override
  String reopenFailedCfg(String roll) {
    return 'Лента $roll не се върна: дневникът е поправен, но настройките на апарата не се записаха.';
  }

  @override
  String reopenDone(String roll, int from) {
    return 'Лента $roll е отново в апарата: продължава от кадър $from.';
  }

  @override
  String get updateAvailableShort => 'В Google Play има нова версия.';

  @override
  String get updateNoneShort => 'Това е последната версия.';

  @override
  String get updateDownloaded =>
      'Новата версия е свалена: инсталира се, когато приложението се рестартира.';

  @override
  String get updateRestart => 'Рестартирай с новата версия';

  @override
  String noticeTitle(int done, int total) {
    return 'Проявява се: $done от $total';
  }

  @override
  String get noticeText => 'Enlarger продължава и при заключен екран.';

  @override
  String get noticeTimeout =>
      'Android позволява на приложение да проявява на заден план 6 часа на ден и те изтекоха: Enlarger спира след кадъра в проявителя. Отворете го, за да проявите останалото.';

  @override
  String get timeoutFinishing =>
      'Шестте часа на ден, в които Android позволява проявяване на заден план, изтекоха: кадърът в проявителя се довършва; нов не започва.';

  @override
  String get stoppedTimeout =>
      'Спряно: Android позволява на приложение да проявява на заден план 6 часа на ден. Докато Enlarger е отворен, останалото може да се прояви сега.';

  @override
  String get goesOnLocked =>
      'Проявяването продължава и при заключен екран, и в друго приложение; известието казва докъде е стигнало.';

  @override
  String moveTitle(String path) {
    return 'Снимките се местят в $path';
  }

  @override
  String moveBody(int count, String old, String path) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ленти са',
      one: '1 лента е',
    );
    return '$_temp0 още в $old. Да ги преместя в $path? Нищо не се копира и нищо не се губи; галерията ги показва там.';
  }

  @override
  String get notNow => 'Не сега';

  @override
  String get moveGo => 'Премести';

  @override
  String moveProgress(int done, int total) {
    return 'Местя снимките: лента $done от $total…';
  }

  @override
  String moveDone(int count, String path) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ленти са',
      one: '1 лента е',
    );
    return '$_temp0 вече в $path.';
  }

  @override
  String moveLeft(int rolls, int count, String old) {
    String _temp0 = intl.Intl.pluralLogic(
      rolls,
      locale: localeName,
      other: '$rolls ленти са преместени',
      one: '1 лента е преместена',
    );
    String _temp1 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count снимки останаха',
      one: '1 снимка остана',
    );
    return '$_temp0; $_temp1 в $old (името е заето или не може да се мести).';
  }

  @override
  String moveDeclined(String old) {
    return 'Нищо не е преместено: снимките остават в $old. Ще попитам пак следващия път.';
  }

  @override
  String get moveFailed => 'Снимките не можаха да се преместят.';

  @override
  String moveStill(int count, String old) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ленти са',
      one: '1 лента е',
    );
    return '$_temp0 още в $old.';
  }

  @override
  String get boxKindOwn => 'Свой';

  @override
  String get groupOwn => 'Свои';

  @override
  String get newProfile => 'Нов профил…';

  @override
  String chooseThisFilm(String film) {
    return 'Избери $film';
  }

  @override
  String get lutErrOpen => 'Файлът не се прочете.';

  @override
  String get lutErrTooBig => 'Таблицата е твърде голяма.';

  @override
  String get lutErrInput => 'Входният формат не е познат.';

  @override
  String get lutErrFormat =>
      'Това не е .cube файл, който тъмната стая може да ползва.';

  @override
  String lutErrLine(String why, int line) {
    return '$why (ред $line)';
  }

  @override
  String lutTooBigForPhone(String size) {
    return 'Този LUT иска около $size памет, повече от свободната на телефона сега. Изберете по-малък (33 или 65 точки на страна).';
  }

  @override
  String lutTight(String size) {
    return 'Този LUT иска около $size памет: близо до свободната на телефона. Проявяването може да спре, ако други приложения заемат памет.';
  }

  @override
  String get profileNeedsName => 'Дайте име на профила.';

  @override
  String profileSaved(String name) {
    return 'Профилът „$name“ е запазен.';
  }

  @override
  String profileDeleteTitle(String name) {
    return 'Махане на „$name“';
  }

  @override
  String get profileDeleteBody =>
      'Профилът и неговият LUT излизат от приложението. Лентите с него се връщат към своя филм; проявените с него снимки остават.';

  @override
  String get profileDelete => 'Махни профила';

  @override
  String get newProfileName => 'Моят филм';

  @override
  String get newProfileTitle => 'Нов профил';

  @override
  String get profileTitle => 'Профил';

  @override
  String get save => 'Запази';

  @override
  String get profileName => 'Име';

  @override
  String get profileBase => 'Основа';

  @override
  String get profileBaseSub =>
      'Стоковият филм, от който тръгва: зърното му (по сканове на истински филм), ореолът, мекотата и балансът. Самият стоков филм не се променя.';

  @override
  String get change => 'Смени';

  @override
  String get profileLut => 'Свой LUT';

  @override
  String get profileLutSub =>
      '.cube файл вместо цветовете на основата; зърното и останалото са на основата.';

  @override
  String get profileNoLut => 'Без LUT: цветовете на основата';

  @override
  String get profileNoLutSub => 'Изберете .cube файл…';

  @override
  String profileLutSize(int size, String memory) {
    return '$size точки на страна · около $memory памет';
  }

  @override
  String get profileRemoveLut => 'Без LUT';

  @override
  String get profileBox => 'Кутията';

  @override
  String get profileLook => 'Спрямо основата';

  @override
  String get profileLookSub => '×1 е основата такава, каквато е.';

  @override
  String get noGrain => 'Без зърно';

  @override
  String get grainSize => 'Едрина на зърното';

  @override
  String get grainAmount => 'Сила на зърното';

  @override
  String get halation => 'Ореол';

  @override
  String get softness => 'Мекота';

  @override
  String get whiteBalanceAsBase => 'Баланс като основата';

  @override
  String get whiteBalance => 'Баланс';

  @override
  String get profileNoIso =>
      'Чувствителността (ISO) е само надпис на кутията: тъмната стая мери шума на всеки кадър.';

  @override
  String get lutLinear => 'Линеен';

  @override
  String get ownProfiles => 'Свои профили';

  @override
  String get ownProfilesSub =>
      'Ваш вид върху стоков филм: LUT, зърно, ореол, мекота, баланс. Те са в избора на филм, в „Свои“.';

  @override
  String unrolledTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count снимки без лента',
      one: '1 снимка без лента',
    );
    return '$_temp0';
  }

  @override
  String get unrolledSub => 'От апарат без M-Film: заредете ги като лента';

  @override
  String get loadRollTitle => 'Зареждане на лента';

  @override
  String get loadRollLede =>
      'Изберете филма и до 36 снимки; проявяват се по реда, в който са снимани, с баланса на филма. На картата нищо не се променя.';

  @override
  String get loadRollFilm => 'Филм';

  @override
  String loadRollPhotos(int count, int max) {
    return '$count от $max снимки';
  }

  @override
  String loadRollGo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Зареди $count снимки като лента',
      one: 'Зареди 1 снимка като лента',
      zero: 'Изберете снимки',
    );
    return '$_temp0';
  }

  @override
  String loadRollDone(String roll) {
    return 'Лента $roll е заредена.';
  }

  @override
  String get loadRollFailed => 'Лентата не се зареди.';

  @override
  String get loadRollMax => 'Най-много 36 снимки.';

  @override
  String get unloadRoll => 'Махни лентата';

  @override
  String get unloadRollSub =>
      'заредена на ръка · снимките и отпечатъците остават';

  @override
  String unloadedRoll(String roll) {
    return 'Лента $roll е махната; снимките и отпечатъците остават.';
  }

  @override
  String get manualShort => 'заредена на ръка';

  @override
  String tabletTimer(String no) {
    return 'Таймер · кадър $no';
  }

  @override
  String fromRolls(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'от $count ленти',
      one: 'от 1 лента',
    );
    return '$_temp0';
  }

  @override
  String get keepRawShort => 'Запази RAW';

  @override
  String get deleteShort => 'Изтрий…';

  @override
  String get paper => 'Хартия';

  @override
  String get paperBandMono => 'Черно-бяла хартия';

  @override
  String get paperBandColour => 'Цветна хартия';

  @override
  String filmOnPaper(String film, String paper) {
    return '$film на хартия като $paper';
  }

  @override
  String get saysMultigradeIvRc => 'Нормална, неутрална';

  @override
  String get saysMultigradeFbClassic => 'Твърда, с повече зърно';

  @override
  String get saysMultigradeFbWarmtone => 'Топъл тон, дълбоко черно';

  @override
  String get saysMultigradeRcCooltone => 'Леко студен тон, по-твърда';

  @override
  String get saysPolymaxFineArt => 'Най-дълбоко черно';

  @override
  String get saysAzo => 'Нежни светлини, по-светло черно';

  @override
  String get saysEktalure => 'Кремава хартия, кафеникаво черно';

  @override
  String get saysMulticontrastClassic => 'Най-твърда, дълбоко черно';

  @override
  String get saysFomabromVariant => 'Меки сенки, по-светло черно';

  @override
  String get saysPortraEndura => 'Мека, за портрети';

  @override
  String get saysSupraEndura => 'Малко по-наситена';

  @override
  String get saysEnduraPremier => 'Контрастна, най-наситена';

  @override
  String get saysEktacolorEdge => 'Наситена, по-светло черно';

  @override
  String get saysFujiflex => 'Контрастна, огледален гланц';

  @override
  String get filter => 'Филтър';

  @override
  String get lookRoll => 'Цялата лента';

  @override
  String get lookByFrame => 'Кадър по кадър';

  @override
  String get lookByFrameShort => 'по кадри';

  @override
  String lookAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Един избор за всичките $count кадъра',
      one: 'Един избор за единствения кадър',
    );
    return '$_temp0';
  }

  @override
  String lookOnlyFrame(String no) {
    return 'Филтър и хартия: само за кадър $no';
  }

  @override
  String lookOnlyFramePaper(String no) {
    return 'Хартия: само за кадър $no';
  }

  @override
  String get lookFilmForRoll => 'за цялата лента';

  @override
  String get lookApply => 'Приложи за цялата лента';

  @override
  String lookApplied(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Приложено за всичките $count кадъра',
      one: 'Приложено за единствения кадър',
    );
    return '$_temp0';
  }

  @override
  String get undo => 'Отмени';

  @override
  String lookKept(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count кадъра',
      one: '1 кадър',
    );
    return 'Изборът по кадри се пази ($_temp0), но сега не се ползва.';
  }

  @override
  String get rollExposure => 'Експозиция на лентата';

  @override
  String get filterNone => 'без филтър';

  @override
  String get filterYellow => 'жълт';

  @override
  String get filterDeepYellow => 'тъмножълт';

  @override
  String get filterOrange => 'оранжев';

  @override
  String get filterRed => 'червен';

  @override
  String get filterYellowGreen => 'жълто-зелен';

  @override
  String get filterGreen => 'зелен';

  @override
  String get filterBlue => 'син';

  @override
  String get filterCollodion => 'подобно на мокър колодий';

  @override
  String filterNamed(String colour) {
    return '$colour филтър';
  }

  @override
  String get saysFilterNone => 'Снимката, каквато е сега.';

  @override
  String get saysFilterYellow => 'Небето по-тъмно, облаците личат.';

  @override
  String get saysFilterDeepYellow => 'Небето още по-тъмно.';

  @override
  String get saysFilterOrange => 'Тъмно небе, по-светла кожа.';

  @override
  String get saysFilterRed => 'Много тъмно небе, светла кожа.';

  @override
  String get saysFilterYellowGreen =>
      'Листата по-светли, небето малко по-тъмно.';

  @override
  String get saysFilterGreen => 'Листата светли, червеното тъмно.';

  @override
  String get saysFilterBlue => 'Светло небе, тъмни листа.';

  @override
  String get saysFilterCollodion => 'Подобно на мокър колодий.';

  @override
  String get filterBoxTop => 'Цветен филтър';

  @override
  String get filterBoxBand => 'За черно-бял филм';

  @override
  String get filterBoxNone1 => 'Без';

  @override
  String get filterBoxNone2 => 'Филтър';

  @override
  String get filterBoxCollodion1 => 'Мокър';

  @override
  String get filterBoxCollodion2 => 'Колодий';
}
