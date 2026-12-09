import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../kiosk/data/kiosk_controller.dart';
import '../data/payment_terminal_registry.dart';
import '../data/synqpay/synqpay_client.dart';
import '../data/synqpay/synqpay_pairing.dart';
import '../data/synqpay/synqpay_payment_terminal.dart';
import '../data/synqpay/synqpay_settings.dart';
import '../data/synqpay/synqpay_transport.dart';
import '../data/unavailable_payment_terminal.dart';
import '../../../core/widgets/button_label.dart';

/// Staff screen for the kiosk's payment terminal: which payment software the
/// dashboard selected, whether card payment is on, and — for Synqpay — pairing
/// with the terminal (serial number → code on the terminal → API key), a
/// terminal check and a manual settlement.
///
/// The terminal's address and transport are set per kiosk in the dashboard;
/// the API key from pairing stays on this kiosk (secure storage).
class PaymentTerminalSettingsScreen extends ConsumerStatefulWidget {
  const PaymentTerminalSettingsScreen({super.key});

  @override
  ConsumerState<PaymentTerminalSettingsScreen> createState() =>
      _PaymentTerminalSettingsScreenState();
}

class _PaymentTerminalSettingsScreenState
    extends ConsumerState<PaymentTerminalSettingsScreen> {
  final _serialCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  bool _busy = false;

  /// A code was requested: the terminal shows it for 30 seconds.
  bool _awaitingCode = false;

  Map<String, dynamic>? _terminalStatus;
  Map<String, dynamic>? _deviceInfo;
  String? _lastResult;

  @override
  void initState() {
    super.initState();
    final pairing = ref.read(synqpayPairingProvider).value;
    _serialCtrl.text = _settings?.serialNumber.isNotEmpty == true
        ? _settings!.serialNumber
        : pairing?.serialNumber ?? '';
  }

  @override
  void dispose() {
    _serialCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  /// Synqpay settings from the dashboard, or null when another vendor is set.
  SynqpaySettings? get _settings {
    final config = ref.read(kioskControllerProvider).kiosk?.paymentConfig;
    if (config == null || config.vendor != synqpayVendor) return null;
    return SynqpaySettings.fromConfig(config);
  }

  Future<void> _run(String label, Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });
    String? outcome;
    try {
      outcome = await action();
    } on SynqpayRpcException catch (e) {
      outcome = '$label failed: ${_rpcMessage(e)}';
    } on Exception catch (e) {
      outcome = '$label failed: $e';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _lastResult = outcome;
    });
  }

  static String _rpcMessage(SynqpayRpcException e) => switch (e.code) {
    SynqpayErrorCode.invalidParam => 'the serial number or code is wrong',
    SynqpayErrorCode.illegalState =>
      'the terminal is busy (or the code expired)',
    SynqpayErrorCode.screenNotReady => 'bring the terminal to its home screen',
    _ => e.message,
  };

  Future<void> _requestCode(SynqpaySettings settings) => _run(
    'Pairing',
    () async {
      final serial = _serialCtrl.text.trim();
      if (serial.isEmpty) {
        return 'Enter the serial number printed on the terminal';
      }
      await ref
          .read(synqpayPairingProvider.notifier)
          .requestCode(terminal: settings.endpoint, serialNumber: serial);
      setState(() => _awaitingCode = true);
      return 'Enter the 6-digit code shown on the terminal (valid 30 seconds)';
    },
  );

  Future<void> _confirmCode(SynqpaySettings settings) =>
      _run('Pairing', () async {
        final code = _codeCtrl.text.trim();
        if (code.length != 6) return 'The code has 6 digits';
        await ref
            .read(synqpayPairingProvider.notifier)
            .confirmCode(
              host: settings.host,
              serialNumber: _serialCtrl.text.trim(),
              code: code,
            );
        _codeCtrl.clear();
        setState(() => _awaitingCode = false);
        return 'Paired — card payment is on';
      });

  Future<void> _forget() => _run('Forget', () async {
    await ref.read(synqpayPairingProvider.notifier).forget();
    return 'Pairing forgotten on this kiosk';
  });

  SynqpayPaymentTerminal? get _terminal {
    final terminal = ref.read(paymentTerminalProvider);
    return terminal is SynqpayPaymentTerminal ? terminal : null;
  }

  Future<void> _check() => _run('Check', () async {
    final terminal = _terminal;
    if (terminal == null) return 'Pair the terminal first';
    final status = await terminal.terminalStatus();
    final info = await terminal.deviceInfo();
    setState(() {
      _terminalStatus = status;
      _deviceInfo = info;
    });
    return 'Terminal ${status['status'] ?? status['terminalStatus'] ?? 'answered'}';
  });

  Future<void> _settle() => _run('Settlement', () async {
    final terminal = _terminal;
    if (terminal == null) return 'Pair the terminal first';
    final result = await terminal.settle();
    final batch = (result['settlement'] as Map?)?['batchNo'];
    return 'Settlement: ${result['result'] ?? 'done'}'
        '${batch == null ? '' : ' (batch $batch)'}';
  });

  @override
  Widget build(BuildContext context) {
    final selection = ref.watch(paymentTerminalSelectionProvider);
    final pairing = ref.watch(synqpayPairingProvider).value;
    final settings = _settings;
    final link = ref.watch(_linkStatusProvider).value;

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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _StatusCard(
                          selection: selection,
                          link: settings == null ? null : link,
                        ),
                        const SizedBox(height: KioskTokens.spaceL),
                        if (settings == null)
                          Text(
                            selection.vendor.isEmpty
                                ? 'No payment software is selected for this kiosk. '
                                      'Choose one in the dashboard (kiosk → Payment).'
                                : 'This kiosk uses "${selection.vendor}", which has '
                                      'nothing to set up here.',
                            style: Theme.of(context).textTheme.bodyLarge,
                          )
                        else ...[
                          ..._connection(context, settings),
                          const SizedBox(height: KioskTokens.spaceL),
                          ..._pairing(context, settings, pairing),
                          const SizedBox(height: KioskTokens.spaceL),
                          ..._operations(context, selection),
                        ],
                        if (_lastResult != null) ...[
                          const SizedBox(height: KioskTokens.spaceM),
                          Text(
                            _lastResult!,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ],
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

  List<Widget> _connection(BuildContext context, SynqpaySettings settings) => [
    const _SectionLabel(label: 'Terminal (set in the dashboard)'),
    const SizedBox(height: KioskTokens.spaceS),
    _InfoRow(
      label: 'Address',
      value: settings.host.isEmpty ? 'not set' : settings.host,
    ),
    _InfoRow(label: 'Connection', value: settings.endpoint.describe),
    _InfoRow(
      label: 'Card slip',
      value: settings.printOnTerminal
          ? 'printed on the terminal'
          : 'not printed on the terminal',
    ),
  ];

  List<Widget> _pairing(
    BuildContext context,
    SynqpaySettings settings,
    SynqpayPairing? pairing,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final fromDashboard = settings.isPaired && pairing == null;
    final canPair = !_busy && settings.host.isNotEmpty;
    return [
      const _SectionLabel(label: 'Pairing'),
      const SizedBox(height: KioskTokens.spaceS),
      _InfoRow(
        label: 'API key',
        value: pairing != null
            ? 'paired on this kiosk (${pairing.serialNumber}, '
                  '${pairing.pairedAt.toLocal().toString().substring(0, 16)})'
            : fromDashboard
            ? 'from the dashboard'
            : 'not paired',
      ),
      const SizedBox(height: KioskTokens.spaceS),
      TextField(
        controller: _serialCtrl,
        enabled: !_busy,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(
          labelText: 'Terminal serial number',
          helperText: 'On the back of the terminal, or in its operator menu',
        ),
      ),
      const SizedBox(height: KioskTokens.spaceS),
      if (_awaitingCode) ...[
        TextField(
          controller: _codeCtrl,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          maxLength: 6,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Code shown on the terminal',
          ),
        ),
        FilledButton.icon(
          onPressed: canPair ? () => _confirmCode(settings) : null,
          icon: const Icon(Icons.link_rounded),
          label: const ButtonLabel('PAIR'),
        ),
      ] else
        FilledButton.icon(
          onPressed: canPair ? () => _requestCode(settings) : null,
          icon: const Icon(Icons.pin_rounded),
          label: ButtonLabel(
            pairing == null && !fromDashboard
                ? 'SHOW PAIRING CODE ON TERMINAL'
                : 'PAIR AGAIN',
          ),
        ),
      if (pairing != null) ...[
        const SizedBox(height: KioskTokens.spaceS),
        OutlinedButton.icon(
          onPressed: _busy ? null : _forget,
          style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
          icon: const Icon(Icons.link_off_rounded),
          label: const ButtonLabel('FORGET PAIRING'),
        ),
      ],
    ];
  }

  List<Widget> _operations(
    BuildContext context,
    PaymentTerminalSelection selection,
  ) {
    final ready = selection.isAvailable && !_busy;
    final status = _terminalStatus;
    final info = _deviceInfo;
    return [
      const _SectionLabel(label: 'Terminal'),
      const SizedBox(height: KioskTokens.spaceS),
      if (status != null) ...[
        _InfoRow(
          label: 'Terminal',
          value:
              '${status['terminalId'] ?? '?'} ${status['terminalName'] ?? ''}',
        ),
        _InfoRow(
          label: 'Status',
          value: '${status['status'] ?? status['terminalStatus'] ?? '?'}',
        ),
        if (status['lastSettlement'] != null)
          _InfoRow(
            label: 'Last settlement',
            value: '${status['lastSettlement']}',
          ),
      ],
      if (info != null)
        _InfoRow(
          label: 'Device',
          value:
              '${info['brand'] ?? ''} ${info['model'] ?? ''} · '
              'S/N ${info['serialNumber'] ?? '?'} · '
              'Synqpay ${info['appVersion'] ?? '?'}',
        ),
      const SizedBox(height: KioskTokens.spaceS),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: ready ? _check : null,
              icon: const Icon(Icons.help_outline_rounded),
              label: const ButtonLabel('CHECK TERMINAL'),
            ),
          ),
          const SizedBox(width: KioskTokens.spaceS),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: ready ? _settle : null,
              icon: const Icon(Icons.summarize_rounded),
              label: const ButtonLabel('SETTLE NOW'),
            ),
          ),
        ],
      ),
      const SizedBox(height: KioskTokens.spaceXS),
      Text(
        'The terminal settles with the card companies by itself every day; '
        'settle now only when asked to.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
  }
}

