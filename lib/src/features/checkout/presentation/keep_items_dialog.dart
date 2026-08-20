import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';

/// A one-time "keep your items in place" reminder shown when the payment screen
/// opens. It tells the shopper not to remove any items until instructed —
/// because tags are only deactivated AFTER payment, and removing an item early
/// means its tag can't be deactivated (and will alarm at the exit).
///
/// Blocking + not barrier-dismissible: the shopper must acknowledge with the
/// single button so the message isn't tapped away by accident.
Future<void> showKeepItemsDialog(BuildContext context) async {
  HapticFeedback.mediumImpact();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => const _KeepItemsDialog(),
  );
}

class _KeepItemsDialog extends StatelessWidget {
  const _KeepItemsDialog();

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
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KioskTokens.spaceXXL,
            KioskTokens.spaceXXL,
            KioskTokens.spaceXXL,
            KioskTokens.spaceXL,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Hand "stop / hold" glyph in an error-tinted circle.
              Container(
                width: 120,
                height: 120,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  shape: BoxShape.circle,
                ),
                // The hand glyph sits right-of-centre and slightly high in its
                // bounding box, so nudge it left and down a few px to look
                // optically centred in the circle.
                child: Transform.translate(
                  offset: const Offset(-4, 3),
                  child: Icon(
                    Icons.pan_tool_rounded,
                    size: 64,
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Text(
                l10n.cartLeaveTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              // Critical instruction in an error-tinted callout so it clearly
              // draws the shopper's attention before they proceed to pay.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: KioskTokens.spaceL,
                  vertical: KioskTokens.spaceL,
                ),
                decoration: BoxDecoration(
                  color: scheme.errorContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
                ),
                child: Text(
                  l10n.cartLeaveBody,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: scheme.onSurface,
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXL),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(foregroundColor: Colors.white),
                child: Text(
                  l10n.cartLeaveConfirm.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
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
