import 'package:flutter/material.dart';
import 'package:mobo_rental/Core/odoo/odoo_calls.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/Core/services/review_service.dart';
import 'package:mobo_rental/features/customer/providers/cusyomer_field_get_service.dart';
import 'package:mobo_rental/shared/search/customer_search_catalog.dart';
import 'package:mobo_rental/shared/search/mobo_search_catalog.dart';

/// Provider for managing customer lists, search, pagination, and grouping.
class CustomerProvider extends ChangeNotifier {
  // ==========================================
  // STATE VARIABLES
  // ==========================================
  List<dynamic> _customers = [];
  bool _isLoading = true;
  String? _error;
  bool _isAdmin = false;
  // Pagination
  int _currentOffset = 0;
  final int _limit = 40;
  int _totalCount = 0;
  String _currentSearchQuery = '';

  // Filter State — ids from CustomerSearchCatalog, which mirrors Odoo's own
  // partner search view for the connected server's version.
  Set<String> _selectedFilterIds = {};
  DateTime? _startDate;
  DateTime? _endDate;

  // Grouping State
  Map<String, String> _groupByOptions = {};
  String? _selectedGroupBy;
  Map<String, int> _groupSummary = {};
  Map<String, List<dynamic>> _loadedGroups = {};

  // [UPDATED] Stores the specific Odoo domain for each group
  final Map<String, dynamic> _groupDomainLookup = {};

  bool _isFieldsFetched = false;
  List<String> _availableFields = [];

  // ==========================================
  // GETTERS
  // ==========================================
  List<dynamic> get customers => _customers;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get totalCount => _totalCount;
  int get currentOffset => _currentOffset;
  int get limit => _limit;
  bool get isAdmin => _isAdmin;
  Set<String> get selectedFilterIds => _selectedFilterIds;

  /// The filters this server actually offers.
  List<MoboSearchFilter> get availableFilters =>
      CustomerSearchCatalog.filters(OdooCompat.cached);

  List<MoboGroupByOption> get availableGroupBys =>
      CustomerSearchCatalog.groupBys();

  /// The section heading for records with no value in the grouped field.
  ///
  /// "Undefined" said nothing about what was missing — grouping by Country
  /// and by Salesperson both landed there with the same label. Naming the
  /// field instead ("No Country", "No Salesperson") makes the empty group as
  /// self-explanatory as every other one, which already reads as the value
  /// itself.
  String get _undefinedGroupLabel {
    final field = _selectedGroupBy;
    for (final option in availableGroupBys) {
      if (option.field == field) return 'No ${option.label}';
    }
    return 'Not Set';
  }

  DateTime? get startDate => _startDate;
  DateTime? get endDate => _endDate;

  Map<String, String> get groupByOptions => _groupByOptions;
  String? get selectedGroupBy => _selectedGroupBy;
  Map<String, int> get groupSummary => _groupSummary;
  Map<String, List<dynamic>> get loadedGroups => _loadedGroups;
  bool get isGrouped => _selectedGroupBy != null;

  bool get hasNextPage => _currentOffset + _limit < _totalCount;
  bool get hasPreviousPage => _currentOffset > 0;

  /// Ticked filters, plus the date range as one.
  int get activeFiltersCount =>
      _selectedFilterIds.length +
      ((_startDate != null || _endDate != null) ? 1 : 0);

  int get startRecord => _totalCount == 0 ? 0 : _currentOffset + 1;
  int get endRecord => (_currentOffset + _limit) > _totalCount
      ? _totalCount
      : (_currentOffset + _limit);

  // ==========================================
  // CORE METHODS
  // ==========================================

