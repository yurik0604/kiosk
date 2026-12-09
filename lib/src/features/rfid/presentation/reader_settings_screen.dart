import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../data/rfid_reader_controller.dart';
import '../domain/antenna_settings.dart';
import '../domain/cart_activation.dart';
import '../domain/deactivation_config.dart';
import '../domain/reader_config.dart';
import '../domain/reader_event.dart';
import '../domain/reader_status.dart';
import '../domain/reader_vendor.dart';
import '../domain/rfid_tag.dart';
import '../domain/singulation_settings.dart';
import '../../../core/widgets/button_label.dart';

class ReaderSettingsScreen extends ConsumerStatefulWidget {
  const ReaderSettingsScreen({super.key});

  @override
  ConsumerState<ReaderSettingsScreen> createState() =>
      _ReaderSettingsScreenState();
}

/// Mutable per-antenna form state backing one antenna row. Holds text
/// controllers for power/RSSI plus the enabled toggle; converts to/from
/// [AntennaSettings].
class _AntennaFormState {
  _AntennaFormState({
    required this.port,
    required this.enabled,
    required String power,
    required String rssiThreshold,
  }) : powerCtrl = TextEditingController(text: power),
       rssiCtrl = TextEditingController(text: rssiThreshold);

  final int port;
  bool enabled;
  final TextEditingController powerCtrl;
  final TextEditingController rssiCtrl;

  factory _AntennaFormState.from(int port, AntennaSettings? s) {
    return _AntennaFormState(
      port: port,
      enabled: s?.enabled ?? true,
      power: s?.power != null ? s!.power!.toStringAsFixed(0) : '',
      rssiThreshold: s?.rssiThreshold?.toString() ?? '',
    );
  }

  /// Null when disabled AND no values set — so we don't emit empty antennas.
  AntennaSettings toSettings() {
    return AntennaSettings(
      enabled: enabled,
      power: double.tryParse(powerCtrl.text.trim()),
      rssiThreshold: int.tryParse(rssiCtrl.text.trim()),
    );
  }

  void dispose() {
    powerCtrl.dispose();
    rssiCtrl.dispose();
  }
}

