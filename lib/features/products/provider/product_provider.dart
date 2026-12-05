import 'package:flutter/material.dart';
import 'package:mobo_rental/Core/odoo/odoo_calls.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/shared/search/mobo_search_catalog.dart';
import 'package:mobo_rental/shared/search/product_search_catalog.dart';

/// A provider that manages product data, search, and filtering logic.
class ProductProvider extends ChangeNotifier {
  bool _hasProductAdminAccess = false;
  bool _permissionsLoaded = false;

  bool get canCreateProduct => _hasProductAdminAccess;
  bool get permissionsLoaded => _permissionsLoaded;

  /// Loads the user's permissions for product creation from Odoo.
  Future<void> loadPermissions() async {
    // One retry: a dropped connection used to leave the answer at "no access"
    // for the whole session, which hid the Edit and Create buttons.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final client = await OdooSessionManager.getClient();

        if (client == null || client.sessionId == null) {
          _hasProductAdminAccess = false;
          break;
        }

        // `check_access_rights` no longer exists on Odoo 20; the helper asks
        // whichever way the connected release understands.
        _hasProductAdminAccess = await OdooCalls.canAccess(
          'product.product',
          'create',
        );
        break;
      } catch (error) {
        _hasProductAdminAccess = false;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 600));
        }
      }
    }
    _permissionsLoaded = true;
    notifyListeners();
  }

  List<dynamic> _products = [];
  bool _isLoading = true;
  String? _error;

  // Pagination
  int _currentOffset = 0;
  final int _limit = 40;
  int _totalCount = 0;
  String _currentSearchQuery = '';

  // Filter State — ids from ProductSearchCatalog, which mirrors Odoo's own
  // product search view for the connected server's version.
  Set<String> _selectedFilterIds = {};

  // Group By State
  final Map<String, String> _groupByOptions = {};
  String? _selectedGroupBy;
  final Map<String, int> _groupSummary = {};
  final Map<String, List<dynamic>> _loadedGroups = {};

  // Getters
  List<dynamic> get products => _products;
  bool get isLoading => _isLoading;
  String? get error => _error;
  int get totalCount => _totalCount;
  int get currentOffset => _currentOffset;
  int get limit => _limit;

  // Filter Getters
  Set<String> get selectedFilterIds => _selectedFilterIds;

  /// The filters this server actually offers.
  List<MoboSearchFilter> get availableFilters =>
      ProductSearchCatalog.filters(OdooCompat.cached);

  List<MoboGroupByOption> get availableGroupBys =>
      ProductSearchCatalog.groupBys(OdooCompat.cached);

  /// The section heading for products with no value in the grouped field.
  ///
  /// "Undefined" said nothing about what was missing — grouping by Category
  /// and by Unit of Measure both landed there with the same label. Naming the
  /// field instead ("No Product Category", "No Unit of Measure") makes the
  /// empty group as self-explanatory as every other one, which already reads
  /// as the value itself. [_buildGroupDomain] below matches back on this same
  /// string to rebuild that group's domain, so both have to keep using it.
  String get _undefinedGroupLabel {
    final field = _selectedGroupBy;
    for (final option in availableGroupBys) {
      if (option.field == field) return 'No ${option.label}';
    }
    return 'Not Set';
  }

  // Group By Getters
  Map<String, String> get groupByOptions => _groupByOptions;
  String? get selectedGroupBy => _selectedGroupBy;
  bool get isGrouped => _selectedGroupBy != null;
  Map<String, int> get groupSummary => _groupSummary;

  bool get hasNextPage => _currentOffset + _limit < _totalCount;
  bool get hasPreviousPage => _currentOffset > 0;

  int get startRecord => _totalCount == 0 ? 0 : _currentOffset + 1;
  int get endRecord => (_currentOffset + _limit) > _totalCount
      ? _totalCount
      : (_currentOffset + _limit);

  // Clear all data (used when switching accounts)
  /// Clears all product data and resets filters.
  Future<void> clearData() async {
    _products.clear();
    // True, not false: the screen's own initState refetches whenever the
    // list is empty, but only after its first frame has already built and
    // shown whatever `isLoading` says in the meantime. False here read as
    // "nothing is loading and there is nothing to show" — the empty state —
    // for that one frame, right before the refetch flipped it back. True
    // matches this field's own declared default, i.e. a fresh provider that
    // has not loaded anything yet.
    _isLoading = true;
    _error = null;

    _currentOffset = 0;
    _totalCount = 0;
    _currentSearchQuery = '';

    _selectedFilterIds = {};

    _selectedGroupBy = null;
    _groupSummary.clear();
    _loadedGroups.clear();

    // Belongs to the previous account's server; re-checked on next load.
    _hasStockModule = null;

    notifyListeners();
  }

  // Null until checked for the current account. loadProducts() awaits the
  // check when null, because asking for `qty_available` on a server without
  // `stock` fails the whole read — and a stale `true` left over from the
  // previous account did exactly that on the first load after a switch.
  bool? _hasStockModule;
  bool get hasStockModule => _hasStockModule ?? false;

  /// What the badge counts: filters the user ticked, not domain leaves — one
  /// filter can contribute several.
  int get activeFiltersCount => _selectedFilterIds.length;

  Future<void> checkStockModuleInstalled() async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'ir.module.module',
        'method': 'search_count',
        'args': [
          [
            ['name', '=', 'stock'],
            ['state', '=', 'installed'],
          ],
        ],
        'kwargs': {},
      });
      _hasStockModule = result is int && result > 0;
    } catch (_) {
      // Left unknown so the next load retries the check.
      _hasStockModule = null;
    }
  }

  /// Fetches a paginated list of products from Odoo.
  Future<void> loadProducts({int offset = 0, String search = ''}) async {
    if (_hasStockModule == null) {
      await checkStockModuleInstalled();
    }
    // Lets the server confirm which rental model it has before the domain
    // below is built from it; a no-op once answered for this account.
    await OdooCompat.current();

    final fields = [
      'name',
      'default_code',
      'list_price',
      'display_price',
      'image_128',
      'uom_id',
      'taxes_id',
      'categ_id',
      'currency_id',
    ];

    if (_hasStockModule == true) {
      fields.add('qty_available');
    }
    try {
      _isLoading = true;
      _error = null;
      _currentOffset = offset;
      _currentSearchQuery = search;
      notifyListeners();

      final domain = _buildDomain(search);

      // Get total count first
      final countResult = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_count',
        'args': [domain],
        'kwargs': {},
      });
      _totalCount = countResult is int ? countResult : 0;

      // Get records
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {
          'fields': fields,
          'offset': offset,
          'limit': _limit,
          'order': 'name asc',
        },
      });

      if (result is List) {
        _products = result;
      } else {
        _products = [];
      }
    } catch (e) {
      _error = _getUserFriendlyErrorMessage(e);
      _products = [];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Convert technical errors to user-friendly messages
  String _getUserFriendlyErrorMessage(dynamic error) {
    final errorString = error.toString().toLowerCase();

    if (errorString.contains('socketexception') ||
        errorString.contains('failed host lookup') ||
        errorString.contains('no address associated') ||
        errorString.contains('connection refused') ||
        errorString.contains('connection timeout') ||
        errorString.contains('host unreachable') ||
        errorString.contains('no route to host') ||
        errorString.contains('network is unreachable') ||
        errorString.contains('failed to connect') ||
        errorString.contains('connection failed')) {
      return 'Unable to connect to server. Please check your internet connection.';
    } else if (errorString.contains('timeout') ||
        errorString.contains('timed out')) {
      return 'Connection timed out. Please check your internet connection and try again.';
    } else if (errorString.contains('html instead of json') ||
        errorString.contains('formatexception')) {
      return 'Server configuration issue. Please contact your administrator.';
    } else if (errorString.contains('session') ||
        errorString.contains('authentication')) {
      return 'Your session has expired. Please log in again.';
    } else if (errorString.contains('access') ||
        errorString.contains('permission')) {
      return 'You do not have permission to access products. Please contact your administrator.';
    }

    return 'Unable to load products. Please try again or contact support.';
  }

  /// Searches for products matching the given [query].
  Future<void> searchProducts(String query) async {
    await loadProducts(offset: 0, search: query);
  }

  /// Navigates to the next page of products.
  Future<void> goToNextPage() async {
    if (hasNextPage) {
      await loadProducts(
        offset: _currentOffset + _limit,
        search: _currentSearchQuery,
      );
    }
  }

  /// Navigates to the previous page of products.
  Future<void> goToPreviousPage() async {
    if (hasPreviousPage) {
      await loadProducts(
        offset: _currentOffset - _limit,
        search: _currentSearchQuery,
      );
    }
  }

  List<dynamic> _buildDomain(String search) {
    final selected = _selectedFilterIds;

    // Odoo's own "Archived" filter is the only thing that should widen the
    // list to inactive records, so `active` is pinned off unless it is ticked.
    final extra = <List<dynamic>>[
      ...ProductSearchCatalog.baseDomain(OdooCompat.cached),
      if (!selected.contains('inactive')) ['active', '=', true],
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

    // Odoo's own search field: reference, name or barcode. Appended last so
    // its '|' prefixes bind to its own three leaves.
    if (search.isNotEmpty) {
      domain.addAll(ProductSearchCatalog.searchDomain(search));
    }

    return domain;
  }

  /// Replaces the ticked filters with what the sheet returned.
  void setFilters(Set<String> filterIds) {
    _selectedFilterIds = {...filterIds};
    _currentOffset = 0;
    notifyListeners();
  }

  /// Resets all active filters.
  void clearFilters() {
    _selectedFilterIds = {};

    _selectedGroupBy = null;
    _groupSummary.clear();
    _loadedGroups.clear();

    _currentOffset = 0;

    notifyListeners();
  }

  /// Sets the "Group By" field and fetches the group summary.
  Future<void> setGroupBy(String? groupBy) async {
    _selectedGroupBy = groupBy;
    _groupSummary.clear();
    _loadedGroups.clear();

    if (groupBy != null) {
      await _fetchGroupSummary();
    } else {
      await loadProducts(search: _currentSearchQuery);
    }
  }

  Future<void> _fetchGroupSummary() async {
    if (_selectedGroupBy == null) return;

    try {
      _isLoading = true;
      _error = null;
      notifyListeners();

      await OdooCompat.current();
      final domain = _buildDomain(_currentSearchQuery);

      final groups = await OdooCalls.readGroups(
        model: 'product.product',
        domain: domain,
        groupBy: _selectedGroupBy!,
      );

      _groupSummary.clear();
      for (final group in groups) {
        _groupSummary[getGroupKeyFromReadGroup(group.raw)] = group.count;
      }
    } catch (e) {
      _error = _getUserFriendlyErrorMessage(e);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Map<String, List<dynamic>> get loadedGroups => _loadedGroups;

  String getGroupKeyFromReadGroup(Map<String, dynamic> groupData) {
    if (_selectedGroupBy == null) return '';

    final groupVal = groupData[_selectedGroupBy];

    if (groupVal is List && groupVal.isNotEmpty) {
      return groupVal[1].toString();
    } else if (groupVal is String) {
      if (_selectedGroupBy == 'type') {
        switch (groupVal) {
          case 'consu':
            return 'Goods';
          case 'service':
            return 'Service';
          case 'product':
            return 'Storable Product';
          case 'combo':
            return 'Combo';
          default:
            return groupVal;
        }
      }

      return groupVal;
    }

    return _undefinedGroupLabel;
  }

  /// Loads products for a specific group identified in the [context].
  Future<void> loadGroupProducts(Map<String, dynamic> context) async {
    if (_selectedGroupBy == null) return;

    final groupKey = context['key'] as String;
    if (_loadedGroups.containsKey(groupKey)) return;
    final fields = [
      'name',
      'default_code',
      'list_price',
      'image_128',
      'uom_id',
      'taxes_id',
      'categ_id',
      'currency_id',
    ];

    if (_hasStockModule == null) {
      await checkStockModuleInstalled();
    }
    if (_hasStockModule == true) {
      fields.add('qty_available');
    }

    try {
      final domain = _buildGroupDomain(groupKey);
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'product.product',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {'fields': fields, 'order': 'name asc'},
      });

      if (result is List) {
        _loadedGroups[groupKey] = result;
        notifyListeners();
      }
    } catch (e) {}
  }

  List<dynamic> _buildGroupDomain(String groupKey) {
    final domain = _buildDomain(_currentSearchQuery);

    if (_selectedGroupBy != null) {
      dynamic searchValue = groupKey;

      if (groupKey == _undefinedGroupLabel) {
        searchValue = false;
      } else if (_selectedGroupBy == 'type') {
        switch (groupKey) {
          case 'Goods':
            searchValue = 'consu';
            break;
          case 'Service':
            searchValue = 'service';
            break;
          case 'Storable Product':
            searchValue = 'product';
            break;
          case 'Combo':
            searchValue = 'combo';
            break;
        }
      }

      domain.add([_selectedGroupBy, '=', searchValue]);
    }

    return domain;
  }

  /// Fetches available "Group By" options for products.
  Future<void> fetchGroupByOptions() async {
    _groupByOptions.clear();
    _groupByOptions.addAll({
      'categ_id': 'Category',
      'type': 'Product Type',
      'uom_id': 'Unit of Measure',
    });
    notifyListeners();
  }
}
