// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appName => 'Kiosk';

  @override
  String get splashTagline => 'SELF-CHECKOUT · FW26';

  @override
  String get topBarSubtitle => 'SELF-CHECKOUT';

  @override
  String get online => 'Online';

  @override
  String get offline => 'Offline';

  @override
  String get heroEyebrow => 'FW26 COLLECTION';

  @override
  String get heroTitle => 'Style,\nuninterrupted.';

  @override
  String get heroSubtitle => 'Checkout, reimagined.\nNo queues. No rush.';

  @override
  String get clickToStart => 'Click To Start';

  @override
  String get language => 'Language';

  @override
  String get adFw26Title => 'Up to 30% off the FW26 edit';

  @override
  String get adFw26Subtitle => 'Selected outerwear & knitwear';

  @override
  String get adAlterationsTitle => 'Free alterations for members';

  @override
  String get adAlterationsSubtitle => 'Tailoring on every full-price piece';

  @override
  String get adSpringTitle => 'Just landed: Spring resort';

  @override
  String get adSpringSubtitle => 'Discover the new arrivals';

  @override
  String get yourBag => 'Your Bag';

  @override
  String get placePieces => 'Place each piece on the reader';

  @override
  String piecesAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pieces added',
      one: '1 piece added',
    );
    return '$_temp0';
  }

  @override
  String get bagEmpty => 'The bin is empty';

  @override
  String get bagEmptyHint =>
      'Place all your items in the\nRFID bin and they will be\nadded automatically.';

  @override
  String get bagEmptyHintBarcode =>
      'Scan the barcode of each item\nand it will be added to your bag.';

  @override
  String barcodeNotFound(String code) {
    return 'Item not found: $code';
  }

  @override
  String get barcodeScanReady => 'Barcode scanner ready';

  @override
  String get outOfServiceTitle => 'Out of service';

  @override
  String get outOfServiceBody =>
      'This checkout is temporarily unavailable.\nPlease contact a member of staff.';

  @override
  String get outOfServiceDismiss => 'Got it';

  @override
  String get backToHome => 'Back to home';

  @override
  String get simulateScan => 'Simulate Scan';

  @override
  String get total => 'Total';

  @override
  String get totalToPay => 'Total to pay';

  @override
  String checkoutItemsInBag(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'items in the basket',
      one: 'item in the basket',
    );
    return '$_temp0';
  }

  @override
  String get checkoutItemsShow => 'Show items';

  @override
  String get checkoutItemsHide => 'Hide';

  @override
  String get subtotal => 'Subtotal';

  @override
  String youSaved(String amount) {
    return 'You saved $amount';
  }

  @override
  String get youSavedLabel => 'You saved';

  @override
  String get cancel => 'Cancel';

  @override
  String get checkout => 'Checkout';

  @override
  String get cancelSessionTitle => 'Cancel session?';

  @override
  String get cancelSessionBody =>
      'Your bag will be emptied and you will return to the welcome screen.';

  @override
  String get confirmQtyTitle => 'Confirm your bag';

  @override
  String confirmQtyBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Please verify $count items are in the bin before paying.',
      one: 'Please verify 1 item is in the bin before paying.',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyItemsSection => 'Items';

  @override
  String confirmQtyBagsLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bags added',
      one: '1 bag added',
    );
    return '$_temp0';
  }

  @override
  String get confirmQtyNoBagTitle => 'No bag added yet';

  @override
  String get confirmQtyNoBagHint => 'Need one? Tap here to add a shopping bag';

  @override
  String get confirmQtyAddBagAction => 'Add';

  @override
  String get confirmQtyConfirm => 'Confirm and pay';

  @override
  String get confirmQtyBack => 'Back to review';

  @override
  String get keepShopping => 'Keep shopping';

  @override
  String get cancelSession => 'Cancel session';

  @override
  String get removeFromBag => 'Remove from bag';

  @override
  String get removeFromBagTitle => 'Remove this item?';

  @override
  String get removeFromBagBody => 'This piece will be taken out of your bag.';

  @override
  String get removeFromBagConfirm => 'Remove item';

  @override
  String size(String size) {
    return 'Size $size';
  }

  @override
  String stockCount(int count) {
    return '$count in stock';
  }

  @override
  String skuLabel(String sku) {
    return 'SKU $sku';
  }

  @override
  String barcodeLabel(String code) {
    return 'Barcode $code';
  }

  @override
  String get sectionMaterial => 'Material';

  @override
  String get sectionOrigin => 'Origin';

  @override
  String get sectionCare => 'Care';

  @override
  String get genderMen => 'Men';

  @override
  String get genderWomen => 'Women';

  @override
  String get genderUnisex => 'Unisex';

  @override
  String get checkoutTitle => 'Checkout';

  @override
  String get back => 'Back';

  @override
  String get finishDemo => 'Finish (demo)';

  @override
  String get paymentComingSoon => 'Payment integration coming next';

  @override
  String get paymentSelectMethods => 'Select payment methods';

  @override
  String get paymentSplitHint =>
      'You can split the bill and pay with more than one payment method.';

  @override
  String get paymentMethodCreditCard => 'Credit card';

  @override
  String get paymentMethodGiftCard => 'Gift card';

  @override
  String giftCardSoonTitle(String brand) {
    return '$brand — coming soon';
  }

  @override
  String get giftCardSoonBody =>
      'Paying with this gift card at the kiosk is coming soon.';

  @override
  String get giftCardSoonDismiss => 'Got it';

  @override
  String get paymentAmount => 'Amount';

  @override
  String get paymentRemaining => 'Remaining';

  @override
  String get paymentAllocated => 'Allocated';

  @override
  String get paymentPayRemaining => 'Pay remaining';

  @override
  String get paymentClear => 'Clear';

  @override
  String get paymentApply => 'Apply';

  @override
  String paymentPayNow(String amount) {
    return 'Pay $amount';
  }

  @override
  String paymentEnterAmountTitle(String method) {
    return 'Enter amount for $method';
  }

  @override
  String paymentMaxAmount(String amount) {
    return 'Max $amount';
  }

  @override
  String get paymentSuccessTitle => 'Payment successful';

  @override
  String get paymentSuccessBody => 'Thank you for shopping with us.';

  @override
  String get paymentDone => 'Done';

  @override
  String get paymentTerminalTitle => 'Follow instructions on the terminal';

  @override
  String get paymentTerminalBody =>
      'Insert, tap, or swipe your card on the payment terminal.';

  @override
  String get paymentTerminalProcessing => 'Processing payment';

  @override
  String get paymentTerminalProcessingBody => 'Please don\'t remove your card.';

  @override
  String get paymentTerminalAmount => 'Amount due';

  @override
  String get paymentApprovedBody => 'Your card was approved.';

  @override
  String get receiptSectionTitle => 'How would you like your receipt?';

  @override
  String get paymentReceiptTitle => 'Please take your receipt';

  @override
  String get paymentReceiptBody =>
      'Your receipt is printing. Take it from the printer and tap Finish.';

  @override
  String get paymentFinish => 'Finish';

  @override
  String get receiptChoiceTitle => 'Your receipt';

  @override
  String get receiptChoiceBody =>
      'Choose what to include and how to receive it.';

  @override
  String get exchangeSlipTitle => 'Add an exchange slip?';

  @override
  String get exchangeSlipBody =>
      'An exchange slip lets someone return or exchange items without seeing the price.';

  @override
  String get exchangeSlipSectionLabel => 'Include';

  @override
  String get exchangeSlipYes => 'Select to add an exchange slip';

  @override
  String get exchangeSlipNo => 'No, thanks';

  @override
  String get receiptDeliverySectionLabel => 'Send by';

  @override
  String get receiptDeliveryTitle => 'How would you like your receipt?';

  @override
  String get receiptDeliveryBody =>
      'Choose how to receive your receipt and any exchange slip.';

  @override
  String get receiptDeliveryPrint => 'Print';

  @override
  String get receiptDeliverySms => 'Text me';

  @override
  String get phoneEntryTitle => 'Enter your phone number';

  @override
  String get phoneEntrySubtitle => 'We\'ll text your receipt to this number.';

  @override
  String get phoneEntryPlaceholder => 'Phone number';

  @override
  String get phoneEntrySend => 'Send';

  @override
  String get paymentPrintingTitle => 'Printing your documents';

  @override
  String get paymentPrintingBody =>
      'Please take your receipt from the printer.';

  @override
  String get paymentSendingSmsTitle => 'Sending your receipt';

  @override
  String paymentSendingSmsBody(String phone) {
    return 'We\'re texting your receipt to $phone.';
  }

  @override
  String get paymentDeclinedTitle => 'Payment declined';

  @override
  String get paymentDeclinedBody =>
      'The terminal could not complete the transaction. Please try again.';

  @override
  String get paymentRetry => 'Try again';

  @override
  String get deactivationRunningTitle => 'Deactivating your items';

  @override
  String get deactivationRunningBody =>
      'Removing the security tags — this takes just a moment. You\'ll be notified as soon as it\'s complete; please wait until then before collecting your items.';

  @override
  String get deactivationDoNotRemove => 'Do not take out the items yet';

  @override
  String get cartLeaveTitle => 'Ready to pay?';

  @override
  String get cartLeaveBody =>
      'Please keep all your items in the basket. Don\'t take them out until you\'re told it\'s done — after payment and tag deactivation.';

  @override
  String cartLeaveItemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items to pay for',
      one: '1 item to pay for',
    );
    return '$_temp0';
  }

  @override
  String get cartLeaveConfirm => 'I understand — continue to payment';

  @override
  String get cartLeaveCancel => 'Back to cart';

  @override
  String get deactivationDoneTitle => 'All set!';

  @override
  String get deactivationDoneBody =>
      'Your items are deactivated. You can now take them and leave.';

  @override
  String get deactivationDoneAction => 'Done';

  @override
  String deactivationPartialTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items not deactivated',
      one: '1 item not deactivated',
    );
    return '$_temp0';
  }

  @override
  String get deactivationPartialBody =>
      'Make sure these items are back in the basket, then press Try again. If it still doesn\'t work, do not press Continue — their security tags are still active and will set off the alarm. Ask a staff member to deactivate them before you leave.';

  @override
  String get deactivationFailedTitle => 'Please see a staff member';

  @override
  String get deactivationFailedBody =>
      'We couldn\'t deactivate the security tags. Please make sure all your items are placed back in the basket, then press Try again. If it still doesn\'t work, hand your items to a staff member to complete your purchase.';

  @override
  String get deactivationFailedListTitle =>
      'Items that couldn\'t be deactivated';

  @override
  String get deactivationRetry => 'Try again';

  @override
  String get deactivationContinueAnyway => 'Continue';

  @override
  String get detachPreparingTitle => 'Getting the detacher ready';

  @override
  String get detachPreparingBody =>
      'One moment — then you\'ll remove the security tags from your items.';

  @override
  String get detachTitle => 'Remove the security tags';

  @override
  String get detachBody =>
      'Place your items on the detacher one at a time, with the tag flat on the pad. Hold each item still until its tag releases, then take the next one.';

  @override
  String detachProgress(int released, int total) {
    return '$released of $total tags removed';
  }

  @override
  String detachMoreItems(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count more items',
      one: '1 more item',
    );
    return '$_temp0';
  }

  @override
  String get detachItemWaiting => 'Waiting';

  @override
  String get detachItemReleased => 'Removed';

  @override
  String get detachItemRetry => 'Place it again';

  @override
  String get detachUnexpected =>
      'That item isn\'t on your receipt, so its tag can\'t be removed.';

  @override
  String get detachUnexpectedTitle => 'This item isn\'t paid for';

  @override
  String get detachUnexpectedClose => 'Close';

  @override
  String get detachIdleBody =>
      'We haven\'t detected any activity for a while. Press the button below to keep removing tags, otherwise this step will end automatically.';

  @override
  String get detachIdleCta => 'Keep removing tags';

  @override
  String get detachFinish => 'I\'m done';

  @override
  String get detachFinishing => 'Finishing up…';

  @override
  String get detachFailedTitle => 'The detacher isn\'t responding';

  @override
  String get detachFailedBody =>
      'Your payment is complete. Press Try again, or continue and ask a staff member to remove the security tags.';

  @override
  String get detachRetry => 'Try again';

  @override
  String get detachSkip => 'Continue';

  @override
  String get receiptPrintFailedTitle => 'We couldn\'t print your receipt';

  @override
  String get receiptSmsFailedTitle => 'We couldn\'t send your receipt';

  @override
  String get receiptFailedBody =>
      'Your payment went through. Try again, get your receipt another way, or continue without it.';

  @override
  String get receiptRetry => 'Try again';

  @override
  String get receiptSendSmsInstead => 'Send by SMS';

  @override
  String get receiptPrintInstead => 'Print instead';

  @override
  String get receiptContinueWithout => 'Continue without receipt';

  @override
  String get menuRestoreTags => 'Restore tags';

  @override
  String get restoreTagsTitle => 'Restore tags';

  @override
  String get restoreTagsIntro =>
      'Put the detached tags in the bucket and press Start. Every tag carrying the sold mark is restored at once, so it can be put back on an item.';

  @override
  String get restoreTagsMarkFirstWord => 'Sold mark: first 16 bits set to FFFF';

  @override
  String get restoreTagsMarkFilterBit => 'Sold mark: filter bit';

  @override
  String get restoreTagsReaderConnected => 'Reader connected';

  @override
  String get restoreTagsReaderOffline =>
      'The reader is not connected. Connect it in Reader settings first.';

  @override
  String get restoreTagsStart => 'Start';

  @override
  String get restoreTagsStartAgain => 'Start again';

  @override
  String get restoreTagsScanning => 'Reading the tags in the bucket…';

  @override
  String restoreTagsRestoring(int count) {
    return 'Restoring $count tags…';
  }

  @override
  String restoreTagsDone(int restored, int failed) {
    return 'Done: $restored restored, $failed failed';
  }

  @override
  String get restoreTagsNoneFound => 'No tags with the sold mark were found.';

  @override
  String get restoreTagsRestored => 'Restored';

  @override
  String get restoreTagsRead => 'Tags read';

  @override
  String restoreTagsFailed(String error) {
    return 'Restore failed: $error';
  }

  @override
  String get restoreTagsItemPending => 'Waiting';

  @override
  String get restoreTagsItemRestored => 'Restored';

  @override
  String get restoreTagsItemFailed => 'Failed';

  @override
  String get restoreTagsBefore => 'Before';

  @override
  String get restoreTagsAfter => 'After';

  @override
  String get thankYouTitle => 'Thank you!';

  @override
  String get thankYouTakeItems =>
      'All done — you can now take your items from the basket.';

  @override
  String get thankYouFinish => 'Finish';

  @override
  String get thankYouBody => 'We hope to see you again soon.';

  @override
  String thankYouAutoClose(int seconds) {
    String _temp0 = intl.Intl.pluralLogic(
      seconds,
      locale: localeName,
      other: 'Closing in $seconds seconds…',
      one: 'Closing in 1 second…',
      zero: 'Closing…',
    );
    return '$_temp0';
  }

  @override
  String itemsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0';
  }

  @override
  String get loginTitle => 'Sign in';

  @override
  String get loginSubtitle => 'Authorized staff access only';

  @override
  String get loginEmail => 'Email';

  @override
  String get loginPassword => 'Password';

  @override
  String get loginSignIn => 'SIGN IN';

  @override
  String get loginSigningIn => 'Signing in…';

  @override
  String get loginEmailRequired => 'Please enter your email';

  @override
  String get loginPasswordRequired => 'Please enter your password';

  @override
  String get loginLoadingKiosk => 'Loading kiosk…';

  @override
  String get kioskNotDefinedTitle => 'Kiosk not available';

  @override
  String get kioskNotDefinedBody =>
      'The kiosk app is not available for this user. Please contact your IT administrator.';

  @override
  String get kioskUnavailableTitle => 'Can\'t reach the server';

  @override
  String get kioskUnavailableBody =>
      'We couldn\'t load this kiosk\'s configuration. Please check the network and try again.';

  @override
  String get kioskServerErrorTitle => 'Kiosk unavailable';

  @override
  String get kioskServerErrorBody =>
      'The server couldn\'t load this kiosk\'s configuration. Please try again or contact your IT administrator.';

  @override
  String get kioskNotDefinedClose => 'Close';

  @override
  String get logout => 'Sign out';

  @override
  String get logoutConfirmTitle => 'Sign out?';

  @override
  String get logoutConfirmBody =>
      'You will need to sign in again to use the kiosk.';

  @override
  String get logoutConfirm => 'Sign out';

  @override
  String get menu => 'Menu';

  @override
  String get menuTitle => 'Kiosk Menu';

  @override
  String get menuCatalog => 'Catalog';

  @override
  String get menuReaderSettings => 'Reader Settings';

  @override
  String get menuPrinterSettings => 'Printer Setup';

  @override
  String get menuPaymentTerminal => 'Payment Terminal';

  @override
  String get printerStatusReady => 'Printer ready';

  @override
  String get printerStatusPrinting => 'Printing…';

  @override
  String get printerStatusUnconfigured => 'Printer not configured';

  @override
  String get printerStatusError => 'Printer error';

  @override
  String get printerStatusAttention => 'Printer needs attention';

  @override
  String get terminalStatusLoading => 'Payment terminal: loading';

  @override
  String get terminalStatusOff => 'Card payment is turned off';

  @override
  String get terminalStatusNotSetUp =>
      'Payment terminal not set up — pair it in the staff menu';

  @override
  String get terminalStatusUnsupported => 'Payment terminal not supported';

  @override
  String get terminalStatusChecking => 'Checking the payment terminal…';

  @override
  String get terminalStatusOnline => 'Payment terminal ready';

  @override
  String get terminalStatusOffline => 'Payment terminal not responding';

  @override
  String get menuPreferences => 'Preferences';

  @override
  String get menuTransactions => 'Transactions';

  @override
  String get menuDeviceInfo => 'Device info';

  @override
  String get deviceInfoDevice => 'Device';

  @override
  String get deviceInfoAppVersion => 'App version';

  @override
  String get deviceInfoBuild => 'Build';

  @override
  String get deviceInfoAndroid => 'Android';

  @override
  String deviceInfoAndroidVersion(String release, String sdk) {
    return '$release (API $sdk)';
  }

  @override
  String get deviceInfoScreen => 'Screen';

  @override
  String get deviceInfoAnimations => 'Animations';

  @override
  String get deviceInfoAnimationsOn => 'On';

  @override
  String get deviceInfoAnimationsOff => 'Off (system setting)';

  @override
  String get deviceInfoClose => 'Close';

  @override
  String get graphics => 'Graphics';

  @override
  String get graphicsGpu => 'GPU';

  @override
  String get graphicsRenderingEngine => 'Rendering engine';

  @override
  String graphicsEngineAutomatic(String engine) {
    return '$engine · automatic';
  }

  @override
  String graphicsSupported(String version) {
    return 'Supported · $version';
  }

  @override
  String get graphicsNotSupported => 'Not supported';

  @override
  String get graphicsUnknown => 'Unknown';

  @override
  String get graphicsVulkanRejected =>
      'This device supports Vulkan, but Flutter didn\'t accept this GPU\'s Vulkan driver and selected OpenGL ES automatically.';

  @override
  String get preferencesTitle => 'Preferences';

  @override
  String get preferencesLanguageSection => 'Language';

  @override
  String get preferencesDefaultLanguage => 'Default language';

  @override
  String get preferencesDefaultLanguageHelp =>
      'The language the kiosk starts in on every restart. A shopper\'s on-screen language switch lasts only until the next restart.';

  @override
  String get preferencesLanguageEnglish => 'English';

  @override
  String get preferencesLanguageHebrew => 'Hebrew';

  @override
  String get preferencesLanguageArabic => 'Arabic';

  @override
  String get preferencesLanguageRussian => 'Russian';

  @override
  String get preferencesApply => 'Apply';

  @override
  String get preferencesApplied =>
      'Language applied for this session (resets on restart)';

  @override
  String get preferencesAppearanceSection => 'Appearance';

  @override
  String get appearancePrimaryColorHelp =>
      'The primary color of buttons, prices and highlights. Applies right away and is kept on this device.';

  @override
  String get appearanceColorBlue => 'Blue';

  @override
  String get appearanceColorBlack => 'Black';

  @override
  String get catalogTitle => 'Catalog';

  @override
  String get catalogLoading => 'Loading products…';

  @override
  String get catalogEmpty => 'No products in the catalog yet';

  @override
  String get catalogSearchHint => 'Search by name or barcode';

  @override
  String get catalogNoResults => 'No products match your search';

  @override
  String get catalogSyncing => 'Syncing catalog…';

  @override
  String get catalogUpdateWaitTitle => 'Updating products';

  @override
  String get catalogUpdateWaitBody =>
      'The product list is being updated.\nThis takes a moment — please wait.';

  @override
  String get catalogRetry => 'Try again';

  @override
  String get catalogInfo => 'Sync';

  @override
  String get catalogSyncTitle => 'Catalog Sync';

  @override
  String get catalogStatus => 'Status';

  @override
  String get catalogLastSync => 'Last Sync';

  @override
  String get catalogServerUpdated => 'Server Updated';

  @override
  String get catalogHoursFromSync => 'Since Last Sync';

  @override
  String get catalogItemsLabel => 'Catalog Items';

  @override
  String get catalogValidity => 'Validity';

  @override
  String get catalogValidityNeverExpires => 'Never expires';

  @override
  String catalogValidityDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days days',
      one: '1 day',
    );
    return '$_temp0';
  }

  @override
  String get catalogNever => 'Never';

  @override
  String get catalogJustNow => 'Just now';

  @override
  String get catalogStatusSyncing => 'Syncing…';

  @override
  String get catalogStatusInitializing => 'Loading catalog status…';

  @override
  String get catalogStatusFailed => 'Sync failed';

  @override
  String get catalogStatusUpdateAvailable => 'Update available';

  @override
  String get catalogStatusUpToDate => 'Up to date';

  @override
  String get catalogStatusNoUpdate => 'No update available';

  @override
  String get catalogProgress => 'Progress';

  @override
  String get catalogPressSyncToStart => 'Press Sync to start';

  @override
  String get catalogNoNewData => 'No new catalog available';

  @override
  String get catalogSyncNow => 'Sync Now';

  @override
  String get catalogRetrySync => 'Retry Sync';

  @override
  String get catalogCheckForUpdates => 'Check for updates';

  @override
  String get catalogNotAvailable => 'No catalog available for this group';

  @override
  String get catalogItemDescription => 'Description';

  @override
  String get catalogItemIdentifiers => 'Identifiers';

  @override
  String get catalogItemAttributes => 'Attributes';

  @override
  String get catalogItemBarcode => 'Barcode';

  @override
  String catalogItemExtraBarcode(int index) {
    return 'Barcode $index';
  }

  @override
  String get catalogItemModel => 'Model';

  @override
  String get catalogItemModelName => 'Model name';

  @override
  String get catalogItemCatalogId => 'Catalog ID';

  @override
  String get catalogItemLastUpdated => 'Last updated';

  @override
  String get catalogItemClose => 'Close';

  @override
  String get catalogAttrBrand => 'Brand';

  @override
  String get catalogAttrCategory => 'Category';

  @override
  String get catalogAttrSubCategory => 'Subcategory';

  @override
  String get catalogAttrGender => 'Gender';

  @override
  String get catalogAttrSize => 'Size';

  @override
  String get catalogAttrColor => 'Color';

  @override
  String get catalogAttrSeason => 'Season';

  @override
  String get memberLookupTitle => 'Are you a club member?';

  @override
  String get memberLookupSubtitle =>
      'Enter your phone number or member ID to enjoy your benefits — or skip and continue as a guest.';

  @override
  String get memberLookupSubtitleInCart =>
      'Enter your phone number or member ID to get your member discount.';

  @override
  String get memberOfferTitle => 'Club member?';

  @override
  String get memberOfferBody =>
      'Add your phone number to get your member discount';

  @override
  String get memberOfferAction => 'Add';

  @override
  String get memberInputPlaceholder => 'Phone number';

  @override
  String get memberSkip => 'Skip';

  @override
  String get memberNext => 'Next';

  @override
  String get memberLooking => 'Checking your membership…';

  @override
  String get memberNotFoundTitle => 'We couldn\'t find that member';

  @override
  String memberNotFoundBody(String query) {
    return 'No club member matched “$query”. Please double-check the number, or continue as a guest.';
  }

  @override
  String get memberRetry => 'Try again';

  @override
  String get memberNotFoundContinuePhone => 'Continue with this number';

  @override
  String get memberNotFoundContinueGuest => 'Continue without a number';

  @override
  String get smsConfirmTitle => 'Send receipt by SMS';

  @override
  String smsConfirmBody(String phone) {
    return 'We\'ll text your receipt to $phone.';
  }

  @override
  String get smsConfirmSend => 'Send';

  @override
  String get smsConfirmDifferent => 'Use a different number';

  @override
  String memberAttachedTitle(String name) {
    return 'Welcome back, $name!';
  }

  @override
  String get memberAttachedBody =>
      'Your membership has been attached to this session.';

  @override
  String get memberContinue => 'Continue';

  @override
  String memberWelcome(String name) {
    return 'Welcome, $name';
  }

  @override
  String memberTierLabel(String tier) {
    return '$tier member';
  }

  @override
  String get memberTierGold => 'Gold';

  @override
  String get memberTierSilver => 'Silver';

  @override
  String get memberTierPlatinum => 'Platinum';

  @override
  String get memberTierStandard => 'Member';

  @override
  String memberBenefitDiscountLabel(String percent) {
    return '$percent% discount';
  }

  @override
  String get memberBenefitDiscountDescription =>
      'Applied automatically to every item';

  @override
  String memberDiscountLineLabel(String percent) {
    return 'Member discount ($percent%)';
  }

  @override
  String get memberDiscountShort => 'Member discount';

  @override
  String get saleDiscountShort => 'Sale discount';

  @override
  String get memberBenefitFreeAlterationsLabel => 'Free alterations';

  @override
  String get memberBenefitFreeAlterationsDescription =>
      'On every full-price piece';

  @override
  String get memberBenefitBirthdayGiftLabel => 'Birthday gift';

  @override
  String get memberBenefitBirthdayGiftDescription =>
      'A surprise during your birthday month';

  @override
  String get memberBenefitEarlyAccessLabel => 'Early access';

  @override
  String get memberBenefitEarlyAccessDescription =>
      'New collections 24h before public release';

  @override
  String get idleWarningTitle => 'Are you still there?';

  @override
  String get idleWarningBody =>
      'We haven\'t detected any activity for a while. Press the button below to continue shopping, otherwise the session will end automatically.';

  @override
  String get idleWarningCta => 'Continue shopping';

  @override
  String get bagTileTitle => 'Need a bag?';

  @override
  String get bagTileAdd => 'Add';

  @override
  String get bagTileEdit => 'Edit';

  @override
  String bagTileFromPrice(String amount) {
    return 'From $amount';
  }

  @override
  String bagTileEach(String amount) {
    return '$amount each';
  }

  @override
  String get bagTileDecrease => 'Remove one bag';

  @override
  String get bagTileIncrease => 'Add one bag';

  @override
  String get bagPickerTitle => 'Choose a bag';

  @override
  String get bagPickerSubtitle =>
      'Add as many as you like — tap the + and − buttons.';

  @override
  String get bagPickerDone => 'Done';

  @override
  String get bagPickerClose => 'Close';

  @override
  String get erpPreflightTitle => 'Let\'s get a staff member';

  @override
  String get erpPreflightBody =>
      'These items can\'t be checked out at this kiosk yet. You haven\'t been charged — please ask a staff member for help.';

  @override
  String get erpPreflightDismiss => 'Got it';

  @override
  String get menuClose => 'Close';

  @override
  String get menuKioskGroup => 'Group';

  @override
  String get menuKioskId => 'Kiosk ID';

  @override
  String get menuSignedInAs => 'Signed in as';

  @override
  String get menuNoLocation => 'No location assigned';

  @override
  String get menuNotAssigned => 'Not assigned';

  @override
  String get menuSectionOperations => 'Operations';

  @override
  String get menuSectionSetup => 'Setup';

  @override
  String get menuCatalogHint => 'Browse products and sync the catalog';

  @override
  String get menuTransactionsHint => 'Sales history and receipts';

  @override
  String get menuRestoreTagsHint => 'Make detached tags reusable';

  @override
  String get menuReaderSettingsHint => 'RFID reader, antennas and power';

  @override
  String get menuPrinterSettingsHint => 'Receipt printer connection';

  @override
  String get menuPaymentTerminalHint => 'Card terminal pairing and status';

  @override
  String get menuPreferencesHint => 'Language and appearance';

  @override
  String get menuDeviceInfoHint => 'Hardware, screen and graphics';

  @override
  String get paymentVerifyingTitle => 'Checking your payment';

  @override
  String get paymentVerifyingBody =>
      'The card terminal didn\'t confirm the payment. We\'re checking with it now — please wait and don\'t pay again.';

  @override
  String get paymentNeedsAttentionTitle => 'We couldn\'t confirm your payment';

  @override
  String get paymentNeedsAttentionBody =>
      'Please don\'t pay again. A staff member will check the card terminal and help you finish.';

  @override
  String paymentNeedsAttentionReference(String reference) {
    return 'Reference: $reference';
  }

  @override
  String get paymentNeedsAttentionDismiss => 'OK, I\'ll ask a staff member';

  @override
  String get paymentUnavailableTitle => 'Payment is unavailable at this kiosk';

  @override
  String get paymentUnavailableBody => 'Please ask a staff member for help.';

  @override
  String get menuDeactivateTags => 'Deactivate tags';

  @override
  String get menuDeactivateTagsHint => 'Mark tags as sold, all at once';

  @override
  String get deactivateTagsTitle => 'Deactivate tags';

  @override
  String get deactivateTagsIntro =>
      'Put the tags in the bucket and press Start. Every tag without the sold mark gets it at once, marking it as sold. Restore tags undoes it.';

  @override
  String deactivateTagsDeactivating(int count) {
    return 'Deactivating $count tags…';
  }

  @override
  String deactivateTagsDone(int deactivated, int failed) {
    return 'Done: $deactivated deactivated, $failed failed';
  }

  @override
  String get deactivateTagsNoneFound => 'No tags to deactivate were found.';

  @override
  String get deactivateTagsDeactivated => 'Deactivated';

  @override
  String deactivateTagsFailed(String error) {
    return 'Deactivation failed: $error';
  }

  @override
  String get restoreTagsReaderNotConnected => 'Reader not connected';

  @override
  String get restoreTagsUnknownItem => 'Not in the catalog';

  @override
  String get deactivateTagsAlreadyDeactivated => 'Already deactivated';

  @override
  String get deactivateTagsCannotDeactivate => 'Can\'t be deactivated';

  @override
  String get paymentPlanTitle => 'How many payments?';

  @override
  String get paymentPlanFreeSection => 'No interest';

  @override
  String get paymentPlanContinue => 'Continue to payment';

  @override
  String paymentPlanInstallmentsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count payments, no interest',
      one: '1 payment',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count credit payments',
      one: '1 payment',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'payments',
      one: 'payment',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanCreditTag => 'Credit · card company interest';

  @override
  String get paymentPlanOnePayment => 'One payment';

  @override
  String get paymentPlanFewer => 'Fewer payments';

  @override
  String get paymentPlanMore => 'More payments';

  @override
  String get paymentPlanAmountLabel => 'Total to pay';

  @override
  String get paymentPlanFirstLabel => 'First payment';

  @override
  String paymentPlanRestLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Then $count payments of',
      one: 'Then 1 payment of',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanEqualLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count payments of',
      one: '1 payment of',
    );
    return '$_temp0';
  }

  @override
  String paymentPlanCreditLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count payments of about',
      one: '1 payment of about',
    );
    return '$_temp0';
  }

  @override
  String get paymentPlanInterestNote => '+ the card company\'s interest';

  @override
  String paymentPlanFreeUpTo(int count) {
    return 'Up to $count payments without interest';
  }

  @override
  String get txnNoticeOffline =>
      'Offline — showing the sales saved on this kiosk.';

  @override
  String get txnNoticeRefused =>
      'The server refused this kiosk\'s login — showing the sales saved on this kiosk.';

  @override
  String get txnNoticeUnreachable =>
      'Can\'t reach the server — showing the sales saved on this kiosk.';

  @override
  String get txnNoticeKioskOnly =>
      'Showing the records saved on this kiosk only.';

  @override
  String txnNoticeNeedsAction(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count records on this kiosk only — not sent yet or waiting for staff.',
      one: '1 record on this kiosk only — not sent yet or waiting for staff.',
    );
    return '$_temp0';
  }

  @override
  String txnNoticeAttempts(int count, int days) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count unsuccessful payment attempts are kept on this kiosk for $days days.',
      one:
          '1 unsuccessful payment attempt is kept on this kiosk for $days days.',
    );
    return '$_temp0';
  }

  @override
  String get txnNoticeShow => 'Show';

  @override
  String get txnNoticeAllSales => 'All sales';

  @override
  String get txnNoticeRetry => 'Retry';
}
