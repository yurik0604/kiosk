import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../erp/data/erp_item_code_resolver.dart';
import '../../../core/widgets/button_label.dart';

/// Blocks payment when some cart items can't be recorded in the store's ERP
/// (their item / color / size codes aren't resolvable from the local catalog).
/// Shown BEFORE the card is charged, so the shopper is never charged for a
/// sale the ERP would reject. Lists the affected items and asks the shopper to
/// call a staff member; the technical reasons go to the log, not the screen.
Future<void> showErpPreflightDialog(
  BuildContext context, {
  required List<ErpItemIssue> issues,
}) async {
  HapticFeedback.mediumImpact();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => _ErpPreflightDialog(issues: issues),
  );
}

class _ErpPreflightDialog extends StatelessWidget {
  const _ErpPreflightDialog({required this.issues});

  final List<ErpItemIssue> issues;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final names = {
      for (final issue in issues)
        issue.name.isNotEmpty ? issue.name : issue.barcode,
    }.toList(growable: false);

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
                  Icons.support_agent_rounded,
                  size: 56,
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Text(
                l10n.erpPreflightTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceM),
              Text(
                l10n.erpPreflightBody,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceM),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final name in names)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          '• $name',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXL),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(foregroundColor: Colors.white),
                child: ButtonLabel(
                  l10n.erpPreflightDismiss.toUpperCase(),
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
