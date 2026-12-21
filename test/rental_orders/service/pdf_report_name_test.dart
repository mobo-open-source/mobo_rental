import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/rental_orders/service/pdf_service_custom.dart';

void main() {
  test('every PDF type names a real report action', () {
    // `sale.report_saleorder_raw` is only a QWeb template. Odoo 19 rendered it
    // anyway; Odoo 20 refuses ("expected ir.actions.report") with HTTP 500.
    // `sale.report_saleorder` is the report action, and titles itself
    // "Quotation" or "Order" from the order's state, so it serves both.
    for (final type in SalePdfType.values) {
      expect(getSaleReportName(type), 'sale.report_saleorder');
      expect(getSaleReportName(type), isNot(endsWith('_raw')));
    }
  });
}
