import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../theme/app_theme.dart';
import '../theme/modal_scale.dart';
import 'numeric_keypad.dart';

/// Prompts the shopper to enter a phone number on the shared [NumericKeypad],
/// returning the entered digits, or `null` if they cancelled / dismissed.
///
/// Used by the receipt flow when SMS delivery is chosen but no phone was
/// captured earlier. The caller is responsible for persisting the result (e.g.
/// into the current-shopper provider).
Future<String?> showPhoneEntryDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => const _PhoneEntryDialog(),
  );
}

/// Confirms which number an SMS receipt should go to.
///
/// Shows the [phone] already on file (member or guest) and lets the shopper
/// either send to it, or pick a different number (which opens the numeric
/// [showPhoneEntryDialog]). Returns the chosen phone, or `null` if the shopper
/// backed out entirely.
Future<String?> showSmsConfirmDialog(
  BuildContext context, {
  required String phone,
}) async {
  final choice = await showDialog<_SmsConfirmChoice>(
    context: context,
    barrierColor: Colors.black54,
    barrierDismissible: false,
    builder: (_) => _SmsConfirmDialog(phone: phone),
  );
  switch (choice) {
    case null:
    case _SmsConfirmChoice.cancel:
      return null;
    case _SmsConfirmChoice.send:
      return phone;
    case _SmsConfirmChoice.different:
      if (!context.mounted) return null;
      // Fall through to manual entry; null there means "backed out".
      return showPhoneEntryDialog(context);
  }
}

enum _SmsConfirmChoice { send, different, cancel }

class _SmsConfirmDialog extends StatelessWidget {
  const _SmsConfirmDialog({required this.phone});

  final String phone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: ms(KioskTokens.spaceXL)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ms(KioskTokens.radiusLarge)),
      ),
      backgroundColor: scheme.surface,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ms(640)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            ms(KioskTokens.spaceXL),
            ms(KioskTokens.spaceXL),
            ms(KioskTokens.spaceXL),
            ms(KioskTokens.spaceL),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: ms(96),
                  height: ms(96),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.sms_rounded,
                    size: ms(48),
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              SizedBox(height: ms(KioskTokens.spaceL)),
              Text(
                l10n.smsConfirmTitle,
                textAlign: TextAlign.center,
                style: ms
                    .text(theme.textTheme.displaySmall)
                    ?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
              ),
              SizedBox(height: ms(KioskTokens.spaceM)),
              Text(
                l10n.smsConfirmBody(phone),
                textAlign: TextAlign.center,
                style: ms
                    .text(theme.textTheme.headlineSmall)
                    ?.copyWith(
                      color: scheme.onSurface,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              SizedBox(height: ms(KioskTokens.spaceXL)),
              SizedBox(
                height: ms.touch(KioskTokens.touchTargetLarge),
                child: FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_SmsConfirmChoice.send),
                  style: FilledButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(
                      horizontal: ms(KioskTokens.spaceL),
                    ),
                  ),
                  child: Text(
                    l10n.smsConfirmSend.toUpperCase(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontSize: ms.font(26),
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              SizedBox(height: ms(KioskTokens.spaceS)),
              SizedBox(
                height: ms.touch(KioskTokens.touchTargetLarge),
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_SmsConfirmChoice.different),
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.symmetric(
                      horizontal: ms(KioskTokens.spaceL),
                    ),
                    foregroundColor: scheme.primary,
                    side: BorderSide(color: scheme.primary, width: 2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        ms(KioskTokens.radiusLarge),
                      ),
                    ),
                  ),
                  child: Text(
                    l10n.smsConfirmDifferent.toUpperCase(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: scheme.primary,
                      fontSize: ms.font(22),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              SizedBox(height: ms(KioskTokens.spaceS)),
              SizedBox(
                height: ms.touch(KioskTokens.touchTargetLarge),
                child: TextButton(
                  onPressed: () =>
                      Navigator.of(context).pop(_SmsConfirmChoice.cancel),
                  child: Text(
                    l10n.cancel.toUpperCase(),
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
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

class _PhoneEntryDialog extends StatefulWidget {
  const _PhoneEntryDialog();

  @override
  State<_PhoneEntryDialog> createState() => _PhoneEntryDialogState();
}

class _PhoneEntryDialogState extends State<_PhoneEntryDialog> {
  final KeypadInput _input = KeypadInput();

  @override
  void initState() {
    super.initState();
    _input.addListener(_onChanged);
  }

  @override
  void dispose() {
    _input.removeListener(_onChanged);
    _input.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool get _isValid => _input.value.length >= 7;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ms = ModalScale.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: ms(KioskTokens.spaceXL)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ms(KioskTokens.radiusLarge)),
      ),
      backgroundColor: scheme.surface,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: ms(720)),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            ms(KioskTokens.spaceXL),
            ms(KioskTokens.spaceXL),
            ms(KioskTokens.spaceXL),
            ms(KioskTokens.spaceL),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: ms(96),
                  height: ms(96),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.smartphone_rounded,
                    size: ms(48),
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              SizedBox(height: ms(KioskTokens.spaceL)),
              Text(
                l10n.phoneEntryTitle,
                textAlign: TextAlign.center,
                style: ms
                    .text(theme.textTheme.displaySmall)
                    ?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurface,
                    ),
              ),
              SizedBox(height: ms(KioskTokens.spaceS)),
              Text(
                l10n.phoneEntrySubtitle,
                textAlign: TextAlign.center,
                style: ms
                    .text(theme.textTheme.headlineSmall)
                    ?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                      fontWeight: FontWeight.w500,
                    ),
              ),
              SizedBox(height: ms(KioskTokens.spaceL)),
              KeypadDisplay(
                input: _input.value,
                placeholder: l10n.phoneEntryPlaceholder,
              ),
              SizedBox(height: ms(KioskTokens.spaceL)),
              NumericKeypad(
                onDigit: _input.append,
                onBackspace: _input.backspace,
                onClear: _input.clear,
                canClear: _input.isNotEmpty,
              ),
              SizedBox(height: ms(KioskTokens.spaceL)),
              SizedBox(
                height: ms.touch(KioskTokens.touchTargetLarge),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.symmetric(
                            horizontal: ms(KioskTokens.spaceL),
                          ),
                          foregroundColor: scheme.onSurfaceVariant,
                        ),
                        child: Text(l10n.cancel.toUpperCase()),
                      ),
                    ),
                    SizedBox(width: ms(KioskTokens.spaceS)),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: _isValid
                            ? () =>
                                  Navigator.of(context).pop(_input.value.trim())
                            : null,
                        style: FilledButton.styleFrom(
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(
                            horizontal: ms(KioskTokens.spaceL),
                          ),
                        ),
                        child: Text(l10n.phoneEntrySend.toUpperCase()),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
