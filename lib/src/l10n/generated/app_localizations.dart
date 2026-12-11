import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_en.dart';
import 'app_localizations_he.dart';
import 'app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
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
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
    Locale('he'),
    Locale('ru'),
  ];

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Kiosk'**
  String get appName;

  /// No description provided for @splashTagline.
  ///
  /// In en, this message translates to:
  /// **'SELF-CHECKOUT · FW26'**
  String get splashTagline;

  /// No description provided for @topBarSubtitle.
  ///
  /// In en, this message translates to:
  /// **'SELF-CHECKOUT'**
  String get topBarSubtitle;

  /// No description provided for @online.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get online;

  /// No description provided for @offline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get offline;

  /// No description provided for @heroEyebrow.
  ///
  /// In en, this message translates to:
  /// **'FW26 COLLECTION'**
  String get heroEyebrow;

  /// No description provided for @heroTitle.
  ///
  /// In en, this message translates to:
  /// **'Style,\nuninterrupted.'**
  String get heroTitle;

  /// No description provided for @heroSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Checkout, reimagined.\nNo queues. No rush.'**
  String get heroSubtitle;

  /// No description provided for @clickToStart.
  ///
  /// In en, this message translates to:
  /// **'Click To Start'**
  String get clickToStart;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @adFw26Title.
  ///
  /// In en, this message translates to:
  /// **'Up to 30% off the FW26 edit'**
  String get adFw26Title;

  /// No description provided for @adFw26Subtitle.
  ///
  /// In en, this message translates to:
  /// **'Selected outerwear & knitwear'**
  String get adFw26Subtitle;

  /// No description provided for @adAlterationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Free alterations for members'**
  String get adAlterationsTitle;

  /// No description provided for @adAlterationsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tailoring on every full-price piece'**
  String get adAlterationsSubtitle;

  /// No description provided for @adSpringTitle.
  ///
  /// In en, this message translates to:
  /// **'Just landed: Spring resort'**
  String get adSpringTitle;

  /// No description provided for @adSpringSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Discover the new arrivals'**
  String get adSpringSubtitle;

  /// No description provided for @yourBag.
  ///
  /// In en, this message translates to:
  /// **'Your Bag'**
  String get yourBag;

  /// No description provided for @placePieces.
  ///
  /// In en, this message translates to:
  /// **'Place each piece on the reader'**
  String get placePieces;

  /// No description provided for @piecesAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 piece added} other{{count} pieces added}}'**
  String piecesAdded(int count);

  /// No description provided for @bagEmpty.
  ///
  /// In en, this message translates to:
  /// **'The bin is empty'**
  String get bagEmpty;

  /// No description provided for @bagEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Place all your items in the\nRFID bin and they will be\nadded automatically.'**
  String get bagEmptyHint;

  /// No description provided for @bagEmptyHintBarcode.
  ///
  /// In en, this message translates to:
  /// **'Scan the barcode of each item\nand it will be added to your bag.'**
  String get bagEmptyHintBarcode;

  /// No description provided for @barcodeNotFound.
  ///
  /// In en, this message translates to:
  /// **'Item not found: {code}'**
  String barcodeNotFound(String code);

  /// No description provided for @barcodeScanReady.
  ///
  /// In en, this message translates to:
  /// **'Barcode scanner ready'**
  String get barcodeScanReady;

  /// No description provided for @outOfServiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Out of service'**
  String get outOfServiceTitle;

  /// No description provided for @outOfServiceBody.
  ///
  /// In en, this message translates to:
  /// **'This checkout is temporarily unavailable.\nPlease contact a member of staff.'**
  String get outOfServiceBody;

  /// No description provided for @outOfServiceDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get outOfServiceDismiss;

  /// No description provided for @backToHome.
  ///
  /// In en, this message translates to:
  /// **'Back to home'**
  String get backToHome;

  /// No description provided for @simulateScan.
  ///
  /// In en, this message translates to:
  /// **'Simulate Scan'**
  String get simulateScan;

  /// No description provided for @total.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get total;

  /// No description provided for @totalToPay.
  ///
  /// In en, this message translates to:
  /// **'Total to pay'**
  String get totalToPay;

  /// After the big item count on the payment screen: "5 items in the basket".
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{item in the basket} other{items in the basket}}'**
  String checkoutItemsInBag(int count);

  /// No description provided for @checkoutItemsShow.
  ///
  /// In en, this message translates to:
  /// **'Show items'**
  String get checkoutItemsShow;

  /// No description provided for @checkoutItemsHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get checkoutItemsHide;

  /// No description provided for @subtotal.
  ///
  /// In en, this message translates to:
  /// **'Subtotal'**
  String get subtotal;

  /// No description provided for @youSaved.
  ///
  /// In en, this message translates to:
  /// **'You saved {amount}'**
  String youSaved(String amount);

  /// No description provided for @youSavedLabel.
  ///
  /// In en, this message translates to:
  /// **'You saved'**
  String get youSavedLabel;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @checkout.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get checkout;

  /// No description provided for @cancelSessionTitle.
  ///
  /// In en, this message translates to:
  /// **'Cancel session?'**
  String get cancelSessionTitle;

  /// No description provided for @cancelSessionBody.
  ///
  /// In en, this message translates to:
  /// **'Your bag will be emptied and you will return to the welcome screen.'**
  String get cancelSessionBody;

  /// No description provided for @confirmQtyTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm your bag'**
  String get confirmQtyTitle;

  /// No description provided for @confirmQtyBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Please verify 1 item is in the bin before paying.} other{Please verify {count} items are in the bin before paying.}}'**
  String confirmQtyBody(int count);

  /// No description provided for @confirmQtyItemsSection.
  ///
  /// In en, this message translates to:
  /// **'Items'**
  String get confirmQtyItemsSection;

  /// No description provided for @confirmQtyBagsLabel.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 bag added} other{{count} bags added}}'**
  String confirmQtyBagsLabel(int count);

  /// No description provided for @confirmQtyNoBagTitle.
  ///
  /// In en, this message translates to:
  /// **'No bag added yet'**
  String get confirmQtyNoBagTitle;

  /// No description provided for @confirmQtyNoBagHint.
  ///
  /// In en, this message translates to:
  /// **'Need one? Tap here to add a shopping bag'**
  String get confirmQtyNoBagHint;

  /// No description provided for @confirmQtyAddBagAction.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get confirmQtyAddBagAction;

  /// No description provided for @confirmQtyConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm and pay'**
  String get confirmQtyConfirm;

  /// No description provided for @confirmQtyBack.
  ///
  /// In en, this message translates to:
  /// **'Back to review'**
  String get confirmQtyBack;

  /// No description provided for @keepShopping.
  ///
  /// In en, this message translates to:
  /// **'Keep shopping'**
  String get keepShopping;

  /// No description provided for @cancelSession.
  ///
  /// In en, this message translates to:
  /// **'Cancel session'**
  String get cancelSession;

  /// No description provided for @removeFromBag.
  ///
  /// In en, this message translates to:
  /// **'Remove from bag'**
  String get removeFromBag;

  /// No description provided for @removeFromBagTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this item?'**
  String get removeFromBagTitle;

  /// No description provided for @removeFromBagBody.
  ///
  /// In en, this message translates to:
  /// **'This piece will be taken out of your bag.'**
  String get removeFromBagBody;

  /// No description provided for @removeFromBagConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove item'**
  String get removeFromBagConfirm;

  /// No description provided for @size.
  ///
  /// In en, this message translates to:
  /// **'Size {size}'**
  String size(String size);

  /// No description provided for @stockCount.
  ///
  /// In en, this message translates to:
  /// **'{count} in stock'**
  String stockCount(int count);

  /// No description provided for @skuLabel.
  ///
  /// In en, this message translates to:
  /// **'SKU {sku}'**
  String skuLabel(String sku);

  /// No description provided for @barcodeLabel.
  ///
  /// In en, this message translates to:
  /// **'Barcode {code}'**
  String barcodeLabel(String code);

  /// No description provided for @sectionMaterial.
  ///
  /// In en, this message translates to:
  /// **'Material'**
  String get sectionMaterial;

  /// No description provided for @sectionOrigin.
  ///
  /// In en, this message translates to:
  /// **'Origin'**
  String get sectionOrigin;

  /// No description provided for @sectionCare.
  ///
  /// In en, this message translates to:
  /// **'Care'**
  String get sectionCare;

  /// No description provided for @genderMen.
  ///
  /// In en, this message translates to:
  /// **'Men'**
  String get genderMen;

  /// No description provided for @genderWomen.
  ///
  /// In en, this message translates to:
  /// **'Women'**
  String get genderWomen;

  /// No description provided for @genderUnisex.
  ///
  /// In en, this message translates to:
  /// **'Unisex'**
  String get genderUnisex;

  /// No description provided for @checkoutTitle.
  ///
  /// In en, this message translates to:
  /// **'Checkout'**
  String get checkoutTitle;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @finishDemo.
  ///
  /// In en, this message translates to:
  /// **'Finish (demo)'**
  String get finishDemo;

  /// No description provided for @paymentComingSoon.
  ///
  /// In en, this message translates to:
  /// **'Payment integration coming next'**
  String get paymentComingSoon;

  /// No description provided for @paymentSelectMethods.
  ///
  /// In en, this message translates to:
  /// **'Select payment methods'**
  String get paymentSelectMethods;

  /// Checkout: under the choose-payment title, tells the shopper they can pay with more than one method.
  ///
  /// In en, this message translates to:
  /// **'You can split the bill and pay with more than one payment method.'**
  String get paymentSplitHint;

  /// No description provided for @paymentMethodCreditCard.
  ///
  /// In en, this message translates to:
  /// **'Credit card'**
  String get paymentMethodCreditCard;

  /// No description provided for @paymentMethodGiftCard.
  ///
  /// In en, this message translates to:
  /// **'Gift card'**
  String get paymentMethodGiftCard;

  /// No description provided for @giftCardSoonTitle.
  ///
  /// In en, this message translates to:
  /// **'{brand} — coming soon'**
  String giftCardSoonTitle(String brand);

  /// No description provided for @giftCardSoonBody.
  ///
  /// In en, this message translates to:
  /// **'Paying with this gift card at the kiosk is coming soon.'**
  String get giftCardSoonBody;

  /// No description provided for @giftCardSoonDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get giftCardSoonDismiss;

  /// No description provided for @paymentAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get paymentAmount;

  /// No description provided for @paymentRemaining.
  ///
  /// In en, this message translates to:
  /// **'Remaining'**
  String get paymentRemaining;

  /// No description provided for @paymentAllocated.
  ///
  /// In en, this message translates to:
  /// **'Allocated'**
  String get paymentAllocated;

  /// No description provided for @paymentPayRemaining.
  ///
  /// In en, this message translates to:
  /// **'Pay remaining'**
  String get paymentPayRemaining;

  /// No description provided for @paymentClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get paymentClear;

  /// No description provided for @paymentApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get paymentApply;

  /// No description provided for @paymentPayNow.
  ///
  /// In en, this message translates to:
  /// **'Pay {amount}'**
  String paymentPayNow(String amount);

  /// No description provided for @paymentEnterAmountTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter amount for {method}'**
  String paymentEnterAmountTitle(String method);

  /// No description provided for @paymentMaxAmount.
  ///
  /// In en, this message translates to:
  /// **'Max {amount}'**
  String paymentMaxAmount(String amount);

  /// No description provided for @paymentSuccessTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment successful'**
  String get paymentSuccessTitle;

  /// No description provided for @paymentSuccessBody.
  ///
  /// In en, this message translates to:
  /// **'Thank you for shopping with us.'**
  String get paymentSuccessBody;

  /// No description provided for @paymentDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get paymentDone;

  /// No description provided for @paymentTerminalTitle.
  ///
  /// In en, this message translates to:
  /// **'Follow instructions on the terminal'**
  String get paymentTerminalTitle;

  /// No description provided for @paymentTerminalBody.
  ///
  /// In en, this message translates to:
  /// **'Insert, tap, or swipe your card on the payment terminal.'**
  String get paymentTerminalBody;

  /// No description provided for @paymentTerminalProcessing.
  ///
  /// In en, this message translates to:
  /// **'Processing payment'**
  String get paymentTerminalProcessing;

  /// No description provided for @paymentTerminalProcessingBody.
  ///
  /// In en, this message translates to:
  /// **'Please don\'t remove your card.'**
  String get paymentTerminalProcessingBody;

  /// No description provided for @paymentTerminalAmount.
  ///
  /// In en, this message translates to:
  /// **'Amount due'**
  String get paymentTerminalAmount;

  /// No description provided for @paymentApprovedBody.
  ///
  /// In en, this message translates to:
  /// **'Your card was approved.'**
  String get paymentApprovedBody;

  /// No description provided for @receiptSectionTitle.
  ///
  /// In en, this message translates to:
  /// **'How would you like your receipt?'**
  String get receiptSectionTitle;

  /// No description provided for @paymentReceiptTitle.
  ///
  /// In en, this message translates to:
  /// **'Please take your receipt'**
  String get paymentReceiptTitle;

  /// No description provided for @paymentReceiptBody.
  ///
  /// In en, this message translates to:
  /// **'Your receipt is printing. Take it from the printer and tap Finish.'**
  String get paymentReceiptBody;

  /// No description provided for @paymentFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get paymentFinish;

  /// No description provided for @receiptChoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Your receipt'**
  String get receiptChoiceTitle;

  /// No description provided for @receiptChoiceBody.
  ///
  /// In en, this message translates to:
  /// **'Choose what to include and how to receive it.'**
  String get receiptChoiceBody;

  /// No description provided for @exchangeSlipTitle.
  ///
  /// In en, this message translates to:
  /// **'Add an exchange slip?'**
  String get exchangeSlipTitle;

  /// No description provided for @exchangeSlipBody.
  ///
  /// In en, this message translates to:
  /// **'An exchange slip lets someone return or exchange items without seeing the price.'**
  String get exchangeSlipBody;

  /// No description provided for @exchangeSlipSectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Include'**
  String get exchangeSlipSectionLabel;

  /// No description provided for @exchangeSlipYes.
  ///
  /// In en, this message translates to:
  /// **'Select to add an exchange slip'**
  String get exchangeSlipYes;

  /// No description provided for @exchangeSlipNo.
  ///
  /// In en, this message translates to:
  /// **'No, thanks'**
  String get exchangeSlipNo;

  /// No description provided for @receiptDeliverySectionLabel.
  ///
  /// In en, this message translates to:
  /// **'Send by'**
  String get receiptDeliverySectionLabel;

  /// No description provided for @receiptDeliveryTitle.
  ///
  /// In en, this message translates to:
  /// **'How would you like your receipt?'**
  String get receiptDeliveryTitle;

  /// No description provided for @receiptDeliveryBody.
  ///
  /// In en, this message translates to:
  /// **'Choose how to receive your receipt and any exchange slip.'**
  String get receiptDeliveryBody;

  /// No description provided for @receiptDeliveryPrint.
  ///
  /// In en, this message translates to:
  /// **'Print'**
  String get receiptDeliveryPrint;

  /// No description provided for @receiptDeliverySms.
  ///
  /// In en, this message translates to:
  /// **'Text me'**
  String get receiptDeliverySms;

  /// No description provided for @phoneEntryTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number'**
  String get phoneEntryTitle;

  /// No description provided for @phoneEntrySubtitle.
  ///
  /// In en, this message translates to:
  /// **'We\'ll text your receipt to this number.'**
  String get phoneEntrySubtitle;

  /// No description provided for @phoneEntryPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get phoneEntryPlaceholder;

  /// No description provided for @phoneEntrySend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get phoneEntrySend;

  /// No description provided for @paymentPrintingTitle.
  ///
  /// In en, this message translates to:
  /// **'Printing your documents'**
  String get paymentPrintingTitle;

  /// No description provided for @paymentPrintingBody.
  ///
  /// In en, this message translates to:
  /// **'Please take your receipt from the printer.'**
  String get paymentPrintingBody;

  /// No description provided for @paymentSendingSmsTitle.
  ///
  /// In en, this message translates to:
  /// **'Sending your receipt'**
  String get paymentSendingSmsTitle;

  /// No description provided for @paymentSendingSmsBody.
  ///
  /// In en, this message translates to:
  /// **'We\'re texting your receipt to {phone}.'**
  String paymentSendingSmsBody(String phone);

  /// No description provided for @paymentDeclinedTitle.
  ///
  /// In en, this message translates to:
  /// **'Payment declined'**
  String get paymentDeclinedTitle;

  /// No description provided for @paymentDeclinedBody.
  ///
  /// In en, this message translates to:
  /// **'The terminal could not complete the transaction. Please try again.'**
  String get paymentDeclinedBody;

  /// No description provided for @paymentRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get paymentRetry;

  /// No description provided for @deactivationRunningTitle.
  ///
  /// In en, this message translates to:
  /// **'Deactivating your items'**
  String get deactivationRunningTitle;

  /// No description provided for @deactivationRunningBody.
  ///
  /// In en, this message translates to:
  /// **'Removing the security tags — this takes just a moment. You\'ll be notified as soon as it\'s complete; please wait until then before collecting your items.'**
  String get deactivationRunningBody;

  /// No description provided for @deactivationDoNotRemove.
  ///
  /// In en, this message translates to:
  /// **'Do not take out the items yet'**
  String get deactivationDoNotRemove;

  /// No description provided for @cartLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Ready to pay?'**
  String get cartLeaveTitle;

  /// No description provided for @cartLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'Please keep all your items in the basket. Don\'t take them out until you\'re told it\'s done — after payment and tag deactivation.'**
  String get cartLeaveBody;

  /// No description provided for @cartLeaveItemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item to pay for} other{{count} items to pay for}}'**
  String cartLeaveItemsCount(int count);

  /// No description provided for @cartLeaveConfirm.
  ///
  /// In en, this message translates to:
  /// **'I understand — continue to payment'**
  String get cartLeaveConfirm;

  /// No description provided for @cartLeaveCancel.
  ///
  /// In en, this message translates to:
  /// **'Back to cart'**
  String get cartLeaveCancel;

  /// No description provided for @deactivationDoneTitle.
  ///
  /// In en, this message translates to:
  /// **'All set!'**
  String get deactivationDoneTitle;

  /// No description provided for @deactivationDoneBody.
  ///
  /// In en, this message translates to:
  /// **'Your items are deactivated. You can now take them and leave.'**
  String get deactivationDoneBody;

  /// No description provided for @deactivationDoneAction.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get deactivationDoneAction;

  /// No description provided for @deactivationPartialTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item not deactivated} other{{count} items not deactivated}}'**
  String deactivationPartialTitle(int count);

  /// No description provided for @deactivationPartialBody.
  ///
  /// In en, this message translates to:
  /// **'Make sure these items are back in the basket, then press Try again. If it still doesn\'t work, do not press Continue — their security tags are still active and will set off the alarm. Ask a staff member to deactivate them before you leave.'**
  String get deactivationPartialBody;

  /// No description provided for @deactivationFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Please see a staff member'**
  String get deactivationFailedTitle;

  /// No description provided for @deactivationFailedBody.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t deactivate the security tags. Please make sure all your items are placed back in the basket, then press Try again. If it still doesn\'t work, hand your items to a staff member to complete your purchase.'**
  String get deactivationFailedBody;

  /// No description provided for @deactivationFailedListTitle.
  ///
  /// In en, this message translates to:
  /// **'Items that couldn\'t be deactivated'**
  String get deactivationFailedListTitle;

  /// No description provided for @deactivationRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get deactivationRetry;

  /// No description provided for @deactivationContinueAnyway.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get deactivationContinueAnyway;

  /// No description provided for @detachPreparingTitle.
  ///
  /// In en, this message translates to:
  /// **'Getting the detacher ready'**
  String get detachPreparingTitle;

  /// No description provided for @detachPreparingBody.
  ///
  /// In en, this message translates to:
  /// **'One moment — then you\'ll remove the security tags from your items.'**
  String get detachPreparingBody;

  /// No description provided for @detachTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove the security tags'**
  String get detachTitle;

  /// No description provided for @detachBody.
  ///
  /// In en, this message translates to:
  /// **'Place your items on the detacher one at a time, with the tag flat on the pad. Hold each item still until its tag releases, then take the next one.'**
  String get detachBody;

  /// No description provided for @detachProgress.
  ///
  /// In en, this message translates to:
  /// **'{released} of {total} tags removed'**
  String detachProgress(int released, int total);

  /// Detach step: how many item cards are below the visible part of the list (tap to scroll).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 more item} other{{count} more items}}'**
  String detachMoreItems(int count);

  /// No description provided for @detachItemWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get detachItemWaiting;

  /// No description provided for @detachItemReleased.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get detachItemReleased;

  /// No description provided for @detachItemRetry.
  ///
  /// In en, this message translates to:
  /// **'Place it again'**
  String get detachItemRetry;

  /// No description provided for @detachUnexpected.
  ///
  /// In en, this message translates to:
  /// **'That item isn\'t on your receipt, so its tag can\'t be removed.'**
  String get detachUnexpected;

  /// Title of the popup shown when an item that is not on the receipt is placed on the hard-tag detacher.
  ///
  /// In en, this message translates to:
  /// **'This item isn\'t paid for'**
  String get detachUnexpectedTitle;

  /// Button that closes the unpaid-item popup on the detach step.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get detachUnexpectedClose;

  /// Body of the are-you-still-there warning shown when the detach step sees no activity.
  ///
  /// In en, this message translates to:
  /// **'We haven\'t detected any activity for a while. Press the button below to keep removing tags, otherwise this step will end automatically.'**
  String get detachIdleBody;

  /// Button on the detach-step idle warning that keeps the step open.
  ///
  /// In en, this message translates to:
  /// **'Keep removing tags'**
  String get detachIdleCta;

  /// No description provided for @detachFinish.
  ///
  /// In en, this message translates to:
  /// **'I\'m done'**
  String get detachFinish;

  /// No description provided for @detachFinishing.
  ///
  /// In en, this message translates to:
  /// **'Finishing up…'**
  String get detachFinishing;

  /// No description provided for @detachFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'The detacher isn\'t responding'**
  String get detachFailedTitle;

  /// No description provided for @detachFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Your payment is complete. Press Try again, or continue and ask a staff member to remove the security tags.'**
  String get detachFailedBody;

  /// No description provided for @detachRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get detachRetry;

  /// No description provided for @detachSkip.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get detachSkip;

  /// No description provided for @receiptPrintFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t print your receipt'**
  String get receiptPrintFailedTitle;

  /// No description provided for @receiptSmsFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t send your receipt'**
  String get receiptSmsFailedTitle;

  /// No description provided for @receiptFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Your payment went through. Try again, get your receipt another way, or continue without it.'**
  String get receiptFailedBody;

  /// No description provided for @receiptRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get receiptRetry;

  /// No description provided for @receiptSendSmsInstead.
  ///
  /// In en, this message translates to:
  /// **'Send by SMS'**
  String get receiptSendSmsInstead;

  /// No description provided for @receiptPrintInstead.
  ///
  /// In en, this message translates to:
  /// **'Print instead'**
  String get receiptPrintInstead;

  /// No description provided for @receiptContinueWithout.
  ///
  /// In en, this message translates to:
  /// **'Continue without receipt'**
  String get receiptContinueWithout;

  /// No description provided for @menuRestoreTags.
  ///
  /// In en, this message translates to:
  /// **'Restore tags'**
  String get menuRestoreTags;

  /// No description provided for @restoreTagsTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore tags'**
  String get restoreTagsTitle;

  /// No description provided for @restoreTagsIntro.
  ///
  /// In en, this message translates to:
  /// **'Put the detached tags in the bucket and press Start. Every tag carrying the sold mark is restored at once, so it can be put back on an item.'**
  String get restoreTagsIntro;

  /// No description provided for @restoreTagsMarkFirstWord.
  ///
  /// In en, this message translates to:
  /// **'Sold mark: first 16 bits set to FFFF'**
  String get restoreTagsMarkFirstWord;

  /// No description provided for @restoreTagsMarkFilterBit.
  ///
  /// In en, this message translates to:
  /// **'Sold mark: filter bit'**
  String get restoreTagsMarkFilterBit;

  /// No description provided for @restoreTagsReaderConnected.
  ///
  /// In en, this message translates to:
  /// **'Reader connected'**
  String get restoreTagsReaderConnected;

  /// No description provided for @restoreTagsReaderOffline.
  ///
  /// In en, this message translates to:
  /// **'The reader is not connected. Connect it in Reader settings first.'**
  String get restoreTagsReaderOffline;

  /// No description provided for @restoreTagsStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get restoreTagsStart;

  /// No description provided for @restoreTagsStartAgain.
  ///
  /// In en, this message translates to:
  /// **'Start again'**
  String get restoreTagsStartAgain;

  /// No description provided for @restoreTagsScanning.
  ///
  /// In en, this message translates to:
  /// **'Reading the tags in the bucket…'**
  String get restoreTagsScanning;

  /// No description provided for @restoreTagsRestoring.
  ///
  /// In en, this message translates to:
  /// **'Restoring {count} tags…'**
  String restoreTagsRestoring(int count);

  /// No description provided for @restoreTagsDone.
  ///
  /// In en, this message translates to:
  /// **'Done: {restored} restored, {failed} failed'**
  String restoreTagsDone(int restored, int failed);

  /// No description provided for @restoreTagsNoneFound.
  ///
  /// In en, this message translates to:
  /// **'No tags with the sold mark were found.'**
  String get restoreTagsNoneFound;

  /// No description provided for @restoreTagsRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored'**
  String get restoreTagsRestored;

  /// No description provided for @restoreTagsRead.
  ///
  /// In en, this message translates to:
  /// **'Tags read'**
  String get restoreTagsRead;

  /// No description provided for @restoreTagsFailed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed: {error}'**
  String restoreTagsFailed(String error);

  /// No description provided for @restoreTagsItemPending.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get restoreTagsItemPending;

  /// No description provided for @restoreTagsItemRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored'**
  String get restoreTagsItemRestored;

  /// No description provided for @restoreTagsItemFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get restoreTagsItemFailed;

  /// No description provided for @restoreTagsBefore.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get restoreTagsBefore;

  /// No description provided for @restoreTagsAfter.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get restoreTagsAfter;

  /// No description provided for @thankYouTitle.
  ///
  /// In en, this message translates to:
  /// **'Thank you!'**
  String get thankYouTitle;

  /// No description provided for @thankYouTakeItems.
  ///
  /// In en, this message translates to:
  /// **'All done — you can now take your items from the basket.'**
  String get thankYouTakeItems;

  /// No description provided for @thankYouFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get thankYouFinish;

  /// No description provided for @thankYouBody.
  ///
  /// In en, this message translates to:
  /// **'We hope to see you again soon.'**
  String get thankYouBody;

  /// No description provided for @thankYouAutoClose.
  ///
  /// In en, this message translates to:
  /// **'{seconds, plural, =0{Closing…} =1{Closing in 1 second…} other{Closing in {seconds} seconds…}}'**
  String thankYouAutoClose(int seconds);

  /// No description provided for @itemsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item} other{{count} items}}'**
  String itemsCount(int count);

  /// No description provided for @loginTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get loginTitle;

  /// No description provided for @loginSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Authorized staff access only'**
  String get loginSubtitle;

  /// No description provided for @loginEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get loginEmail;

  /// No description provided for @loginPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get loginPassword;

  /// No description provided for @loginSignIn.
  ///
  /// In en, this message translates to:
  /// **'SIGN IN'**
  String get loginSignIn;

  /// No description provided for @loginSigningIn.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get loginSigningIn;

  /// No description provided for @loginEmailRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter your email'**
  String get loginEmailRequired;

  /// No description provided for @loginPasswordRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter your password'**
  String get loginPasswordRequired;

  /// No description provided for @loginLoadingKiosk.
  ///
  /// In en, this message translates to:
  /// **'Loading kiosk…'**
  String get loginLoadingKiosk;

  /// No description provided for @kioskNotDefinedTitle.
  ///
  /// In en, this message translates to:
  /// **'Kiosk not available'**
  String get kioskNotDefinedTitle;

  /// No description provided for @kioskNotDefinedBody.
  ///
  /// In en, this message translates to:
  /// **'The kiosk app is not available for this user. Please contact your IT administrator.'**
  String get kioskNotDefinedBody;

  /// No description provided for @kioskUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server'**
  String get kioskUnavailableTitle;

  /// No description provided for @kioskUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load this kiosk\'s configuration. Please check the network and try again.'**
  String get kioskUnavailableBody;

  /// No description provided for @kioskServerErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Kiosk unavailable'**
  String get kioskServerErrorTitle;

  /// No description provided for @kioskServerErrorBody.
  ///
  /// In en, this message translates to:
  /// **'The server couldn\'t load this kiosk\'s configuration. Please try again or contact your IT administrator.'**
  String get kioskServerErrorBody;

  /// No description provided for @kioskNotDefinedClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get kioskNotDefinedClose;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get logout;

  /// No description provided for @logoutConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Sign out?'**
  String get logoutConfirmTitle;

  /// No description provided for @logoutConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'You will need to sign in again to use the kiosk.'**
  String get logoutConfirmBody;

  /// No description provided for @logoutConfirm.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get logoutConfirm;

  /// No description provided for @menu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menu;

  /// No description provided for @menuTitle.
  ///
  /// In en, this message translates to:
  /// **'Kiosk Menu'**
  String get menuTitle;

  /// No description provided for @menuCatalog.
  ///
  /// In en, this message translates to:
  /// **'Catalog'**
  String get menuCatalog;

  /// No description provided for @menuReaderSettings.
  ///
  /// In en, this message translates to:
  /// **'Reader Settings'**
  String get menuReaderSettings;

  /// No description provided for @menuPrinterSettings.
  ///
  /// In en, this message translates to:
  /// **'Printer Setup'**
  String get menuPrinterSettings;

  /// No description provided for @menuPaymentTerminal.
  ///
  /// In en, this message translates to:
  /// **'Payment Terminal'**
  String get menuPaymentTerminal;

  /// No description provided for @printerStatusReady.
  ///
  /// In en, this message translates to:
  /// **'Printer ready'**
  String get printerStatusReady;

  /// No description provided for @printerStatusPrinting.
  ///
  /// In en, this message translates to:
  /// **'Printing…'**
  String get printerStatusPrinting;

  /// No description provided for @printerStatusUnconfigured.
  ///
  /// In en, this message translates to:
  /// **'Printer not configured'**
  String get printerStatusUnconfigured;

  /// No description provided for @printerStatusError.
  ///
  /// In en, this message translates to:
  /// **'Printer error'**
  String get printerStatusError;

  /// No description provided for @printerStatusAttention.
  ///
  /// In en, this message translates to:
  /// **'Printer needs attention'**
  String get printerStatusAttention;

  /// No description provided for @terminalStatusLoading.
  ///
  /// In en, this message translates to:
  /// **'Payment terminal: loading'**
  String get terminalStatusLoading;

  /// No description provided for @terminalStatusOff.
  ///
  /// In en, this message translates to:
  /// **'Card payment is turned off'**
  String get terminalStatusOff;

  /// No description provided for @terminalStatusNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Payment terminal not set up — pair it in the staff menu'**
  String get terminalStatusNotSetUp;

  /// No description provided for @terminalStatusUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Payment terminal not supported'**
  String get terminalStatusUnsupported;

  /// No description provided for @terminalStatusChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking the payment terminal…'**
  String get terminalStatusChecking;

  /// No description provided for @terminalStatusOnline.
  ///
  /// In en, this message translates to:
  /// **'Payment terminal ready'**
  String get terminalStatusOnline;

  /// No description provided for @terminalStatusOffline.
  ///
  /// In en, this message translates to:
  /// **'Payment terminal not responding'**
  String get terminalStatusOffline;

  /// No description provided for @menuPreferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get menuPreferences;

  /// No description provided for @menuTransactions.
  ///
  /// In en, this message translates to:
  /// **'Transactions'**
  String get menuTransactions;

  /// No description provided for @menuDeviceInfo.
  ///
  /// In en, this message translates to:
  /// **'Device info'**
  String get menuDeviceInfo;

  /// No description provided for @deviceInfoDevice.
  ///
  /// In en, this message translates to:
  /// **'Device'**
  String get deviceInfoDevice;

  /// Device info: the installed kiosk app version, e.g. 1.4.0 (12)
  ///
  /// In en, this message translates to:
  /// **'App version'**
  String get deviceInfoAppVersion;

  /// Device info: the build identifier (environment, build time, git commit)
  ///
  /// In en, this message translates to:
  /// **'Build'**
  String get deviceInfoBuild;

  /// No description provided for @deviceInfoAndroid.
  ///
  /// In en, this message translates to:
  /// **'Android'**
  String get deviceInfoAndroid;

  /// Android version row: version name and API level.
  ///
  /// In en, this message translates to:
  /// **'{release} (API {sdk})'**
  String deviceInfoAndroidVersion(String release, String sdk);

  /// No description provided for @deviceInfoScreen.
  ///
  /// In en, this message translates to:
  /// **'Screen'**
  String get deviceInfoScreen;

  /// No description provided for @deviceInfoAnimations.
  ///
  /// In en, this message translates to:
  /// **'Animations'**
  String get deviceInfoAnimations;

  /// No description provided for @deviceInfoAnimationsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get deviceInfoAnimationsOn;

  /// No description provided for @deviceInfoAnimationsOff.
  ///
  /// In en, this message translates to:
  /// **'Off (system setting)'**
  String get deviceInfoAnimationsOff;

  /// No description provided for @deviceInfoClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get deviceInfoClose;

  /// No description provided for @graphics.
  ///
  /// In en, this message translates to:
  /// **'Graphics'**
  String get graphics;

  /// No description provided for @graphicsGpu.
  ///
  /// In en, this message translates to:
  /// **'GPU'**
  String get graphicsGpu;

  /// No description provided for @graphicsRenderingEngine.
  ///
  /// In en, this message translates to:
  /// **'Rendering engine'**
  String get graphicsRenderingEngine;

  /// The rendering engine Flutter selected automatically, e.g. 'OpenGL ES · automatic'.
  ///
  /// In en, this message translates to:
  /// **'{engine} · automatic'**
  String graphicsEngineAutomatic(String engine);

  /// A rendering engine the device supports, with its version.
  ///
  /// In en, this message translates to:
  /// **'Supported · {version}'**
  String graphicsSupported(String version);

  /// No description provided for @graphicsNotSupported.
  ///
  /// In en, this message translates to:
  /// **'Not supported'**
  String get graphicsNotSupported;

  /// No description provided for @graphicsUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get graphicsUnknown;

  /// No description provided for @graphicsVulkanRejected.
  ///
  /// In en, this message translates to:
  /// **'This device supports Vulkan, but Flutter didn\'t accept this GPU\'s Vulkan driver and selected OpenGL ES automatically.'**
  String get graphicsVulkanRejected;

  /// No description provided for @preferencesTitle.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get preferencesTitle;

  /// No description provided for @preferencesLanguageSection.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get preferencesLanguageSection;

  /// No description provided for @preferencesDefaultLanguage.
  ///
  /// In en, this message translates to:
  /// **'Default language'**
  String get preferencesDefaultLanguage;

  /// No description provided for @preferencesDefaultLanguageHelp.
  ///
  /// In en, this message translates to:
  /// **'The language the kiosk starts in on every restart. A shopper\'s on-screen language switch lasts only until the next restart.'**
  String get preferencesDefaultLanguageHelp;

  /// No description provided for @preferencesLanguageEnglish.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get preferencesLanguageEnglish;

  /// No description provided for @preferencesLanguageHebrew.
  ///
  /// In en, this message translates to:
  /// **'Hebrew'**
  String get preferencesLanguageHebrew;

  /// No description provided for @preferencesLanguageArabic.
  ///
  /// In en, this message translates to:
  /// **'Arabic'**
  String get preferencesLanguageArabic;

  /// No description provided for @preferencesLanguageRussian.
  ///
  /// In en, this message translates to:
  /// **'Russian'**
  String get preferencesLanguageRussian;

  /// No description provided for @preferencesApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get preferencesApply;

  /// No description provided for @preferencesApplied.
  ///
  /// In en, this message translates to:
  /// **'Language applied for this session (resets on restart)'**
  String get preferencesApplied;

  /// No description provided for @preferencesAppearanceSection.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get preferencesAppearanceSection;

  /// No description provided for @appearancePrimaryColorHelp.
  ///
  /// In en, this message translates to:
  /// **'The primary color of buttons, prices and highlights. Applies right away and is kept on this device.'**
  String get appearancePrimaryColorHelp;

  /// No description provided for @appearanceColorBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get appearanceColorBlue;

  /// No description provided for @appearanceColorBlack.
  ///
  /// In en, this message translates to:
  /// **'Black'**
  String get appearanceColorBlack;

  /// No description provided for @catalogTitle.
  ///
  /// In en, this message translates to:
  /// **'Catalog'**
  String get catalogTitle;

  /// No description provided for @catalogLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading products…'**
  String get catalogLoading;

  /// No description provided for @catalogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No products in the catalog yet'**
  String get catalogEmpty;

  /// No description provided for @catalogSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search by name or barcode'**
  String get catalogSearchHint;

  /// No description provided for @catalogNoResults.
  ///
  /// In en, this message translates to:
  /// **'No products match your search'**
  String get catalogNoResults;

  /// No description provided for @catalogSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing catalog…'**
  String get catalogSyncing;

  /// Shown to a shopper who taps Start while the kiosk is importing a new catalog.
  ///
  /// In en, this message translates to:
  /// **'Updating products'**
  String get catalogUpdateWaitTitle;

  /// No description provided for @catalogUpdateWaitBody.
  ///
  /// In en, this message translates to:
  /// **'The product list is being updated.\nThis takes a moment — please wait.'**
  String get catalogUpdateWaitBody;

  /// No description provided for @catalogRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get catalogRetry;

  /// No description provided for @catalogInfo.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get catalogInfo;

  /// No description provided for @catalogSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Catalog Sync'**
  String get catalogSyncTitle;

  /// No description provided for @catalogStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get catalogStatus;

  /// No description provided for @catalogLastSync.
  ///
  /// In en, this message translates to:
  /// **'Last Sync'**
  String get catalogLastSync;

  /// No description provided for @catalogServerUpdated.
  ///
  /// In en, this message translates to:
  /// **'Server Updated'**
  String get catalogServerUpdated;

  /// No description provided for @catalogHoursFromSync.
  ///
  /// In en, this message translates to:
  /// **'Since Last Sync'**
  String get catalogHoursFromSync;

  /// No description provided for @catalogItemsLabel.
  ///
  /// In en, this message translates to:
  /// **'Catalog Items'**
  String get catalogItemsLabel;

  /// No description provided for @catalogValidity.
  ///
  /// In en, this message translates to:
  /// **'Validity'**
  String get catalogValidity;

  /// No description provided for @catalogValidityNeverExpires.
  ///
  /// In en, this message translates to:
  /// **'Never expires'**
  String get catalogValidityNeverExpires;

  /// No description provided for @catalogValidityDays.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{1 day} other{{days} days}}'**
  String catalogValidityDays(int days);

  /// No description provided for @catalogNever.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get catalogNever;

  /// No description provided for @catalogJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get catalogJustNow;

  /// No description provided for @catalogStatusSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get catalogStatusSyncing;

  /// No description provided for @catalogStatusInitializing.
  ///
  /// In en, this message translates to:
  /// **'Loading catalog status…'**
  String get catalogStatusInitializing;

  /// No description provided for @catalogStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Sync failed'**
  String get catalogStatusFailed;

  /// No description provided for @catalogStatusUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Update available'**
  String get catalogStatusUpdateAvailable;

  /// No description provided for @catalogStatusUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get catalogStatusUpToDate;

  /// No description provided for @catalogStatusNoUpdate.
  ///
  /// In en, this message translates to:
  /// **'No update available'**
  String get catalogStatusNoUpdate;

  /// No description provided for @catalogProgress.
  ///
  /// In en, this message translates to:
  /// **'Progress'**
  String get catalogProgress;

  /// No description provided for @catalogPressSyncToStart.
  ///
  /// In en, this message translates to:
  /// **'Press Sync to start'**
  String get catalogPressSyncToStart;

  /// No description provided for @catalogNoNewData.
  ///
  /// In en, this message translates to:
  /// **'No new catalog available'**
  String get catalogNoNewData;

  /// No description provided for @catalogSyncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync Now'**
  String get catalogSyncNow;

  /// No description provided for @catalogRetrySync.
  ///
  /// In en, this message translates to:
  /// **'Retry Sync'**
  String get catalogRetrySync;

  /// No description provided for @catalogCheckForUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get catalogCheckForUpdates;

  /// No description provided for @catalogNotAvailable.
  ///
  /// In en, this message translates to:
  /// **'No catalog available for this group'**
  String get catalogNotAvailable;

  /// No description provided for @catalogItemDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get catalogItemDescription;

  /// No description provided for @catalogItemIdentifiers.
  ///
  /// In en, this message translates to:
  /// **'Identifiers'**
  String get catalogItemIdentifiers;

  /// No description provided for @catalogItemAttributes.
  ///
  /// In en, this message translates to:
  /// **'Attributes'**
  String get catalogItemAttributes;

  /// No description provided for @catalogItemBarcode.
  ///
  /// In en, this message translates to:
  /// **'Barcode'**
  String get catalogItemBarcode;

  /// Label of an additional barcode row in the catalog item details (2, 3, 4…).
  ///
  /// In en, this message translates to:
  /// **'Barcode {index}'**
  String catalogItemExtraBarcode(int index);

  /// No description provided for @catalogItemModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get catalogItemModel;

  /// No description provided for @catalogItemModelName.
  ///
  /// In en, this message translates to:
  /// **'Model name'**
  String get catalogItemModelName;

  /// No description provided for @catalogItemCatalogId.
  ///
  /// In en, this message translates to:
  /// **'Catalog ID'**
  String get catalogItemCatalogId;

  /// No description provided for @catalogItemLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated'**
  String get catalogItemLastUpdated;

  /// No description provided for @catalogItemClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get catalogItemClose;

  /// No description provided for @catalogAttrBrand.
  ///
  /// In en, this message translates to:
  /// **'Brand'**
  String get catalogAttrBrand;

  /// No description provided for @catalogAttrCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get catalogAttrCategory;

  /// No description provided for @catalogAttrSubCategory.
  ///
  /// In en, this message translates to:
  /// **'Subcategory'**
  String get catalogAttrSubCategory;

  /// No description provided for @catalogAttrGender.
  ///
  /// In en, this message translates to:
  /// **'Gender'**
  String get catalogAttrGender;

  /// No description provided for @catalogAttrSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get catalogAttrSize;

  /// No description provided for @catalogAttrColor.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get catalogAttrColor;

  /// No description provided for @catalogAttrSeason.
  ///
  /// In en, this message translates to:
  /// **'Season'**
  String get catalogAttrSeason;

  /// No description provided for @memberLookupTitle.
  ///
  /// In en, this message translates to:
  /// **'Are you a club member?'**
  String get memberLookupTitle;

  /// No description provided for @memberLookupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number or member ID to enjoy your benefits — or skip and continue as a guest.'**
  String get memberLookupSubtitle;

  /// Member lookup subtitle when opened from the cart (no skip option: closing the dialog is the skip).
  ///
  /// In en, this message translates to:
  /// **'Enter your phone number or member ID to get your member discount.'**
  String get memberLookupSubtitleInCart;

  /// Title of the cart / pay-confirmation card that invites a shopper to add their club membership.
  ///
  /// In en, this message translates to:
  /// **'Club member?'**
  String get memberOfferTitle;

  /// Body of the club-membership invitation card.
  ///
  /// In en, this message translates to:
  /// **'Add your phone number to get your member discount'**
  String get memberOfferBody;

  /// Button cue on the club-membership invitation card.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get memberOfferAction;

  /// No description provided for @memberInputPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Phone number'**
  String get memberInputPlaceholder;

  /// No description provided for @memberSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get memberSkip;

  /// No description provided for @memberNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get memberNext;

  /// No description provided for @memberLooking.
  ///
  /// In en, this message translates to:
  /// **'Checking your membership…'**
  String get memberLooking;

  /// No description provided for @memberNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t find that member'**
  String get memberNotFoundTitle;

  /// No description provided for @memberNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'No club member matched “{query}”. Please double-check the number, or continue as a guest.'**
  String memberNotFoundBody(String query);

  /// No description provided for @memberRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get memberRetry;

  /// No description provided for @memberNotFoundContinuePhone.
  ///
  /// In en, this message translates to:
  /// **'Continue with this number'**
  String get memberNotFoundContinuePhone;

  /// No description provided for @memberNotFoundContinueGuest.
  ///
  /// In en, this message translates to:
  /// **'Continue without a number'**
  String get memberNotFoundContinueGuest;

  /// No description provided for @smsConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Send receipt by SMS'**
  String get smsConfirmTitle;

  /// No description provided for @smsConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'We\'ll text your receipt to {phone}.'**
  String smsConfirmBody(String phone);

  /// No description provided for @smsConfirmSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get smsConfirmSend;

  /// No description provided for @smsConfirmDifferent.
  ///
  /// In en, this message translates to:
  /// **'Use a different number'**
  String get smsConfirmDifferent;

  /// No description provided for @memberAttachedTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome back, {name}!'**
  String memberAttachedTitle(String name);

  /// No description provided for @memberAttachedBody.
  ///
  /// In en, this message translates to:
  /// **'Your membership has been attached to this session.'**
  String get memberAttachedBody;

  /// No description provided for @memberContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get memberContinue;

  /// No description provided for @memberWelcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome, {name}'**
  String memberWelcome(String name);

  /// No description provided for @memberTierLabel.
  ///
  /// In en, this message translates to:
  /// **'{tier} member'**
  String memberTierLabel(String tier);

  /// No description provided for @memberTierGold.
  ///
  /// In en, this message translates to:
  /// **'Gold'**
  String get memberTierGold;

  /// No description provided for @memberTierSilver.
  ///
  /// In en, this message translates to:
  /// **'Silver'**
  String get memberTierSilver;

  /// No description provided for @memberTierPlatinum.
  ///
  /// In en, this message translates to:
  /// **'Platinum'**
  String get memberTierPlatinum;

  /// No description provided for @memberTierStandard.
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get memberTierStandard;

  /// No description provided for @memberBenefitDiscountLabel.
  ///
  /// In en, this message translates to:
  /// **'{percent}% discount'**
  String memberBenefitDiscountLabel(String percent);

  /// No description provided for @memberBenefitDiscountDescription.
  ///
  /// In en, this message translates to:
  /// **'Applied automatically to every item'**
  String get memberBenefitDiscountDescription;

  /// No description provided for @memberDiscountLineLabel.
  ///
  /// In en, this message translates to:
  /// **'Member discount ({percent}%)'**
  String memberDiscountLineLabel(String percent);

  /// No description provided for @memberDiscountShort.
  ///
  /// In en, this message translates to:
  /// **'Member discount'**
  String get memberDiscountShort;

  /// No description provided for @saleDiscountShort.
  ///
  /// In en, this message translates to:
  /// **'Sale discount'**
  String get saleDiscountShort;

  /// No description provided for @memberBenefitFreeAlterationsLabel.
  ///
  /// In en, this message translates to:
  /// **'Free alterations'**
  String get memberBenefitFreeAlterationsLabel;

  /// No description provided for @memberBenefitFreeAlterationsDescription.
  ///
  /// In en, this message translates to:
  /// **'On every full-price piece'**
  String get memberBenefitFreeAlterationsDescription;

  /// No description provided for @memberBenefitBirthdayGiftLabel.
  ///
  /// In en, this message translates to:
  /// **'Birthday gift'**
  String get memberBenefitBirthdayGiftLabel;

  /// No description provided for @memberBenefitBirthdayGiftDescription.
  ///
  /// In en, this message translates to:
  /// **'A surprise during your birthday month'**
  String get memberBenefitBirthdayGiftDescription;

  /// No description provided for @memberBenefitEarlyAccessLabel.
  ///
  /// In en, this message translates to:
  /// **'Early access'**
  String get memberBenefitEarlyAccessLabel;

  /// No description provided for @memberBenefitEarlyAccessDescription.
  ///
  /// In en, this message translates to:
  /// **'New collections 24h before public release'**
  String get memberBenefitEarlyAccessDescription;

  /// No description provided for @idleWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'Are you still there?'**
  String get idleWarningTitle;

  /// No description provided for @idleWarningBody.
  ///
  /// In en, this message translates to:
  /// **'We haven\'t detected any activity for a while. Press the button below to continue shopping, otherwise the session will end automatically.'**
  String get idleWarningBody;

  /// No description provided for @idleWarningCta.
  ///
  /// In en, this message translates to:
  /// **'Continue shopping'**
  String get idleWarningCta;

  /// No description provided for @bagTileTitle.
  ///
  /// In en, this message translates to:
  /// **'Need a bag?'**
  String get bagTileTitle;

  /// No description provided for @bagTileAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get bagTileAdd;

  /// No description provided for @bagTileEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get bagTileEdit;

  /// No description provided for @bagTileFromPrice.
  ///
  /// In en, this message translates to:
  /// **'From {amount}'**
  String bagTileFromPrice(String amount);

  /// No description provided for @bagTileEach.
  ///
  /// In en, this message translates to:
  /// **'{amount} each'**
  String bagTileEach(String amount);

  /// No description provided for @bagTileDecrease.
  ///
  /// In en, this message translates to:
  /// **'Remove one bag'**
  String get bagTileDecrease;

  /// No description provided for @bagTileIncrease.
  ///
  /// In en, this message translates to:
  /// **'Add one bag'**
  String get bagTileIncrease;

  /// No description provided for @bagPickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a bag'**
  String get bagPickerTitle;

  /// No description provided for @bagPickerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add as many as you like — tap the + and − buttons.'**
  String get bagPickerSubtitle;

  /// No description provided for @bagPickerDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get bagPickerDone;

  /// No description provided for @bagPickerClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get bagPickerClose;

  /// No description provided for @erpPreflightTitle.
  ///
  /// In en, this message translates to:
  /// **'Let\'s get a staff member'**
  String get erpPreflightTitle;

  /// No description provided for @erpPreflightBody.
  ///
  /// In en, this message translates to:
  /// **'These items can\'t be checked out at this kiosk yet. You haven\'t been charged — please ask a staff member for help.'**
  String get erpPreflightBody;

  /// No description provided for @erpPreflightDismiss.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get erpPreflightDismiss;

  /// No description provided for @menuClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get menuClose;

  /// No description provided for @menuKioskGroup.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get menuKioskGroup;

  /// No description provided for @menuKioskId.
  ///
  /// In en, this message translates to:
  /// **'Kiosk ID'**
  String get menuKioskId;

  /// No description provided for @menuSignedInAs.
  ///
  /// In en, this message translates to:
  /// **'Signed in as'**
  String get menuSignedInAs;

  /// No description provided for @menuNoLocation.
  ///
  /// In en, this message translates to:
  /// **'No location assigned'**
  String get menuNoLocation;

  /// No description provided for @menuNotAssigned.
  ///
  /// In en, this message translates to:
  /// **'Not assigned'**
  String get menuNotAssigned;

  /// No description provided for @menuSectionOperations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get menuSectionOperations;

  /// No description provided for @menuSectionSetup.
  ///
  /// In en, this message translates to:
  /// **'Setup'**
  String get menuSectionSetup;

  /// No description provided for @menuCatalogHint.
  ///
  /// In en, this message translates to:
  /// **'Browse products and sync the catalog'**
  String get menuCatalogHint;

  /// No description provided for @menuTransactionsHint.
  ///
  /// In en, this message translates to:
  /// **'Sales history and receipts'**
  String get menuTransactionsHint;

  /// No description provided for @menuRestoreTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Make detached tags reusable'**
  String get menuRestoreTagsHint;

  /// No description provided for @menuReaderSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'RFID reader, antennas and power'**
  String get menuReaderSettingsHint;

  /// No description provided for @menuPrinterSettingsHint.
  ///
  /// In en, this message translates to:
  /// **'Receipt printer connection'**
  String get menuPrinterSettingsHint;

  /// No description provided for @menuPaymentTerminalHint.
  ///
  /// In en, this message translates to:
  /// **'Card terminal pairing and status'**
  String get menuPaymentTerminalHint;

  /// No description provided for @menuPreferencesHint.
  ///
  /// In en, this message translates to:
  /// **'Language and appearance'**
  String get menuPreferencesHint;

  /// No description provided for @menuDeviceInfoHint.
  ///
  /// In en, this message translates to:
  /// **'Hardware, screen and graphics'**
  String get menuDeviceInfoHint;

  /// No description provided for @paymentVerifyingTitle.
  ///
  /// In en, this message translates to:
  /// **'Checking your payment'**
  String get paymentVerifyingTitle;

  /// No description provided for @paymentVerifyingBody.
  ///
  /// In en, this message translates to:
  /// **'The card terminal didn\'t confirm the payment. We\'re checking with it now — please wait and don\'t pay again.'**
  String get paymentVerifyingBody;

  /// No description provided for @paymentNeedsAttentionTitle.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confirm your payment'**
  String get paymentNeedsAttentionTitle;

  /// No description provided for @paymentNeedsAttentionBody.
  ///
  /// In en, this message translates to:
  /// **'Please don\'t pay again. A staff member will check the card terminal and help you finish.'**
  String get paymentNeedsAttentionBody;

  /// No description provided for @paymentNeedsAttentionReference.
  ///
  /// In en, this message translates to:
  /// **'Reference: {reference}'**
  String paymentNeedsAttentionReference(String reference);

  /// No description provided for @paymentNeedsAttentionDismiss.
  ///
  /// In en, this message translates to:
  /// **'OK, I\'ll ask a staff member'**
  String get paymentNeedsAttentionDismiss;

  /// Checkout: no tender can be offered (no payment terminal configured and no other tender).
  ///
  /// In en, this message translates to:
  /// **'Payment is unavailable at this kiosk'**
  String get paymentUnavailableTitle;

  /// No description provided for @paymentUnavailableBody.
  ///
  /// In en, this message translates to:
  /// **'Please ask a staff member for help.'**
  String get paymentUnavailableBody;

  /// No description provided for @menuDeactivateTags.
  ///
  /// In en, this message translates to:
  /// **'Deactivate tags'**
  String get menuDeactivateTags;

  /// No description provided for @menuDeactivateTagsHint.
  ///
  /// In en, this message translates to:
  /// **'Mark tags as sold, all at once'**
  String get menuDeactivateTagsHint;

  /// No description provided for @deactivateTagsTitle.
  ///
  /// In en, this message translates to:
  /// **'Deactivate tags'**
  String get deactivateTagsTitle;

  /// No description provided for @deactivateTagsIntro.
  ///
  /// In en, this message translates to:
  /// **'Put the tags in the bucket and press Start. Every tag without the sold mark gets it at once, marking it as sold. Restore tags undoes it.'**
  String get deactivateTagsIntro;

  /// No description provided for @deactivateTagsDeactivating.
  ///
  /// In en, this message translates to:
  /// **'Deactivating {count} tags…'**
  String deactivateTagsDeactivating(int count);

  /// No description provided for @deactivateTagsDone.
  ///
  /// In en, this message translates to:
  /// **'Done: {deactivated} deactivated, {failed} failed'**
  String deactivateTagsDone(int deactivated, int failed);

  /// No description provided for @deactivateTagsNoneFound.
  ///
  /// In en, this message translates to:
  /// **'No tags to deactivate were found.'**
  String get deactivateTagsNoneFound;

  /// No description provided for @deactivateTagsDeactivated.
  ///
  /// In en, this message translates to:
  /// **'Deactivated'**
  String get deactivateTagsDeactivated;

  /// No description provided for @deactivateTagsFailed.
  ///
  /// In en, this message translates to:
  /// **'Deactivation failed: {error}'**
  String deactivateTagsFailed(String error);

  /// No description provided for @restoreTagsReaderNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Reader not connected'**
  String get restoreTagsReaderNotConnected;

  /// No description provided for @restoreTagsUnknownItem.
  ///
  /// In en, this message translates to:
  /// **'Not in the catalog'**
  String get restoreTagsUnknownItem;

  /// No description provided for @deactivateTagsAlreadyDeactivated.
  ///
  /// In en, this message translates to:
  /// **'Already deactivated'**
  String get deactivateTagsAlreadyDeactivated;

  /// No description provided for @deactivateTagsCannotDeactivate.
  ///
  /// In en, this message translates to:
  /// **'Can\'t be deactivated'**
  String get deactivateTagsCannotDeactivate;

  /// Payment-count picker shown before the card terminal: title
  ///
  /// In en, this message translates to:
  /// **'How many payments?'**
  String get paymentPlanTitle;

  /// No description provided for @paymentPlanFreeSection.
  ///
  /// In en, this message translates to:
  /// **'No interest'**
  String get paymentPlanFreeSection;

  /// No description provided for @paymentPlanContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue to payment'**
  String get paymentPlanContinue;

  /// On the terminal screen: the chosen interest-free split
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 payment} other{{count} payments, no interest}}'**
  String paymentPlanInstallmentsSummary(int count);

  /// On the terminal screen: the chosen credit split
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 payment} other{{count} credit payments}}'**
  String paymentPlanCreditSummary(int count);

  /// Payment-count stepper: the word under the number
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{payment} other{payments}}'**
  String paymentPlanCountLabel(int count);

  /// Payment-count stepper: tag for credit payments (the card company splits them, with interest)
  ///
  /// In en, this message translates to:
  /// **'Credit · card company interest'**
  String get paymentPlanCreditTag;

  /// No description provided for @paymentPlanOnePayment.
  ///
  /// In en, this message translates to:
  /// **'One payment'**
  String get paymentPlanOnePayment;

  /// No description provided for @paymentPlanFewer.
  ///
  /// In en, this message translates to:
  /// **'Fewer payments'**
  String get paymentPlanFewer;

  /// No description provided for @paymentPlanMore.
  ///
  /// In en, this message translates to:
  /// **'More payments'**
  String get paymentPlanMore;

  /// Payment-count dialog: the label over the total
  ///
  /// In en, this message translates to:
  /// **'Total to pay'**
  String get paymentPlanAmountLabel;

  /// Label over the first interest-free payment (it takes the odd agorot)
  ///
  /// In en, this message translates to:
  /// **'First payment'**
  String get paymentPlanFirstLabel;

  /// Label over the amount of each payment after the first (interest-free)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Then 1 payment of} other{Then {count} payments of}}'**
  String paymentPlanRestLabel(int count);

  /// Label over the amount of each payment, when all are equal (interest-free)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 payment of} other{{count} payments of}}'**
  String paymentPlanEqualLabel(int count);

  /// Label over the estimated amount of each credit payment
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 payment of about} other{{count} payments of about}}'**
  String paymentPlanCreditLabel(int count);

  /// Under a credit payment amount: the card company adds interest
  ///
  /// In en, this message translates to:
  /// **'+ the card company\'s interest'**
  String get paymentPlanInterestNote;

  /// Payment-count dialog subtitle while one payment or an interest-free split is selected: the most interest-free payments offered
  ///
  /// In en, this message translates to:
  /// **'Up to {count} payments without interest'**
  String paymentPlanFreeUpTo(int count);

  /// No description provided for @txnNoticeOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline — showing the sales saved on this kiosk.'**
  String get txnNoticeOffline;

  /// No description provided for @txnNoticeRefused.
  ///
  /// In en, this message translates to:
  /// **'The server refused this kiosk\'s login — showing the sales saved on this kiosk.'**
  String get txnNoticeRefused;

  /// No description provided for @txnNoticeUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server — showing the sales saved on this kiosk.'**
  String get txnNoticeUnreachable;

  /// No description provided for @txnNoticeKioskOnly.
  ///
  /// In en, this message translates to:
  /// **'Showing the records saved on this kiosk only.'**
  String get txnNoticeKioskOnly;

  /// Staff transactions screen: records only the kiosk holds that need action (unsent sales, payments awaiting staff review).
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 record on this kiosk only — not sent yet or waiting for staff.} other{{count} records on this kiosk only — not sent yet or waiting for staff.}}'**
  String txnNoticeNeedsAction(int count);

  /// Staff transactions screen: declined/failed/voided payment attempts, never sent, deleted after {days} days.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unsuccessful payment attempt is kept on this kiosk for {days} days.} other{{count} unsuccessful payment attempts are kept on this kiosk for {days} days.}}'**
  String txnNoticeAttempts(int count, int days);

  /// No description provided for @txnNoticeShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get txnNoticeShow;

  /// No description provided for @txnNoticeAllSales.
  ///
  /// In en, this message translates to:
  /// **'All sales'**
  String get txnNoticeAllSales;

  /// No description provided for @txnNoticeRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get txnNoticeRetry;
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
      <String>['ar', 'en', 'he', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'en':
      return AppLocalizationsEn();
    case 'he':
      return AppLocalizationsHe();
    case 'ru':
      return AppLocalizationsRu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
