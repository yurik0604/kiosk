/// Formats a percentage value for display without the `%` sign: whole numbers
/// drop the decimals (`10`), others keep one place (`7.5`).
String formatPercent(double pct) {
  if (pct == pct.roundToDouble()) return pct.toStringAsFixed(0);
  return pct.toStringAsFixed(1);
}
