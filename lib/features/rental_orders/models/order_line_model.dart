import 'package:mobo_rental/features/rental_orders/models/tax_model.dart';

/// A line of the order that is being created or edited.
class ProductLine {
  /// The `sale.order.line` id, or a negative number for a line that exists
  /// only on screen.
  ///
  /// A new order holds its lines locally until the user presses Create, so
  /// they have no server id yet. A negative sentinel keeps this field
  /// non-null — it is used as a map key and passed around widely — while
  /// still being unmistakable for a real id.
  final int id;
  final int productId;
  final String name;
  final double price;
  final int quantity;
  final List<TaxModel> taxes;
  final double subtotal;
  final double tax;
  final double lineTotal;

  /// True while this line exists only on screen.
  bool get isUnsaved => id < 0;

  ProductLine({
    required this.id,
    required this.productId,
    required this.name,
    required this.price,
    required this.quantity,
    required this.taxes,
    required this.subtotal,
    required this.tax,
    required this.lineTotal,
  });
}
