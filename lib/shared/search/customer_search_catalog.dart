import 'package:flutter/material.dart';

import '../../Core/odoo/odoo_compat.dart';
import 'mobo_search_catalog.dart';

/// The filters and group-bys Odoo's partner search view defines.
///
/// Taken from `view_res_partner_filter` in `base/views/res_partner_views.xml`.
/// The view is stable across 17, 18 and 19 apart from 19 renaming
/// "Individuals" to "Persons". Odoo 20 then rebuilt the partner's company
/// concept (see [OdooCompat.partnerHasCompanyFields]): it replaced the Persons
/// and Companies filters with "Subject to VAT", and dropped the company
/// registry from the search field.
///
/// The view's "Properties" grouping, added in 19, is deliberately not offered:
/// the web client expands it into one group-by per property the database
/// defines (`properties.<name>`), which this app cannot enumerate, and asking
/// the server to group by the bare field fails on every release that has it
/// ("Wrong property field value name").
abstract final class CustomerSearchCatalog {
  /// This list is the customer list, so it carries Odoo's own `customer_rank`
  /// restriction rather than offering every contact in the database.
  static const List<List<dynamic>> baseDomain = [
    ['customer_rank', '>', 0],
  ];

  static List<MoboSearchFilter> filters(OdooCompat compat) => [
    if (compat.partnerHasCompanyFields) ...[
      MoboSearchFilter(
        id: 'type_person',
        // 19 renamed this; the domain is unchanged.
        label: compat.major >= 19 ? 'Persons' : 'Individuals',
        section: 0,
        leaves: (_) => [
          ['is_company', '=', false],
        ],
      ),
      MoboSearchFilter(
        id: 'type_company',
        label: 'Companies',
        section: 0,
        leaves: (_) => [
          ['is_company', '=', true],
        ],
      ),
    ] else
      // What 20 offers in their place. `is_company` still exists there, but is
      // derived from this very flag, so a filter on it would only be this one
      // under a name the web client no longer shows.
      MoboSearchFilter(
        id: 'filter_vat_set',
        label: 'Subject to VAT',
        section: 0,
        leaves: (_) => [
          ['has_vat', '=', true],
        ],
      ),
    MoboSearchFilter(
      id: 'inactive',
      label: 'Archived',
      section: 1,
      leaves: (_) => [
        ['active', '=', false],
      ],
    ),
  ];

  /// Headings for the separator groups. See
  /// [ProductSearchCatalog.sectionLabels].
  static Map<int, String> sectionLabels([OdooCompat? compat]) => {
    0: (compat?.partnerHasCompanyFields ?? true) ? 'Contact Type' : 'Tax',
    1: 'Status',
  };

  static List<MoboGroupByOption> groupBys() => [
    const MoboGroupByOption(
      field: 'user_id',
      label: 'Salesperson',
      description: 'Group customers by who looks after them',
      icon: Icons.person_outline,
    ),
    const MoboGroupByOption(
      field: 'parent_id',
      label: 'Company',
      description: 'Group contacts under the company they belong to',
      icon: Icons.business_outlined,
    ),
    const MoboGroupByOption(
      field: 'country_id',
      label: 'Country',
      description: 'Group customers by country',
      icon: Icons.public_outlined,
    ),
  ];

  /// Odoo's own search field: name, reference, email, VAT or company registry.
  ///
  /// The registry is left out where the server has no such field — naming it
  /// fails every customer search on Odoo 20, not just the ones that would have
  /// matched it.
  static List<dynamic> searchDomain(OdooCompat compat, String query) {
    final leaves = <List<dynamic>>[
      ['complete_name', 'ilike', query],
      ['ref', 'ilike', query],
      ['email', 'ilike', query],
      ['vat', 'ilike', query],
      if (compat.partnerHasCompanyFields) ['company_registry', 'ilike', query],
    ];
    // One '|' for each leaf after the first, so they OR together.
    return [for (var i = 1; i < leaves.length; i++) '|', ...leaves];
  }
}
