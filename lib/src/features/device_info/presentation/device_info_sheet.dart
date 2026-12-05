import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_version.dart';
import '../../../core/config/build_stamp.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/info_table.dart';
import '../../../core/widgets/kiosk_sheet.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/device_info_service.dart';
import '../domain/device_info.dart';

/// Opens the read-only device info panel: the device, its screen and
/// animation speed, the GPU, the rendering engines the device supports and the
/// one Flutter selected automatically.
Future<void> showDeviceInfoSheet(BuildContext context) => showKioskSheet<void>(
  context: context,
  builder: (_) => const DeviceInfoSheet(),
);

class DeviceInfoSheet extends ConsumerWidget {
  const DeviceInfoSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final infoAsync = ref.watch(deviceInfoProvider);
    final info = infoAsync.value;

    return KioskSheetFrame(
      header: KioskSheetTitle(
        title: l10n.menuDeviceInfo,
        subtitle: info?.deviceName,
        closeTooltip: l10n.deviceInfoClose,
        leading: Icon(
          Icons.developer_board_rounded,
          size: 32,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      closeLabel: l10n.deviceInfoClose,
      sections: infoAsync.isLoading
          ? const [
              Padding(
                padding: EdgeInsets.symmetric(vertical: KioskTokens.spaceXL),
                child: Center(child: CircularProgressIndicator()),
              ),
            ]
          : [
              InfoSection(
                title: l10n.deviceInfoDevice,
                child: InfoTable(
                  rows: _deviceRows(
                    context,
                    l10n,
                    info,
                    ref.watch(appVersionProvider).value,
                  ),
                ),
              ),
              InfoSection(
                title: l10n.graphics,
                child: InfoTable(rows: _graphicsRows(l10n, info)),
              ),
              if (info?.vulkanDriverRejected ?? false)
                _Note(text: l10n.graphicsVulkanRejected),
            ],
    );
  }

  List<InfoRowData> _deviceRows(
    BuildContext context,
    AppLocalizations l10n,
    DeviceInfo? info,
    AppVersion? version,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final unknown = l10n.graphicsUnknown;
    // What Flutter goes by: the system switch that turns animations off. (The
    // Developer-options speed scales don't affect Flutter animations.)
    final animationsOff = MediaQuery.disableAnimationsOf(context);

    return [
      InfoRowData(l10n.deviceInfoDevice, info?.deviceName ?? unknown),
      InfoRowData(
        l10n.deviceInfoAppVersion,
        version == null ? unknown : '${version.name} (${version.buildNumber})',
        ltr: true,
      ),
      InfoRowData(l10n.deviceInfoBuild, kBuildStamp, ltr: true),
      InfoRowData(
        l10n.deviceInfoAndroid,
        info?.androidRelease == null
            ? unknown
            : l10n.deviceInfoAndroidVersion(
                info!.androidRelease!,
                info.sdkInt?.toString() ?? '?',
              ),
        ltr: true,
      ),
      InfoRowData(l10n.deviceInfoScreen, _screen(context), ltr: true),
      InfoRowData(
        l10n.deviceInfoAnimations,
        animationsOff
            ? l10n.deviceInfoAnimationsOff
            : l10n.deviceInfoAnimationsOn,
        // Off means every sheet and transition just appears.
        valueColor: animationsOff ? scheme.error : null,
      ),
    ];
  }

  List<InfoRowData> _graphicsRows(AppLocalizations l10n, DeviceInfo? info) {
    final unknown = l10n.graphicsUnknown;
    String support(String? version) => version == null
        ? l10n.graphicsNotSupported
        : l10n.graphicsSupported(version);

    return [
      InfoRowData(l10n.graphicsGpu, info?.gpu ?? unknown, ltr: true),
      InfoRowData(
        l10n.graphicsRenderingEngine,
        info?.selectedEngine == null
            ? unknown
            : l10n.graphicsEngineAutomatic(info!.selectedEngine!.displayName),
      ),
      InfoRowData(
        RenderingEngine.vulkan.displayName,
        info == null ? unknown : support(info.vulkanVersion),
      ),
      InfoRowData(
        RenderingEngine.openGles.displayName,
        info == null ? unknown : support(info.glesVersion),
      ),
    ];
  }

  /// Physical resolution and density, e.g. "800 × 1280 px · 160 dpi".
  static String _screen(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final width = (size.width * ratio).round();
    final height = (size.height * ratio).round();
    // Android's baseline density: 1 logical pixel = 1 physical pixel at 160 dpi.
    final dpi = (ratio * 160).round();
    return '$width × $height px · $dpi dpi';
  }
}

/// An explanatory line under the tables.
class _Note extends StatelessWidget {
  const _Note({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          Icons.info_outline_rounded,
          size: 22,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: KioskTokens.spaceXS),
        Expanded(
          child: Text(
            text,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
