import 'package:flutter/material.dart';

import '../../Core/odoo/odoo_compat.dart';
import 'mobo_search_catalog.dart';

/// The filters and group-bys Odoo's product search view defines.
///
/// Taken from `product_template_search_view` in `product/views/product_views.xml`,
/// plus the "Rental" filter `sale_renting` adds to it in
/// `sale_renting/views/product_template_views.xml` — which is `rent_ok` up to
/// Odoo 19 and `rent_periodicity` from 20, where rentals were rebuilt around a
/// period (see [OdooCompat.usesRentPeriodicity]).
///
/// Odoo 18 reworked product types: 17 has a separate storable `product` type
/// and prices favourites off `priority`, while 18 and 19 fold storables into
/// `consu`, add `combo`, and use `is_favorite`. Asking a 17 server for
/// `type = 'consu'` alone would silently hide every storable product, so the
/// list is chosen per server rather than merged.
abstract final class ProductSearchCatalog {
  /// True for the servers that still have a distinct storable product type.
  static bool _isLegacyTypes(OdooCompat compat) => compat.major < 18;

  /// This is the Rental app, so the product list is the rentable one — Odoo
  /// ticks the same filter itself via `search_default_filter_to_rent`.
  static List<List<dynamic>> baseDomain(OdooCompat compat) =>
      compat.rentableProductDomain;

  static List<MoboSearchFilter> filters(OdooCompat compat) {
    final legacy = _isLegacyTypes(compat);

    return [
      // Product type. Section 0 — these are alternatives, so ticking two widens.
      if (legacy)
        MoboSearchFilter(
          id: 'consumable',
          label: 'Products',
          section: 0,
          leaves: (_) => [
            [
              'type',
              'in',
              ['consu', 'product'],
            ],
          ],
        )
      else
        MoboSearchFilter(
          id: 'goods',
          label: 'Goods',
          section: 0,
          leaves: (_) => [
            ['type', '=', 'consu'],
          ],
        ),
      MoboSearchFilter(
        id: 'services',
        label: 'Services',
        section: 0,
        leaves: (_) => [
          ['type', '=', 'service'],
        ],
      ),
      if (!legacy)
        MoboSearchFilter(
          id: 'combo',
          label: 'Combo',
          section: 0,
          leaves: (_) => [
            ['type', '=', 'combo'],
          ],
        ),

      // What the product can be used for.
      MoboSearchFilter(
        id: 'filter_to_sell',
        label: legacy ? 'Can be Sold' : 'Sales',
        section: 1,
        leaves: (_) => [
          ['sale_ok', '=', true],
        ],
      ),
      MoboSearchFilter(
        id: 'filter_to_purchase',
        label: legacy ? 'Can be Purchased' : 'Purchase',
        section: 1,
        leaves: (_) => [
          ['purchase_ok', '=', true],
        ],
      ),

      MoboSearchFilter(
        id: 'favorites',
        label: 'Favorites',
        section: 2,
        // 17 has no `is_favorite`; its starred products carry priority '1'.
        leaves: (_) => legacy
            ? [
                ['priority', '=', '1'],
              ]
            : [
                ['is_favorite', '=', true],
              ],
      ),

      MoboSearchFilter(
        id: 'inactive',
        label: 'Archived',
        section: 3,
        leaves: (_) => [
          ['active', '=', false],
        ],
      ),
    ];
  }

  /// Headings for the separator groups, so a row of chips says what it is
  /// narrowing. Odoo's `<separator/>` carries no name of its own, so these
  /// describe the field each group actually filters. A group with no entry
  /// here renders its chips unheaded.
  static Map<int, String> sectionLabels() => const {
    0: 'Type',
    1: 'Usage',
    // Its own separator group in Odoo, so it cannot be folded into Usage or
    // Status without changing how the filters combine. "Other" rather than
    // "Favorites", which would just repeat the only chip under it.
    2: 'Other',
    3: 'Status',
  };

  static List<MoboGroupByOption> groupBys(OdooCompat compat) => [
    MoboGroupByOption(
      // Renamed in 18: 17 groups on `detailed_type`, which is the field that
      // still distinguishes storable from consumable there.
      field: _isLegacyTypes(compat) ? 'detailed_type' : 'type',
      label: 'Product Type',
      description: 'Group products by goods, service or combo',
      icon: Icons.category_outlined,
    ),
    const MoboGroupByOption(
      field: 'categ_id',
      label: 'Product Category',
      description: 'Group products by their category',
      icon: Icons.folder_outlined,
    ),
    const MoboGroupByOption(
      field: 'uom_id',
      label: 'Unit of Measure',
      description: 'Group products by the unit they are sold in',
      icon: Icons.straighten_outlined,
    ),
  ];

  /// Odoo's own search field: internal reference, name or barcode.
  static List<dynamic> searchDomain(String query) => [
    '|',
    '|',
    ['default_code', 'ilike', query],
    ['name', 'ilike', query],
    ['barcode', 'ilike', query],
  ];
}
