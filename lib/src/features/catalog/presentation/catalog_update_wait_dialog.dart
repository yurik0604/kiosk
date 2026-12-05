import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/catalog_sync_controller.dart';

/// Holds the shopper on a "Updating products" message while a catalog sync
/// runs, and returns once it's done (at once when none is running). An import
/// empties the catalog before refilling it, so a session must not start
/// during one.
Future<void> waitForCatalogUpdate(BuildContext context, WidgetRef ref) async {
  if (!ref.read(catalogSyncControllerProvider).isSyncing) return;
  await showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => const _CatalogUpdateWaitDialog(),
  );
}

class _CatalogUpdateWaitDialog extends ConsumerWidget {
  const _CatalogUpdateWaitDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(catalogSyncControllerProvider.select((s) => s.isSyncing), (
      _,
      syncing,
    ) {
      if (!syncing) Navigator.of(context).pop();
    });
    final progress = ref.watch(catalogSyncProgressProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: false,
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: KioskTokens.spaceXL,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
        ),
        backgroundColor: scheme.surface,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const EdgeInsets.all(KioskTokens.spaceXL),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.cloud_sync_rounded, size: 72, color: scheme.primary),
                const SizedBox(height: KioskTokens.spaceL),
                Text(
                  l10n.catalogUpdateWaitTitle,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceM),
                Text(
                  l10n.catalogUpdateWaitBody,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: KioskTokens.spaceL),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    // Indeterminate until the import reports progress.
                    value: progress > 0 ? progress : null,
                    minHeight: 12,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
