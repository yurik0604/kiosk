// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hebrew (`he`).
class AppLocalizationsHe extends AppLocalizations {
  AppLocalizationsHe([String locale = 'he']) : super(locale);

  @override
  String get appName => 'Kiosk';

  @override
  String get splashTagline => 'קופה עצמית · FW26';

  @override
  String get topBarSubtitle => 'קופה עצמית';

  @override
  String get online => 'מחובר';

  @override
  String get offline => 'מנותק';

  @override
  String get heroEyebrow => 'קולקציית FW26';

  @override
  String get heroTitle => 'סטייל,\nבלי הפרעות.';

  @override
  String get heroSubtitle => 'קופה בגישה חדשה.\nבלי תורים. בלי לחץ.';

  @override
  String get clickToStart => 'לחצו להתחלה';

  @override
  String get language => 'שפה';

  @override
  String get adFw26Title => 'עד 30% הנחה על קולקציית FW26';

  @override
  String get adFw26Subtitle => 'מעילים וסריגים נבחרים';

  @override
  String get adAlterationsTitle => 'תיקונים חינם לחברי מועדון';

  @override
  String get adAlterationsSubtitle => 'תפירה על כל פריט במחיר מלא';

  @override
  String get adSpringTitle => 'חדש: קולקציית אביב';

  @override
  String get adSpringSubtitle => 'גלו את החדשים';

  @override
  String get yourBag => 'התיק שלך';

  @override
  String get placePieces => 'הניחו כל פריט על הקורא';

