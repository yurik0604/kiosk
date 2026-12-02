import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk/src/features/erp/data/erp_item_code_resolver.dart';
import 'package:kiosk/src/features/erp/domain/sale_settings.dart';

void main() {
  ErpItemSource item({
    String model = '3610232',
    Map<String, String> attrs = const {},
  }) =>
      ErpItemSource(
        barcode: '7290001064610',
        model: model,
        name: 'טייץ ארוך בייסיק',
        attrs: attrs,
      );

  const resolver = ErpItemCodeResolver(ErpFieldMap());

  test('dedicated code attributes win; descriptions come from the names', () {
    final r = resolver.resolve(item(attrs: {
      'color_code': '002',
      'color': '002 שחור',
      'size_code': '12M',
      'size': '6-12M',
    }));
    expect(r.isOk, isTrue);
    expect(r.codes!.itemCode, '3610232');
    expect(r.codes!.colorCode, '002');
    expect(r.codes!.colorDesc, 'שחור', reason: 'code prefix stripped');
    expect(r.codes!.sizeCode, '12M');
    expect(r.codes!.sizeDesc, '6-12M');
  });

  test('color code taken from a "code name" description', () {
    final r = resolver.resolve(item(attrs: {'color': '002 שחור', 'size': 'M'}));
    expect(r.codes!.colorCode, '002');
    expect(r.codes!.colorDesc, 'שחור');
    expect(r.codes!.sizeCode, 'M', reason: 'a size is its own code');
  });

  test('a code-only color is used as both code and description', () {
    final r = resolver.resolve(item(attrs: {'color': '00', 'size': '42'}));
    expect(r.codes!.colorCode, '00');
    expect(r.codes!.colorDesc, '00');
  });

  test('a plain color name has no code: default, else an issue', () {
    final attrs = {'color': 'אבן', 'size': 'M'};
    final r = resolver.resolve(item(attrs: attrs));
    expect(r.issue!.reason, ErpItemIssueReason.missingColor);

    const withDefault =
        ErpItemCodeResolver(ErpFieldMap(defaultColorCode: '0'));
    final d = withDefault.resolve(item(attrs: attrs));
    expect(d.codes!.colorCode, '0');
    expect(d.codes!.colorDesc, 'אבן');
  });

  test('missing size uses the default size code, else is an issue', () {
    final attrs = {'color': '002 שחור'};
    expect(resolver.resolve(item(attrs: attrs)).issue!.reason,
        ErpItemIssueReason.missingSize);
    const withDefault = ErpItemCodeResolver(ErpFieldMap(defaultSizeCode: '00'));
    expect(withDefault.resolve(item(attrs: attrs)).codes!.sizeCode, '00');
  });

  test('codes are never truncated; over-long codes are issues', () {
    expect(
      resolver.resolve(item(attrs: {'color': '002 x', 'size': 'XXXXXL'}))
          .issue!
          .reason,
      ErpItemIssueReason.sizeCodeTooLong,
    );
    expect(
      resolver.resolve(item(model: '1234567890123456', attrs: {
        'color': '002 x',
        'size': 'M',
      })).issue!.reason,
      ErpItemIssueReason.itemCodeTooLong,
    );
    expect(resolver.resolve(item(model: '')).issue!.reason,
        ErpItemIssueReason.missingItemCode);
  });

  test('descriptions are truncated to 15 chars', () {
    final r = resolver.resolve(item(attrs: {
      'color': '7 ירוק זית כהה מאוד מאוד',
      'size': 'M',
    }));
    expect(r.codes!.colorDesc.length, 15);
  });

  test('field map can point at first-class fields and custom attr keys', () {
    const custom = ErpItemCodeResolver(ErpFieldMap(
      itemCode: 'sku',
      colorDesc: 'צבע',
      sizeDesc: 'מידה',
    ));
    final r = custom.resolve(item(attrs: {
      'sku': '36102322812M',
      'צבע': '12 אבן',
      'מידה': '6-12M',
    }));
    expect(r.codes!.itemCode, '36102322812M');
    expect(r.codes!.colorCode, '12');
    expect(r.codes!.sizeCode, '6-12M');
  });
}