/// The Synqpay link's state, as the driver reports it.
final _linkStatusProvider = StreamProvider.autoDispose<SynqpayLinkStatus>((
  ref,
) async* {
  final client = ref.watch(synqpayClientProvider);
  yield client.status;
  yield* client.statusChanges;
});

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.selection, this.link});

  final PaymentTerminalSelection selection;
  final SynqpayLinkStatus? link;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final (color, title) = switch (selection.status) {
      PaymentTerminalSelectionStatus.ready => (
        scheme.tertiary,
        'CARD PAYMENT ON',
      ),
      PaymentTerminalSelectionStatus.pending => (scheme.outline, 'LOADING'),
      PaymentTerminalSelectionStatus.disabled => (
        scheme.outline,
        'CARD PAYMENT OFF',
      ),
      PaymentTerminalSelectionStatus.incomplete => (scheme.error, 'NOT SET UP'),
      PaymentTerminalSelectionStatus.unsupported => (
        scheme.error,
        'NOT SUPPORTED',
      ),
    };
    final terminal = selection.terminal;
    final reason = terminal is UnavailablePaymentTerminal
        ? terminal.reason
        : null;
    return Container(
      padding: const EdgeInsets.all(KioskTokens.spaceM),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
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
                  title,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                Text(
                  [
                    selection.vendor.isEmpty
                        ? 'no payment software'
                        : selection.vendor,
                    if (link != null) 'link ${link!.name}',
                  ].join(' · '),
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                if (reason != null)
                  Text(
                    reason,
                    style: textTheme.bodySmall?.copyWith(color: scheme.error),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 160,
            child: Text(
              label,
              style: textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: textTheme.bodyLarge)),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label.toUpperCase(),
    style: Theme.of(context).textTheme.labelLarge?.copyWith(
      letterSpacing: 2,
      color: Theme.of(context).colorScheme.secondary,
    ),
  );
}

/// Back button + title, like the other setup screens.
class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceL,
        KioskTokens.spaceM,
      ),
      child: SizedBox(
        height: 96,
        child: Row(
          children: [
            IconButton(
              iconSize: 40,
              icon: const Icon(Icons.arrow_back_rounded),
              color: scheme.onSurfaceVariant,
              onPressed: () =>
                  context.canPop() ? context.pop() : context.go(AppRoutes.home),
            ),
            const SizedBox(width: KioskTokens.spaceM),
            Flexible(
              child: Text(
                'Payment Terminal',
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                  height: 1.0,
                ),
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
