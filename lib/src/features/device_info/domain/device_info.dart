/// A GPU rendering engine Flutter (Impeller) can run on Android.
enum RenderingEngine {
  vulkan('Vulkan'),
  openGles('OpenGL ES');

  const RenderingEngine(this.displayName);

  /// Name as shown to people (not translated: these are product names).
  final String displayName;

  /// Parses the engine's own name for it ("Vulkan", "OpenGLES"); null when
  /// [raw] is unknown or missing.
  static RenderingEngine? tryParse(String? raw) {
    final value = raw?.toLowerCase();
    if (value == null || value.isEmpty) return null;
    if (value.contains('vulkan')) return RenderingEngine.vulkan;
    if (value.contains('gl')) return RenderingEngine.openGles;
    return null;
  }
}

/// Facts about the kiosk device and its graphics, read from the Android side.
///
/// Flutter selects the [selectedEngine] automatically at startup from the
/// engines the device supports — Vulkan when its driver passes Flutter's
/// checks, OpenGL ES otherwise. Nothing in the app overrides that choice.
class DeviceInfo {
  const DeviceInfo({
    this.manufacturer,
    this.model,
    this.androidRelease,
    this.sdkInt,
    this.gpu,
    this.selectedEngine,
    this.vulkanVersion,
    this.glesVersion,
  });

  factory DeviceInfo.fromMap(Map<String, Object?> map) => DeviceInfo(
    manufacturer: map['manufacturer'] as String?,
    model: map['model'] as String?,
    androidRelease: map['androidRelease'] as String?,
    sdkInt: map['sdkInt'] as int?,
    gpu: map['gpu'] as String?,
    selectedEngine: RenderingEngine.tryParse(map['activeBackend'] as String?),
    vulkanVersion: map['vulkanVersion'] as String?,
    glesVersion: map['glesVersion'] as String?,
  );

  final String? manufacturer;
  final String? model;

  /// Android version name, e.g. "15".
  final String? androidRelease;

  /// Android API level, e.g. 35.
  final int? sdkInt;

  /// GPU name, e.g. "PowerVR B-Series BXM-4-64".
  final String? gpu;

  /// The engine Flutter selected; null when it couldn't be determined.
  final RenderingEngine? selectedEngine;

  /// Vulkan version the hardware driver supports, e.g. "1.3.0"; null = none.
  final String? vulkanVersion;

  /// OpenGL ES version the device supports, e.g. "3.2"; null = unknown.
  final String? glesVersion;

  bool get supportsVulkan => vulkanVersion != null;
  bool get supportsOpenGles => glesVersion != null;

  /// The engines the device supports, in Flutter's order of preference.
  List<RenderingEngine> get supportedEngines => [
    if (supportsVulkan) RenderingEngine.vulkan,
    if (supportsOpenGles) RenderingEngine.openGles,
  ];

  /// The device has Vulkan, yet Flutter chose OpenGL ES — it rejected this
  /// GPU's Vulkan driver.
  bool get vulkanDriverRejected =>
      supportsVulkan && selectedEngine == RenderingEngine.openGles;

  /// "Manufacturer Model", without repeating a manufacturer the model already
  /// starts with.
  String? get deviceName {
    final m = model?.trim() ?? '';
    final maker = manufacturer?.trim() ?? '';
    if (m.isEmpty) return maker.isEmpty ? null : maker;
    if (maker.isEmpty || m.toLowerCase().startsWith(maker.toLowerCase())) {
      return m;
    }
    return '$maker $m';
  }

  @override
  String toString() =>
      'DeviceInfo(device: $deviceName, android: $androidRelease/$sdkInt, '
      'gpu: $gpu, engine: ${selectedEngine?.displayName}, '
      'vulkan: $vulkanVersion, gles: $glesVersion)';
}