  /// Clears all customer data and resets filters/pagination.
  Future<void> clearData() async {
    _customers.clear();
    // True, not false — see the matching comment in
    // ProductProvider.clearData. A screen that sees "not loading, nothing to
    // show" on its first build renders the empty state for a frame before
    // its own refetch (triggered because the list is now empty) flips this
    // back; true is this field's own fresh-provider default and skips that.
    _isLoading = true;
    _error = null;
    _currentOffset = 0;
    _totalCount = 0;
    _currentSearchQuery = '';
    _selectedFilterIds = {};
    _startDate = null;
    _endDate = null;
    _selectedGroupBy = null;
    _groupSummary.clear();
    _loadedGroups.clear();
    _groupDomainLookup.clear(); // Clear domains
    _isFieldsFetched = false;
    _availableFields.clear();
    // Rights belong to the previous account: a stale _isAdmin makes the next
    // read ask for `total_invoiced`, which a non-accounting user can't read.
    _permissionsLoaded = false;
    _isAdmin = false;
    _canViewCustomerDetails = false;
    notifyListeners();
  }

  bool get canViewCustomerDetails => _canViewCustomerDetails;
  bool get permissionsLoaded => _permissionsLoaded;

  bool _canViewCustomerDetails = false;
  bool _permissionsLoaded = false;

  /// Loads user permissions for viewing customer details and admin features.
  Future<void> loadPermissions() async {
    try {
      final client = await OdooSessionManager.getClient();
      final userId = client?.sessionId?.userId;

      if (userId == null) {
        _canViewCustomerDetails = false;
        _isAdmin = false;
        _permissionsLoaded = true;
        notifyListeners();
        return;
      }

      // Check for Partner Manager Group
      final bool hasPartnerManagerGroup = await client!.callKw({
        'model': 'res.users',
        'method': 'has_group',
        'args': [
          [userId],
          'base.group_partner_manager',
        ],
        'kwargs': {},
      });

      // Check for System Admin Group (Settings Access)
      final bool hasSystemGroup = await client.callKw({
        'model': 'res.users',
        'method': 'has_group',
        'args': [
          [userId],
          'base.group_system', // This is the standard "Administration / Settings" group
        ],
        'kwargs': {},
      });
      // Check for Accounting Readonly
      final bool hasAccountingReadonly = await client.callKw({
        'model': 'res.users',
        'method': 'has_group',
        'args': [
          [userId],
          'account.group_account_readonly',
        ],
        'kwargs': {},
      });

      // Check for Accounting User
      final bool hasAccountingUser = await client.callKw({
        'model': 'res.users',
        'method': 'has_group',
        'args': [
          [userId],
          'account.group_account_user',
        ],
        'kwargs': {},
      });

      _isAdmin = hasAccountingReadonly || hasAccountingUser;

      _canViewCustomerDetails = hasPartnerManagerGroup;
    } catch (e) {
      _canViewCustomerDetails = false;
      _isAdmin = false;
    } finally {
      _permissionsLoaded = true;
      notifyListeners();
    }
  }

  /// The fields a customer row is read with.
  ///
  /// `company_name` is asked for only where the server has it: Odoo 20 removed
  /// it, and a read that names a missing field fails whole — which is how every
  /// customer list came back empty there. The detail screen shows the employer
  /// from `parent_id` when it is given one, so that is read in its place.
  List<String> _customerReadFields() => [
    'name',
    'email',
    'phone',
    'vat',
    'street',
    'street2',
    'city',
    'zip',
    'website',
    'comment',
    'function',
    'industry_id',
    // The employer: a free-text name where Odoo has one, the linked company on
    // 20, which dropped the text field.
    if (OdooCompat.cached.partnerHasCompanyFields)
      'company_name'
    else
      'parent_id',
    'lang',
    'tz',
    'user_id',
    'property_payment_term_id',
    'country_id',
    'state_id',
    'image_128',
    'customer_rank',
    'supplier_rank',
    'is_company',
    'create_date',
    'write_date',
    'currency_id',
    'active',
    'partner_latitude',
    'partner_longitude',
  ];

  /// Helper method to build the list of fields based on permissions
  List<String> _getFieldsToFetch() {
    final fields = _customerReadFields();

    // Only add financial fields if the user is an Admin
    if (_isAdmin) {
      fields.add('total_invoiced');
    }

    return fields;
  }
  //   try {

