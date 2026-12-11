import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/generated/app_localizations.dart';
import '../theme/app_theme.dart';
import 'button_label.dart';

/// Shows the "out of service" message as a blocking modal and resolves once the
/// user dismisses it. Use when an action can't proceed because the kiosk can't
/// serve a shopper — e.g. pressing "start" on the home screen while the RFID
/// reader is not connected or the payment terminal is unavailable.
///
/// The dialog is barrier-dismissible-free (a single explicit "got it" button)
/// so the shopper acknowledges it rather than tapping it away by accident.
Future<void> showOutOfServiceDialog(BuildContext context) async {
  HapticFeedback.mediumImpact();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => const _OutOfServiceDialog(),
  );
}

class _OutOfServiceDialog extends StatelessWidget {
  const _OutOfServiceDialog();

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
              Container(
                width: 96,
                height: 96,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.report_gmailerrorred_rounded,
                  size: 56,
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Text(
                l10n.outOfServiceTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceM),
              Text(
                l10n.outOfServiceBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXL),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(foregroundColor: Colors.white),
                child: ButtonLabel(
                  l10n.outOfServiceDismiss.toUpperCase(),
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
