import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// A payment brand's logo from the app's assets — SVG or raster, picked by the
/// file's extension — scaled to fit [width] × [height] without distortion.
class PaymentLogo extends StatelessWidget {
  const PaymentLogo({
    super.key,
    required this.asset,
    required this.semanticLabel,
    this.width,
    this.height,
  });

  final String asset;

  /// The brand's name, read out instead of the image.
  final String semanticLabel;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    if (asset.endsWith('.svg')) {
      return SvgPicture.asset(
        asset,
        width: width,
        height: height,
        semanticsLabel: semanticLabel,
      );
    }
    return Image.asset(
      asset,
      width: width,
      height: height,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: semanticLabel,
    );
  }
}
