import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/gift_card_program.dart';
import 'payment_logo.dart';
import '../../../core/widgets/button_label.dart';

/// Tells the shopper that paying with [program] at this kiosk is coming soon.
/// Gift-card redemption isn't implemented yet, so the tile only shows this —
/// nothing is charged.
Future<void> showGiftCardSoonDialog(
  BuildContext context, {
  required GiftCardProgram program,
}) async {
  HapticFeedback.selectionClick();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => _GiftCardSoonDialog(program: program),
  );
}

class _GiftCardSoonDialog extends StatelessWidget {
  const _GiftCardSoonDialog({required this.program});

  final GiftCardProgram program;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceXL),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
      ),
      backgroundColor: scheme.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceXL,
            KioskTokens.spaceL,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: PaymentLogo(
                  asset: program.logoAsset,
                  semanticLabel: program.brandName,
                  width: 200,
                  height: 96,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Text(
                l10n.giftCardSoonTitle(program.brandName),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceM),
              Text(
                l10n.giftCardSoonBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXL),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(foregroundColor: Colors.white),
                child: ButtonLabel(
                  l10n.giftCardSoonDismiss.toUpperCase(),
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
