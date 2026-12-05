import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';

Map<String, dynamic> order(Map<String, dynamic> extra) => {
  'id': 1,
  'name': 'S00001',
  'partner_id': [7, 'Acme'],
  'amount_total': 10.0,
  'rental_status': 'draft',
  ...extra,
};

void main() {
  group('RentalOrderItem.onlinePayment', () {
    test('up to Odoo 19 it is `require_payment`', () {
      expect(
        RentalOrderItem.fromJson(order({'require_payment': true})).onlinePayment,
        isTrue,
      );
      expect(
        RentalOrderItem.fromJson(order({'require_payment': false})).onlinePayment,
        isFalse,
      );
    });

    test('`require_payment` wins even if a prepayment percentage is present',
        () {
      expect(
        RentalOrderItem.fromJson(
          order({'require_payment': false, 'prepayment_percent': 1.0}),
        ).onlinePayment,
        isFalse,
      );
    });

    test('Odoo 20 removed it: payment is required when there is a prepayment',
        () {
      expect(
        RentalOrderItem.fromJson(order({'prepayment_percent': 0.5})).onlinePayment,
        isTrue,
      );
      expect(
        RentalOrderItem.fromJson(order({'prepayment_percent': 0.0})).onlinePayment,
        isFalse,
      );
      expect(
        RentalOrderItem.fromJson(order({'prepayment_percent': false})).onlinePayment,
        isFalse,
      );
    });

    test('with neither field it is simply off', () {
      expect(RentalOrderItem.fromJson(order({})).onlinePayment, isFalse);
    });
  });
}
