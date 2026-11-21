import '../../catalog/domain/catalog_item.dart';
import 'erp_item_code_resolver.dart';

/// Adapts a live local-catalog item to the ERP code resolver's input.
extension CatalogItemErpSource on CatalogItem {
  ErpItemSource toErpSource() =>
      ErpItemSource(barcode: barcode, model: model, name: name, attrs: attrs);
}
