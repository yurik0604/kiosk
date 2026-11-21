import 'package:flutter/material.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../transaction/domain/transaction_enums.dart';

enum PaymentMethod {
  creditCard,
  giftCard;

  String label(AppLocalizations l10n) => switch (this) {
    PaymentMethod.creditCard => l10n.paymentMethodCreditCard,
    PaymentMethod.giftCard => l10n.paymentMethodGiftCard,
  };

  String subtitle(AppLocalizations l10n) => switch (this) {
    PaymentMethod.creditCard => l10n.paymentMethodCreditCardSubtitle,
    PaymentMethod.giftCard => l10n.paymentMethodGiftCardSubtitle,
  };

  /// The transaction module's (persisted) counterpart of this method.
  TxnPaymentMethod get txnMethod => switch (this) {
    PaymentMethod.creditCard => TxnPaymentMethod.creditCard,
    PaymentMethod.giftCard => TxnPaymentMethod.giftCard,
  };

  IconData get icon => switch (this) {
    PaymentMethod.creditCard => Icons.credit_card_rounded,
    PaymentMethod.giftCard => Icons.card_giftcard_rounded,
  };
}