class _ReaderSettingsScreenState extends ConsumerState<ReaderSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _readMsCtrl;
  late final TextEditingController _idleMsCtrl;

  /// Number of antenna ports shown in the per-antenna editor. The IDX-4000 has
  /// four RF ports (RF1–RF4); other readers clamp unused ports on the native
  /// side.
  static const int _antennaPorts = 4;

  /// Per-antenna form state, index-aligned to ports 1.._antennaPorts.
  late final List<_AntennaFormState> _antennas;

  ReaderVendor _vendor = ReaderVendor.sensormaticIdx4000;
  bool _preventDuplicates = true;
  bool _cartActivationEnabled = false;
  DutyCycleMode _dutyCycleMode = DutyCycleMode.host;
  bool _rereadOnCycle = true;
  int _session = SingulationSettings.defaultSession;
  SingulationTarget _target = SingulationTarget.dual;

  // --- post-payment tag deactivation ---
  DeactivationMethod _deactivationMethod = DeactivationMethod.none;
  late final TextEditingController _maskWordCtrl;
  late final TextEditingController _maskWordPointerCtrl;

  bool _saving = false;

  /// Debug capture of raw reads from the reader's tag events. Newest first,
  /// capped at [_maxDebugTags] so a long session doesn't grow unbounded.
  final List<RfidTag> _debugTags = [];
  static const int _maxDebugTags = 200;
  StreamSubscription<ReaderEvent>? _debugTagsSub;

  bool get _vendorOverridesRf => !_vendor.honorsRfOverrides;

  @override
  void initState() {
    super.initState();
    _debugTagsSub = ref
        .read(rfidReaderControllerProvider.notifier)
        .events
        .listen(_onReaderEvent);
    final current = ref.read(rfidReaderControllerProvider).config;
    _vendor = current?.vendor ?? ReaderVendor.sensormaticIdx4000;
    _hostCtrl = TextEditingController(text: current?.host ?? '');
    _portCtrl = TextEditingController(text: '${current?.port ?? 5084}');
    final antennas = current?.antennas ?? const {};
    _antennas = [
      for (var port = 1; port <= _antennaPorts; port++)
        _AntennaFormState.from(port, antennas[port]),
    ];
    _preventDuplicates = current?.preventDuplicates ?? true;

    final singulation = current?.singulation ?? SingulationSettings.cartDefault;
    _session = singulation.session;
    _target = singulation.target;

    final activation = current?.cartActivation ?? CartActivation.disabled;
    _cartActivationEnabled = activation.cycleActivation;
    _dutyCycleMode = activation.mode;
    _rereadOnCycle = activation.rereadOnCycle;
    _readMsCtrl = TextEditingController(text: '${activation.readMs}');
    _idleMsCtrl = TextEditingController(text: '${activation.idleMs}');

    final deactivation = current?.deactivation ?? DeactivationConfig.disabled;
    _deactivationMethod = deactivation.method;
    _maskWordCtrl = TextEditingController(text: deactivation.maskWord);
    _maskWordPointerCtrl = TextEditingController(
      text: '${deactivation.wordPointer}',
    );
  }

  @override
  void dispose() {
    _debugTagsSub?.cancel();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    for (final a in _antennas) {
      a.dispose();
    }
    _readMsCtrl.dispose();
    _idleMsCtrl.dispose();
    _maskWordCtrl.dispose();
    _maskWordPointerCtrl.dispose();
    super.dispose();
  }

  /// Collect raw reads from tag events into [_debugTags] for the debug list.
  void _onReaderEvent(ReaderEvent event) {
    if (event is! ReaderTagsEvent || event.tags.isEmpty) return;
    if (!mounted) return;
    setState(() {
      // Newest reads on top.
      _debugTags.insertAll(0, event.tags.reversed);
      if (_debugTags.length > _maxDebugTags) {
        _debugTags.removeRange(_maxDebugTags, _debugTags.length);
      }
    });
  }

  void _clearDebugTags() => setState(_debugTags.clear);

  /// Apply the form values to the current runtime only — does not connect and
  /// does NOT persist. On the next app start the reader is re-initialized from
  /// the kiosk's server `rfid_config`, overriding whatever is set here.
  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final antennas = <int, AntennaSettings>{
      for (final a in _antennas) a.port: a.toSettings(),
    };
    final config = ReaderConfig(
      vendor: _vendor,
      host: _hostCtrl.text.trim(),
      port: int.parse(_portCtrl.text.trim()),
      antennas: antennas,
      preventDuplicates: _preventDuplicates,
      cartActivation: CartActivation(
        cycleActivation: _cartActivationEnabled,
        readMs: int.tryParse(_readMsCtrl.text.trim()) ?? 800,
        idleMs: int.tryParse(_idleMsCtrl.text.trim()) ?? 2000,
        mode: _dutyCycleMode,
        rereadOnCycle: _rereadOnCycle,
      ),
      singulation: SingulationSettings(session: _session, target: _target),
      deactivation: DeactivationConfig(
        method: _deactivationMethod,
        maskWord: _maskWordCtrl.text.trim(),
        wordPointer: int.tryParse(_maskWordPointerCtrl.text.trim()) ?? 2,
      ),
    );
    try {
      await ref
          .read(rfidReaderControllerProvider.notifier)
          .applyConfig(config, connect: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Applied for this session (resets on restart)'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Multifunctional connection action, based on the current reader status:
  ///   - not connected → connect (using the currently saved config)
  ///   - connecting    → cancel the in-flight attempt
  ///   - connected     → disconnect
  ///
  /// Does not save the form; connect uses whatever config was last persisted.
  Future<void> _toggleConnection() async {
    final notifier = ref.read(rfidReaderControllerProvider.notifier);
    final status = ref.read(rfidReaderControllerProvider).status;

    setState(() => _saving = true);
    try {
      if (status == ReaderStatus.connecting) {
        // CANCEL an in-flight attempt — aborts without waiting the timeout.
        await notifier.cancelConnect();
      } else if (status.isConnected) {
        // DISCONNECT a live connection.
        await notifier.disconnect();
      } else {
        if (ref.read(rfidReaderControllerProvider).config == null) {
          if (!mounted) return;
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Save a config first')));
          return;
        }
        await notifier.connect();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Label for the multifunctional connection button per current status.
  String _connectionActionLabel(ReaderStatus status) {
    if (status == ReaderStatus.connecting) return 'CANCEL';
    if (status.isConnected) return 'DISCONNECT';
    return 'CONNECT';
  }

  /// Validate a duty-cycle window (ms): required, positive, sane upper bound.
  String? _validateMs(String? v) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n <= 0) return 'Required';
    if (n > 60000) return 'Max 60000';
    return null;
  }

  /// Show the recommended periodic (read/idle) values per antenna count.
  ///
  /// The read window is split evenly across the enabled antennas — with N
  /// antennas each dwells `read ÷ N` — so read must be big enough to give every
  /// antenna ~200–300ms, and idle must be > 0 so the sweep finishes before the
  /// next one re-arms (otherwise the last antenna is clipped).
  void _showPeriodicHelp() {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => const _PeriodicHelpDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = ref.watch(rfidReaderControllerProvider);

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
                            vendorLabel:
                                state.config?.vendor.displayName ?? '—',
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Vendor'),
                          const SizedBox(height: KioskTokens.spaceS),
                          DropdownButtonFormField<ReaderVendor>(
                            initialValue: _vendor,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                            ),
                            items: ReaderVendor.values
                                .map(
                                  (v) => DropdownMenuItem(
                                    value: v,
                                    child: Text(v.displayName),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setState(() => _vendor = v!),
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Network'),
                          const SizedBox(height: KioskTokens.spaceS),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  controller: _hostCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Host / IP',
                                    hintText: '192.168.1.50',
                                    border: OutlineInputBorder(),
                                  ),
                                  keyboardType: TextInputType.url,
                                  textInputAction: TextInputAction.next,
                                  validator: (v) {
                                    if (v == null || v.trim().isEmpty) {
                                      return 'Required';
                                    }
                                    return null;
                                  },
                                ),
                              ),
                              const SizedBox(width: KioskTokens.spaceM),
                              Expanded(
                                flex: 1,
                                child: TextFormField(
                                  controller: _portCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Port',
                                    border: OutlineInputBorder(),
                                  ),
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  validator: (v) {
                                    final n = int.tryParse(v ?? '');
                                    if (n == null || n <= 0 || n > 65535) {
                                      return 'Invalid';
                                    }
                                    return null;
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Antennas'),
                          const SizedBox(height: KioskTokens.spaceXS),
                          Text(
                            _vendorOverridesRf
                                ? 'Per-antenna power (dBm) and optional RSSI '
                                      'threshold. Power maps to the reader\'s '
                                      'power index; the reader clamps to its '
                                      'range.'
                                : 'This reader manages RF on its own. These '
                                      'values are sent but may be ignored.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: KioskTokens.spaceS),
                          for (final antenna in _antennas) ...[
                            _AntennaRow(
                              state: antenna,
                              onToggle: (v) =>
                                  setState(() => antenna.enabled = v),
                            ),
                            const SizedBox(height: KioskTokens.spaceS),
                          ],
                          const SizedBox(height: KioskTokens.spaceM),
                          _SectionLabel(label: 'Reporting'),
                          const SizedBox(height: KioskTokens.spaceS),
                          SwitchListTile(
                            value: _preventDuplicates,
                            onChanged: (v) =>
                                setState(() => _preventDuplicates = v),
                            title: const Text('Prevent Duplicates'),
                            subtitle: const Text(
                              'Report each EPC only once per inventory run. '
                              'List clears on every START INVENTORY.',
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Singulation'),
                          const SizedBox(height: KioskTokens.spaceXS),
                          Text(
                            'Controls how overlapping antennas share tags. '
                            'S0 + Dual keeps every antenna re-reading a tag in '
                            'the bucket; higher sessions let a tag go quiet '
                            'after the first antenna reads it.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: KioskTokens.spaceS),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  initialValue: _session,
                                  decoration: const InputDecoration(
                                    labelText: 'Session',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 0,
                                      child: Text('S0 — re-read (cart)'),
                                    ),
                                    DropdownMenuItem(
                                      value: 1,
                                      child: Text('S1 — short'),
                                    ),
                                    DropdownMenuItem(
                                      value: 2,
                                      child: Text('S2 — long'),
                                    ),
                                    DropdownMenuItem(
                                      value: 3,
                                      child: Text('S3 — long (multi-reader)'),
                                    ),
                                  ],
                                  onChanged: (v) => setState(
                                    () => _session =
                                        v ?? SingulationSettings.defaultSession,
                                  ),
                                ),
                              ),
                              const SizedBox(width: KioskTokens.spaceM),
                              Expanded(
                                child:
                                    DropdownButtonFormField<SingulationTarget>(
                                      initialValue: _target,
                                      decoration: const InputDecoration(
                                        labelText: 'Target',
                                        border: OutlineInputBorder(),
                                      ),
                                      items: const [
                                        DropdownMenuItem(
                                          value: SingulationTarget.dual,
                                          child: Text('Dual (cart)'),
                                        ),
                                        DropdownMenuItem(
                                          value: SingulationTarget.single,
                                          child: Text('Single'),
                                        ),
                                      ],
                                      onChanged: (v) => setState(
                                        () => _target =
                                            v ?? SingulationTarget.dual,
                                      ),
                                    ),
                              ),
                            ],
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _SectionLabel(label: 'Tag Deactivation'),
                          const SizedBox(height: KioskTokens.spaceXS),
                          Text(
                            'On a successful payment, deactivate the paid tags so '
                            'they no longer alarm at the exit. The shopper is held '
                            'until every tag is done. "Mask EPC" overwrites one EPC '
                            'word with a fixed marker (e.g. 0x3036 → 0x1111).',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: KioskTokens.spaceS),
                          DropdownButtonFormField<DeactivationMethod>(
                            initialValue: _deactivationMethod,
                            decoration: const InputDecoration(
                              labelText: 'Method',
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: DeactivationMethod.none,
                                child: Text('Off — do not deactivate'),
                              ),
                              DropdownMenuItem(
                                value: DeactivationMethod.maskEpc,
                                child: Text('Mask EPC (write a word)'),
                              ),
                              DropdownMenuItem(
                                value: DeactivationMethod.easBit,
                                child: Text('EAS bit (coming soon)'),
                              ),
                              DropdownMenuItem(
                                value: DeactivationMethod.kill,
                                child: Text('Kill tag (coming soon)'),
                              ),
                            ],
                            onChanged: (v) => setState(
                              () => _deactivationMethod =
                                  v ?? DeactivationMethod.none,
                            ),
                          ),
                          if (_deactivationMethod ==
                              DeactivationMethod.maskEpc) ...[
                            const SizedBox(height: KioskTokens.spaceS),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: TextFormField(
                                    controller: _maskWordCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Mask word (hex)',
                                      hintText: '1111',
                                      border: OutlineInputBorder(),
                                    ),
                                    textCapitalization:
                                        TextCapitalization.characters,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp('[0-9a-fA-F]'),
                                      ),
                                      LengthLimitingTextInputFormatter(4),
                                    ],
                                    validator: (v) {
                                      final t = (v ?? '').trim();
                                      if (!RegExp(
                                        r'^[0-9a-fA-F]{4}$',
                                      ).hasMatch(t)) {
                                        return '4 hex digits';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                                const SizedBox(width: KioskTokens.spaceM),
                                Expanded(
                                  flex: 1,
                                  child: TextFormField(
                                    controller: _maskWordPointerCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Word #',
                                      helperText: '2 = header',
                                      border: OutlineInputBorder(),
                                    ),
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    validator: (v) {
                                      final n = int.tryParse((v ?? '').trim());
                                      if (n == null || n < 2 || n > 7) {
                                        return '2–7';
                                      }
                                      return null;
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: KioskTokens.spaceL),
                          Row(
                            children: [
                              _SectionLabel(label: 'Cart Activation'),
                              const SizedBox(width: KioskTokens.spaceXS),
                              IconButton(
                                onPressed: _showPeriodicHelp,
                                icon: const Icon(Icons.info_outline, size: 20),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                tooltip: 'Recommended periodic values',
                                color: Theme.of(context).colorScheme.secondary,
                              ),
                            ],
                          ),
                          const SizedBox(height: KioskTokens.spaceS),
                          SwitchListTile(
                            value: _cartActivationEnabled,
                            onChanged: (v) =>
                                setState(() => _cartActivationEnabled = v),
                            title: const Text('Periodic read / idle'),
                            subtitle: const Text(
                              'While shopping, cycle the reader: read for a '
                              'window, then pause, repeating. Off = read '
                              'continuously.',
                            ),
                            contentPadding: EdgeInsets.zero,
                          ),
                          if (_cartActivationEnabled) ...[
                            const SizedBox(height: KioskTokens.spaceS),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _readMsCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Read window (ms)',
                                      border: OutlineInputBorder(),
                                    ),
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    validator: _validateMs,
                                  ),
                                ),
                                const SizedBox(width: KioskTokens.spaceM),
                                Expanded(
                                  child: TextFormField(
                                    controller: _idleMsCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Idle window (ms)',
                                      border: OutlineInputBorder(),
                                    ),
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    validator: _validateMs,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: KioskTokens.spaceM),
                            DropdownButtonFormField<DutyCycleMode>(
                              initialValue: _dutyCycleMode,
                              decoration: const InputDecoration(
                                labelText: 'Duty-cycle mode',
                                helperText:
                                    'Host = app-timed start/stop (safe). '
                                    'Native = reader periodic trigger (test on device).',
                                border: OutlineInputBorder(),
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: DutyCycleMode.host,
                                  child: Text('Host-timed (recommended)'),
                                ),
                                DropdownMenuItem(
                                  value: DutyCycleMode.native,
                                  child: Text('Native periodic ROSpec'),
                                ),
                              ],
                              onChanged: (v) => setState(
                                () => _dutyCycleMode = v ?? DutyCycleMode.host,
                              ),
                            ),
                            const SizedBox(height: KioskTokens.spaceS),
                            SwitchListTile(
                              value: _rereadOnCycle,
                              onChanged: (v) =>
                                  setState(() => _rereadOnCycle = v),
                              title: const Text('Re-read tags each cycle'),
                              subtitle: const Text(
                                'Clear the duplicate list at the start of every '
                                'read window, so a tag still on the antenna is '
                                'reported again after each idle. Off = a tag '
                                'seen once stays suppressed for the whole run.',
                              ),
                              contentPadding: EdgeInsets.zero,
                            ),
                          ],
                          const SizedBox(height: KioskTokens.spaceXL),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _saving ? null : _save,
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
                                child: FilledButton(
                                  onPressed: _saving ? null : _toggleConnection,
                                  style: FilledButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 18,
                                    ),
                                    backgroundColor:
                                        state.status.isConnected ||
                                            state.status ==
                                                ReaderStatus.connecting
                                        ? scheme.error
                                        : null,
                                  ),
                                  child: ButtonLabel(
                                    _saving
                                        ? 'WORKING…'
                                        : _connectionActionLabel(state.status),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: state.status.canStop
                                      ? () => ref
                                            .read(
                                              rfidReaderControllerProvider
                                                  .notifier,
                                            )
                                            .stopInventory()
                                      : (state.status.canStart
                                            ? () => ref
                                                  .read(
                                                    rfidReaderControllerProvider
                                                        .notifier,
                                                  )
                                                  .startInventory()
                                            : null),
                                  icon: Icon(
                                    state.status == ReaderStatus.reading
                                        ? Icons.stop_circle_outlined
                                        : Icons.play_circle_outline,
                                  ),
                                  label: ButtonLabel(
                                    state.status == ReaderStatus.reading
                                        ? 'STOP INVENTORY'
                                        : 'START INVENTORY',
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 16,
                                    ),
                                    foregroundColor: scheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: KioskTokens.spaceL),
                          _DebugTagsSection(
                            tags: _debugTags,
                            onClear: _clearDebugTags,
                          ),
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

/// Debug/test panel that shows the raw reads streamed from the reader's tag
/// events. For each read, the raw [RfidTag] fields are shown first, then a `|`
/// pipe separator, then the decoded EPC line — so the raw tag data reads before
/// the tag-data pipe.
class _DebugTagsSection extends StatelessWidget {
  const _DebugTagsSection({required this.tags, required this.onClear});

  final List<RfidTag> tags;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _SectionLabel(label: 'Tags (${tags.length})')),
            TextButton.icon(
              onPressed: tags.isEmpty ? null : onClear,
              icon: const Icon(Icons.clear_all, size: 20),
              label: const ButtonLabel('CLEAR'),
              style: TextButton.styleFrom(foregroundColor: scheme.secondary),
            ),
          ],
        ),
        const SizedBox(height: KioskTokens.spaceS),
        Container(
          height: 260,
          decoration: BoxDecoration(
            color: scheme.surfaceContainer,
            borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
            border: Border.all(color: scheme.outline.withValues(alpha: 0.4)),
          ),
          clipBehavior: Clip.antiAlias,
          child: tags.isEmpty
              ? Center(
                  child: Text(
                    'No tags read yet.\nStart inventory to see raw reads here.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    vertical: KioskTokens.spaceS,
                  ),
                  itemCount: tags.length,
                  separatorBuilder: (context, index) =>
                      Divider(height: 1, color: scheme.outlineVariant),
                  itemBuilder: (context, index) => _DebugTagRow(
                    tag: tags[index],
                    index: tags.length - index,
                  ),
                ),
        ),
      ],
    );
  }
}

