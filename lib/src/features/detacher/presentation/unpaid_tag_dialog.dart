import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/detach_controller.dart';
import '../../../core/widgets/button_label.dart';

/// Tells the shopper that an item they put on the detacher is not on their
/// receipt, so its tag will not come off. Shown over the detach modal.
///
/// It closes on its own once the detach step is no longer running, so it
/// never outlives the modal underneath it.
Future<void> showUnpaidTagDialog(BuildContext context) async {
  HapticFeedback.heavyImpact();
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => const UnpaidTagDialog(),
  );
}

@visibleForTesting
class UnpaidTagDialog extends ConsumerWidget {
  const UnpaidTagDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<DetachPhase>(detachControllerProvider.select((s) => s.phase), (
      _,
      phase,
    ) {
      if (phase != DetachPhase.detaching && context.mounted) {
        Navigator.of(context).pop();
      }
    });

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
        constraints: const BoxConstraints(maxWidth: 560),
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
                child: Container(
                  width: 104,
                  height: 104,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.receipt_long_rounded,
                    size: 56,
                    color: scheme.onErrorContainer,
                  ),
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              Text(
                l10n.detachUnexpectedTitle,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceS),
              Text(
                l10n.detachUnexpected,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceXL),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    vertical: KioskTokens.spaceM,
                  ),
                ),
                child: ButtonLabel(l10n.detachUnexpectedClose),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