  //       'model': 'res.partner',
  //       'method': 'search_count',
  //       'args': [domain],
  //       'kwargs': {},
  //     });

  //       'model': 'res.partner',
  //       'method': 'fields_get',
  //       'args': [],
  //       'kwargs': {},
  //     });

  //       'model': 'res.partner',
  //       'method': 'search_read',
  //       'args': [domain],
  //       'kwargs': {
  //         'fields': [
  //           'name',
  //           'email',
  //           'phone',
  //           'vat',
  //           'street',
  //           'street2',
  //           'city',
  //           'zip',
  //           'website',
  //           'comment',
  //           'function',
  //           // 'credit_limit',
  //           'industry_id',
  //           'company_name',
  //           'lang',
  //           'tz',
  //           'user_id',
  //           'property_payment_term_id',
  //           'country_id',
  //           'state_id',
  //           'image_128',
  //           'customer_rank',
  //           'supplier_rank',
  //           'is_company',
  //           'create_date',
  //           'write_date',
  //           'currency_id',
  //           'active',
  //           // 'total_invoiced',
  //           // 'credit',
  //           // 'debit',
  //           'partner_latitude',
  //           'partner_longitude',
  //         ],
  //         'offset': offset,
  //         'limit': _limit,
  //         'order': 'name asc',
  //       },
  //     });

  //     } else {
  //   } catch (e) {
  //   } finally {
  /// Fetches customers from Odoo with optional [offset] and [search] query.
  Future<void> loadCustomers({int offset = 0, String search = ''}) async {
    // Ensure permissions are loaded before fetching data if they haven't been already
    if (!_permissionsLoaded) {
      await loadPermissions();
    }

    try {
      _isLoading = true;
      _error = null;
      _currentOffset = offset;
      _currentSearchQuery = search;
      notifyListeners();

      // Lets the server confirm its partner model before the domain and field
      // list below are built from it; a no-op once answered for this account.
      await OdooCompat.current();
      final List<dynamic> domain = _buildDomain(search);

      final countResult = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'search_count',
        'args': [domain],
        'kwargs': {},
      });

      // (Optional) You can keep fields_get if you use it for metadata,
      // but for reading data, we use the specific list below.

      _totalCount = countResult is int ? countResult : 0;