/// A single raw read row: raw tag data (EPC, RSSI, antenna, channel, seen
/// count, time) rendered before a `|` pipe, then the tag-data pipe line.
class _DebugTagRow extends StatelessWidget {
  const _DebugTagRow({required this.tag, required this.index});

  final RfidTag tag;
  final int index;

  /// Raw tag data shown before the pipe: the fields exactly as the reader
  /// reported them.
  String get _rawTagData {
    final parts = <String>['EPC=${tag.epc}'];
    if (tag.rssi != null) parts.add('RSSI=${tag.rssi}');
    if (tag.antenna != null) parts.add('ANT=${tag.antenna}');
    if (tag.channelIndex != null) parts.add('CH=${tag.channelIndex}');
    if (tag.tagSeenCount != null) parts.add('SEEN=${tag.tagSeenCount}');
    return parts.join('  ');
  }

  /// The tag-data pipe: everything after the `|`.
  String get _tagDataPipe {
    final t = tag.readTime.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    String three(int n) => n.toString().padLeft(3, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}'
        '.${three(t.millisecond)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mono = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontFamily: 'monospace',
      color: scheme.onSurface,
      height: 1.3,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceM,
        vertical: KioskTokens.spaceS,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 36,
            child: Text(
              '#$index',
              style: mono?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: mono,
                children: [
                  TextSpan(text: _rawTagData),
                  TextSpan(
                    text: '  |  ',
                    style: mono?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(
                    text: _tagDataPipe,
                    style: mono?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kiosk-style header matching the catalog/session screens: back button, a
/// section icon + title on the start edge. No trailing action.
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
                'Reader Settings',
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

/// One antenna's editable row: enable toggle + power (dBm) + RSSI threshold.
class _AntennaRow extends StatelessWidget {
  const _AntennaRow({required this.state, required this.onToggle});

  final _AntennaFormState state;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: KioskTokens.spaceM,
        vertical: KioskTokens.spaceS,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Antenna ${state.port}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              Switch(
                value: state.enabled,
                onChanged: onToggle,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
          const SizedBox(width: KioskTokens.spaceM),
          Expanded(
            child: TextFormField(
              controller: state.powerCtrl,
              enabled: state.enabled,
              decoration: const InputDecoration(
                labelText: 'Power (dBm)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return null; // optional → reader default
                final n = double.tryParse(t);
                if (n == null || n < 0 || n > 36) return '0–36';
                return null;
              },
            ),
          ),
          const SizedBox(width: KioskTokens.spaceS),
          Expanded(
            child: TextFormField(
              controller: state.rssiCtrl,
              enabled: state.enabled,
              decoration: const InputDecoration(
                labelText: 'RSSI ≥ (dBm)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              validator: (v) {
                final t = (v ?? '').trim();
                if (t.isEmpty) return null; // optional → no threshold
                final n = int.tryParse(t);
                if (n == null || n > 0 || n < -100) return '-100–0';
                return null;
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// One recommended periodic profile: antenna count + read/idle windows and the
/// resulting per-antenna dwell (read ÷ count).
class _PeriodicRec {
  const _PeriodicRec({
    required this.antennas,
    required this.readMs,
    required this.idleMs,
  });

  final int antennas;
  final int readMs;
  final int idleMs;

  /// Per-antenna dwell = read window split evenly across the antennas.
  int get perAntennaMs => (readMs / antennas).round();

  /// Full cart refresh interval (one whole sweep + idle).
  int get cycleMs => readMs + idleMs;
}

/// Modal with recommended periodic read/idle values for 1–4 antennas.
class _PeriodicHelpDialog extends StatelessWidget {
  const _PeriodicHelpDialog();

  static const List<_PeriodicRec> _recs = [
    _PeriodicRec(antennas: 1, readMs: 400, idleMs: 200),
    _PeriodicRec(antennas: 2, readMs: 600, idleMs: 300),
    _PeriodicRec(antennas: 3, readMs: 900, idleMs: 300),
    _PeriodicRec(antennas: 4, readMs: 1200, idleMs: 400),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: KioskTokens.spaceXL),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KioskTokens.radiusLarge),
      ),
      backgroundColor: scheme.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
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
              Row(
                children: [
                  Icon(Icons.timer_outlined, color: scheme.primary),
                  const SizedBox(width: KioskTokens.spaceS),
                  Expanded(
                    child: Text(
                      'Recommended periodic values',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: KioskTokens.spaceS),
              Text(
                'The read window is split evenly across the enabled antennas — '
                'with N antennas each dwells read ÷ N. Idle is the pause after '
                'each full sweep; keep it above zero so the last antenna is not '
                'cut short.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: KioskTokens.spaceL),
              _RecTable(recs: _recs),
              const SizedBox(height: KioskTokens.spaceM),
              Container(
                padding: const EdgeInsets.all(KioskTokens.spaceM),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(KioskTokens.radiusMedium),
                ),
                child: Text(
                  'Tips: aim for ~200–300 ms per antenna. Enable only ports '
                  'that actually have an antenna connected — an empty enabled '
                  'port steals a dwell slice. Use Native periodic mode so the '
                  'reader self-cycles and every antenna gets equal airtime.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: KioskTokens.spaceM),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const ButtonLabel('GOT IT'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact table rendering the periodic recommendations.
class _RecTable extends StatelessWidget {
  const _RecTable({required this.recs});

  final List<_PeriodicRec> recs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final headerStyle = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w700,
      color: scheme.secondary,
    );
    final cellStyle = theme.textTheme.bodyMedium;

    TableRow header() => TableRow(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      children: [
        _cell('Antennas', headerStyle),
        _cell('Read (ms)', headerStyle),
        _cell('Idle (ms)', headerStyle),
        _cell('Per-antenna', headerStyle),
        _cell('Refresh', headerStyle),
      ],
    );

    TableRow row(_PeriodicRec r) => TableRow(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      children: [
        _cell('${r.antennas}', cellStyle),
        _cell('${r.readMs}', cellStyle),
        _cell('${r.idleMs}', cellStyle),
        _cell('${r.perAntennaMs} ms', cellStyle),
        _cell('~${(r.cycleMs / 1000).toStringAsFixed(1)} s', cellStyle),
      ],
    );

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(1.1),
        1: FlexColumnWidth(1.1),
        2: FlexColumnWidth(1.0),
        3: FlexColumnWidth(1.2),
        4: FlexColumnWidth(1.0),
      },
      children: [header(), ...recs.map(row)],
    );
  }

  static Widget _cell(String text, TextStyle? style) => Padding(
    padding: const EdgeInsets.symmetric(vertical: KioskTokens.spaceS),
    child: Text(text, style: style),
  );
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
    required this.vendorLabel,
    this.message,
  });

  final ReaderStatus status;
  final String vendorLabel;
  final String? message;

  Color _color(ColorScheme scheme) {
    switch (status) {
      case ReaderStatus.reading:
      case ReaderStatus.connected:
      case ReaderStatus.idle:
        return scheme.tertiary;
      case ReaderStatus.connecting:
        return scheme.secondary;
      case ReaderStatus.error:
        return scheme.error;
      case ReaderStatus.offline:
      case ReaderStatus.disconnected:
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
                  status.name.toUpperCase(),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
                Text(
                  vendorLabel,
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
    );
  }
}
