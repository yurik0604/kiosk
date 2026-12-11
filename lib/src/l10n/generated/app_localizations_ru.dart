// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get appName => 'Kiosk';

  @override
  String get splashTagline => 'САМООБСЛУЖИВАНИЕ · FW26';

  @override
  String get topBarSubtitle => 'САМООБСЛУЖИВАНИЕ';

  @override
  String get online => 'В сети';

  @override
  String get offline => 'Не в сети';

  @override
  String get heroEyebrow => 'КОЛЛЕКЦИЯ FW26';

  @override
  String get heroTitle => 'Стиль\nбез ожидания.';

  @override
  String get heroSubtitle => 'Оплата по-новому.\nБез очередей и спешки.';

  @override
  String get clickToStart => 'Нажмите для начала';

  @override
  String get language => 'Язык';

  @override
  String get adFw26Title => 'До 30% на коллекцию FW26';

  @override
  String get adFw26Subtitle => 'Избранная верхняя одежда и трикотаж';

  @override
  String get adAlterationsTitle => 'Бесплатная подгонка для участников';

  @override
  String get adAlterationsSubtitle => 'На каждую вещь без скидки';

  @override
  String get adSpringTitle => 'Только что: весенний резорт';

  @override
  String get adSpringSubtitle => 'Новые поступления';

  @override
  String get yourBag => 'Ваша корзина';

  @override
  String get placePieces => 'Поместите каждую вещь на считыватель';

  @override
  String piecesAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'добавлено $count вещи',
      many: 'добавлено $count вещей',
      few: 'добавлено $count вещи',
      one: 'добавлена 1 вещь',
    );
    return '$_temp0';
  }

  @override
  String get bagEmpty => 'Лоток пуст';

  @override
  String get bagEmptyHint =>
      'Положите все товары в\nRFID-лоток — они добавятся\nавтоматически.';

  @override
  String get bagEmptyHintBarcode =>
      'Отсканируйте штрихкод\nкаждого товара — он добавится\nв корзину.';

  @override
  String barcodeNotFound(String code) {
    return 'Товар не найден: $code';
  }

  @override
  String get barcodeScanReady => 'Сканер штрихкодов готов';

  @override
  String get outOfServiceTitle => 'Не работает';

  @override
  String get outOfServiceBody =>
      'Касса временно недоступна.\nПожалуйста, обратитесь к сотруднику.';

  @override
  String get outOfServiceDismiss => 'Понятно';

  @override
  String get backToHome => 'На главный экран';

  @override
  String get simulateScan => 'Имитация сканирования';

  @override
  String get total => 'Итого';

  @override
  String get totalToPay => 'Итого к оплате';

  @override
  String checkoutItemsInBag(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'товара в корзине',
      many: 'товаров в корзине',
      few: 'товара в корзине',
      one: 'товар в корзине',
    );
    return '$_temp0';
  }

  @override
  String get checkoutItemsShow => 'Показать товары';

  @override
  String get checkoutItemsHide => 'Скрыть';

  @override
  String get subtotal => 'Без скидки';

  @override
  String youSaved(String amount) {
    return 'Вы экономите $amount';
  }

  @override
  String get youSavedLabel => 'Вы экономите';

  @override
  String get cancel => 'Отмена';

  @override
  String get checkout => 'К оплате';

  @override
  String get cancelSessionTitle => 'Отменить сессию?';

  @override
  String get cancelSessionBody =>
      'Корзина будет очищена, и вы вернётесь на главный экран.';

  @override
  String get confirmQtyTitle => 'Подтвердите заказ';

  @override
  String confirmQtyBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Убедитесь, что в лотке $count товара, прежде чем оплатить.',
      many: 'Убедитесь, что в лотке $count товаров, прежде чем оплатить.',
      few: 'Убедитесь, что в лотке $count товара, прежде чем оплатить.',
      one: 'Убедитесь, что в лотке 1 товар, прежде чем оплатить.',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyItemsSection => 'Товары';

  @override
  String confirmQtyBagsLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Добавлено $count пакета',
      many: 'Добавлено $count пакетов',
      few: 'Добавлено $count пакета',
      one: 'Добавлен 1 пакет',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyNoBagTitle => 'Пакет ещё не добавлен';

  @override
  String get confirmQtyNoBagHint =>
      'Нужен пакет? Нажмите здесь, чтобы добавить';

  @override
  String get confirmQtyAddBagAction => 'Добавить';

  @override
  String get confirmQtyConfirm => 'Подтвердить и оплатить';

  @override
  String get confirmQtyBack => 'Назад к проверке';

  @override
  String get keepShopping => 'Продолжить';

  @override
  String get cancelSession => 'Отменить сессию';

  @override
  String get removeFromBag => 'Удалить из корзины';

  @override
  String get removeFromBagTitle => 'Удалить этот товар?';

  @override
  String get removeFromBagBody => 'Эта вещь будет убрана из корзины.';

  @override
  String get removeFromBagConfirm => 'Удалить товар';

  @override
  String size(String size) {
    return 'Размер $size';
  }

  @override
  String stockCount(int count) {
    return '$count в наличии';
  }

  @override
  String skuLabel(String sku) {
    return 'Артикул $sku';
  }

  @override
  String barcodeLabel(String code) {
    return 'Штрих-код $code';
  }

  @override
  String get sectionMaterial => 'Материал';

  @override
  String get sectionOrigin => 'Происхождение';

  @override
  String get sectionCare => 'Уход';

  @override
  String get genderMen => 'Мужское';

  @override
  String get genderWomen => 'Женское';

  @override
  String get genderUnisex => 'Унисекс';

  @override
  String get checkoutTitle => 'Оплата';

  @override
  String get back => 'Назад';

  @override
  String get finishDemo => 'Завершить (демо)';

  @override
  String get paymentComingSoon => 'Интеграция оплаты скоро';

  @override
  String get paymentSelectMethods => 'Выберите способы оплаты';

  @override
  String get paymentSplitHint =>
      'Счёт можно разделить и оплатить несколькими способами.';

  @override
  String get paymentMethodCreditCard => 'Кредитная карта';

  @override
  String get paymentMethodGiftCard => 'Подарочная карта';

  @override
  String giftCardSoonTitle(String brand) {
    return '$brand — скоро';
  }

  @override
  String get giftCardSoonBody =>
      'Оплата этой подарочной картой в киоске скоро появится.';

  @override
  String get giftCardSoonDismiss => 'Понятно';

  @override
  String get paymentAmount => 'Сумма';

  @override
  String get paymentRemaining => 'Остаток';

  @override
  String get paymentAllocated => 'Назначено';

  @override
  String get paymentPayRemaining => 'Оплатить остаток';

  @override
  String get paymentClear => 'Очистить';

  @override
  String get paymentApply => 'Применить';

  @override
  String paymentPayNow(String amount) {
    return 'Оплатить $amount';
  }

  @override
  String paymentEnterAmountTitle(String method) {
    return 'Введите сумму для $method';
  }

  @override
  String paymentMaxAmount(String amount) {
    return 'Макс. $amount';
  }

  @override
  String get paymentSuccessTitle => 'Оплата прошла успешно';

  @override
  String get paymentSuccessBody => 'Спасибо за покупку.';

  @override
  String get paymentDone => 'Готово';

  @override
  String get paymentTerminalTitle => 'Следуйте инструкциям на терминале';

  @override
  String get paymentTerminalBody =>
      'Вставьте, приложите или проведите картой по платёжному терминалу.';

  @override
  String get paymentTerminalProcessing => 'Обработка платежа';

  @override
  String get paymentTerminalProcessingBody =>
      'Пожалуйста, не извлекайте карту.';

  @override
  String get paymentTerminalAmount => 'Сумма к оплате';

  @override
  String get paymentApprovedBody => 'Карта подтверждена.';

  @override
  String get receiptSectionTitle => 'Как вы хотите получить чек?';

  @override
  String get paymentReceiptTitle => 'Заберите чек';

  @override
  String get paymentReceiptBody =>
      'Чек печатается. Возьмите его из принтера и нажмите «Готово».';

  @override
  String get paymentFinish => 'Готово';

  @override
  String get receiptChoiceTitle => 'Ваш чек';

  @override
  String get receiptChoiceBody => 'Выберите, что включить и как его получить.';

  @override
  String get exchangeSlipTitle => 'Добавить чек обмена?';

  @override
  String get exchangeSlipBody =>
      'Чек обмена позволяет вернуть или обменять товары без указания цены.';

  @override
  String get exchangeSlipSectionLabel => 'Включить';

  @override
  String get exchangeSlipYes => 'Отметьте, чтобы добавить чек обмена';

  @override
  String get exchangeSlipNo => 'Нет, спасибо';

  @override
  String get receiptDeliverySectionLabel => 'Отправить через';

  @override
  String get receiptDeliveryTitle => 'Как вы хотите получить чек?';

  @override
  String get receiptDeliveryBody =>
      'Выберите способ получения чека и чека обмена.';

  @override
  String get receiptDeliveryPrint => 'Печать';

  @override
  String get receiptDeliverySms => 'Отправить SMS';

  @override
  String get phoneEntryTitle => 'Введите номер телефона';

  @override
  String get phoneEntrySubtitle => 'Мы отправим чек в SMS на этот номер.';

  @override
  String get phoneEntryPlaceholder => 'Номер телефона';

  @override
  String get phoneEntrySend => 'Отправить';

  @override
  String get paymentPrintingTitle => 'Печать документов';

  @override
  String get paymentPrintingBody => 'Пожалуйста, заберите чек из принтера.';

  @override
  String get paymentSendingSmsTitle => 'Отправка чека';

  @override
  String paymentSendingSmsBody(String phone) {
    return 'Отправляем чек в SMS на $phone.';
  }

  @override
  String get paymentDeclinedTitle => 'Платёж отклонён';

  @override
  String get paymentDeclinedBody =>
      'Терминал не смог завершить операцию. Попробуйте ещё раз.';

  @override
  String get paymentRetry => 'Повторить';

  @override
  String get deactivationRunningTitle => 'Деактивация ваших товаров';

  @override
  String get deactivationRunningBody =>
      'Снимаем защитные метки — это займёт мгновение. Вы получите уведомление, как только всё будет готово; пожалуйста, дождитесь его, прежде чем забрать товары.';

  @override
  String get deactivationDoNotRemove => 'Пока не забирайте товары';

  @override
  String get cartLeaveTitle => 'Готовы к оплате?';

  @override
  String get cartLeaveBody =>
      'Пожалуйста, оставьте все товары в корзине. Не доставайте их, пока не появится сообщение о завершении — после оплаты и деактивации меток.';

  @override
  String cartLeaveItemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товаров к оплате',
      one: '1 товар к оплате',
    );
    return '$_temp0';
  }

  @override
  String get cartLeaveConfirm => 'Понятно — перейти к оплате';

  @override
  String get cartLeaveCancel => 'Назад в корзину';

  @override
  String get deactivationDoneTitle => 'Готово!';

  @override
  String get deactivationDoneBody =>
      'Ваши товары деактивированы. Теперь вы можете забрать их и выйти.';

  @override
  String get deactivationDoneAction => 'Готово';

  @override
  String deactivationPartialTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Не деактивировано товаров: $count',
      one: '1 товар не деактивирован',
    );
    return '$_temp0';
  }

  @override
  String get deactivationPartialBody =>
      'Убедитесь, что эти товары в корзине, и нажмите «Повторить». Если снова не получится, не нажимайте «Продолжить» — защитные метки всё ещё активны и вызовут сигнал тревоги. Обратитесь к сотруднику, чтобы он их деактивировал, прежде чем выходить.';

  @override
  String get deactivationFailedTitle => 'Обратитесь к сотруднику';

  @override
  String get deactivationFailedBody =>
      'Не удалось деактивировать защитные метки. Пожалуйста, убедитесь, что все ваши товары снова в корзине, и нажмите «Повторить». Если снова не получится, передайте товары сотруднику для завершения покупки.';

  @override
  String get deactivationFailedListTitle =>
      'Товары, которые не удалось деактивировать';

  @override
  String get deactivationRetry => 'Повторить';

  @override
  String get deactivationContinueAnyway => 'Продолжить';

  @override
  String get detachPreparingTitle => 'Готовим съёмник';

  @override
  String get detachPreparingBody =>
      'Секунду — затем вы снимете защитные метки с товаров.';

  @override
  String get detachTitle => 'Снимите защитные метки';

  @override
  String get detachBody =>
      'Кладите товары на съёмник по одному, меткой плашмя на площадку. Держите товар неподвижно, пока метка не откроется, затем берите следующий.';

  @override
  String detachProgress(int released, int total) {
    return 'Снято меток: $released из $total';
  }

  @override
  String detachMoreItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ещё $count товара',
      many: 'Ещё $count товаров',
      few: 'Ещё $count товара',
      one: 'Ещё 1 товар',
    );
    return '$_temp0';
  }

  @override
  String get detachItemWaiting => 'Ожидание';

  @override
  String get detachItemReleased => 'Снята';

  @override
  String get detachItemRetry => 'Положите ещё раз';

  @override
  String get detachUnexpected =>
      'Этого товара нет в вашем чеке, поэтому его метку снять нельзя.';

  @override
  String get detachUnexpectedTitle => 'Этот товар не оплачен';

  @override
  String get detachUnexpectedClose => 'Закрыть';

  @override
  String get detachIdleBody =>
      'Мы давно не замечали активности. Нажмите кнопку ниже, чтобы продолжить снимать метки, иначе этот шаг завершится автоматически.';

  @override
  String get detachIdleCta => 'Продолжить снимать метки';

  @override
  String get detachFinish => 'Готово';

  @override
  String get detachFinishing => 'Завершаем…';

  @override
  String get detachFailedTitle => 'Съёмник не отвечает';

  @override
  String get detachFailedBody =>
      'Оплата завершена. Нажмите «Повторить» или продолжите и попросите сотрудника снять защитные метки.';

  @override
  String get detachRetry => 'Повторить';

  @override
  String get detachSkip => 'Продолжить';

  @override
  String get receiptPrintFailedTitle => 'Не удалось распечатать чек';

  @override
  String get receiptSmsFailedTitle => 'Не удалось отправить чек';

  @override
  String get receiptFailedBody =>
      'Оплата прошла. Попробуйте ещё раз, получите чек другим способом или продолжите без него.';

  @override
  String get receiptRetry => 'Повторить';

  @override
  String get receiptSendSmsInstead => 'Отправить по SMS';

  @override
  String get receiptPrintInstead => 'Распечатать';

  @override
  String get receiptContinueWithout => 'Продолжить без чека';

  @override
  String get menuRestoreTags => 'Восстановление меток';

  @override
  String get restoreTagsTitle => 'Восстановление меток';

  @override
  String get restoreTagsIntro =>
      'Положите снятые метки в корзину и нажмите «Старт». Все метки с отметкой о продаже восстанавливаются одновременно, чтобы их можно было снова повесить на товар.';

  @override
  String get restoreTagsMarkFirstWord =>
      'Отметка о продаже: первые 16 бит = FFFF';

  @override
  String get restoreTagsMarkFilterBit => 'Отметка о продаже: бит фильтра';

  @override
  String get restoreTagsReaderConnected => 'Считыватель подключён';

  @override
  String get restoreTagsReaderOffline =>
      'Считыватель не подключён. Сначала подключите его в настройках считывателя.';

  @override
  String get restoreTagsStart => 'Старт';

  @override
  String get restoreTagsStartAgain => 'Начать снова';

  @override
  String get restoreTagsScanning => 'Считываем метки в корзине…';

  @override
  String restoreTagsRestoring(int count) {
    return 'Восстанавливаем меток: $count…';
  }

  @override
  String restoreTagsDone(int restored, int failed) {
    return 'Готово: восстановлено $restored, ошибок $failed';
  }

  @override
  String get restoreTagsNoneFound => 'Метки с отметкой о продаже не найдены.';

  @override
  String get restoreTagsRestored => 'Восстановлено';

  @override
  String get restoreTagsRead => 'Считано меток';

  @override
  String restoreTagsFailed(String error) {
    return 'Ошибка восстановления: $error';
  }

  @override
  String get restoreTagsItemPending => 'Ожидание';

  @override
  String get restoreTagsItemRestored => 'Восстановлена';

  @override
  String get restoreTagsItemFailed => 'Ошибка';

  @override
  String get restoreTagsBefore => 'До';

  @override
  String get restoreTagsAfter => 'После';

  @override
  String get thankYouTitle => 'Спасибо!';

  @override
  String get thankYouTakeItems =>
      'Готово — теперь вы можете забрать товары из корзины.';

  @override
  String get thankYouFinish => 'Завершить';

  @override
  String get thankYouBody => 'Будем рады видеть вас снова.';

  @override
  String thankYouAutoClose(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'Закрытие через $seconds секунды…',
      many: 'Закрытие через $seconds секунд…',
      few: 'Закрытие через $seconds секунды…',
      one: 'Закрытие через 1 секунду…',
      zero: 'Закрывается…',
    );
    return '$_temp0';
  }

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count товара',
      many: '$count товаров',
      few: '$count товара',
      one: '1 товар',
    );
    return '$_temp0';
  }

  @override
  String get loginTitle => 'Вход';

  @override
  String get loginSubtitle => 'Доступ только для авторизованных сотрудников';

  @override
  String get loginEmail => 'Эл. почта';

  @override
  String get loginPassword => 'Пароль';

  @override
  String get loginSignIn => 'ВОЙТИ';

  @override
  String get loginSigningIn => 'Вход…';

  @override
  String get loginEmailRequired => 'Введите эл. почту';

  @override
  String get loginPasswordRequired => 'Введите пароль';

  @override
  String get loginLoadingKiosk => 'Загрузка киоска…';

  @override
  String get kioskNotDefinedTitle => 'Киоск недоступен';

  @override
  String get kioskNotDefinedBody =>
      'Приложение киоска недоступно для этого пользователя. Обратитесь к ИТ-администратору.';

  @override
  String get kioskUnavailableTitle => 'Нет связи с сервером';

  @override
  String get kioskUnavailableBody =>
      'Не удалось загрузить настройки киоска. Проверьте сеть и повторите попытку.';

  @override
  String get kioskServerErrorTitle => 'Киоск недоступен';

  @override
  String get kioskServerErrorBody =>
      'Серверу не удалось загрузить настройки киоска. Повторите попытку или обратитесь к ИТ-администратору.';

  @override
  String get kioskNotDefinedClose => 'Закрыть';

  @override
  String get logout => 'Выйти';

  @override
  String get logoutConfirmTitle => 'Выйти из системы?';

  @override
  String get logoutConfirmBody =>
      'Для использования киоска потребуется войти снова.';

  @override
  String get logoutConfirm => 'Выйти';

  @override
  String get menu => 'Меню';

  @override
  String get menuTitle => 'Меню киоска';

  @override
  String get menuCatalog => 'Каталог';

  @override
  String get menuReaderSettings => 'Настройки считывателя';

  @override
  String get menuPrinterSettings => 'Настройка принтера';

  @override
  String get menuPaymentTerminal => 'Платёжный терминал';

  @override
  String get printerStatusReady => 'Принтер готов';

  @override
  String get printerStatusPrinting => 'Печать…';

  @override
  String get printerStatusUnconfigured => 'Принтер не настроен';

  @override
  String get printerStatusError => 'Ошибка принтера';

  @override
  String get printerStatusAttention => 'Принтеру требуется внимание';

  @override
  String get terminalStatusLoading => 'Платёжный терминал: загрузка';

  @override
  String get terminalStatusOff => 'Оплата картой отключена';

  @override
  String get terminalStatusNotSetUp =>
      'Платёжный терминал не настроен — выполните сопряжение в меню персонала';

  @override
  String get terminalStatusUnsupported =>
      'Платёжный терминал не поддерживается';

  @override
  String get terminalStatusChecking => 'Проверка платёжного терминала…';

  @override
  String get terminalStatusOnline => 'Платёжный терминал готов';

  @override
  String get terminalStatusOffline => 'Платёжный терминал не отвечает';

  @override
  String get menuPreferences => 'Настройки';

  @override
  String get menuTransactions => 'Транзакции';

  @override
  String get menuDeviceInfo => 'Об устройстве';

  @override
  String get deviceInfoDevice => 'Устройство';

  @override
  String get deviceInfoAppVersion => 'Версия приложения';

  @override
  String get deviceInfoBuild => 'Сборка';

  @override
  String get deviceInfoAndroid => 'Android';

  @override
  String deviceInfoAndroidVersion(String release, String sdk) {
    return '$release (API $sdk)';
  }

  @override
  String get deviceInfoScreen => 'Экран';

  @override
  String get deviceInfoAnimations => 'Анимации';

  @override
  String get deviceInfoAnimationsOn => 'Включены';

  @override
  String get deviceInfoAnimationsOff => 'Выключены (системная настройка)';

  @override
  String get deviceInfoClose => 'Закрыть';

  @override
  String get graphics => 'Графика';

  @override
  String get graphicsGpu => 'GPU';

  @override
  String get graphicsRenderingEngine => 'Графический движок';

  @override
  String graphicsEngineAutomatic(String engine) {
    return '$engine · автоматически';
  }

  @override
  String graphicsSupported(String version) {
    return 'Поддерживается · $version';
  }

  @override
  String get graphicsNotSupported => 'Не поддерживается';

  @override
  String get graphicsUnknown => 'Неизвестно';

  @override
  String get graphicsVulkanRejected =>
      'Устройство поддерживает Vulkan, но Flutter не принял драйвер Vulkan этого GPU и автоматически выбрал OpenGL ES.';

  @override
  String get preferencesTitle => 'Настройки';

  @override
  String get preferencesLanguageSection => 'Язык';

  @override
  String get preferencesDefaultLanguage => 'Язык по умолчанию';

  @override
  String get preferencesDefaultLanguageHelp =>
      'Язык, на котором киоск запускается при каждом перезапуске. Выбор языка покупателем на экране сохраняется только до следующего перезапуска.';

  @override
  String get preferencesLanguageEnglish => 'Английский';

  @override
  String get preferencesLanguageHebrew => 'Иврит';

  @override
  String get preferencesLanguageArabic => 'Арабский';

  @override
  String get preferencesLanguageRussian => 'Русский';

  @override
  String get preferencesApply => 'Применить';

  @override
  String get preferencesApplied =>
      'Язык применён для этого сеанса (сбрасывается при перезапуске)';

  @override
  String get preferencesAppearanceSection => 'Оформление';

  @override
  String get appearancePrimaryColorHelp =>
      'Основной цвет кнопок, цен и выделений. Применяется сразу и сохраняется на этом устройстве.';

  @override
  String get appearanceColorBlue => 'Синий';

  @override
  String get appearanceColorBlack => 'Чёрный';

  @override
  String get catalogTitle => 'Каталог';

  @override
  String get catalogLoading => 'Загрузка товаров…';

  @override
  String get catalogEmpty => 'В каталоге пока нет товаров';

  @override
  String get catalogSearchHint => 'Поиск по названию или штрих-коду';

  @override
  String get catalogNoResults => 'Нет товаров по вашему запросу';

  @override
  String get catalogSyncing => 'Синхронизация каталога…';

  @override
  String get catalogUpdateWaitTitle => 'Обновляем товары';

  @override
  String get catalogUpdateWaitBody =>
      'Список товаров обновляется.\nЭто займёт немного времени — пожалуйста, подождите.';

  @override
  String get catalogRetry => 'Повторить';

  @override
  String get catalogInfo => 'Синхр.';

  @override
  String get catalogSyncTitle => 'Синхронизация каталога';

  @override
  String get catalogStatus => 'Статус';

  @override
  String get catalogLastSync => 'Последняя синхронизация';

  @override
  String get catalogServerUpdated => 'Обновлено на сервере';

  @override
  String get catalogHoursFromSync => 'С последней синхронизации';

  @override
  String get catalogItemsLabel => 'Товаров в каталоге';

  @override
  String get catalogValidity => 'Срок действия';

  @override
  String get catalogValidityNeverExpires => 'Бессрочно';

  @override
  String catalogValidityDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days дн.',
      one: '1 день',
    );
    return '$_temp0';
  }

  @override
  String get catalogNever => 'Никогда';

  @override
  String get catalogJustNow => 'Только что';

  @override
  String get catalogStatusSyncing => 'Синхронизация…';

  @override
  String get catalogStatusInitializing => 'Загрузка статуса каталога…';

  @override
  String get catalogStatusFailed => 'Ошибка синхронизации';

  @override
  String get catalogStatusUpdateAvailable => 'Доступно обновление';

  @override
  String get catalogStatusUpToDate => 'Актуально';

  @override
  String get catalogStatusNoUpdate => 'Нет обновлений';

  @override
  String get catalogProgress => 'Прогресс';

  @override
  String get catalogPressSyncToStart => 'Нажмите «Синхронизировать»';

  @override
  String get catalogNoNewData => 'Нет нового каталога';

  @override
  String get catalogSyncNow => 'Синхронизировать';

  @override
  String get catalogRetrySync => 'Повторить синхронизацию';

  @override
  String get catalogCheckForUpdates => 'Проверить обновления';

  @override
  String get catalogNotAvailable => 'Для этой группы нет каталога';

  @override
  String get catalogItemDescription => 'Описание';

  @override
  String get catalogItemIdentifiers => 'Идентификаторы';

  @override
  String get catalogItemAttributes => 'Характеристики';

  @override
  String get catalogItemBarcode => 'Штрихкод';

  @override
  String catalogItemExtraBarcode(int index) {
    return 'Штрихкод $index';
  }

  @override
  String get catalogItemModel => 'Модель';

  @override
  String get catalogItemModelName => 'Название модели';

  @override
  String get catalogItemCatalogId => 'ID каталога';

  @override
  String get catalogItemLastUpdated => 'Обновлено';

  @override
  String get catalogItemClose => 'Закрыть';

  @override
  String get catalogAttrBrand => 'Бренд';

  @override
  String get catalogAttrCategory => 'Категория';

  @override
  String get catalogAttrSubCategory => 'Подкатегория';

  @override
  String get catalogAttrGender => 'Пол';

  @override
  String get catalogAttrSize => 'Размер';

  @override
  String get catalogAttrColor => 'Цвет';

  @override
  String get catalogAttrSeason => 'Сезон';

  @override
  String get memberLookupTitle => 'Вы участник клуба?';

  @override
  String get memberLookupSubtitle =>
      'Введите номер телефона или номер участника, чтобы воспользоваться привилегиями — или пропустите и продолжите как гость.';

  @override
  String get memberLookupSubtitleInCart =>
      'Введите номер телефона или номер участника, чтобы получить скидку участника.';

  @override
  String get memberOfferTitle => 'Участник клуба?';

  @override
  String get memberOfferBody =>
      'Добавьте номер телефона, чтобы получить скидку участника';

  @override
  String get memberOfferAction => 'Добавить';

  @override
  String get memberInputPlaceholder => 'Номер телефона';

  @override
  String get memberSkip => 'Пропустить';

  @override
  String get memberNext => 'Далее';

  @override
  String get memberLooking => 'Проверяем ваше членство…';

  @override
  String get memberNotFoundTitle => 'Участник не найден';

  @override
  String memberNotFoundBody(String query) {
    return 'Не удалось найти участника по запросу «$query». Проверьте номер или продолжите как гость.';
  }

  @override
  String get memberRetry => 'Попробовать снова';

  @override
  String get memberNotFoundContinuePhone => 'Продолжить с этим номером';

  @override
  String get memberNotFoundContinueGuest => 'Продолжить без номера';

  @override
  String get smsConfirmTitle => 'Отправить чек по SMS';

  @override
  String smsConfirmBody(String phone) {
    return 'Мы отправим чек на номер $phone.';
  }

  @override
  String get smsConfirmSend => 'Отправить';

  @override
  String get smsConfirmDifferent => 'Использовать другой номер';

  @override
  String memberAttachedTitle(String name) {
    return 'С возвращением, $name!';
  }

  @override
  String get memberAttachedBody =>
      'Ваша карта участника привязана к этой сессии.';

  @override
  String get memberContinue => 'Продолжить';

  @override
  String memberWelcome(String name) {
    return 'Здравствуйте, $name';
  }

  @override
  String memberTierLabel(String tier) {
    return 'Участник $tier';
  }

  @override
  String get memberTierGold => 'Gold';

  @override
  String get memberTierSilver => 'Silver';

  @override
  String get memberTierPlatinum => 'Platinum';

  @override
  String get memberTierStandard => 'Участник';

  @override
  String memberBenefitDiscountLabel(String percent) {
    return 'Скидка $percent%';
  }

  @override
  String get memberBenefitDiscountDescription =>
      'Применяется автоматически к каждому товару';

  @override
  String memberDiscountLineLabel(String percent) {
    return 'Скидка участника ($percent%)';
  }

  @override
  String get memberDiscountShort => 'Скидка участника';

  @override
  String get saleDiscountShort => 'Скидка акции';

  @override
  String get memberBenefitFreeAlterationsLabel => 'Бесплатная подгонка';

  @override
  String get memberBenefitFreeAlterationsDescription =>
      'На каждую вещь по полной цене';

  @override
  String get memberBenefitBirthdayGiftLabel => 'Подарок ко дню рождения';

  @override
  String get memberBenefitBirthdayGiftDescription =>
      'Сюрприз в месяц вашего дня рождения';

  @override
  String get memberBenefitEarlyAccessLabel => 'Ранний доступ';

  @override
  String get memberBenefitEarlyAccessDescription =>
      'Новые коллекции на 24 часа раньше публичного релиза';

  @override
  String get idleWarningTitle => 'Вы ещё здесь?';

  @override
  String get idleWarningBody =>
      'Мы не зафиксировали активности некоторое время. Нажмите кнопку ниже, чтобы продолжить покупки, иначе сессия завершится автоматически.';

  @override
  String get idleWarningCta => 'Продолжить покупки';

  @override
  String get bagTileTitle => 'Нужен пакет?';

  @override
  String get bagTileAdd => 'Добавить';

  @override
  String get bagTileEdit => 'Изменить';

  @override
  String bagTileFromPrice(String amount) {
    return 'От $amount';
  }

  @override
  String bagTileEach(String amount) {
    return '$amount за штуку';
  }

  @override
  String get bagTileDecrease => 'Убрать пакет';

  @override
  String get bagTileIncrease => 'Добавить пакет';

  @override
  String get bagPickerTitle => 'Выберите пакет';

  @override
  String get bagPickerSubtitle =>
      'Добавьте сколько нужно — используйте кнопки + и −.';

  @override
  String get bagPickerDone => 'Готово';

  @override
  String get bagPickerClose => 'Закрыть';

  @override
  String get erpPreflightTitle => 'Позовём сотрудника';

  @override
  String get erpPreflightBody =>
      'Эти товары пока нельзя оплатить в этом киоске. Деньги не списаны — пожалуйста, обратитесь к сотруднику.';

  @override
  String get erpPreflightDismiss => 'Понятно';

  @override
  String get menuClose => 'Закрыть';

  @override
  String get menuKioskGroup => 'Группа';

  @override
  String get menuKioskId => 'ID киоска';

  @override
  String get menuSignedInAs => 'Вход выполнен как';

  @override
  String get menuNoLocation => 'Расположение не назначено';

  @override
  String get menuNotAssigned => 'Не назначена';

  @override
  String get menuSectionOperations => 'Операции';

  @override
  String get menuSectionSetup => 'Настройка';

  @override
  String get menuCatalogHint => 'Просмотр товаров и синхронизация каталога';

  @override
  String get menuTransactionsHint => 'История продаж и чеки';

  @override
  String get menuRestoreTagsHint => 'Повторное использование снятых меток';

  @override
  String get menuReaderSettingsHint => 'RFID-считыватель, антенны и мощность';

  @override
  String get menuPrinterSettingsHint => 'Подключение чекового принтера';

  @override
  String get menuPaymentTerminalHint => 'Сопряжение и состояние терминала';

  @override
  String get menuPreferencesHint => 'Язык и оформление';

  @override
  String get menuDeviceInfoHint => 'Оборудование, экран и графика';

  @override
  String get paymentVerifyingTitle => 'Проверяем оплату';

  @override
  String get paymentVerifyingBody =>
      'Терминал не подтвердил оплату. Сейчас проверяем — пожалуйста, подождите и не оплачивайте повторно.';

  @override
  String get paymentNeedsAttentionTitle => 'Не удалось подтвердить оплату';

  @override
  String get paymentNeedsAttentionBody =>
      'Пожалуйста, не оплачивайте повторно. Сотрудник проверит терминал и поможет завершить покупку.';

  @override
  String paymentNeedsAttentionReference(String reference) {
    return 'Номер: $reference';
  }

  @override
  String get paymentNeedsAttentionDismiss => 'Хорошо, обращусь к сотруднику';

  @override
  String get paymentUnavailableTitle => 'Оплата на этом киоске недоступна';

  @override
  String get paymentUnavailableBody => 'Пожалуйста, обратитесь к сотруднику.';

  @override
  String get menuDeactivateTags => 'Деактивация меток';

  @override
  String get menuDeactivateTagsHint => 'Пометить метки как проданные разом';

  @override
  String get deactivateTagsTitle => 'Деактивация меток';

  @override
  String get deactivateTagsIntro =>
      'Положите метки в корзину и нажмите «Старт». Все метки без отметки о продаже получают её одновременно и считаются проданными. «Восстановление меток» это отменяет.';

  @override
  String deactivateTagsDeactivating(int count) {
    return 'Деактивируем меток: $count…';
  }

  @override
  String deactivateTagsDone(int deactivated, int failed) {
    return 'Готово: деактивировано $deactivated, ошибок $failed';
  }

  @override
  String get deactivateTagsNoneFound => 'Метки для деактивации не найдены.';

  @override
  String get deactivateTagsDeactivated => 'Деактивировано';

  @override
  String deactivateTagsFailed(String error) {
    return 'Ошибка деактивации: $error';
  }

  @override
  String get restoreTagsReaderNotConnected => 'Ридер не подключён';

  @override
  String get restoreTagsUnknownItem => 'Нет в каталоге';

  @override
  String get deactivateTagsAlreadyDeactivated => 'Уже деактивирована';

  @override
  String get deactivateTagsCannotDeactivate => 'Нельзя деактивировать';

  @override
  String get paymentPlanTitle => 'Сколько платежей?';

  @override
  String get paymentPlanFreeSection => 'Без процентов';

  @override
  String get paymentPlanContinue => 'Перейти к оплате';

  @override
  String paymentPlanInstallmentsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count платежа без процентов',
      many: '$count платежей без процентов',
      few: '$count платежа без процентов',
      one: '1 платёж',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count кредитного платежа',
      many: '$count кредитных платежей',
      few: '$count кредитных платежа',
      one: '1 платёж',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'платежа',
      many: 'платежей',
      few: 'платежа',
      one: 'платёж',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanCreditTag => 'Кредит · проценты компании-эмитента';

  @override
  String get paymentPlanOnePayment => 'Один платёж';

  @override
  String get paymentPlanFewer => 'Меньше платежей';

  @override
  String get paymentPlanMore => 'Больше платежей';

  @override
  String get paymentPlanAmountLabel => 'Итого к оплате';

  @override
  String get paymentPlanFirstLabel => 'Первый платёж';

  @override
  String paymentPlanRestLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Затем $count платежа по',
      many: 'Затем $count платежей по',
      few: 'Затем $count платежа по',
      one: 'Затем $count платёж по',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanEqualLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count платежа по',
      many: '$count платежей по',
      few: '$count платежа по',
      one: '$count платёж по',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count платежа примерно по',
      many: '$count платежей примерно по',
      few: '$count платежа примерно по',
      one: '$count платёж примерно по',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanInterestNote => '+ проценты компании-эмитента';

  @override
  String paymentPlanFreeUpTo(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'До $count платежей без процентов',
      one: 'До $count платежа без процентов',
    );
    return '$_temp0';
  }

  @override
  String get txnNoticeOffline =>
      'Нет сети — показаны продажи, сохранённые на этом киоске.';

  @override
  String get txnNoticeRefused =>
      'Сервер отклонил вход киоска — показаны продажи, сохранённые на этом киоске.';

  @override
  String get txnNoticeUnreachable =>
      'Сервер недоступен — показаны продажи, сохранённые на этом киоске.';

  @override
  String get txnNoticeKioskOnly =>
      'Показаны только записи, сохранённые на этом киоске.';

  @override
  String txnNoticeNeedsAction(int count) {
    return 'Записей только на этом киоске: $count — ещё не отправлены или ждут сотрудника.';
  }

  @override
  String txnNoticeAttempts(int count, int days) {
    return 'Неудачных попыток оплаты: $count. Хранятся на этом киоске $days дн.';
  }

  @override
  String get txnNoticeShow => 'Показать';

  @override
  String get txnNoticeAllSales => 'Все продажи';

  @override
  String get txnNoticeRetry => 'Повторить';
}
