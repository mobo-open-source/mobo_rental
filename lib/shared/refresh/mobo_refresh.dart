import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../features/customer/providers/customer_provider.dart';
import '../../features/dashboard/providers/dashboard_provider.dart';
import '../../features/products/provider/product_provider.dart';
import '../../features/rental_orders/providers/rental_order_provider.dart';

/// The kind of record that just changed.
enum MoboEntity { rentalOrder, product, customer }

/// Re-fetches whatever a save has just invalidated.
///
/// A record does not live on one screen. Confirming a rental order changes the
/// orders list, the dashboard's counts, today's pickups and drop-offs, and the
/// recently-created panel; editing a customer changes the customer list and the
/// dashboard's top-customers panel. Without this, the app shows the user stale
/// numbers immediately after their own edit — the one moment they are certain
/// something should have changed, and the one place a stale screen reads as a
/// bug rather than as caching.
///
/// Call it after the write succeeds and before or just after popping the form.
abstract final class MoboRefresh {
  /// Fire-and-forget refresh of everything [entity] affects.
  ///
  /// Never throws: the write has already succeeded, so a failed refresh must
  /// not surface as a failed save. Each provider reports its own error through
  /// its own state, and the user can always pull to refresh.
  static Future<void> after(BuildContext context, MoboEntity entity) async {
    final futures = <Future<void>>[];

    // Read every provider up front: an `await` invalidates the context, and
    // reading across one is what produces "used after dispose" in release.
    final dashboard = _read<DashboardProvider>(context);

    switch (entity) {
      case MoboEntity.rentalOrder:
        final orders = _read<RentalOrderProvider>(context);
        if (orders != null) {
          futures.add(orders.searchRentalOrders(context, searchQuery: null));
        }
      case MoboEntity.product:
        final products = _read<ProductProvider>(context);
        if (products != null) futures.add(products.loadProducts());
      case MoboEntity.customer:
        final customers = _read<CustomerProvider>(context);
        if (customers != null) futures.add(customers.loadCustomers());
    }

    // The dashboard aggregates all three, so every entity touches it.
    if (dashboard != null) futures.add(dashboard.refreshAll());

    await Future.wait(
      futures.map(
        (future) => future.catchError((Object error, StackTrace stack) {
        }),
      ),
    );
  }

  /// Null when the provider is not above this context, so a form opened from
  /// somewhere unusual degrades to refreshing what it can rather than throwing.
  static T? _read<T>(BuildContext context) {
    try {
      return Provider.of<T>(context, listen: false);
    } on ProviderNotFoundException {
      return null;
    }
  }
}
