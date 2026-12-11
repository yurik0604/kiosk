import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../barcode/barcode_scanner_service.dart';

/// Hands the USB barcode scanner's scans to [onScan] while this widget is in
/// the tree, ahead of any screen below it (see [BarcodeScannerService.claim]).
///
/// Scans are captured app-wide by the [BarcodeScannerService] — even when no
/// text field is focused — so wrapping a screen (or a dialog's content) in
/// this widget is all it takes to receive them.
class BarcodeScannerListener extends ConsumerStatefulWidget {
  const BarcodeScannerListener({
    super.key,
    required this.onScan,
    required this.child,
  });

  /// Called with the decoded barcode when a scan completes.
  final ValueChanged<String> onScan;

  final Widget child;

  @override
  ConsumerState<BarcodeScannerListener> createState() =>
      _BarcodeScannerListenerState();
}

class _BarcodeScannerListenerState
    extends ConsumerState<BarcodeScannerListener> {
  late final BarcodeScanClaim _claim;

  @override
  void initState() {
    super.initState();
    // Reads the latest widget's callback, so a rebuilt parent's new closure
    // takes effect without re-claiming.
    _claim = ref
        .read(barcodeScannerServiceProvider)
        .claim((code) => widget.onScan(code));
  }

  @override
  void dispose() {
    _claim.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
