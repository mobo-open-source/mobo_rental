import 'package:flutter/material.dart';

import '../../Core/odoo/odoo_compat.dart';
import 'mobo_search_catalog.dart';

/// The filters and group-bys Odoo's rental order search view defines.
///
/// Taken from `sale_renting/views/sale_order_views.xml` — `rental_order_view_search`
/// and the `rental_order_view_search_without_searchpanel` that extends it. The
/// view is the same in 17, 18 and 19; only the way the two date filters are
/// written differs (19 uses `'today'` / `'+1H'` shorthand where 17 and 18 spell
/// out Python datetime expressions), and both sides evaluate to the same
/// instants, which this computes locally anyway. Odoo 20 keeps every domain and
/// only shortens the label "To Do Today" to "Today".
abstract final class RentalOrderSearchCatalog {
  /// `is_rental_order` is not offered as a filter here.
  ///
  /// Odoo ticks it by default via `search_default_from_rental` and this app
  /// only ever shows rental orders, so it belongs in every query rather than
  /// being something the user can untick and reveal plain sales orders.
  static const List<List<dynamic>> baseDomain = [
    ['is_rental_order', '=', true],
  ];

  /// Odoo's `rental_status` selection, from `RENTAL_STATUS` in
  /// `sale_renting/models/sale_order.py`.
  ///
  /// The stored value and the label differ on purpose: `rental_status` is the
  /// *next action*, so an order waiting to be picked up is stored `pickup` and
  /// shown "Reserved".
  static const Map<String, String> rentalStatusLabels = {
    'draft': 'Quotation',
    'sent': 'Quotation Sent',
    'pickup': 'Reserved',
    'return': 'Pickedup',
    'returned': 'Returned',
    'cancel': 'Cancelled',
  };

  /// Colour per `rental_status`. The single place this lives now — it used
  /// to be a hand-copied switch statement in five different widgets (the
  /// order card, the detail view, and three dashboard cards), each of which
  /// independently forgot 'sent' and drew it white-on-white or with an empty
  /// label. One of them also spelled 'draft' as "Qutation".
  static const Map<String, Color> rentalStatusColors = {
    // The billing app's status palette (StatusColors): draft orange, sent
    // blue, done green, cancelled red, secondary teal.
    'draft': Color(0xFFF97316),
    'sent': Color(0xFF3B82F6),
    'pickup': Color(0xFF14B8A6),
    'return': Color(0xFF3B82F6),
    'returned': Color(0xFF00A63E),
    'cancel': Color(0xFFEF4444),
  };


  /// A confirmed but non-rental sale order — 'sale' is not itself a
  /// `rental_status` value, but some screens pass the base order state
  /// through the same label/colour lookup.
  static const Color saleOrderColor = Color(0xFF00A63E);

  /// Grey, not white: a status this app does not recognise should look
  /// unstyled, not invisible on a white card.
  static const Color unknownStatusColor = Color(0xFF6B7280);

  /// The label for a `rental_status`, or for the base order state on a
  /// screen that has not distinguished the two.
  static String statusLabel(String status) {
    final key = status.toLowerCase();
    if (key == 'sale') return 'Sale Order';
    return rentalStatusLabels[key] ?? status;
  }

  /// The colour for a `rental_status`, or for the base order state.
  static Color statusColor(String status) {
    final key = status.toLowerCase();
    if (key == 'sale') return saleOrderColor;
    return rentalStatusColors[key] ?? unknownStatusColor;
  }

  static List<MoboSearchFilter> filters(OdooCompat compat) => [
    MoboSearchFilter(
      id: 'my_rental_orders',
      label: 'My Orders',
      section: 0,
      leaves: (ctx) => [
        ['user_id', '=', ctx.uid],
      ],
    ),

    // Odoo's own "To Do Today" ("Today" on 20) and "Late", which share a
    // separator.
    MoboSearchFilter(
      id: 'filter_today',
      label: compat.usesRentPeriodicity ? 'Today' : 'To Do Today',
      section: 1,
      leaves: (ctx) {
        final startOfDay = DateTime(ctx.now.year, ctx.now.month, ctx.now.day);
        final startOfNextDay = startOfDay.add(const Duration(days: 1));
        return [
          ['next_action_date', '>=', ctx.odooDateTime(startOfDay)],
          ['next_action_date', '<', ctx.odooDateTime(startOfNextDay)],
        ];
      },
    ),
    MoboSearchFilter(
      id: 'rental_late_orders',
      label: 'Late',
      section: 1,
      leaves: (ctx) => [
        [
          'rental_status',
          'in',
          ['pickup', 'return'],
        ],
        // Odoo's "+1H": an order is late once its next action is less than an
        // hour away, not once the deadline has already passed.
        [
          'next_action_date',
          '<',
          ctx.odooDateTime(ctx.now.add(const Duration(hours: 1))),
        ],
      ],
    ),

    // From the `_without_searchpanel` view, which is what the Rental app's
    // Pickup and Return menus use.
    MoboSearchFilter(
      id: 'filter_to_pickup',
      label: 'To Pickup',
      section: 2,
      leaves: (_) => [
        ['rental_status', '=', 'pickup'],
      ],
    ),
    MoboSearchFilter(
      id: 'filter_to_return',
      label: 'To Return',
      section: 2,
      leaves: (_) => [
        ['rental_status', '=', 'return'],
      ],
    ),

    // Not in Odoo's rental search view, which reaches these through the
    // searchpanel on `rental_status` instead. Offered here because this app has
    // no searchpanel and they are the two states the list is most often cut by.
    MoboSearchFilter(
      id: 'state_quotation',
      label: 'Quotation',
      section: 2,
      leaves: (_) => [
        [
          'rental_status',
          'in',
          ['draft', 'sent'],
        ],
      ],
    ),
    MoboSearchFilter(
      id: 'state_returned',
      label: 'Returned',
      section: 2,
      leaves: (_) => [
        ['rental_status', '=', 'returned'],
      ],
    ),
    MoboSearchFilter(
      id: 'state_cancelled',
      label: 'Cancelled',
      section: 2,
      leaves: (_) => [
        ['state', '=', 'cancel'],
      ],
    ),
  ];

  /// Headings for the separator groups. See
  /// [ProductSearchCatalog.sectionLabels].
  static Map<int, String> sectionLabels() => const {
    0: 'Ownership',
    1: 'Schedule',
    2: 'Status',
  };

  /// The `<group>` at the foot of the search view: Status, then Salesperson and
  /// Customer after a separator.
  static List<MoboGroupByOption> groupBys() => const [
    MoboGroupByOption(
      field: 'rental_status',
      label: 'Status',
      description: 'Group orders by where they are in the rental flow',
      icon: Icons.flag_outlined,
    ),
    MoboGroupByOption(
      field: 'user_id',
      label: 'Salesperson',
      description: 'Group orders by who owns them',
      icon: Icons.person_outline,
    ),
    MoboGroupByOption(
      field: 'partner_id',
      label: 'Customer',
      description: 'Group orders by customer',
      icon: Icons.business_outlined,
    ),
    MoboGroupByOption(
      field: 'state',
      label: 'Order Status',
      description: 'Group orders by quotation, confirmed or cancelled',
      icon: Icons.assignment_outlined,
    ),
  ];

  /// What Odoo's own search field matches on, from the view's `filter_domain`:
  /// order reference, the customer's reference, or the customer.
  static List<dynamic> searchDomain(String query) => [
    '|',
    '|',
    ['name', 'ilike', query],
    ['client_order_ref', 'ilike', query],
    ['partner_id', 'ilike', query],
  ];
}