  @override
  String piecesAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'נוספו $count פריטים',
      two: 'נוספו $count פריטים',
      one: 'נוסף פריט אחד',
    );
    return '$_temp0';
  }

  @override
  String get bagEmpty => 'הסל ריק';

  @override
  String get bagEmptyHint =>
      'הניחו את כל הפריטים בסל ה-RFID\nוהם יתווספו אוטומטית.';

  @override
  String get bagEmptyHintBarcode =>
      'סרקו את הברקוד של כל פריט\nוהוא יתווסף לסל.';

  @override
  String barcodeNotFound(String code) {
    return 'הפריט לא נמצא: $code';
  }

  @override
  String get barcodeScanReady => 'סורק הברקוד מוכן';

  @override
  String get outOfServiceTitle => 'מחוץ לשירות';

  @override
  String get outOfServiceBody =>
      'עמדת התשלום אינה זמינה כרגע.\nאנא פנו לאחד מאנשי הצוות.';

  @override
  String get outOfServiceDismiss => 'הבנתי';

  @override
  String get backToHome => 'חזרה למסך הבית';

  @override
  String get simulateScan => 'סריקה לדוגמה';

  @override
  String get total => 'סה״כ';

  @override
  String get totalToPay => 'סה״כ לתשלום';

  @override
  String checkoutItemsInBag(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'פריטים בסל',
      two: 'פריטים בסל',
      one: 'פריט בסל',
    );
    return '$_temp0';
  }

  @override
  String get checkoutItemsShow => 'הצגת פריטים';

  @override
  String get checkoutItemsHide => 'הסתרה';

  @override
  String get subtotal => 'מחיר מקורי';

  @override
  String youSaved(String amount) {
    return 'חסכת $amount';
  }

  @override
  String get youSavedLabel => 'חסכת';

  @override
  String get cancel => 'ביטול';

  @override
  String get checkout => 'תשלום';

  @override
  String get cancelSessionTitle => 'לבטל את הקנייה?';

  @override
  String get cancelSessionBody => 'התיק יתרוקן ותחזרו למסך הפתיחה.';

  @override
  String get confirmQtyTitle => 'אישור התיק שלכם';

  @override
  String confirmQtyBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ודאו שיש $count פריטים בסל לפני התשלום.',
      two: 'ודאו שיש $count פריטים בסל לפני התשלום.',
      one: 'ודאו שיש פריט אחד בסל לפני התשלום.',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyItemsSection => 'פריטים';

  @override
  String confirmQtyBagsLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count שקיות נוספו',
      two: '$count שקיות נוספו',
      one: 'שקית אחת נוספה',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyNoBagTitle => 'עדיין לא הוספתם שקית';

  @override
  String get confirmQtyNoBagHint => 'צריכים שקית? הקישו כאן להוספה';

  @override
  String get confirmQtyAddBagAction => 'הוספה';

  @override
  String get confirmQtyConfirm => 'אישור והמשך לתשלום';

  @override
  String get confirmQtyBack => 'חזרה לבדיקה';

  @override
  String get keepShopping => 'להמשיך בקנייה';

  @override
  String get cancelSession => 'בטלו את הקנייה';

  @override
  String get removeFromBag => 'הסירו מהתיק';

  @override
  String get removeFromBagTitle => 'להסיר את הפריט?';

  @override
  String get removeFromBagBody => 'הפריט הזה יוסר מהתיק שלכם.';

  @override
  String get removeFromBagConfirm => 'הסר פריט';

  @override
  String size(String size) {
    return 'מידה $size';
  }

  @override
  String stockCount(int count) {
    return '$count במלאי';
  }

  @override
  String skuLabel(String sku) {
    return 'מק״ט $sku';
  }

  @override
  String barcodeLabel(String code) {
    return 'ברקוד $code';
  }

  @override
  String get sectionMaterial => 'חומר';

  @override
  String get sectionOrigin => 'מקור';

  @override
  String get sectionCare => 'טיפול';

  @override
  String get genderMen => 'גברים';

  @override
  String get genderWomen => 'נשים';

  @override
  String get genderUnisex => 'יוניסקס';

  @override
  String get checkoutTitle => 'תשלום';

  @override
  String get back => 'חזרה';

  @override
  String get finishDemo => 'סיום (הדגמה)';

  @override
  String get paymentComingSoon => 'שילוב תשלומים בקרוב';

  @override
  String get paymentSelectMethods => 'בחרו אמצעי תשלום';

  @override
  String get paymentSplitHint => 'ניתן לפצל את החשבון ולשלם בכמה אמצעי תשלום.';

  @override
  String get paymentMethodCreditCard => 'כרטיס אשראי';

  @override
  String get paymentMethodGiftCard => 'כרטיס מתנה';

  @override
  String giftCardSoonTitle(String brand) {
    return '$brand — בקרוב';
  }

  @override
  String get giftCardSoonBody => 'תשלום בכרטיס מתנה זה בעמדה יתאפשר בקרוב.';

  @override
  String get giftCardSoonDismiss => 'הבנתי';

  @override
  String get paymentAmount => 'סכום';

  @override
  String get paymentRemaining => 'נותר לתשלום';

  @override
  String get paymentAllocated => 'הוקצה';

  @override
  String get paymentPayRemaining => 'שלמו את היתרה';

  @override
  String get paymentClear => 'ניקוי';

  @override
  String get paymentApply => 'אישור';

  @override
  String paymentPayNow(String amount) {
    return 'תשלום $amount';
  }

  @override
  String paymentEnterAmountTitle(String method) {
    return 'הזינו סכום עבור $method';
  }

  @override
  String paymentMaxAmount(String amount) {
    return 'מקסימום $amount';
  }

  @override
  String get paymentSuccessTitle => 'התשלום בוצע בהצלחה';

  @override
  String get paymentSuccessBody => 'תודה שקניתם אצלנו.';

  @override
  String get paymentDone => 'סיום';

  @override
  String get paymentTerminalTitle => 'פעלו לפי ההוראות על המסוף';

  @override
  String get paymentTerminalBody =>
      'הכניסו, הצמידו או העבירו את הכרטיס במסוף התשלום.';

  @override
  String get paymentTerminalProcessing => 'מבצע תשלום';

  @override
  String get paymentTerminalProcessingBody => 'אנא אל תוציאו את הכרטיס.';

  @override
  String get paymentTerminalAmount => 'סכום לתשלום';

  @override
  String get paymentApprovedBody => 'הכרטיס אושר.';

  @override
  String get receiptSectionTitle => 'איך תרצו לקבל את הקבלה?';

  @override
  String get paymentReceiptTitle => 'אנא קחו את הקבלה';

  @override
  String get paymentReceiptBody =>
      'הקבלה מודפסת. קחו אותה מהמדפסת והקישו על סיום.';

  @override
  String get paymentFinish => 'סיום';

  @override
  String get receiptChoiceTitle => 'הקבלה שלכם';

  @override
  String get receiptChoiceBody => 'בחרו מה לכלול וכיצד לקבל אותה.';

  @override
  String get exchangeSlipTitle => 'להוסיף פתק החלפה?';

  @override
  String get exchangeSlipBody =>
      'פתק החלפה מאפשר להחזיר או להחליף פריטים בלי לראות את המחיר.';

  @override
  String get exchangeSlipSectionLabel => 'כלולים';

  @override
  String get exchangeSlipYes => 'סמנו לקבלת פתק החלפה';

  @override
  String get exchangeSlipNo => 'לא, תודה';

  @override
  String get receiptDeliverySectionLabel => 'שליחה באמצעות';

  @override
  String get receiptDeliveryTitle => 'איך תרצו לקבל את הקבלה?';

  @override
  String get receiptDeliveryBody => 'בחרו כיצד לקבל את הקבלה ואת פתק ההחלפה.';

  @override
  String get receiptDeliveryPrint => 'הדפסה';

  @override
  String get receiptDeliverySms => 'שלחו לי SMS';

  @override
  String get phoneEntryTitle => 'הזינו את מספר הטלפון';

  @override
  String get phoneEntrySubtitle => 'נשלח את הקבלה במסרון למספר הזה.';

  @override
  String get phoneEntryPlaceholder => 'מספר טלפון';

  @override
  String get phoneEntrySend => 'שליחה';

  @override
  String get paymentPrintingTitle => 'מדפיסים את המסמכים';

  @override
  String get paymentPrintingBody => 'אנא קחו את הקבלה מהמדפסת.';

  @override
  String get paymentSendingSmsTitle => 'שולחים את הקבלה';

  @override
  String paymentSendingSmsBody(String phone) {
    return 'שולחים את הקבלה במסרון אל $phone.';
  }

  @override
  String get paymentDeclinedTitle => 'התשלום נדחה';

  @override
  String get paymentDeclinedBody => 'המסוף לא הצליח להשלים את העסקה. נסו שוב.';

  @override
  String get paymentRetry => 'ניסיון נוסף';

  @override
  String get deactivationRunningTitle => 'מנטרלים את הפריטים שלך';

  @override
  String get deactivationRunningBody =>
      'מסירים את תגי האבטחה — זה ייקח רק רגע. תקבלו הודעה ברגע שהתהליך יסתיים; אנא המתינו עד אז לפני שתיקחו את הפריטים.';

  @override
  String get deactivationDoNotRemove => 'אין להוציא את הפריטים עדיין';

  @override
  String get cartLeaveTitle => 'מוכנים לתשלום?';

  @override
  String get cartLeaveBody =>
      'אנא השאירו את כל הפריטים בסל. אין להוציא אותם עד שתקבלו הודעה שהסתיים — לאחר התשלום וניטרול התגים.';

  @override
  String cartLeaveItemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count פריטים לתשלום',
      one: 'פריט אחד לתשלום',
    );
    return '$_temp0';
  }

  @override
  String get cartLeaveConfirm => 'הבנתי — המשך לתשלום';

  @override
  String get cartLeaveCancel => 'חזרה לעגלה';

  @override
  String get deactivationDoneTitle => 'הכול מוכן!';

  @override
  String get deactivationDoneBody =>
      'הפריטים שלך נוטרלו. אפשר לקחת אותם ולצאת.';

  @override
  String get deactivationDoneAction => 'סיום';

  @override
  String deactivationPartialTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count פריטים לא נוטרלו',
      one: 'פריט אחד לא נוטרל',
    );
    return '$_temp0';
  }

  @override
  String get deactivationPartialBody =>
      'ודאו שהפריטים הבאים נמצאים בסל ולחצו על ניסיון נוסף. אם עדיין לא הצליח, אין ללחוץ על המשך — תגי האבטחה עדיין פעילים והם יפעילו את האזעקה. פנו לאיש צוות שינטרל אותם לפני היציאה.';

  @override
  String get deactivationFailedTitle => 'אנא פנו לאיש צוות';

  @override
  String get deactivationFailedBody =>
      'לא הצלחנו לנטרל את תגי האבטחה. אנא ודאו שכל הפריטים חזרו לסל ולחצו על ניסיון נוסף. אם עדיין לא הצליח, מסרו את הפריטים לאיש צוות להשלמת הרכישה.';

  @override
  String get deactivationFailedListTitle => 'פריטים שלא ניתן היה לנטרל';

  @override
  String get deactivationRetry => 'ניסיון נוסף';

  @override
  String get deactivationContinueAnyway => 'המשך';

  @override
  String get detachPreparingTitle => 'מכינים את מסיר התגים';

  @override
  String get detachPreparingBody =>
      'רק רגע — מיד תוכלו להסיר את תגי האבטחה מהפריטים.';

  @override
  String get detachTitle => 'הסירו את תגי האבטחה';

  @override
  String get detachBody =>
      'הניחו את הפריטים על מסיר התגים אחד אחרי השני, כשהתג שטוח על המשטח. החזיקו כל פריט ללא תזוזה עד שהתג משתחרר, ואז עברו לפריט הבא.';

  @override
  String detachProgress(int released, int total) {
    return '$released מתוך $total תגים הוסרו';
  }

  @override
  String detachMoreItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'עוד $count פריטים',
      one: 'עוד פריט אחד',
    );
    return '$_temp0';
  }

  @override
  String get detachItemWaiting => 'ממתין';

  @override
  String get detachItemReleased => 'הוסר';

  @override
  String get detachItemRetry => 'הניחו שוב';

  @override
  String get detachUnexpected =>
      'הפריט הזה אינו בקבלה שלכם, ולכן לא ניתן להסיר את התג שלו.';

  @override
  String get detachUnexpectedTitle => 'הפריט הזה לא שולם';

  @override
  String get detachUnexpectedClose => 'סגירה';

  @override
  String get detachIdleBody =>
      'לא זוהתה פעילות במשך זמן מה. הקישו על הכפתור למטה כדי להמשיך להסיר תגים, אחרת השלב הזה יסתיים אוטומטית.';

  @override
  String get detachIdleCta => 'המשך הסרת תגים';

  @override
  String get detachFinish => 'סיימתי';

  @override
  String get detachFinishing => 'מסיימים…';

  @override
  String get detachFailedTitle => 'מסיר התגים אינו מגיב';

  @override
  String get detachFailedBody =>
      'התשלום הושלם. לחצו על \'נסו שוב\', או המשיכו ופנו לאיש צוות שיסיר את תגי האבטחה.';

  @override
  String get detachRetry => 'נסו שוב';

  @override
  String get detachSkip => 'המשך';

  @override
  String get receiptPrintFailedTitle => 'לא הצלחנו להדפיס את הקבלה';

  @override
  String get receiptSmsFailedTitle => 'לא הצלחנו לשלוח את הקבלה';

  @override
  String get receiptFailedBody =>
      'התשלום בוצע בהצלחה. נסו שוב, קבלו את הקבלה בדרך אחרת, או המשיכו בלעדיה.';

  @override
  String get receiptRetry => 'נסו שוב';

  @override
  String get receiptSendSmsInstead => 'שליחה ב-SMS';

  @override
  String get receiptPrintInstead => 'הדפסה במקום';

  @override
  String get receiptContinueWithout => 'המשך ללא קבלה';

  @override
  String get menuRestoreTags => 'שחזור תגים';

  @override
  String get restoreTagsTitle => 'שחזור תגים';

  @override
  String get restoreTagsIntro =>
      'הניחו את התגים שהוסרו בסל ולחצו על \'התחל\'. כל התגים המסומנים כנמכרים ישוחזרו בבת אחת, כך שאפשר יהיה להצמיד אותם שוב לפריטים.';

  @override
  String get restoreTagsMarkFirstWord =>
      'סימון נמכר: 16 הביטים הראשונים הם FFFF';

  @override
  String get restoreTagsMarkFilterBit => 'סימון נמכר: ביט הסינון';

  @override
  String get restoreTagsReaderConnected => 'הקורא מחובר';

  @override
  String get restoreTagsReaderOffline =>
      'הקורא אינו מחובר. חברו אותו תחילה בהגדרות הקורא.';

  @override
  String get restoreTagsStart => 'התחל';

  @override
  String get restoreTagsStartAgain => 'התחל שוב';

  @override
  String get restoreTagsScanning => 'קוראים את התגים בסל…';

  @override
  String restoreTagsRestoring(int count) {
    return 'משחזרים $count תגים…';
  }

  @override
  String restoreTagsDone(int restored, int failed) {
    return 'הסתיים: $restored שוחזרו, $failed נכשלו';
  }

  @override
  String get restoreTagsNoneFound => 'לא נמצאו תגים עם סימון נמכר.';

  @override
  String get restoreTagsRestored => 'שוחזרו';

  @override
  String get restoreTagsRead => 'תגים שנקראו';

  @override
  String restoreTagsFailed(String error) {
    return 'השחזור נכשל: $error';
  }

  @override
  String get restoreTagsItemPending => 'ממתין';

  @override
  String get restoreTagsItemRestored => 'שוחזר';

  @override
  String get restoreTagsItemFailed => 'נכשל';

  @override
  String get restoreTagsBefore => 'לפני';

  @override
  String get restoreTagsAfter => 'אחרי';

  @override
  String get thankYouTitle => 'תודה רבה!';

  @override
  String get thankYouTakeItems =>
      'התהליך הושלם בהצלחה — אפשר לקחת את הפריטים מהסל.';

  @override
  String get thankYouFinish => 'סיום';

  @override
  String get thankYouBody => 'נשמח לראותכם שוב בקרוב.';

  @override
  String thankYouAutoClose(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'נסגר בעוד $seconds שניות…',
      two: 'נסגר בעוד $seconds שניות…',
      one: 'נסגר בעוד שנייה…',
      zero: 'סוגר…',
    );
    return '$_temp0';
  }

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count פריטים',
      two: '$count פריטים',
      one: 'פריט אחד',
    );
    return '$_temp0';
  }

  @override
  String get loginTitle => 'התחברות';

  @override
  String get loginSubtitle => 'גישה למורשים בלבד';

  @override
  String get loginEmail => 'אימייל';

  @override
  String get loginPassword => 'סיסמה';

  @override
  String get loginSignIn => 'התחברות';

  @override
  String get loginSigningIn => 'מתחבר…';

  @override
  String get loginEmailRequired => 'נא להזין אימייל';

  @override
  String get loginPasswordRequired => 'נא להזין סיסמה';

  @override
  String get loginLoadingKiosk => 'טוען קיוסק…';

  @override
  String get kioskNotDefinedTitle => 'הקיוסק אינו זמין';

  @override
  String get kioskNotDefinedBody =>
      'אפליקציית הקיוסק אינה זמינה עבור משתמש זה. נא לפנות למנהל ה-IT.';

  @override
  String get kioskUnavailableTitle => 'אין גישה לשרת';

  @override
  String get kioskUnavailableBody =>
      'לא הצלחנו לטעון את הגדרות הקיוסק. נא לבדוק את החיבור לרשת ולנסות שוב.';

  @override
  String get kioskServerErrorTitle => 'הקיוסק אינו זמין';

  @override
  String get kioskServerErrorBody =>
      'השרת לא הצליח לטעון את הגדרות הקיוסק. נא לנסות שוב או לפנות למנהל ה-IT.';

  @override
  String get kioskNotDefinedClose => 'סגירה';

  @override
  String get logout => 'התנתקות';

  @override
  String get logoutConfirmTitle => 'להתנתק?';

  @override
  String get logoutConfirmBody => 'יהיה עליך להתחבר שוב כדי להשתמש בעמדה.';

  @override
  String get logoutConfirm => 'התנתקות';

  @override
  String get menu => 'תפריט';

  @override
  String get menuTitle => 'תפריט העמדה';

  @override
  String get menuCatalog => 'קטלוג';

  @override
  String get menuReaderSettings => 'הגדרות קורא';

  @override
  String get menuPrinterSettings => 'הגדרות מדפסת';

  @override
  String get menuPaymentTerminal => 'מסוף תשלום';

  @override
  String get printerStatusReady => 'המדפסת מוכנה';

  @override
  String get printerStatusPrinting => 'מדפיס…';

  @override
  String get printerStatusUnconfigured => 'המדפסת אינה מוגדרת';

  @override
  String get printerStatusError => 'שגיאת מדפסת';

  @override
  String get printerStatusAttention => 'המדפסת דורשת טיפול';

  @override
  String get terminalStatusLoading => 'מסוף התשלום: בטעינה';

  @override
  String get terminalStatusOff => 'תשלום בכרטיס כבוי';

  @override
  String get terminalStatusNotSetUp =>
      'מסוף התשלום לא מוגדר — יש לצמד אותו בתפריט הצוות';

  @override
  String get terminalStatusUnsupported => 'מסוף התשלום אינו נתמך';

  @override
  String get terminalStatusChecking => 'בודק את מסוף התשלום…';

  @override
  String get terminalStatusOnline => 'מסוף התשלום מוכן';

  @override
  String get terminalStatusOffline => 'מסוף התשלום לא מגיב';

  @override
  String get menuPreferences => 'העדפות';

  @override
  String get menuTransactions => 'עסקאות';

  @override
  String get menuDeviceInfo => 'מידע על המכשיר';

  @override
  String get deviceInfoDevice => 'מכשיר';

  @override
  String get deviceInfoAppVersion => 'גרסת האפליקציה';

  @override
  String get deviceInfoBuild => 'מזהה בנייה';

  @override
  String get deviceInfoAndroid => 'Android';

  @override
  String deviceInfoAndroidVersion(String release, String sdk) {
    return '$release (API $sdk)';
  }

  @override
  String get deviceInfoScreen => 'מסך';

  @override
  String get deviceInfoAnimations => 'אנימציות';

  @override
  String get deviceInfoAnimationsOn => 'פעילות';

  @override
  String get deviceInfoAnimationsOff => 'כבויות (הגדרת מערכת)';

  @override
  String get deviceInfoClose => 'סגירה';

  @override
  String get graphics => 'גרפיקה';

  @override
  String get graphicsGpu => 'מעבד גרפי';

  @override
  String get graphicsRenderingEngine => 'מנוע רינדור';

  @override
  String graphicsEngineAutomatic(String engine) {
    return '$engine · אוטומטי';
  }

  @override
  String graphicsSupported(String version) {
    return 'נתמך · $version';
  }

  @override
  String get graphicsNotSupported => 'לא נתמך';

  @override
  String get graphicsUnknown => 'לא ידוע';

  @override
  String get graphicsVulkanRejected =>
      'המכשיר תומך ב-Vulkan, אך Flutter לא קיבל את מנהל ההתקן של Vulkan עבור מעבד גרפי זה ובחר אוטומטית ב-OpenGL ES.';

  @override
  String get preferencesTitle => 'העדפות';

  @override
  String get preferencesLanguageSection => 'שפה';

  @override
  String get preferencesDefaultLanguage => 'שפת ברירת מחדל';

  @override
  String get preferencesDefaultLanguageHelp =>
      'השפה שבה הקיוסק מופעל בכל הפעלה מחדש. בחירת השפה של הלקוח במסך נשמרת רק עד ההפעלה מחדש הבאה.';

  @override
  String get preferencesLanguageEnglish => 'אנגלית';

  @override
  String get preferencesLanguageHebrew => 'עברית';

  @override
  String get preferencesLanguageArabic => 'ערבית';

  @override
  String get preferencesLanguageRussian => 'רוסית';

  @override
  String get preferencesApply => 'החל';

  @override
  String get preferencesApplied =>
      'השפה הוחלה עבור מושב זה (מתאפסת בהפעלה מחדש)';

  @override
  String get preferencesAppearanceSection => 'מראה';

  @override
  String get appearancePrimaryColorHelp =>
      'הצבע הראשי של הכפתורים, המחירים וההדגשות. חל מיד ונשמר במכשיר זה.';

  @override
  String get appearanceColorBlue => 'כחול';

  @override
  String get appearanceColorBlack => 'שחור';

  @override
  String get catalogTitle => 'קטלוג';

  @override
  String get catalogLoading => 'טוען מוצרים…';

  @override
  String get catalogEmpty => 'אין עדיין מוצרים בקטלוג';

  @override
  String get catalogSearchHint => 'חיפוש לפי שם או ברקוד';

  @override
  String get catalogNoResults => 'אין מוצרים התואמים לחיפוש';

  @override
  String get catalogSyncing => 'מסנכרן קטלוג…';

  @override
  String get catalogUpdateWaitTitle => 'מעדכנים את המוצרים';

  @override
  String get catalogUpdateWaitBody =>
      'רשימת המוצרים מתעדכנת.\nזה ייקח רגע — אנא המתינו.';

  @override
  String get catalogRetry => 'נסה שוב';

  @override
  String get catalogInfo => 'סנכרון';

  @override
  String get catalogSyncTitle => 'סנכרון קטלוג';

  @override
  String get catalogStatus => 'סטטוס';

  @override
  String get catalogLastSync => 'סנכרון אחרון';

  @override
  String get catalogServerUpdated => 'עודכן בשרת';

  @override
  String get catalogHoursFromSync => 'מאז הסנכרון האחרון';

  @override
  String get catalogItemsLabel => 'פריטים בקטלוג';

  @override
  String get catalogValidity => 'תוקף';

  @override
  String get catalogValidityNeverExpires => 'ללא תפוגה';

  @override
  String catalogValidityDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days ימים',
      one: 'יום אחד',
    );
    return '$_temp0';
  }

  @override
  String get catalogNever => 'אף פעם';

  @override
  String get catalogJustNow => 'עכשיו';

  @override
  String get catalogStatusSyncing => 'מסנכרן…';

  @override
  String get catalogStatusInitializing => 'טוען סטטוס קטלוג…';

  @override
  String get catalogStatusFailed => 'הסנכרון נכשל';

  @override
  String get catalogStatusUpdateAvailable => 'קיים עדכון';

  @override
  String get catalogStatusUpToDate => 'מעודכן';

  @override
  String get catalogStatusNoUpdate => 'אין עדכון זמין';

  @override
  String get catalogProgress => 'התקדמות';

  @override
  String get catalogPressSyncToStart => 'לחצו על סנכרון כדי להתחיל';

  @override
  String get catalogNoNewData => 'אין קטלוג חדש זמין';

  @override
  String get catalogSyncNow => 'סנכרן עכשיו';

  @override
  String get catalogRetrySync => 'נסה לסנכרן שוב';

  @override
  String get catalogCheckForUpdates => 'בדוק עדכונים';

  @override
  String get catalogNotAvailable => 'אין קטלוג זמין לקבוצה זו';

  @override
  String get catalogItemDescription => 'תיאור';

  @override
  String get catalogItemIdentifiers => 'מזהים';

  @override
  String get catalogItemAttributes => 'מאפיינים';

  @override
  String get catalogItemBarcode => 'ברקוד';

  @override
  String catalogItemExtraBarcode(int index) {
    return 'ברקוד $index';
  }

  @override
  String get catalogItemModel => 'דגם';

  @override
  String get catalogItemModelName => 'שם דגם';

  @override
  String get catalogItemCatalogId => 'מזהה קטלוג';

  @override
  String get catalogItemLastUpdated => 'עודכן לאחרונה';

  @override
  String get catalogItemClose => 'סגירה';

  @override
  String get catalogAttrBrand => 'מותג';

  @override
  String get catalogAttrCategory => 'קטגוריה';

  @override
  String get catalogAttrSubCategory => 'תת-קטגוריה';

  @override
  String get catalogAttrGender => 'מגדר';

  @override
  String get catalogAttrSize => 'מידה';

  @override
  String get catalogAttrColor => 'צבע';

  @override
  String get catalogAttrSeason => 'עונה';

  @override
  String get memberLookupTitle => 'האם אתם חברי מועדון?';

  @override
  String get memberLookupSubtitle =>
      'הזינו מספר טלפון או מספר חבר כדי ליהנות מההטבות — או דלגו והמשיכו כאורח.';

  @override
  String get memberLookupSubtitleInCart =>
      'הזינו מספר טלפון או מספר חבר כדי לקבל את הנחת המועדון.';

  @override
  String get memberOfferTitle => 'חברי מועדון?';

  @override
  String get memberOfferBody =>
      'הוסיפו את מספר הטלפון כדי לקבל את הנחת המועדון';

  @override
  String get memberOfferAction => 'הוספה';

  @override
  String get memberInputPlaceholder => 'מספר טלפון';

  @override
  String get memberSkip => 'דלג';

  @override
  String get memberNext => 'הבא';

  @override
  String get memberLooking => 'בודק את חברותך…';

  @override
  String get memberNotFoundTitle => 'לא הצלחנו לאתר חבר מועדון';

  @override
  String memberNotFoundBody(String query) {
    return 'לא נמצא חבר מועדון עבור „$query”. אנא בדקו את המספר שוב, או המשיכו כאורח.';
  }

  @override
  String get memberRetry => 'נסה שוב';

  @override
  String get memberNotFoundContinuePhone => 'המשך עם המספר הזה';

  @override
  String get memberNotFoundContinueGuest => 'המשך ללא מספר';

  @override
  String get smsConfirmTitle => 'שליחת קבלה ב-SMS';

  @override
  String smsConfirmBody(String phone) {
    return 'נשלח את הקבלה שלכם ל-$phone.';
  }

  @override
  String get smsConfirmSend => 'שלח';

  @override
  String get smsConfirmDifferent => 'השתמש במספר אחר';

  @override
  String memberAttachedTitle(String name) {
    return 'ברוך שובך, $name!';
  }

  @override
  String get memberAttachedBody => 'החברות שלך צורפה לעסקה זו בהצלחה.';

  @override
  String get memberContinue => 'המשך';

  @override
  String memberWelcome(String name) {
    return 'שלום, $name';
  }

  @override
  String memberTierLabel(String tier) {
    return 'חבר $tier';
  }

  @override
  String get memberTierGold => 'זהב';

  @override
  String get memberTierSilver => 'כסף';

  @override
  String get memberTierPlatinum => 'פלטינה';

  @override
  String get memberTierStandard => 'חבר';

  @override
  String memberBenefitDiscountLabel(String percent) {
    return 'הנחה של $percent%';
  }

  @override
  String get memberBenefitDiscountDescription => 'מוחל אוטומטית על כל פריט';

  @override
  String memberDiscountLineLabel(String percent) {
    return 'הנחת חבר ($percent%)';
  }

  @override
  String get memberDiscountShort => 'הנחת חבר';

  @override
  String get saleDiscountShort => 'הנחת מבצע';

  @override
  String get memberBenefitFreeAlterationsLabel => 'תיקוני חינם';

  @override
  String get memberBenefitFreeAlterationsDescription => 'על כל פריט במחיר מלא';

  @override
  String get memberBenefitBirthdayGiftLabel => 'מתנת יום הולדת';

  @override
  String get memberBenefitBirthdayGiftDescription =>
      'הפתעה בחודש יום ההולדת שלך';

  @override
  String get memberBenefitEarlyAccessLabel => 'גישה מוקדמת';

  @override
  String get memberBenefitEarlyAccessDescription =>
      'קולקציות חדשות 24 שעות לפני ההשקה לציבור';

  @override
  String get idleWarningTitle => 'עדיין כאן?';

  @override
  String get idleWarningBody =>
      'לא זוהתה פעילות במשך זמן מה. הקישו על הכפתור למטה כדי להמשיך לקנות, אחרת הסשן יסתיים אוטומטית.';

  @override
  String get idleWarningCta => 'המשך קניות';

  @override
  String get bagTileTitle => 'צריך שקית?';

  @override
  String get bagTileAdd => 'הוספה';

  @override
  String get bagTileEdit => 'עריכה';

  @override
  String bagTileFromPrice(String amount) {
    return 'החל מ-$amount';
  }

  @override
  String bagTileEach(String amount) {
    return '$amount ליחידה';
  }

  @override
  String get bagTileDecrease => 'הסר שקית';

  @override
  String get bagTileIncrease => 'הוסף שקית';

  @override
  String get bagPickerTitle => 'בחרו שקית';

  @override
  String get bagPickerSubtitle =>
      'ניתן להוסיף כמה שצריך — הקישו על הכפתורים + ו-−.';

  @override
  String get bagPickerDone => 'סיום';

  @override
  String get bagPickerClose => 'סגור';

  @override
  String get erpPreflightTitle => 'נקרא לאיש צוות';

  @override
  String get erpPreflightBody =>
      'לא ניתן עדיין לשלם על הפריטים האלה בעמדה זו. לא חויבת — נא לפנות לאיש צוות לעזרה.';

  @override
  String get erpPreflightDismiss => 'הבנתי';

  @override
  String get menuClose => 'סגירה';

  @override
  String get menuKioskGroup => 'קבוצה';

  @override
  String get menuKioskId => 'מזהה עמדה';

  @override
  String get menuSignedInAs => 'מחובר בתור';

  @override
  String get menuNoLocation => 'לא הוגדר מיקום';

  @override
  String get menuNotAssigned => 'לא משויך';

  @override
  String get menuSectionOperations => 'תפעול';

  @override
  String get menuSectionSetup => 'הגדרות';

  @override
  String get menuCatalogHint => 'עיון במוצרים וסנכרון הקטלוג';

  @override
  String get menuTransactionsHint => 'היסטוריית מכירות וקבלות';

  @override
  String get menuRestoreTagsHint => 'החזרת תגים מנותקים לשימוש';

  @override
  String get menuReaderSettingsHint => 'קורא RFID, אנטנות ועוצמה';

  @override
  String get menuPrinterSettingsHint => 'חיבור מדפסת הקבלות';

  @override
  String get menuPaymentTerminalHint => 'צימוד מסוף האשראי ומצבו';

  @override
  String get menuPreferencesHint => 'שפה ומראה';

  @override
  String get menuDeviceInfoHint => 'חומרה, מסך וגרפיקה';

  @override
  String get paymentVerifyingTitle => 'בודקים את התשלום';

  @override
  String get paymentVerifyingBody =>
      'מסוף האשראי לא אישר את התשלום. אנחנו בודקים מולו עכשיו — נא להמתין ולא לשלם שוב.';

  @override
  String get paymentNeedsAttentionTitle => 'לא הצלחנו לאמת את התשלום';

  @override
  String get paymentNeedsAttentionBody =>
      'נא לא לשלם שוב. איש צוות יבדוק את מסוף האשראי ויעזור לך לסיים.';

  @override
  String paymentNeedsAttentionReference(String reference) {
    return 'אסמכתא: $reference';
  }

  @override
  String get paymentNeedsAttentionDismiss => 'הבנתי, אפנה לאיש צוות';

  @override
  String get paymentUnavailableTitle => 'התשלום אינו זמין בעמדה זו';

  @override
  String get paymentUnavailableBody => 'אנא פנו לאיש צוות לעזרה.';

  @override
  String get menuDeactivateTags => 'השבתת תגים';

  @override
  String get menuDeactivateTagsHint => 'סימון תגים כנמכרים, בבת אחת';

  @override
  String get deactivateTagsTitle => 'השבתת תגים';

  @override
  String get deactivateTagsIntro =>
      'הניחו את התגים בסל ולחצו על \'התחל\'. כל תג ללא סימון נמכר יקבל אותו בבת אחת, והתג יסומן כנמכר. \'שחזור תגים\' מבטל זאת.';

  @override
  String deactivateTagsDeactivating(int count) {
    return 'משביתים $count תגים…';
  }

  @override
  String deactivateTagsDone(int deactivated, int failed) {
    return 'הסתיים: $deactivated הושבתו, $failed נכשלו';
  }

  @override
  String get deactivateTagsNoneFound => 'לא נמצאו תגים להשבתה.';

  @override
  String get deactivateTagsDeactivated => 'הושבתו';

  @override
  String deactivateTagsFailed(String error) {
    return 'ההשבתה נכשלה: $error';
  }

  @override
  String get restoreTagsReaderNotConnected => 'הקורא לא מחובר';

  @override
  String get restoreTagsUnknownItem => 'לא נמצא בקטלוג';

  @override
  String get deactivateTagsAlreadyDeactivated => 'כבר מושבת';

  @override
  String get deactivateTagsCannotDeactivate => 'לא ניתן להשבית';

  @override
  String get paymentPlanTitle => 'בכמה תשלומים?';

  @override
  String get paymentPlanFreeSection => 'ללא ריבית';

  @override
  String get paymentPlanContinue => 'המשך לתשלום';

  @override
  String paymentPlanInstallmentsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count תשלומים ללא ריבית',
      one: 'תשלום אחד',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count תשלומי קרדיט',
      one: 'תשלום אחד',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'תשלומים',
      one: 'תשלום',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanCreditTag => 'קרדיט · בריבית חברת האשראי';

  @override
  String get paymentPlanOnePayment => 'תשלום אחד';

  @override
  String get paymentPlanFewer => 'פחות תשלומים';

  @override
  String get paymentPlanMore => 'יותר תשלומים';

  @override
  String get paymentPlanAmountLabel => 'סה״כ לתשלום';

  @override
  String get paymentPlanFirstLabel => 'תשלום ראשון';

  @override
  String paymentPlanRestLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ועוד $count תשלומים של',
      one: 'ועוד תשלום אחד של',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanEqualLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count תשלומים של',
      one: 'תשלום אחד של',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count תשלומים של בערך',
      one: 'תשלום אחד של בערך',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanInterestNote => '+ ריבית של חברת האשראי';

  @override
  String paymentPlanFreeUpTo(int count) {
    return 'עד $count תשלומים ללא ריבית';
  }

  @override
  String get txnNoticeOffline => 'אין חיבור — מוצגות המכירות השמורות בעמדה זו.';

  @override
  String get txnNoticeRefused =>
      'השרת דחה את התחברות העמדה — מוצגות המכירות השמורות בעמדה זו.';

  @override
  String get txnNoticeUnreachable =>
      'אין גישה לשרת — מוצגות המכירות השמורות בעמדה זו.';

  @override
  String get txnNoticeKioskOnly => 'מוצגות רק הרשומות השמורות בעמדה זו.';

  @override
  String txnNoticeNeedsAction(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count רשומות שמורות רק בעמדה זו — טרם נשלחו או ממתינות לצוות.',
      two: '$count רשומות שמורות רק בעמדה זו — טרם נשלחו או ממתינות לצוות.',
      one: 'רשומה אחת שמורה רק בעמדה זו — טרם נשלחה או ממתינה לצוות.',
    );
    return '$_temp0';
  }

  @override
  String txnNoticeAttempts(int count, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count ניסיונות תשלום שלא הצליחו נשמרים בעמדה זו למשך $days ימים.',
      two: '$count ניסיונות תשלום שלא הצליחו נשמרים בעמדה זו למשך $days ימים.',
      one: 'ניסיון תשלום אחד שלא הצליח נשמר בעמדה זו למשך $days ימים.',
    );
    return '$_temp0';
  }

  @override
  String get txnNoticeShow => 'הצגה';

  @override
  String get txnNoticeAllSales => 'כל המכירות';

  @override
  String get txnNoticeRetry => 'ניסיון חוזר';
}
