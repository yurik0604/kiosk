import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../checkout/data/demo_card_approval.dart';
import '../../checkout/data/installment_policy_provider.dart';
import '../../checkout/domain/payment_method.dart';
import '../../checkout/domain/payment_plan.dart';
import '../../checkout/domain/receipt_payment_mapper.dart';
import '../../group/data/group_controller.dart';
import '../../group/domain/display_currency.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../../transaction/data/receipt_number_service.dart';
import '../data/printer_controller.dart';
import '../domain/printer_config.dart';
import '../domain/printer_hardware_status.dart';
import '../domain/printer_vendor.dart';
import '../domain/receipt_document.dart';
import '../domain/receipt_language.dart';
import '../domain/sample_receipt.dart';
import 'receipt_preview.dart';
import '../../../core/widgets/button_label.dart';

class PrinterSettingsScreen extends ConsumerStatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  ConsumerState<PrinterSettingsScreen> createState() =>
      _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends ConsumerState<PrinterSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  PrinterVendor _vendor = PrinterVendor.escPosGeneric;
  bool _enabled = true;

  /// The language receipts print in; the preview follows it as it changes.
  ReceiptLanguage _language = ReceiptLanguage.english;
  bool _busy = false;

  /// Captured once so the preview is stable across rebuilds yet shows a
  /// realistic current time (and matches the printed test receipt).
  late final DateTime _sampleTimestamp;

  /// The sample's payment block: a demo card approval shaped like a real
  /// terminal's (a random card each visit), built once so the preview stays
  /// put and the test print matches it.
  late final ReceiptPayment _samplePayment;

  @override
  void initState() {
    super.initState();
    _sampleTimestamp = DateTime.now();
    _samplePayment = _buildSamplePayment();
    final current = ref.read(printerControllerProvider).config;
    _vendor = current?.vendor ?? PrinterVendor.snbcBtpS80;
    _language = current?.language ?? ReceiptLanguage.english;
    _hostCtrl = TextEditingController(text: current?.host ?? '');
    _portCtrl = TextEditingController(text: '${current?.port ?? 9100}');
    // A configured runtime printer implies it's enabled; default on otherwise.
    _enabled = current?.isConfigured ?? true;
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    super.dispose();
  }

  /// Build a [PrinterConfig] from the current form values. When disabled, the
  /// host is cleared so the config resolves as unconfigured (→ simulated
  /// printing), mirroring the backend `enabled:false` semantics.
  PrinterConfig _configFromForm() {
    return PrinterConfig(
      vendor: _vendor,
      host: _enabled ? _hostCtrl.text.trim() : '',
      port: int.tryParse(_portCtrl.text.trim()) ?? 9100,
      language: _language,
    );
  }

  /// Apply the form values to the runtime only — does NOT persist. On the next
  /// app start the printer is re-initialized from the kiosk's server
  /// `printer_config`, overriding whatever is set here (same as the reader).
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      ref
          .read(printerControllerProvider.notifier)
          .applyConfig(_configFromForm());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Applied for this session (resets on restart)'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Apply the current form first, then print the sample receipt so what prints
  /// reflects the values on screen (not a stale saved config).
  Future<void> _printTest() async {
    if (!_formKey.currentState!.validate()) return;
    final notifier = ref.read(printerControllerProvider.notifier);
    notifier.applyConfig(_configFromForm());

    setState(() => _busy = true);
    try {
      await notifier.print(_sampleDocument());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Test receipt sent to the printer')),
      );
      // Refresh live status after printing (catches e.g. paper now low).
      await notifier.refreshStatus();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Print failed: $e')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Query the printer's live hardware state (paper / cover / error) without
  /// printing. Applies the current form first so the query hits the entered host.
  Future<void> _checkStatus() async {
    if (!_formKey.currentState!.validate()) return;
    final notifier = ref.read(printerControllerProvider.notifier);
    notifier.applyConfig(_configFromForm());

    setState(() => _busy = true);
    try {
      final hw = await notifier.refreshStatus();
      if (!mounted) return;
      final msg = !hw.answered
          ? 'Printer did not report status (will print anyway)'
          : hw.blockReason ?? hw.advisory ?? 'Printer is ready';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  DisplayCurrency get _currency =>
      ref.read(groupControllerProvider).group?.settings.displayCurrency ??
      DisplayCurrency.ils;

  /// Receipt title: the group name (with the location label as its subtitle,
  /// set in [_sampleDocument]). Mirrors the real receipt in
  /// `_buildReceipt` so the preview matches what prints. Falls back to the
  /// kiosk name, then a placeholder.
  String get _storeName {
    final kiosk = ref.read(kioskControllerProvider).kiosk;
    final group = ref.read(groupControllerProvider).group;
    if (group?.name.isNotEmpty == true) return group!.name;
    return kiosk?.name ?? 'Sample Store';
  }

  /// A demo card payment of the sample's total. When this kiosk offers
  /// interest-free payments for that amount, the sample shows the most it
  /// offers, so staff see how a split prints.
  ReceiptPayment _buildSamplePayment() {
    final plans = ref
        .read(installmentPolicyProvider)
        .plansFor(sampleReceiptTotal);
    final plan = plans.lastWhere(
      (p) => p.kind == PaymentPlanKind.installments,
      orElse: () => PaymentPlan.single,
    );
    return receiptPaymentFor(
      method: PaymentMethod.creditCard,
      amount: sampleReceiptTotal,
      plan: plan,
      approval: demoCardApproval(
        amount: sampleReceiptTotal,
        transactionId: 'TEST-0001',
        plan: plan,
        approvedAt: _sampleTimestamp,
      ),
    );
  }

  /// The sample used for both the preview and the printed test receipt, so what
  /// staff see matches what the printer emits. Timestamp and payment are
  /// captured once (in [initState]) to stay stable across rebuilds.
  ReceiptDocument _sampleDocument() {
    final kiosk = ref.read(kioskControllerProvider).kiosk;
    return buildSampleReceipt(
      timestamp: _sampleTimestamp,
      storeName: _storeName,
      storeLocation: kiosk?.location?.label ?? '',
      currency: _currency,
      receiptNumber: kiosk == null
          ? null
          : ReceiptNumberService.format(kioskId: kiosk.id, seq: 1),
      payment: _samplePayment,
      language: _language,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(printerControllerProvider);
    final sample = _sampleDocument();

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const _Header(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  KioskTokens.spaceL,
                  0,
                  KioskTokens.spaceL,
                  KioskTokens.spaceL,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: KioskTokens.maxContentWidth,
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _StatusCard(
                            status: state.status,
                            message: state.lastError,
                            subtitle: state.config?.vendor.displayName ?? '—',
                            hardware: state.hardware,
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Printer'),
                          const SizedBox(height: KioskTokens.spaceS),
                          DropdownButtonFormField<PrinterVendor>(
                            initialValue: _vendor,
                            decoration: const InputDecoration(
                              labelText: 'Model',
                              border: OutlineInputBorder(),
                            ),
                            items: PrinterVendor.values
                                .map(
                                  (v) => DropdownMenuItem(
                                    value: v,
                                    child: Text(v.displayName),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _vendor = v!),
                          ),
                          const SizedBox(height: KioskTokens.spaceM),
                          DropdownButtonFormField<ReceiptLanguage>(
                            initialValue: _language,
                            decoration: const InputDecoration(
                              labelText: 'Receipt language',
                              helperText:
                                  'Hebrew prints as an image (right-to-left, '
                                  'with the ₪ sign)',
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final language in ReceiptLanguage.values)
                                DropdownMenuItem(
                                  value: language,
                                  child: Text(language.nativeName),
                                ),
                            ],
                            onChanged: (v) => setState(() => _language = v!),
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Network'),
                          const SizedBox(height: KioskTokens.spaceS),
                          TextFormField(
                            controller: _hostCtrl,
                            enabled: _enabled,
                            decoration: const InputDecoration(
                              labelText: 'Host / IP',
                              hintText: '192.168.1.80',
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.url,
                            textInputAction: TextInputAction.next,
                            validator: (v) {
                              if (!_enabled) return null;
                              if (v == null || v.trim().isEmpty) {
                                return 'Required';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KioskTokens.spaceM),
                          TextFormField(
                            controller: _portCtrl,
                            enabled: _enabled,
                            decoration: const InputDecoration(
                              labelText: 'Port',
                              helperText: 'RAW/JetDirect standard is 9100',
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                            ],
                            validator: (v) {
                              if (!_enabled) return null;
                              final n = int.tryParse(v ?? '');
                              if (n == null || n <= 0 || n > 65535) {
                                return 'Invalid port';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Printing'),
                          const SizedBox(height: KioskTokens.spaceS),
                          SwitchListTile(
                            value: _enabled,
                            onChanged: (v) => setState(() => _enabled = v),
                            title: const Text('Enable printing'),
                            subtitle: const Text(
                              'When off, receipts are simulated (no hardware). '
                              'Turn on and set a host to print for real.',
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                          const SizedBox(height: KioskTokens.spaceXL),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy ? null : _save,
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 18,
                                    ),
                                  ),
                                  child: const ButtonLabel('SAVE'),
                                ),
                              ),
                              const SizedBox(width: KioskTokens.spaceM),
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: (_busy || !_enabled)
                                      ? null
                                      : _printTest,
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 18,
                                    ),
                                    backgroundColor: scheme.primary,
                                  ),
                                  icon: Icon(
                                    _busy
                                        ? Icons.hourglass_top_rounded
                                        : Icons.print_rounded,
                                  ),
                                  label: ButtonLabel(
                                    _busy ? 'WORKING…' : 'PRINT TEST',
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: KioskTokens.spaceM),
                          OutlinedButton.icon(
                            onPressed: (_busy || !_enabled)
                                ? null
                                : _checkStatus,
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              foregroundColor: scheme.primary,
                            ),
                            icon: const Icon(Icons.help_outline_rounded),
                            label: const ButtonLabel('CHECK STATUS'),
                          ),
                          const SizedBox(height: KioskTokens.spaceXL),
                          _SectionLabel(label: 'Receipt Preview'),
                          const SizedBox(height: KioskTokens.spaceM),
                          Center(child: ReceiptPreview(document: sample)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Kiosk-style header matching the reader-settings screen: back button + title.
class _Header extends StatelessWidget {
  const _Header();

  static const double _appBarHeight = 96;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final titleStyle = Theme.of(context).textTheme.displayMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
      height: 1.0,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      child: SizedBox(
        height: _appBarHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.arrow_back_rounded),
              color: scheme.onSurfaceVariant,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRoutes.home);
                }
              },
            ),
            const SizedBox(width: KioskTokens.spaceM),
            Flexible(
              child: Text(
                'Printer Setup',
                style: titleStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        letterSpacing: 2,
        color: Theme.of(context).colorScheme.secondary,
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.status,
    required this.subtitle,
    this.message,
    this.hardware,
  });

  final PrinterStatus status;
  final String subtitle;
  final String? message;
  final PrinterHardwareStatus? hardware;

  Color _color(ColorScheme scheme) {
    switch (status) {
      case PrinterStatus.ready:
        return scheme.tertiary;
      case PrinterStatus.printing:
        return scheme.secondary;
      case PrinterStatus.error:
        return scheme.error;
      case PrinterStatus.unconfigured:
        return scheme.outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = _color(scheme);
    return Container(
      padding: const EdgeInsets.all(KioskTokens.spaceM),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: KioskTokens.spaceM),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.name.toUpperCase(),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    if (message != null && message!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        message!,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: scheme.error),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          ..._hardwareChips(context, scheme),
        ],
      ),
    );
  }

  /// Renders the live hardware snapshot (paper / cover / error) as coloured
  /// chips below the main row. Empty when status was never queried.
  List<Widget> _hardwareChips(BuildContext context, ColorScheme scheme) {
    final hw = hardware;
    if (hw == null) return const [];

    if (!hw.answered) {
      return [
        const SizedBox(height: KioskTokens.spaceS),
        _HwChip(
          label: 'Status not reported',
          color: scheme.outline,
          icon: Icons.help_outline_rounded,
        ),
      ];
    }

    final chips = <Widget>[];
    if (hw.blockReason != null) {
      chips.add(
        _HwChip(
          label: hw.blockReason!,
          color: scheme.error,
          icon: Icons.error_outline_rounded,
        ),
      );
    }
    if (hw.advisory != null) {
      chips.add(
        _HwChip(
          label: hw.advisory!,
          color: scheme.tertiary,
          icon: Icons.warning_amber_rounded,
        ),
      );
    }
    if (hw.isHealthy) {
      chips.add(
        _HwChip(
          label: 'Paper OK · Cover closed',
          color: scheme.tertiary,
          icon: Icons.check_circle_outline_rounded,
        ),
      );
    }

    return [
      const SizedBox(height: KioskTokens.spaceS),
      Wrap(spacing: KioskTokens.spaceS, runSpacing: 8, children: chips),
    ];
  }
}

class _HwChip extends StatelessWidget {
  const _HwChip({required this.label, required this.color, required this.icon});

  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