      // Get fields dynamically based on admin status
      final List<String> fieldsToRead = _getFieldsToFetch();

      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {
          'fields': fieldsToRead,
          'offset': offset,
          'limit': _limit,
          'order': 'name asc',
        },
      });

      if (result is List) {
        _customers = result;
      } else {
        _customers = [];
      }
    } catch (e) {
      _error = _getUserFriendlyErrorMessage(e);
      _customers = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
  //   try {

  //     // Fetch field metadata
  //       'model': 'res.partner',
  //       'method': 'fields_get',
  //       'args': [],
  //       'kwargs': {
  //         'attributes': ['store', 'type'],
  //       },
  //     });

  //     // Get safe fields using the filter service

  //       // Use the service to filter out problematic fields
  //         fieldsResult,
  //         includeBinary: true, // Skip binary fields (images)
  //         includeRelational: true, // Include one2many/many2many

  //       // Optional: Log problematic fields for debugging
  //         fieldsResult,

  //     } else {
  //       // Fallback

  //       'model': 'res.partner',
  //       'method': 'search_count',
  //       'args': [domain],
  //       'kwargs': {},
  //     });

  //       'model': 'res.partner',
  //       'method': 'search_read',
  //       'args': [domain],
  //       'kwargs': {
  //         'offset': offset,
  //         'limit': _limit,
  //         'order': 'name asc',
  //         'fields': fields,
  //       },
  //     });

  //     } else {
  //   } catch (e) {
  //   } finally {

  // ==========================================
  // GROUPING LOGIC (SILVER BULLET FIX)
  // ==========================================

  void setGroupBy(String? groupBy) {
    _selectedGroupBy = groupBy;
    _groupSummary.clear();
    _loadedGroups.clear();
    _groupDomainLookup.clear();

    if (_selectedGroupBy != null) {
      _fetchGroupSummary();
    } else {
      loadCustomers(search: _currentSearchQuery);
    }
    notifyListeners();
  }

  Future<void> _fetchGroupSummary() async {
    if (_selectedGroupBy == null) return;

    try {
      _isLoading = true;
      notifyListeners();

      final domain = _buildDomain(_currentSearchQuery);

      // `read_group` takes different arguments on Odoo 20 than on every
      // release before it; the helper calls whichever the server has.
      final groups = await OdooCalls.readGroups(
        model: 'res.partner',
        domain: domain,
        groupBy: _selectedGroupBy!,
      );

      _groupSummary.clear();
      _groupDomainLookup.clear();

      for (final group in groups) {
        final rawValue = group.value;

        // 1. Determine the Group Name (Key)
        String groupKey;
        if (rawValue == null || rawValue == false) {
          groupKey = _undefinedGroupLabel;
        } else if (rawValue is List && rawValue.isNotEmpty) {
          // [ID, Name] tuple
          groupKey = rawValue.length > 1 ? rawValue[1].toString() : 'Unknown';
        } else {
          groupKey = rawValue.toString();
        }

        if (groupKey.isEmpty) groupKey = _undefinedGroupLabel;

        // 2. Store Count
        _groupSummary[groupKey] = group.count;

        // 3. Store the domain that selects exactly this group
        _groupDomainLookup[groupKey] = group.domain;
      }    } catch (e) {
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Loads contacts for a specific group identified by [groupKey].
  Future<void> loadGroupContacts(String groupKey) async {
    if (_selectedGroupBy == null) return;
    if (_loadedGroups.containsKey(groupKey)) return;

    try {
      // 1. Retrieve the exact domain Odoo gave us
      List<dynamic> targetDomain = [];

      if (_groupDomainLookup.containsKey(groupKey)) {
        targetDomain = _groupDomainLookup[groupKey];
      } else {
        // Should not happen, but safe fallback
        targetDomain = _buildDomain(_currentSearchQuery);
      }

      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'search_read',
        'args': [targetDomain], // Use the captured domain directly
        'kwargs': {
          'fields': _customerReadFields(),
          'order': 'name asc',
        },
      });

      if (result is List) {
        _loadedGroups[groupKey] = result;
        notifyListeners();
      }
    } catch (e) {}
  }

  /// Fetches available "Group By" options for the UI.
  Future<void> fetchGroupByOptions() async {
    _groupByOptions = {
      'user_id': 'Salesperson',
      'country_id': 'Country',
      'state_id': 'State',
      'parent_id': 'Company',
    };
    notifyListeners();
  }

  // ==========================================
  // HELPERS & DOMAIN BUILDER
  // ==========================================

  List<dynamic> _buildDomain(String search) {
    final selected = _selectedFilterIds;

    final extra = <List<dynamic>>[
      ...CustomerSearchCatalog.baseDomain,
      // Odoo's own "Archived" filter is the only thing that should widen the
      // list to inactive records.
      if (!selected.contains('inactive')) ['active', '=', true],
      if (_startDate != null)
        [
          'create_date',
          '>=',
          '${_startDate!.toIso8601String().split('T')[0]} 00:00:00',
        ],
      if (_endDate != null)
        [
          'create_date',
          '<=',
          '${_endDate!.toIso8601String().split('T')[0]} 23:59:59',
        ],
    ];

    final domain = MoboDomainBuilder.build(
      available: availableFilters,
      selectedIds: selected,
      ctx: MoboFilterContext(
        uid: OdooSessionManager.currentUid,
        now: DateTime.now(),
      ),
      extra: extra,
    );

    // Odoo's own search field: name, reference, email, VAT or registry.
    if (search.isNotEmpty) {
      domain.addAll(CustomerSearchCatalog.searchDomain(OdooCompat.cached, search));
    }

    return domain;
  }

  /// Replaces the ticked filters and date range with what the sheet returned.
  ///
  /// The dates are assigned outright rather than only when non-null, so
  /// clearing one in the sheet actually clears it here.
  void setFilters(Set<String> filterIds, {DateTime? from, DateTime? to}) {
    _selectedFilterIds = {...filterIds};
    _startDate = from;
    _endDate = to;
    _currentOffset = 0;
    notifyListeners();
  }

  /// Clears all active filters and grouping settings.
  void clearFilters() {
    _selectedFilterIds = {};
    _startDate = null;
    _endDate = null;

    // 3. Reset Grouping
    _selectedGroupBy = null;
    _groupSummary.clear();
    _loadedGroups.clear();
    _groupDomainLookup.clear();

    // 4. Reset Pagination (Crucial for a clean reload)
    _currentOffset = 0;

    notifyListeners();
  }

  /// Performs a search for customers based on the [query] string.
  Future<void> searchCustomers(String query) async {
    await loadCustomers(offset: 0, search: query);
  }

  /// Navigates to the next page of results.
  Future<void> goToNextPage() async {
    if (hasNextPage) {
      await loadCustomers(
        offset: _currentOffset + _limit,
        search: _currentSearchQuery,
      );
    }
  }

  /// Navigates to the previous page of results.
  Future<void> goToPreviousPage() async {
    if (hasPreviousPage) {
      await loadCustomers(
        offset: _currentOffset - _limit,
        search: _currentSearchQuery,
      );
    }
  }

  String _getUserFriendlyErrorMessage(dynamic error) {
    final errorString = error.toString().toLowerCase();
    if (errorString.contains('socketexception') ||
        errorString.contains('connection')) {
      return 'Unable to connect to server. Please check your internet connection.';
    }
    return 'Unable to load data. Please try again.';
  }

  // ==========================================
  // UNCHANGED HELPER METHODS (Create, Update, Dropdowns, etc)
  // ==========================================

  Future<Map<String, dynamic>?> getCustomerDetails(int partnerId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'read',
        'args': [
          [partnerId],
        ],
        'kwargs': {
          'fields': [
            // 'name',
            // 'email',
            // 'phone',
            // 'vat',
            // 'street',
            // 'street2',
            // 'city',
            // 'zip',
            // 'website',
            // 'comment',
            // 'function',
            // // 'credit_limit',
            // 'industry_id',
            // 'parent_id',
            // 'lang',
            // 'tz',
            // 'user_id',
            // 'property_payment_term_id',
            // 'country_id',
            // 'state_id',
            // 'image_128',
            // 'customer_rank',
            // 'supplier_rank',
            // 'is_company',
            // 'create_date',
            // 'write_date',
            // 'currency_id',
            // 'active',
            // 'total_invoiced',
            // 'credit',
            // 'debit',
            // 'partner_latitude',
            // 'partner_longitude',
          ],
        },
      });
      if (result is List && result.isNotEmpty) {
        return result[0] as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Fetches the list of all available countries from Odoo.
  Future<List<Map<String, dynamic>>> getCountries() async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.country',
      'method': 'search_read',
      'args': [[]],
      'kwargs': {
        'fields': ['id', 'name', 'code'],
        'order': 'name asc',
      },
    });
    return result is List
        ? result.cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
  }

  Future<List<Map<String, dynamic>>> getStatesByCountry(int countryId) async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.country.state',
      'method': 'search_read',
      'args': [
        [
          ['country_id', '=', countryId],
        ],
      ],
      'kwargs': {
        'fields': ['id', 'name', 'code', 'country_id'],
        'order': 'name asc',
      },
    });
    return result is List
        ? result.cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
  }

  Future<List<dynamic>> getTitleOptions() async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.partner.title',
      'method': 'search_read',
      'args': [[]],
      'kwargs': {
        'fields': ['id', 'name'],
        'order': 'name asc',
      },
    });
    return result is List ? result : [];
  }

  Future<List<Map<String, dynamic>>> getCurrencies() async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.currency',
      'method': 'search_read',
      'args': [[]],
      'kwargs': {
        'fields': ['id', 'name', 'symbol'],
        'order': 'name asc',
      },
    });
    return result is List
        ? result.cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
  }

  Future<List<Map<String, dynamic>>> getLanguages() async {
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.lang',
      'method': 'search_read',
      'args': [[]],
      'kwargs': {
        'fields': ['code', 'name'],
        'order': 'name asc',
      },
    });
    return result is List
        ? result.cast<Map<String, dynamic>>()
        : <Map<String, dynamic>>[];
  }

  // res.partner's field name -> {type, relation}. Keyed by server+database so
  // switching accounts between a 17 and a 19 server doesn't reuse the wrong
  // schema.
  Map<String, Map<String, dynamic>>? _partnerFieldsCache;
  String? _partnerFieldsCacheKey;

  Future<Map<String, Map<String, dynamic>>> _partnerFields() async {
    final session = await OdooSessionManager.getCurrentSession();
    final key = '${session?.serverUrl}|${session?.database}';
    if (_partnerFieldsCache != null && _partnerFieldsCacheKey == key) {
      return _partnerFieldsCache!;
    }
    final result = await OdooSessionManager.callKwWithCompany({
      'model': 'res.partner',
      'method': 'fields_get',
      'args': [],
      'kwargs': {
        'attributes': ['type', 'relation'],
      },
    });
    final fields = <String, Map<String, dynamic>>{};
    if (result is Map) {
      result.forEach((name, attrs) {
        if (attrs is Map) {
          fields[name.toString()] = Map<String, dynamic>.from(attrs);
        }
      });
    }
    _partnerFieldsCache = fields;
    _partnerFieldsCacheKey = key;
    return fields;
  }

  /// Fits the form's values to the fields this server actually has.
  ///
  /// res.partner differs across 17/18/19: `mobile` and `title` exist on 17
  /// and 18 but were removed in 19, and Odoo rejects the whole create/write
  /// for a single unknown key. `industry_id` is a Many2one on all three, so
  /// the typed name is resolved to a record id the way Odoo's own many2one
  /// input does (match by name, else quick-create via name_create).
  Future<Map<String, dynamic>> _preparePartnerVals(
    Map<String, dynamic> vals,
  ) async {
    final Map<String, Map<String, dynamic>> fields;
    try {
      fields = await _partnerFields();
    } catch (_) {
      // Without the schema, send as-is and let the server report the error.
      return vals;
    }
    if (fields.isEmpty) return vals;

    final prepared = <String, dynamic>{};
    for (final entry in vals.entries) {
      final field = fields[entry.key];
      if (field == null) continue;

      final value = entry.value;
      if (field['type'] == 'many2one' && value is String) {
        final id = await _resolveMany2one(field['relation'] as String?, value);
        if (id != null) prepared[entry.key] = id;
        continue;
      }
      prepared[entry.key] = value;
    }

    // 19 merged mobile into phone; keep the number rather than dropping it.
    final mobile = vals['mobile'];
    if (!fields.containsKey('mobile') &&
        mobile is String &&
        mobile.isNotEmpty &&
        (prepared['phone'] == null || prepared['phone'].toString().isEmpty)) {
      prepared['phone'] = mobile;
    }

    return prepared;
  }

  Future<int?> _resolveMany2one(String? model, String name) async {
    final text = name.trim();
    if (model == null || text.isEmpty) return null;
    try {
      final found = await OdooSessionManager.callKwWithCompany({
        'model': model,
        'method': 'search',
        'args': [
          [
            ['name', '=ilike', text],
          ],
        ],
        'kwargs': {'limit': 1},
      });
      if (found is List && found.isNotEmpty && found.first is int) {
        return found.first as int;
      }
      final created = await OdooSessionManager.callKwWithCompany({
        'model': model,
        'method': 'name_create',
        'args': [text],
        'kwargs': {},
      });
      if (created is List && created.isNotEmpty && created.first is int) {
        return created.first as int;
      }
    } catch (_) {}
    return null;
  }

  /// Creates a new customer record in Odoo with the provided [customerData].
  Future<int> createCustomer(Map<String, dynamic> customerData) async {
    try {
      _isLoading = true;
      notifyListeners();
      final vals = await _preparePartnerVals(customerData);
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'create',
        'args': [vals],
        'kwargs': {},
      });
      await loadCustomers();
      ReviewService().trackSignificantEvent();
      return result is int ? result : 0;
    } catch (e) {
      _error = _getUserFriendlyErrorMessage(e);
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updateCustomer(int id, Map<String, dynamic> customerData) async {
    try {
      _isLoading = true;
      notifyListeners();
      final vals = await _preparePartnerVals(customerData);
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'write',
        'args': [
          [id],
          vals,
        ],
        'kwargs': {},
      });
      if (result == true) {
        await loadCustomers(
          offset: _currentOffset,
          search: _currentSearchQuery,
        );
        ReviewService().trackSignificantEvent();
        return true;
      }
      return false;
    } catch (e) {
      _error = _getUserFriendlyErrorMessage(e);
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> getCustomerStats(int partnerId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'search_read',
        'args': [
          [
            ['partner_id', '=', partnerId],
          ],
        ],
        'kwargs': {
          'fields': ['state', 'amount_total'],
        },
      });

      int totalOrdersCount = 0;
      int confirmedOrdersCount = 0;
      int draftOrdersCount = 0;
      double totalAmountValue = 0.0;

      if (result is List) {
        totalOrdersCount = result.length;

        for (final orderData in result) {
          if (orderData is Map) {
            final String state = orderData['state']?.toString() ?? '';
            final double amount = (orderData['amount_total'] is num)
                ? (orderData['amount_total'] as num).toDouble()
                : 0.0;

            if (state == 'sale' || state == 'done') {
              confirmedOrdersCount++;
              totalAmountValue += amount;
            } else if (state == 'draft' || state == 'sent') {
              draftOrdersCount++;
            }
          }
        }
      }

      return {
        'total_orders': totalOrdersCount,
        'confirmed_orders': confirmedOrdersCount,
        'draft_orders': draftOrdersCount,
        'total_amount': totalAmountValue,
      };
    } catch (error) {
      return {
        'total_orders': 0,
        'confirmed_orders': 0,
        'draft_orders': 0,
        'total_amount': 0.0,
      };
    }
  }

  Future<Map<String, List<dynamic>>> fetchDropdownOptions() async {
    final results = await Future.wait([
      getCountries(),
      getTitleOptions(),
      getCurrencies(),
      getLanguages(),
    ]);
    return {
      'countries': results[0],
      'titles': results[1],
      'currencies': results[2],
      'languages': results[3],
    };
  }

  Future<List<Map<String, dynamic>>> fetchStates(int countryId) async {
    // Duplicate of getStatesByCountry but kept for compatibility
    return getStatesByCountry(countryId);
  }

  Future<bool> archiveCustomer(int customerId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'write',
        'args': [
          [customerId],
          {'active': false},
        ],
        'kwargs': {},
      });
      return result == true;
    } catch (_) {
      rethrow;
    }
  }

  Future<bool> deleteCustomer(int customerId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'unlink',
        'args': [
          [customerId],
        ],
        'kwargs': {},
      });
      if (result == true) {
        _customers.removeWhere((customer) => customer['id'] == customerId);
        _totalCount--;
        notifyListeners();
      }
      return result == true;
    } catch (_) {
      rethrow;
    }
  }

  Future<bool> geoLocalizeCustomer(int customerId) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'geo_localize',
        'args': [
          [customerId],
        ],
        'kwargs': {
          'context': {'force_geo_localize': true},
        },
      });
      return result == true;
    } catch (_) {
      rethrow;
    }
  }
}
