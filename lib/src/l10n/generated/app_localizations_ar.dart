// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appName => 'Kiosk';

  @override
  String get splashTagline => 'الدفع الذاتي · FW26';

  @override
  String get topBarSubtitle => 'الدفع الذاتي';

  @override
  String get online => 'متصل';

  @override
  String get offline => 'غير متصل';

  @override
  String get heroEyebrow => 'مجموعة FW26';

  @override
  String get heroTitle => 'أناقة\nبلا انتظار.';

  @override
  String get heroSubtitle => 'تجربة دفع متجددة.\nبلا طوابير. بلا استعجال.';

  @override
  String get clickToStart => 'انقر للبدء';

  @override
  String get language => 'اللغة';

  @override
  String get adFw26Title => 'خصم حتى 30٪ على مجموعة FW26';

  @override
  String get adFw26Subtitle => 'ملابس خارجية ومحبوكات مختارة';

  @override
  String get adAlterationsTitle => 'تعديلات مجانية للأعضاء';

  @override
  String get adAlterationsSubtitle => 'خياطة لكل قطعة بالسعر الكامل';

  @override
  String get adSpringTitle => 'وصل حديثاً: مجموعة الربيع';

  @override
  String get adSpringSubtitle => 'اكتشف الإضافات الجديدة';

  @override
  String get yourBag => 'حقيبتك';

  @override
  String get placePieces => 'ضع كل قطعة على القارئ';

  @override
  String piecesAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count قطعة',
      many: '$count قطعة',
      few: '$count قطع',
      two: 'قطعتان',
      one: 'قطعة واحدة',
      zero: 'لا توجد قطع',
    );
    return '$_temp0';
  }

  @override
  String get bagEmpty => 'الصندوق فارغ';

  @override
  String get bagEmptyHint =>
      'ضع كل القطع في صندوق\nالـ RFID وسيتم إضافتها\nتلقائياً.';

  @override
  String get bagEmptyHintBarcode =>
      'امسح الباركود لكل قطعة\nوستتم إضافتها إلى السلة.';

  @override
  String barcodeNotFound(String code) {
    return 'لم يتم العثور على القطعة: $code';
  }

  @override
  String get barcodeScanReady => 'ماسح الباركود جاهز';

  @override
  String get outOfServiceTitle => 'خارج الخدمة';

  @override
  String get outOfServiceBody =>
      'نقطة الدفع غير متاحة مؤقتاً.\nيرجى التواصل مع أحد الموظفين.';

  @override
  String get outOfServiceDismiss => 'حسناً';

  @override
  String get backToHome => 'العودة إلى الصفحة الرئيسية';

  @override
  String get simulateScan => 'محاكاة مسح';

  @override
  String get total => 'المجموع';

  @override
  String get totalToPay => 'المبلغ المستحق للدفع';

  @override
  String checkoutItemsInBag(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'منتج في السلة',
      many: 'منتجًا في السلة',
      few: 'منتجات في السلة',
      two: 'منتجان في السلة',
      one: 'منتج في السلة',
    );
    return '$_temp0';
  }

  @override
  String get checkoutItemsShow => 'عرض المنتجات';

  @override
  String get checkoutItemsHide => 'إخفاء';

  @override
  String get subtotal => 'السعر الأصلي';

  @override
  String youSaved(String amount) {
    return 'وفّرت $amount';
  }

  @override
  String get youSavedLabel => 'وفّرت';

  @override
  String get cancel => 'إلغاء';

  @override
  String get checkout => 'الدفع';

  @override
  String get cancelSessionTitle => 'إلغاء الجلسة؟';

  @override
  String get cancelSessionBody => 'ستُفرَّغ حقيبتك وستعود إلى شاشة الترحيب.';

  @override
  String get confirmQtyTitle => 'تأكيد طلبك';

  @override
  String confirmQtyBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'يرجى التحقق من وجود $count قطعة في الصندوق قبل الدفع.',
      many: 'يرجى التحقق من وجود $count قطعة في الصندوق قبل الدفع.',
      few: 'يرجى التحقق من وجود $count قطع في الصندوق قبل الدفع.',
      two: 'يرجى التحقق من وجود قطعتين في الصندوق قبل الدفع.',
      one: 'يرجى التحقق من وجود قطعة واحدة في الصندوق قبل الدفع.',
      zero: 'يرجى التحقق من عدم وجود قطع قبل الدفع.',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyItemsSection => 'القطع';

  @override
  String confirmQtyBagsLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count كيس أُضيف',
      many: '$count كيسًا أُضيف',
      few: '$count أكياس أُضيفت',
      two: 'كيسان أُضيفا',
      one: 'كيس واحد أُضيف',
      zero: 'لا توجد أكياس',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyNoBagTitle => 'لم تُضف كيسًا بعد';

  @override
  String get confirmQtyNoBagHint => 'تحتاج إلى كيس؟ اضغط هنا لإضافته';

  @override
  String get confirmQtyAddBagAction => 'إضافة';

  @override
  String get confirmQtyConfirm => 'تأكيد ومتابعة الدفع';

  @override
  String get confirmQtyBack => 'العودة للمراجعة';

  @override
  String get keepShopping => 'متابعة التسوق';

  @override
  String get cancelSession => 'إلغاء الجلسة';

  @override
  String get removeFromBag => 'إزالة من الحقيبة';

  @override
  String get removeFromBagTitle => 'هل تريد إزالة هذا العنصر؟';

  @override
  String get removeFromBagBody => 'ستتم إزالة هذه القطعة من حقيبتك.';

  @override
  String get removeFromBagConfirm => 'إزالة العنصر';

  @override
  String size(String size) {
    return 'المقاس $size';
  }

  @override
  String stockCount(int count) {
    return '$count في المخزون';
  }

  @override
  String skuLabel(String sku) {
    return 'رمز $sku';
  }

  @override
  String barcodeLabel(String code) {
    return 'الباركود $code';
  }

  @override
  String get sectionMaterial => 'الخامة';

  @override
  String get sectionOrigin => 'المنشأ';

  @override
  String get sectionCare => 'العناية';

  @override
  String get genderMen => 'رجال';

  @override
  String get genderWomen => 'نساء';

  @override
  String get genderUnisex => 'للجنسين';

  @override
  String get checkoutTitle => 'الدفع';

  @override
  String get back => 'رجوع';

  @override
  String get finishDemo => 'إنهاء (تجريبي)';

  @override
  String get paymentComingSoon => 'تكامل الدفع قريباً';

  @override
  String get paymentSelectMethods => 'اختر طرق الدفع';

  @override
  String get paymentSplitHint =>
      'يمكنك تقسيم الفاتورة والدفع بأكثر من طريقة دفع.';

  @override
  String get paymentMethodCreditCard => 'بطاقة ائتمان';

  @override
  String get paymentMethodGiftCard => 'بطاقة هدية';

  @override
  String giftCardSoonTitle(String brand) {
    return '$brand — قريبًا';
  }

  @override
  String get giftCardSoonBody =>
      'الدفع بهذه البطاقة الهدية في الكشك سيتوفر قريبًا.';

  @override
  String get giftCardSoonDismiss => 'حسنًا';

  @override
  String get paymentAmount => 'المبلغ';

  @override
  String get paymentRemaining => 'المتبقي';

  @override
  String get paymentAllocated => 'المخصص';

  @override
  String get paymentPayRemaining => 'دفع المتبقي';

  @override
  String get paymentClear => 'مسح';

  @override
  String get paymentApply => 'تطبيق';

  @override
  String paymentPayNow(String amount) {
    return 'دفع $amount';
  }

  @override
  String paymentEnterAmountTitle(String method) {
    return 'أدخل المبلغ لـ $method';
  }

  @override
  String paymentMaxAmount(String amount) {
    return 'الحد الأقصى $amount';
  }

  @override
  String get paymentSuccessTitle => 'تم الدفع بنجاح';

  @override
  String get paymentSuccessBody => 'شكراً للتسوق معنا.';

  @override
  String get paymentDone => 'تم';

  @override
  String get paymentTerminalTitle => 'اتبع التعليمات على الجهاز';

  @override
  String get paymentTerminalBody =>
      'أدخل البطاقة أو مررها أو قربها من جهاز الدفع.';

  @override
  String get paymentTerminalProcessing => 'جارٍ معالجة الدفع';

  @override
  String get paymentTerminalProcessingBody => 'يرجى عدم إزالة البطاقة.';

  @override
  String get paymentTerminalAmount => 'المبلغ المستحق';

  @override
  String get paymentApprovedBody => 'تمت الموافقة على البطاقة.';

  @override
  String get receiptSectionTitle => 'كيف تريد استلام إيصالك؟';

  @override
  String get paymentReceiptTitle => 'يرجى أخذ الإيصال';

  @override
  String get paymentReceiptBody =>
      'تتم طباعة الإيصال. خذه من الطابعة ثم اضغط إنهاء.';

  @override
  String get paymentFinish => 'إنهاء';

  @override
  String get receiptChoiceTitle => 'إيصالك';

  @override
  String get receiptChoiceBody => 'اختر ما تريد تضمينه وكيفية استلامه.';

  @override
  String get exchangeSlipTitle => 'إضافة إيصال استبدال؟';

  @override
  String get exchangeSlipBody =>
      'يتيح إيصال الاستبدال إرجاع المنتجات أو استبدالها دون إظهار السعر.';

  @override
  String get exchangeSlipSectionLabel => 'يشمل';

  @override
  String get exchangeSlipYes => 'حدِّد لإضافة إيصال استبدال';

  @override
  String get exchangeSlipNo => 'لا، شكرًا';

  @override
  String get receiptDeliverySectionLabel => 'الإرسال عبر';

  @override
  String get receiptDeliveryTitle => 'كيف تريد استلام إيصالك؟';

  @override
  String get receiptDeliveryBody =>
      'اختر طريقة استلام الإيصال وإيصال الاستبدال.';

  @override
  String get receiptDeliveryPrint => 'طباعة';

  @override
  String get receiptDeliverySms => 'أرسِله كرسالة';

  @override
  String get phoneEntryTitle => 'أدخل رقم هاتفك';

  @override
  String get phoneEntrySubtitle => 'سنرسل إيصالك برسالة نصية إلى هذا الرقم.';

  @override
  String get phoneEntryPlaceholder => 'رقم الهاتف';

  @override
  String get phoneEntrySend => 'إرسال';

  @override
  String get paymentPrintingTitle => 'جارٍ طباعة مستنداتك';

  @override
  String get paymentPrintingBody => 'يرجى أخذ إيصالك من الطابعة.';

  @override
  String get paymentSendingSmsTitle => 'جارٍ إرسال إيصالك';

  @override
  String paymentSendingSmsBody(String phone) {
    return 'نرسل إيصالك برسالة نصية إلى $phone.';
  }

  @override
  String get paymentDeclinedTitle => 'تم رفض الدفع';

  @override
  String get paymentDeclinedBody =>
      'تعذّر على الجهاز إتمام المعاملة. يرجى المحاولة مرة أخرى.';

  @override
  String get paymentRetry => 'حاول مجدداً';

  @override
  String get deactivationRunningTitle => 'جارٍ إلغاء تفعيل مشترياتك';

  @override
  String get deactivationRunningBody =>
      'نزيل بطاقات الأمان — لن يستغرق ذلك سوى لحظة. سنُعلمك فور اكتمال العملية؛ يرجى الانتظار حتى ذلك الحين قبل أخذ منتجاتك.';

  @override
  String get deactivationDoNotRemove => 'لا تأخذ المنتجات بعد';

  @override
  String get cartLeaveTitle => 'جاهز للدفع؟';

  @override
  String get cartLeaveBody =>
      'يرجى إبقاء جميع المنتجات في السلة. لا تُخرجها حتى تظهر رسالة الانتهاء — بعد الدفع وإلغاء تفعيل البطاقات.';

  @override
  String cartLeaveItemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count منتجات للدفع',
      one: 'منتج واحد للدفع',
    );
    return '$_temp0';
  }

  @override
  String get cartLeaveConfirm => 'فهمت — المتابعة إلى الدفع';

  @override
  String get cartLeaveCancel => 'العودة إلى السلة';

  @override
  String get deactivationDoneTitle => 'تم كل شيء!';

  @override
  String get deactivationDoneBody =>
      'تم إلغاء تفعيل منتجاتك. يمكنك الآن أخذها والمغادرة.';

  @override
  String get deactivationDoneAction => 'تم';

  @override
  String deactivationPartialTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'لم يتم إلغاء تفعيل $count منتجات',
      one: 'لم يتم إلغاء تفعيل منتج واحد',
    );
    return '$_temp0';
  }

  @override
  String get deactivationPartialBody =>
      'تأكد من وجود هذه المنتجات في السلة ثم اضغط على حاول مجدداً. إذا استمرت المشكلة، لا تضغط على متابعة — فبطاقات الأمان لا تزال مفعّلة وستُطلق جهاز الإنذار. اطلب من أحد الموظفين إلغاء تفعيلها قبل المغادرة.';

  @override
  String get deactivationFailedTitle => 'يرجى مراجعة أحد الموظفين';

  @override
  String get deactivationFailedBody =>
      'تعذّر علينا إلغاء تفعيل بطاقات الأمان. يرجى التأكد من إعادة جميع منتجاتك إلى السلة ثم الضغط على حاول مجدداً. وإذا استمرت المشكلة، سلّم منتجاتك لأحد الموظفين لإتمام عملية الشراء.';

  @override
  String get deactivationFailedListTitle => 'منتجات تعذّر إلغاء تفعيلها';

  @override
  String get deactivationRetry => 'حاول مجدداً';

  @override
  String get deactivationContinueAnyway => 'متابعة';

  @override
  String get detachPreparingTitle => 'جارٍ تجهيز مزيل البطاقات';

  @override
  String get detachPreparingBody =>
      'لحظة واحدة — بعدها يمكنك إزالة بطاقات الأمان من مشترياتك.';

  @override
  String get detachTitle => 'أزِل بطاقات الأمان';

  @override
  String get detachBody =>
      'ضع مشترياتك على المزيل واحدةً تلو الأخرى، مع وضع البطاقة مسطّحة على السطح. أمسك كل قطعة بثبات حتى تتحرّر بطاقتها، ثم انتقل إلى التالية.';

  @override
  String detachProgress(int released, int total) {
    return 'تمت إزالة $released من $total بطاقات';
  }

  @override
  String detachMoreItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عنصر آخر',
      many: '$count عنصرًا آخر',
      few: '$count عناصر أخرى',
      two: 'عنصران آخران',
      one: 'عنصر واحد آخر',
    );
    return '$_temp0';
  }

  @override
  String get detachItemWaiting => 'في الانتظار';

  @override
  String get detachItemReleased => 'أُزيلت';

  @override
  String get detachItemRetry => 'ضعها مرة أخرى';

  @override
  String get detachUnexpected =>
      'هذه القطعة ليست في إيصالك، لذا لا يمكن إزالة بطاقتها.';

  @override
  String get detachUnexpectedTitle => 'هذه القطعة غير مدفوعة';

  @override
  String get detachUnexpectedClose => 'إغلاق';

  @override
  String get detachIdleBody =>
      'لم نرصد أي نشاط منذ فترة. اضغط على الزر أدناه لمواصلة إزالة البطاقات، وإلا فستنتهي هذه الخطوة تلقائيًا.';

  @override
  String get detachIdleCta => 'مواصلة إزالة البطاقات';

  @override
  String get detachFinish => 'انتهيت';

  @override
  String get detachFinishing => 'جارٍ الإنهاء…';

  @override
  String get detachFailedTitle => 'مزيل البطاقات لا يستجيب';

  @override
  String get detachFailedBody =>
      'اكتمل الدفع. اضغط \"حاول مرة أخرى\"، أو تابع واطلب من أحد الموظفين إزالة بطاقات الأمان.';

  @override
  String get detachRetry => 'حاول مرة أخرى';

  @override
  String get detachSkip => 'متابعة';

  @override
  String get receiptPrintFailedTitle => 'تعذّرت طباعة إيصالك';

  @override
  String get receiptSmsFailedTitle => 'تعذّر إرسال إيصالك';

  @override
  String get receiptFailedBody =>
      'تمت عملية الدفع بنجاح. حاول مرة أخرى، أو احصل على الإيصال بطريقة أخرى، أو تابع بدونه.';

  @override
  String get receiptRetry => 'حاول مرة أخرى';

  @override
  String get receiptSendSmsInstead => 'إرسال برسالة نصية';

  @override
  String get receiptPrintInstead => 'الطباعة بدلاً من ذلك';

  @override
  String get receiptContinueWithout => 'المتابعة بدون إيصال';

  @override
  String get menuRestoreTags => 'استعادة البطاقات';

  @override
  String get restoreTagsTitle => 'استعادة البطاقات';

  @override
  String get restoreTagsIntro =>
      'ضع البطاقات المُزالة في السلة واضغط \"ابدأ\". تُستعاد كل البطاقات التي تحمل علامة البيع دفعة واحدة لتُعاد إلى القطع.';

  @override
  String get restoreTagsMarkFirstWord => 'علامة البيع: أول 16 بت تصبح FFFF';

  @override
  String get restoreTagsMarkFilterBit => 'علامة البيع: بت التصفية';

  @override
  String get restoreTagsReaderConnected => 'القارئ متصل';

  @override
  String get restoreTagsReaderOffline =>
      'القارئ غير متصل. قم بتوصيله أولاً من إعدادات القارئ.';

  @override
  String get restoreTagsStart => 'ابدأ';

  @override
  String get restoreTagsStartAgain => 'ابدأ مرة أخرى';

  @override
  String get restoreTagsScanning => 'جارٍ قراءة البطاقات في السلة…';

  @override
  String restoreTagsRestoring(int count) {
    return 'جارٍ استعادة $count بطاقات…';
  }

  @override
  String restoreTagsDone(int restored, int failed) {
    return 'تم: استُعيدت $restored، وفشلت $failed';
  }

  @override
  String get restoreTagsNoneFound => 'لم يُعثر على بطاقات تحمل علامة البيع.';

  @override
  String get restoreTagsRestored => 'تمت استعادتها';

  @override
  String get restoreTagsRead => 'البطاقات المقروءة';

  @override
  String restoreTagsFailed(String error) {
    return 'فشلت الاستعادة: $error';
  }

  @override
  String get restoreTagsItemPending => 'في الانتظار';

  @override
  String get restoreTagsItemRestored => 'تمت الاستعادة';

  @override
  String get restoreTagsItemFailed => 'فشلت';

  @override
  String get restoreTagsBefore => 'قبل';

  @override
  String get restoreTagsAfter => 'بعد';

  @override
  String get thankYouTitle => 'شكراً لك!';

  @override
  String get thankYouTakeItems =>
      'اكتملت العملية بنجاح — يمكنك الآن أخذ منتجاتك من السلة.';

  @override
  String get thankYouFinish => 'إنهاء';

  @override
  String get thankYouBody => 'نأمل أن نراك مجدداً قريباً.';

  @override
  String thankYouAutoClose(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'الإغلاق خلال $seconds ثانية…',
      many: 'الإغلاق خلال $seconds ثانية…',
      few: 'الإغلاق خلال $seconds ثوانٍ…',
      two: 'الإغلاق خلال ثانيتين…',
      one: 'الإغلاق خلال ثانية…',
      zero: 'جارٍ الإغلاق…',
    );
    return '$_temp0';
  }

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count عنصر',
      many: '$count عنصراً',
      few: '$count عناصر',
      two: 'عنصران',
      one: 'عنصر واحد',
      zero: 'لا توجد عناصر',
    );
    return '$_temp0';
  }

  @override
  String get loginTitle => 'تسجيل الدخول';

  @override
  String get loginSubtitle => 'للمستخدمين المصرح لهم فقط';

  @override
  String get loginEmail => 'البريد الإلكتروني';

  @override
  String get loginPassword => 'كلمة المرور';

  @override
  String get loginSignIn => 'تسجيل الدخول';

  @override
  String get loginSigningIn => 'جاري تسجيل الدخول…';

  @override
  String get loginEmailRequired => 'يرجى إدخال البريد الإلكتروني';

  @override
  String get loginPasswordRequired => 'يرجى إدخال كلمة المرور';

  @override
  String get loginLoadingKiosk => 'جارٍ تحميل الكشك…';

  @override
  String get kioskNotDefinedTitle => 'الكشك غير متاح';

  @override
  String get kioskNotDefinedBody =>
      'تطبيق الكشك غير متاح لهذا المستخدم. يرجى التواصل مع مسؤول تقنية المعلومات.';

  @override
  String get kioskUnavailableTitle => 'تعذّر الوصول إلى الخادم';

  @override
  String get kioskUnavailableBody =>
      'تعذّر تحميل إعدادات الكشك. يرجى التحقق من الشبكة والمحاولة مرة أخرى.';

  @override
  String get kioskServerErrorTitle => 'الكشك غير متاح';

  @override
  String get kioskServerErrorBody =>
      'تعذّر على الخادم تحميل إعدادات الكشك. يرجى المحاولة مرة أخرى أو التواصل مع مسؤول تقنية المعلومات.';

  @override
  String get kioskNotDefinedClose => 'إغلاق';

  @override
  String get logout => 'تسجيل الخروج';

  @override
  String get logoutConfirmTitle => 'تسجيل الخروج؟';

  @override
  String get logoutConfirmBody =>
      'ستحتاج إلى تسجيل الدخول مرة أخرى لاستخدام الجهاز.';

  @override
  String get logoutConfirm => 'تسجيل الخروج';

  @override
  String get menu => 'القائمة';

  @override
  String get menuTitle => 'قائمة الجهاز';

  @override
  String get menuCatalog => 'الكتالوج';

  @override
  String get menuReaderSettings => 'إعدادات القارئ';

  @override
  String get menuPrinterSettings => 'إعداد الطابعة';

  @override
  String get menuPaymentTerminal => 'جهاز الدفع';

  @override
  String get printerStatusReady => 'الطابعة جاهزة';

  @override
  String get printerStatusPrinting => 'جارٍ الطباعة…';

  @override
  String get printerStatusUnconfigured => 'الطابعة غير مهيأة';

  @override
  String get printerStatusError => 'خطأ في الطابعة';

  @override
  String get printerStatusAttention => 'الطابعة تحتاج إلى انتباه';

  @override
  String get terminalStatusLoading => 'جهاز الدفع: جارٍ التحميل';

  @override
  String get terminalStatusOff => 'الدفع بالبطاقة متوقف';

  @override
  String get terminalStatusNotSetUp =>
      'جهاز الدفع غير مُعدّ — قم بإقرانه من قائمة الموظفين';

  @override
  String get terminalStatusUnsupported => 'جهاز الدفع غير مدعوم';

  @override
  String get terminalStatusChecking => 'جارٍ فحص جهاز الدفع…';

  @override
  String get terminalStatusOnline => 'جهاز الدفع جاهز';

  @override
  String get terminalStatusOffline => 'جهاز الدفع لا يستجيب';

  @override
  String get menuPreferences => 'التفضيلات';

  @override
  String get menuTransactions => 'المعاملات';

  @override
  String get menuDeviceInfo => 'معلومات الجهاز';

  @override
  String get deviceInfoDevice => 'الجهاز';

  @override
  String get deviceInfoAppVersion => 'إصدار التطبيق';

  @override
  String get deviceInfoBuild => 'معرّف البناء';

  @override
  String get deviceInfoAndroid => 'Android';

  @override
  String deviceInfoAndroidVersion(String release, String sdk) {
    return '$release (API $sdk)';
  }

  @override
  String get deviceInfoScreen => 'الشاشة';

  @override
  String get deviceInfoAnimations => 'الحركات';

  @override
  String get deviceInfoAnimationsOn => 'مفعّلة';

  @override
  String get deviceInfoAnimationsOff => 'متوقفة (إعداد النظام)';

  @override
  String get deviceInfoClose => 'إغلاق';

  @override
  String get graphics => 'الرسومات';

  @override
  String get graphicsGpu => 'وحدة معالجة الرسومات';

  @override
  String get graphicsRenderingEngine => 'محرك العرض';

  @override
  String graphicsEngineAutomatic(String engine) {
    return '$engine · تلقائي';
  }

  @override
  String graphicsSupported(String version) {
    return 'مدعوم · $version';
  }

  @override
  String get graphicsNotSupported => 'غير مدعوم';

  @override
  String get graphicsUnknown => 'غير معروف';

  @override
  String get graphicsVulkanRejected =>
      'يدعم هذا الجهاز Vulkan، لكن Flutter لم يقبل برنامج تشغيل Vulkan لوحدة معالجة الرسومات هذه واختار OpenGL ES تلقائيًا.';

  @override
  String get preferencesTitle => 'التفضيلات';

  @override
  String get preferencesLanguageSection => 'اللغة';

  @override
  String get preferencesDefaultLanguage => 'اللغة الافتراضية';

  @override
  String get preferencesDefaultLanguageHelp =>
      'اللغة التي يبدأ بها الكشك عند كل إعادة تشغيل. يبقى تبديل اللغة الذي يختاره المتسوّق على الشاشة حتى إعادة التشغيل التالية فقط.';

  @override
  String get preferencesLanguageEnglish => 'الإنجليزية';

  @override
  String get preferencesLanguageHebrew => 'العبرية';

  @override
  String get preferencesLanguageArabic => 'العربية';

  @override
  String get preferencesLanguageRussian => 'الروسية';

  @override
  String get preferencesApply => 'تطبيق';

  @override
  String get preferencesApplied =>
      'تم تطبيق اللغة لهذه الجلسة (تُعاد عند إعادة التشغيل)';

  @override
  String get preferencesAppearanceSection => 'المظهر';

  @override
  String get appearancePrimaryColorHelp =>
      'اللون الأساسي للأزرار والأسعار والعناصر المميزة. يُطبَّق فورًا ويُحفظ على هذا الجهاز.';

  @override
  String get appearanceColorBlue => 'أزرق';

  @override
  String get appearanceColorBlack => 'أسود';

  @override
  String get catalogTitle => 'الكتالوج';

  @override
  String get catalogLoading => 'جارٍ تحميل المنتجات…';

  @override
  String get catalogEmpty => 'لا توجد منتجات في الكتالوج بعد';

  @override
  String get catalogSearchHint => 'ابحث بالاسم أو الباركود';

  @override
  String get catalogNoResults => 'لا توجد منتجات مطابقة لبحثك';

  @override
  String get catalogSyncing => 'جارٍ مزامنة الكتالوج…';

  @override
  String get catalogUpdateWaitTitle => 'جارٍ تحديث المنتجات';

  @override
  String get catalogUpdateWaitBody =>
      'يجري تحديث قائمة المنتجات.\nسيستغرق ذلك لحظة — يرجى الانتظار.';

  @override
  String get catalogRetry => 'أعد المحاولة';

  @override
  String get catalogInfo => 'مزامنة';

  @override
  String get catalogSyncTitle => 'مزامنة الكتالوج';

  @override
  String get catalogStatus => 'الحالة';

  @override
  String get catalogLastSync => 'آخر مزامنة';

  @override
  String get catalogServerUpdated => 'تحديث الخادم';

  @override
  String get catalogHoursFromSync => 'منذ آخر مزامنة';

  @override
  String get catalogItemsLabel => 'عناصر الكتالوج';

  @override
  String get catalogValidity => 'الصلاحية';

  @override
  String get catalogValidityNeverExpires => 'لا تنتهي';

  @override
  String catalogValidityDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days أيام',
      one: 'يوم واحد',
    );
    return '$_temp0';
  }

  @override
  String get catalogNever => 'أبداً';

  @override
  String get catalogJustNow => 'الآن';

  @override
  String get catalogStatusSyncing => 'جارٍ المزامنة…';

  @override
  String get catalogStatusInitializing => 'جارٍ تحميل حالة الكتالوج…';

  @override
  String get catalogStatusFailed => 'فشلت المزامنة';

  @override
  String get catalogStatusUpdateAvailable => 'يتوفر تحديث';

  @override
  String get catalogStatusUpToDate => 'محدَّث';

  @override
  String get catalogStatusNoUpdate => 'لا يوجد تحديث';

  @override
  String get catalogProgress => 'التقدم';

  @override
  String get catalogPressSyncToStart => 'اضغط مزامنة للبدء';

  @override
  String get catalogNoNewData => 'لا يتوفر كتالوج جديد';

  @override
  String get catalogSyncNow => 'زامن الآن';

  @override
  String get catalogRetrySync => 'أعد المزامنة';

  @override
  String get catalogCheckForUpdates => 'التحقق من التحديثات';

  @override
  String get catalogNotAvailable => 'لا يوجد كتالوج متاح لهذه المجموعة';

  @override
  String get catalogItemDescription => 'الوصف';

  @override
  String get catalogItemIdentifiers => 'المعرّفات';

  @override
  String get catalogItemAttributes => 'الخصائص';

  @override
  String get catalogItemBarcode => 'الباركود';

  @override
  String catalogItemExtraBarcode(int index) {
    return 'الباركود $index';
  }

  @override
  String get catalogItemModel => 'الموديل';

  @override
  String get catalogItemModelName => 'اسم الموديل';

  @override
  String get catalogItemCatalogId => 'معرّف الكتالوج';

  @override
  String get catalogItemLastUpdated => 'آخر تحديث';

  @override
  String get catalogItemClose => 'إغلاق';

  @override
  String get catalogAttrBrand => 'العلامة التجارية';

  @override
  String get catalogAttrCategory => 'الفئة';

  @override
  String get catalogAttrSubCategory => 'الفئة الفرعية';

  @override
  String get catalogAttrGender => 'الجنس';

  @override
  String get catalogAttrSize => 'المقاس';

  @override
  String get catalogAttrColor => 'اللون';

  @override
  String get catalogAttrSeason => 'الموسم';

  @override
  String get memberLookupTitle => 'هل أنت عضو في النادي؟';

  @override
  String get memberLookupSubtitle =>
      'أدخل رقم هاتفك أو رقم العضوية للاستفادة من المزايا — أو تخطَّ وتابع كزائر.';

  @override
  String get memberLookupSubtitleInCart =>
      'أدخل رقم هاتفك أو رقم العضوية للحصول على خصم الأعضاء.';

  @override
  String get memberOfferTitle => 'عضو في النادي؟';

  @override
  String get memberOfferBody => 'أضف رقم هاتفك للحصول على خصم الأعضاء';

  @override
  String get memberOfferAction => 'إضافة';

  @override
  String get memberInputPlaceholder => 'رقم الهاتف';

  @override
  String get memberSkip => 'تخطّي';

  @override
  String get memberNext => 'التالي';

  @override
  String get memberLooking => 'جارٍ التحقق من عضويتك…';

  @override
  String get memberNotFoundTitle => 'تعذّر العثور على هذا العضو';

  @override
  String memberNotFoundBody(String query) {
    return 'لم نعثر على أي عضو مطابق لـ ”$query“. يرجى التحقق من الرقم، أو المتابعة كزائر.';
  }

  @override
  String get memberRetry => 'حاول مرة أخرى';

  @override
  String get memberNotFoundContinuePhone => 'المتابعة بهذا الرقم';

  @override
  String get memberNotFoundContinueGuest => 'المتابعة بدون رقم';

  @override
  String get smsConfirmTitle => 'إرسال الإيصال عبر SMS';

  @override
  String smsConfirmBody(String phone) {
    return 'سنرسل إيصالك إلى $phone.';
  }

  @override
  String get smsConfirmSend => 'إرسال';

  @override
  String get smsConfirmDifferent => 'استخدام رقم آخر';

  @override
  String memberAttachedTitle(String name) {
    return 'مرحبًا بعودتك يا $name!';
  }

  @override
  String get memberAttachedBody => 'تم ربط عضويتك بهذه الجلسة بنجاح.';

  @override
  String get memberContinue => 'متابعة';

  @override
  String memberWelcome(String name) {
    return 'أهلاً، $name';
  }

  @override
  String memberTierLabel(String tier) {
    return 'عضو $tier';
  }

  @override
  String get memberTierGold => 'ذهبي';

  @override
  String get memberTierSilver => 'فضي';

  @override
  String get memberTierPlatinum => 'بلاتيني';

  @override
  String get memberTierStandard => 'عضو';

  @override
  String memberBenefitDiscountLabel(String percent) {
    return 'خصم $percent%';
  }

  @override
  String get memberBenefitDiscountDescription => 'يُطبَّق تلقائيًا على كل قطعة';

  @override
  String memberDiscountLineLabel(String percent) {
    return 'خصم العضوية ($percent%)';
  }

  @override
  String get memberDiscountShort => 'خصم العضوية';

  @override
  String get saleDiscountShort => 'خصم العرض';

  @override
  String get memberBenefitFreeAlterationsLabel => 'تعديلات مجانية';

  @override
  String get memberBenefitFreeAlterationsDescription =>
      'على كل قطعة بالسعر الكامل';

  @override
  String get memberBenefitBirthdayGiftLabel => 'هدية عيد الميلاد';

  @override
  String get memberBenefitBirthdayGiftDescription =>
      'مفاجأة خلال شهر عيد ميلادك';

  @override
  String get memberBenefitEarlyAccessLabel => 'وصول مبكر';

  @override
  String get memberBenefitEarlyAccessDescription =>
      'تشكيلات جديدة قبل 24 ساعة من الإصدار العام';

  @override
  String get idleWarningTitle => 'هل ما زلت هنا؟';

  @override
  String get idleWarningBody =>
      'لم نلاحظ أي نشاط منذ فترة. اضغط على الزر أدناه لمتابعة التسوّق، وإلا ستنتهي الجلسة تلقائيًا.';

  @override
  String get idleWarningCta => 'متابعة التسوّق';

  @override
  String get bagTileTitle => 'هل تحتاج إلى كيس؟';

  @override
  String get bagTileAdd => 'إضافة';

  @override
  String get bagTileEdit => 'تعديل';

  @override
  String bagTileFromPrice(String amount) {
    return 'ابتداءً من $amount';
  }

  @override
  String bagTileEach(String amount) {
    return '$amount للقطعة';
  }

  @override
  String get bagTileDecrease => 'إزالة كيس';

  @override
  String get bagTileIncrease => 'إضافة كيس';

  @override
  String get bagPickerTitle => 'اختَر كيسًا';

  @override
  String get bagPickerSubtitle => 'أضف بقدر ما تشاء — اضغط على زرّي + و−.';

  @override
  String get bagPickerDone => 'تم';

  @override
  String get bagPickerClose => 'إغلاق';

  @override
  String get erpPreflightTitle => 'لنستدعِ أحد الموظفين';

  @override
  String get erpPreflightBody =>
      'لا يمكن دفع ثمن هذه المنتجات في هذا الكشك بعد. لم يتم خصم أي مبلغ — يرجى طلب المساعدة من أحد الموظفين.';

  @override
  String get erpPreflightDismiss => 'حسنًا';

  @override
  String get menuClose => 'إغلاق';

  @override
  String get menuKioskGroup => 'المجموعة';

  @override
  String get menuKioskId => 'معرّف الجهاز';

  @override
  String get menuSignedInAs => 'تم تسجيل الدخول باسم';

  @override
  String get menuNoLocation => 'لم يتم تعيين موقع';

  @override
  String get menuNotAssigned => 'غير معيّن';

  @override
  String get menuSectionOperations => 'العمليات';

  @override
  String get menuSectionSetup => 'الإعداد';

  @override
  String get menuCatalogHint => 'تصفح المنتجات ومزامنة الكتالوج';

  @override
  String get menuTransactionsHint => 'سجل المبيعات والإيصالات';

  @override
  String get menuRestoreTagsHint => 'إعادة البطاقات المفصولة للاستخدام';

  @override
  String get menuReaderSettingsHint => 'قارئ RFID والهوائيات والطاقة';

  @override
  String get menuPrinterSettingsHint => 'اتصال طابعة الإيصالات';

  @override
  String get menuPaymentTerminalHint => 'إقران جهاز البطاقات وحالته';

  @override
  String get menuPreferencesHint => 'اللغة والمظهر';

  @override
  String get menuDeviceInfoHint => 'العتاد والشاشة والرسومات';

  @override
  String get paymentVerifyingTitle => 'نتحقق من الدفع';

  @override
  String get paymentVerifyingBody =>
      'لم يؤكد جهاز الدفع العملية. نتحقق منه الآن — يرجى الانتظار وعدم الدفع مرة أخرى.';

  @override
  String get paymentNeedsAttentionTitle => 'تعذّر تأكيد الدفع';

  @override
  String get paymentNeedsAttentionBody =>
      'يرجى عدم الدفع مرة أخرى. سيتحقق أحد الموظفين من جهاز الدفع ويساعدك على الإتمام.';

  @override
  String paymentNeedsAttentionReference(String reference) {
    return 'المرجع: $reference';
  }

  @override
  String get paymentNeedsAttentionDismiss => 'حسنًا، سأطلب أحد الموظفين';

  @override
  String get paymentUnavailableTitle => 'الدفع غير متاح في هذا الكشك';

  @override
  String get paymentUnavailableBody => 'يرجى طلب المساعدة من أحد الموظفين.';

  @override
  String get menuDeactivateTags => 'تعطيل البطاقات';

  @override
  String get menuDeactivateTagsHint => 'وسم البطاقات كمُباعة دفعة واحدة';

  @override
  String get deactivateTagsTitle => 'تعطيل البطاقات';

  @override
  String get deactivateTagsIntro =>
      'ضع البطاقات في السلة واضغط \"ابدأ\". تحصل كل بطاقة لا تحمل علامة البيع عليها دفعة واحدة، فتُوسَم كمُباعة. \"استعادة البطاقات\" تُلغي ذلك.';

  @override
  String deactivateTagsDeactivating(int count) {
    return 'جارٍ تعطيل $count بطاقات…';
  }

  @override
  String deactivateTagsDone(int deactivated, int failed) {
    return 'تم: عُطّلت $deactivated، وفشلت $failed';
  }

  @override
  String get deactivateTagsNoneFound => 'لم يُعثر على بطاقات لتعطيلها.';

  @override
  String get deactivateTagsDeactivated => 'تم تعطيلها';

  @override
  String deactivateTagsFailed(String error) {
    return 'فشل التعطيل: $error';
  }

  @override
  String get restoreTagsReaderNotConnected => 'القارئ غير متصل';

  @override
  String get restoreTagsUnknownItem => 'غير موجود في الكتالوج';

  @override
  String get deactivateTagsAlreadyDeactivated => 'معطّلة مسبقًا';

  @override
  String get deactivateTagsCannotDeactivate => 'لا يمكن تعطيلها';

  @override
  String get paymentPlanTitle => 'كم دفعة؟';

  @override
  String get paymentPlanFreeSection => 'بدون فائدة';

  @override
  String get paymentPlanContinue => 'متابعة الدفع';

  @override
  String paymentPlanInstallmentsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دفعات بدون فائدة',
      one: 'دفعة واحدة',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دفعات ائتمانية',
      one: 'دفعة واحدة',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'دفعات',
      one: 'دفعة',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanCreditTag => 'ائتمان · بفائدة شركة البطاقة';

  @override
  String get paymentPlanOnePayment => 'دفعة واحدة';

  @override
  String get paymentPlanFewer => 'دفعات أقل';

  @override
  String get paymentPlanMore => 'دفعات أكثر';

  @override
  String get paymentPlanAmountLabel => 'المبلغ الإجمالي';

  @override
  String get paymentPlanFirstLabel => 'الدفعة الأولى';

  @override
  String paymentPlanRestLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'ثم $count دفعات بقيمة',
      one: 'ثم دفعة واحدة بقيمة',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanEqualLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دفعات بقيمة',
      one: 'دفعة واحدة بقيمة',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count دفعات بقيمة تقريبية',
      one: 'دفعة واحدة بقيمة تقريبية',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanInterestNote => '+ فائدة شركة البطاقة';

  @override
  String paymentPlanFreeUpTo(int count) {
    return 'حتى $count دفعات بدون فائدة';
  }

  @override
  String get txnNoticeOffline =>
      'غير متصل — يتم عرض المبيعات المحفوظة على هذا الكشك.';

  @override
  String get txnNoticeRefused =>
      'رفض الخادم تسجيل دخول هذا الكشك — يتم عرض المبيعات المحفوظة على هذا الكشك.';

  @override
  String get txnNoticeUnreachable =>
      'تعذّر الوصول إلى الخادم — يتم عرض المبيعات المحفوظة على هذا الكشك.';

  @override
  String get txnNoticeKioskOnly =>
      'يتم عرض السجلات المحفوظة على هذا الكشك فقط.';

  @override
  String txnNoticeNeedsAction(int count) {
    return 'سجلات على هذا الكشك فقط: $count — لم تُرسل بعد أو بانتظار الموظفين.';
  }

  @override
  String txnNoticeAttempts(int count, int days) {
    return 'محاولات دفع غير ناجحة: $count — تُحفظ على هذا الكشك لمدة $days يومًا.';
  }

  @override
  String get txnNoticeShow => 'عرض';

  @override
  String get txnNoticeAllSales => 'كل المبيعات';

  @override
  String get txnNoticeRetry => 'إعادة المحاولة';
}
