import 'dart:convert';
import 'dart:io';

import 'package:printing/printing.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/Core/odoo/odoo_calls.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/shared/search/mobo_search_catalog.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';
import 'package:mobo_rental/shared/widgets/loaders/downloading_icon.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/Core/Widgets/common/alert_dialog.dart';
import 'package:mobo_rental/Core/Widgets/common/snack_bar.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/home/screens/home_screen.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';
import 'package:mobo_rental/features/rental_orders/models/fetched_order_line_model.dart';
import 'package:mobo_rental/features/rental_orders/widgets/pickup_validate_dialog.dart';
import 'package:mobo_rental/features/rental_orders/models/quote_model.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/models/tax_model.dart';
import 'package:mobo_rental/features/rental_orders/service/pdf_service_custom.dart';
import 'package:mobo_rental/Core/utils/dashbord_clear_helper.dart';
import 'package:mobo_rental/Core/utils/schedule_refresh_helper.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_button.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

/// A provider that manages rental order data and related operations.
///
/// Handles fetching rental orders, filtering, pagination, order details,
/// cancellation, and status transitions (pickup/return).
class RentalOrderProvider extends ChangeNotifier {
  Set<String> tempFilters = {};
  Set<String> appliedFilters = {};

  DateTime? tempStartDate;
  DateTime? tempEndDate;

  DateTime? appliedStartDate;
  DateTime? appliedEndDate;

  String tempStartDateLabel = 'Select Start Date';
  String tempEndDateLabel = 'Select End Date';

  String appliedStartDateLabel = 'Select Start Date';
  String appliedEndDateLabel = 'Select End Date';

  DateTime? startDate;
  DateTime? endDate;

  bool isRentalOrderScreenLoading = true;
  List<RentalOrderItem> rentalOrderScreenList = [];

  String? _activeSearchQuery;
  String? error;
  String _getUserFriendlyErrorMessage(dynamic error) {
    final errorString = error.toString().toLowerCase();

    if (errorString.contains('socketexception') ||
        errorString.contains('failed host lookup') ||
        errorString.contains('connection timeout')) {
      return 'Unable to connect to server. Please check your internet connection.';
    } else if (errorString.contains('permission') ||
        errorString.contains('access')) {
      return 'You do not have permission to view rental orders. Please contact your administrator.';
    } else if (errorString.contains('session') ||
        errorString.contains('authentication')) {
      return 'Your session has expired. Please log in again.';
    }

    return 'Unable to load rental orders. Please try again.';
  }

  /// Toggles a temporary filter and notifies listeners.
  void toggleTempFilter(String filter) {
    if (tempFilters.contains(filter)) {
      tempFilters.remove(filter);
    } else {
      tempFilters.add(filter);
    }
    notifyListeners();
  }

  /// Applies the temporary filters to the active filter set and resets pagination.
  void applyFilters() {
    appliedFilters = {...tempFilters};

    appliedStartDate = tempStartDate;
    appliedEndDate = tempEndDate;
    appliedStartDateLabel = tempStartDateLabel;
    appliedEndDateLabel = tempEndDateLabel;

    _currentPage = 0;
    notifyListeners();
  }

  /// Replaces the applied filters and date range with what the sheet returned.
  ///
  /// The sheet holds its own draft until Apply, so there is no temp set to
  /// commit here — the dates are assigned outright, which is what lets one be
  /// cleared rather than only replaced.
  void setFilters(Set<String> filterIds, {DateTime? from, DateTime? to}) {
    appliedFilters = {...filterIds};
    tempFilters = {...filterIds};

    appliedStartDate = from;
    appliedEndDate = to;
    tempStartDate = from;
    tempEndDate = to;

    final formatter = DateFormat('dd/MM/yyyy');
    appliedStartDateLabel = from == null
        ? 'Start Date'
        : formatter.format(from);
    appliedEndDateLabel = to == null ? 'End Date' : formatter.format(to);
    tempStartDateLabel = appliedStartDateLabel;
    tempEndDateLabel = appliedEndDateLabel;

    _currentPage = 0;
    notifyListeners();
  }

  /// Resets the temporary filter set to match the currently applied filters.
  void resetTempFiltersToApplied() {
    tempFilters = {...appliedFilters};
    tempStartDate = appliedStartDate;
    tempEndDate = appliedEndDate;
    tempStartDateLabel = appliedStartDateLabel;
    tempEndDateLabel = appliedEndDateLabel;

    notifyListeners();
  }

  /// Clears all active and temporary filters and resets labels.
  void clearFilters() {
    tempFilters.clear();
    appliedFilters.clear();
    startDate = null;
    endDate = null;
    tempStartDate = null;
    tempEndDate = null;
    appliedStartDate = null;
    appliedEndDate = null;

    tempStartDateLabel = 'Select Start Date';
    tempEndDateLabel = 'Select End Date';
    appliedStartDateLabel = 'Select Start Date';
    appliedEndDateLabel = 'Select End Date';
    _activeSearchQuery = null;
    _currentPage = 0;
    notifyListeners();
  }

  void setStartDate(DateTime selectedDate) {
    tempStartDate = selectedDate;
    tempStartDateLabel = DateFormat('MMM dd, yyyy').format(selectedDate);
    notifyListeners();
  }

  /// Sets the end date for filtering and notifies listeners.
  void setEndDate(DateTime selectedDate) {
    tempEndDate = selectedDate;
    tempEndDateLabel = DateFormat('MMM dd, yyyy').format(selectedDate);
    notifyListeners();
  }

  final Map<String, List<dynamic>> statusDomains = {
    'Quotation': [
      [
        'state',
        'in',
        ['draft', 'sent'],
      ],
    ],
    'Pickup': [
      ['rental_status', '=', 'pickup'],
    ],
    'Return': [
      ['rental_status', '=', 'return'],
    ],
    'Cancelled': [
      ['state', '=', 'cancel'],
    ],
  };

  /// The filters this server offers, from Odoo's own rental order search view.
  List<MoboSearchFilter> get availableFilters =>
      RentalOrderSearchCatalog.filters(OdooCompat.cached);

  List<MoboGroupByOption> get availableGroupBys =>
      RentalOrderSearchCatalog.groupBys();

  /// Builds the Odoo domain for fetching rental orders based on filters and
  /// search.
  ///
  /// The section semantics come from [MoboDomainBuilder]: filters Odoo puts
  /// between the same pair of separators are OR-ed, and the groups AND-ed.
  List<dynamic> buildDomain({required int userId, String? searchQuery}) {
    final extra = <List<dynamic>>[
      ...RentalOrderSearchCatalog.baseDomain,
      if (appliedStartDate != null)
        [
          'date_order',
          '>=',
          DateFormat('yyyy-MM-dd').format(appliedStartDate!),
        ],
      if (appliedEndDate != null)
        ['date_order', '<=', DateFormat('yyyy-MM-dd').format(appliedEndDate!)],
    ];

    final domain = MoboDomainBuilder.build(
      available: availableFilters,
      selectedIds: appliedFilters,
      ctx: MoboFilterContext(uid: userId, now: DateTime.now()),
      extra: extra,
    );

    final query = searchQuery?.trim() ?? '';
    if (query.isNotEmpty) {
      domain.addAll(RentalOrderSearchCatalog.searchDomain(query));
    }

    return domain;
  }

  // ==========================================
  // GROUP BY
  // ==========================================

  String? _selectedGroupBy;
  String? get selectedGroupBy => _selectedGroupBy;
  bool get isGrouped => _selectedGroupBy != null;

  /// The grouped field's label, for the pill on the list header.
  String? get selectedGroupByLabel {
    final field = _selectedGroupBy;
    if (field == null) return null;
    for (final option in availableGroupBys) {
      if (option.field == field) return option.label;
    }
    return field;
  }

  List<RentalOrderGroup> _groups = [];
  List<RentalOrderGroup> get groups => _groups;

  final Map<String, List<RentalOrderItem>> _groupRecords = {};
  Map<String, List<RentalOrderItem>> get groupRecords => _groupRecords;

  final Set<String> _loadingGroups = {};
  Set<String> get loadingGroups => _loadingGroups;

  final Map<String, String> _groupErrors = {};
  Map<String, String> get groupErrors => _groupErrors;

  /// Switches grouping and fetches the section headers.
  ///
  /// Null returns the flat list, which is a plain reload rather than a
  /// `read_group`.
  Future<void> setGroupBy(BuildContext context, String? field) async {
    _selectedGroupBy = field;
    _groups = [];
    _groupRecords.clear();
    _loadingGroups.clear();
    _groupErrors.clear();

    if (field == null) {
      await searchRentalOrders(context, searchQuery: _activeSearchQuery);
      return;
    }

    await _fetchGroupSummary(context);
  }

  /// Fetches one row per group: its label and the server's own count.
  ///
  /// Each row carries Odoo's `__domain`, which is kept and reused when the
  /// section is opened — rebuilding the domain by hand is where grouped lists
  /// usually start disagreeing with their own headers.
  Future<void> _fetchGroupSummary(BuildContext context) async {
    final field = _selectedGroupBy;
    if (field == null) return;

    isRentalOrderScreenLoading = true;
    error = null;
    notifyListeners();

    try {
      final userId = context.mounted
          ? context.read<UserProvider>().userId
          : null;
      final domain = buildDomain(
        userId: userId ?? 0,
        searchQuery: _activeSearchQuery,
      );

      // `read_group` takes different arguments on Odoo 20 than on every
      // release before it; the helper calls whichever the server has, and
      // hands back the domain that selects each group.
      final groups = await OdooCalls.readGroups(
        model: 'sale.order',
        domain: domain,
        groupBy: field,
      );

      final parsed = <RentalOrderGroup>[
        for (final group in groups)
          RentalOrderGroup(
            key: '$field:${_rawKey(group.value)}',
            label: _groupLabel(field, group.value),
            count: group.count,
            domain: group.domain,
          ),
      ];

      _groups = parsed;
      _totalCount = parsed.fold(0, (sum, group) => sum + group.count);
    } catch (e) {
      error = _getUserFriendlyErrorMessage(e);
      _groups = [];
    } finally {
      isRentalOrderScreenLoading = false;
      notifyListeners();
    }
  }

  /// Fetches one section's records, the first time it is opened.
  ///
  /// Grouping by customer across a busy database would otherwise be one
  /// request per customer before anything appeared on screen.
  Future<void> loadGroupRecords(RentalOrderGroup group) async {
    if (_loadingGroups.contains(group.key)) return;
    if (_groupRecords.containsKey(group.key) &&
        !_groupErrors.containsKey(group.key)) {
      return;
    }

    _loadingGroups.add(group.key);
    _groupErrors.remove(group.key);
    notifyListeners();

    try {
      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'search_read',
        'args': [group.domain],
        'kwargs': {
          'fields': [],
          'limit': _pageSize,
          'order': 'date_order desc',
        },
      });

      _groupRecords[group.key] = (response as List)
          .map<RentalOrderItem>((e) => RentalOrderItem.fromJson(e))
          .toList();
    } catch (e) {
      _groupErrors[group.key] = _getUserFriendlyErrorMessage(e);
    } finally {
      _loadingGroups.remove(group.key);
      notifyListeners();
    }
  }

  /// A stable key for a group value, which may be false, a scalar, or an
  /// Odoo `[id, name]` pair.
  static String _rawKey(dynamic value) {
    if (value == null || value == false) return 'none';
    if (value is List && value.isNotEmpty) return '${value.first}';
    return '$value';
  }

  /// The heading for a group.
  ///
  /// `rental_status` and `state` come back as raw selection keys, which mean
  /// little on their own — Odoo stores the *next action*, so an order waiting
  /// to be collected is `pickup` and reads "Reserved".
  static String _groupLabel(String field, dynamic value) {
    if (value == null || value == false) return 'None';
    if (value is List && value.length > 1) return '${value[1]}';

    if (field == 'rental_status') {
      return RentalOrderSearchCatalog.rentalStatusLabels['$value'] ?? '$value';
    }
    if (field == 'state') {
      const stateLabels = {
        'draft': 'Quotation',
        'sent': 'Quotation Sent',
        'sale': 'Sales Order',
        'done': 'Locked',
        'cancel': 'Cancelled',
      };
      return stateLabels['$value'] ?? '$value';
    }
    return '$value';
  }

  int get totalCount => _totalCount;
  int _totalCount = 0;
  static const int _pageSize = 40;
  int _currentPage = 0;

  bool get canGoPrevious => _currentPage > 0;
  bool get canGoNext => (_currentPage + 1) * _pageSize < _totalCount;
  int get startIndex => _totalCount == 0 ? 0 : (_currentPage * _pageSize) + 1;

  int get endIndex {
    if (_totalCount == 0) return 0;
    final end = (_currentPage + 1) * _pageSize;
    return end > _totalCount ? _totalCount : end;
  }

  Future<void> nextPage(BuildContext context) async {
    if (!canGoNext) return;

    isRentalOrderScreenLoading = true;
    notifyListeners();

    _currentPage++;

    await searchCountForRentalOrders(context, searchQuery: _activeSearchQuery);

    await fetchRentalOrdersScreen(context, searchQuery: _activeSearchQuery);

    isRentalOrderScreenLoading = false;
    notifyListeners();
  }

  Future<void> previousPage(BuildContext context) async {
    if (!canGoPrevious) return;

    isRentalOrderScreenLoading = true;
    notifyListeners();

    _currentPage--;

    await searchCountForRentalOrders(context, searchQuery: _activeSearchQuery);

    await fetchRentalOrdersScreen(context, searchQuery: _activeSearchQuery);

    isRentalOrderScreenLoading = false;
    notifyListeners();
  }

  Future<void> searchRentalOrders(
    BuildContext context, {
    String? searchQuery,
  }) async {
    isRentalOrderScreenLoading = true;
    notifyListeners();

    _activeSearchQuery = searchQuery;
    _currentPage = 0;

    await searchCountForRentalOrders(context, searchQuery: searchQuery);
    await fetchRentalOrdersScreen(context, searchQuery: searchQuery);

    isRentalOrderScreenLoading = false;
    notifyListeners();
  }

  Future<void> searchCountForRentalOrders(
    BuildContext context, {
    String? searchQuery,
  }) async {
    final userId = context.read<UserProvider>().userId;
    if (userId == null) {
      _totalCount = 0;
      notifyListeners();
      return;
    }

    final domain = buildDomain(userId: userId, searchQuery: searchQuery);

    try {
      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'search_count',
        'args': [domain],
        'kwargs': {},
      });

      _totalCount = response as int;
      notifyListeners();
    } catch (e) {
      _totalCount = 0;
      notifyListeners();
    }
  }

  Future<void> fetchRentalOrdersScreen(
    BuildContext context, {
    String? searchQuery,
  }) async {
    notifyListeners();

    try {
      final userId = context.read<UserProvider>().userId;

      final queryToUse = searchQuery ?? _activeSearchQuery;

      final domain = buildDomain(userId: userId!, searchQuery: queryToUse);

      final offset = _currentPage * _pageSize;

      Future<dynamic> load() => OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'search_read',
        'args': [domain],
        'kwargs': {
          'fields': [],
          'limit': _pageSize,
          'offset': offset,
          'order': 'date_order desc',
        },
      });

      // A reused connection the server has already closed ("Connection reset
      // by peer", typically the first request after the app opens) fails
      // once and works on the next try. Retry that case quietly instead of
      // showing the "Something Went Wrong" screen for a hiccup.
      dynamic response;
      try {
        response = await load();
      } catch (e) {
        final text = e.toString().toLowerCase();
        final transient =
            text.contains('connection reset') ||
            text.contains('connection closed') ||
            text.contains('broken pipe') ||
            text.contains('socketexception') ||
            text.contains('clientexception') ||
            text.contains('timeout');
        if (!transient) rethrow;
        await Future.delayed(const Duration(milliseconds: 600));
        response = await load();
      }

      rentalOrderScreenList = response
          .map<RentalOrderItem>((e) => RentalOrderItem.fromJson(e))
          .toList();
      notifyListeners();
    } catch (e) {
      error = _getUserFriendlyErrorMessage(e);

      rentalOrderScreenList = [];
      notifyListeners();
    }
  }

  RentalOrderItem? selectedOrder;
  double totalTaxamount = 0.0;
  bool isViewOrderLoading = false;

  /// Fetches a specific rental order by its [orderId].
  Future<void> fetchOrderById(BuildContext context, int orderId) async {
    isViewOrderLoading = true;
    notifyListeners();

    try {
      fetchOrderline = [];
      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'search_read',
        'args': [
          [
            ['id', '=', orderId],
          ],
        ],
        'kwargs': {'fields': [], 'limit': 1},
      });

      if (response is List && response.isNotEmpty) {
        final orderData = response.first;
        selectedOrder = RentalOrderItem.fromJson(orderData);

        if (orderData['partner_id'] is List &&
            orderData['partner_id'].isNotEmpty) {
          final partnerId = orderData['partner_id'][0];

          final addressResponse = await OdooSessionManager.callKwWithCompany({
            'model': 'res.partner',
            'method': 'read',
            'args': [
              [partnerId],
              [
                'street',
                'street2',
                'city',
                'state_id',
                'zip',
                'country_id',
                'phone',
                'email',
              ],
            ],
            'kwargs': {},
          });

          if (addressResponse is List &&
              addressResponse.isNotEmpty &&
              selectedOrder != null) {
            final address = addressResponse.first;

            String str(dynamic v) => (v is String && v.isNotEmpty) ? v : '';
            String name(dynamic v) =>
                (v is List && v.length > 1) ? v[1].toString() : '';

            selectedOrder = selectedOrder!.copyWith(
              street: str(address['street']),
              street2: str(address['street2']),
              city: str(address['city']),
              state: name(address['state_id']),
              zip: str(address['zip']),
              country: name(address['country_id']),
              customerPhone: str(address['phone']),
              customerEmail: str(address['email']),
            );
          }
          notifyListeners();
        }

        final orderLineIds = (orderData['order_line'] as List?)?.cast<int>();
        if (orderLineIds != null && orderLineIds.isNotEmpty) {
          await fetchOrderLine(context, orderLineIds);
        }
        if (selectedOrder?.isQuoteAvailable == true) {
          await fetchQuoteBuilderParams(context, orderId);
        }
      } else {
        selectedOrder = null;
      }
    } catch (e) {
      fetchOrderline = [];
      selectedOrder = null;
    }

    isViewOrderLoading = false;
    notifyListeners();
  }

  /// Cancels a rental order.
  /// Re-fetches whatever the list is currently showing.
  ///
  /// Every order action lands the user back on the orders tab, and that screen
  /// only loads when its list is empty — so without this it shows the list as
  /// it was before the action, with the order still in its old state. Which
  /// query to repeat depends on the view: a grouped list has to redo its
  /// `read_group`, since a status change can move an order between sections.
  Future<void> refreshCurrentView(BuildContext context) async {
    if (_selectedGroupBy != null) {
      // Cached section records describe the old state, so they go too.
      _groupRecords.clear();
      _groupErrors.clear();
      await _fetchGroupSummary(context);
    } else {
      await searchRentalOrders(context, searchQuery: _activeSearchQuery);
    }
  }

  Future<void> cancelOrder(BuildContext context, int orderId) async {
    // On 17 and 18, sale.order.action_cancel() does not cancel a confirmed
    // order at all — it checks _show_cancel_wizard(), which is true for any
    // non-draft order, and if so returns a `sale.order.cancel` wizard action
    // dict INSTEAD of writing state='cancel'. A real client would open that
    // wizard; this RPC call just gets the dict back and ignores it, so the
    // order silently stayed exactly as it was — no error, no visible sign
    // anything had gone wrong, which is why "Cancel" looked like it worked
    // (the app refetched and showed a success message) while the order's
    // state on the server never actually changed.
    //
    // `disable_cancel_warning` in the context is the escape hatch
    // _show_cancel_wizard() itself checks first, and skips straight to
    // cancelling. Odoo 19 removed this wizard branch entirely — action_cancel
    // there always cancels directly — so the flag is a no-op there, not a
    // behaviour change.
    await OdooSessionManager.callKwWithCompany({
      'model': 'sale.order',
      'method': 'action_cancel',
      'args': [
        [orderId],
      ],
      'kwargs': {
        'context': {'disable_cancel_warning': true},
      },
    });

    if (!context.mounted) return;

    // Refresh the list data before navigating to it — not the detail screen
    // being left behind, which would otherwise flash the updated order for
    // a frame before the navigation away completes.
    await refreshCurrentView(context);
    if (!context.mounted) return;

    context.refreshDashboard();
    context.refreshRentalSchedule();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen(initialIndex: 1)),
      (_) => false,
    );

    CustomSnackbar.showSuccess(context, 'Order cancelled successfully');
  }

  /// Shows Odoo's own "Validate" review dialog for a Pickup/Return action,
  /// and only advances the order's stage if the user confirms it.
  Future<void> confirmAndAdvanceStage(
    BuildContext context,
    int orderId,
    String currentStatus,
  ) async {
    final isPickup = currentStatus == 'pickup' || currentStatus == 'sale';

    final confirmed = await PickupValidateDialog.show(
      context,
      isPickup: isPickup,
      lines: fetchOrderline,
    );

    if (confirmed != true) return;
    if (!context.mounted) return;

    await nextStageOnOrder(context, orderId, currentStatus);
  }

  /// Advances the rental order to the next status (e.g., pickup to return).
  Future<void> nextStageOnOrder(
    BuildContext context,
    int orderId,
    String currentStatus,
  ) async {
    if (isProcessingStageChange) return;

    final String nextStatus =
        (currentStatus == 'pickup' || currentStatus == 'sale')
        ? 'return'
        : 'returned';
    final bool isPickup = nextStatus == 'return';

    isProcessingStageChange = true;
    notifyListeners();
    loadingDialog(
      context,
      isPickup ? 'Validating pickup...' : 'Validating return...',
      'Please hold for a moment!',
      LoadingAnimationWidget.fourRotatingDots(
        color: Theme.of(context).colorScheme.primary,
        size: 30,
      ),
    );

    bool success = false;
    String? failureMessage;

    try {
      // Try to run this through Odoo's own pickup/return wizard so per-line
      // qty_delivered/qty_returned get updated the same way the web
      // client's Validate button would, not just the header's
      // rental_status. If the wizard isn't available on this server (model
      // name differs across versions/customisations), fall back to the
      // header-only write rather than leaving the action stuck.
      final ranWizard = await _validateThroughRentalWizard(
        orderId: orderId,
        currentStatus: currentStatus,
      );

      if (!ranWizard) {
        await OdooSessionManager.callKwWithCompany({
          'model': 'sale.order',
          'method': 'write',
          'args': [
            [orderId],
            {'rental_status': nextStatus},
          ],
          'kwargs': {},
        });
      }

      success = true;
    } catch (e) {
      failureMessage = e.toString();
    } finally {
      isProcessingStageChange = false;
      notifyListeners();

      if (context.mounted) {
        hideLoadingDialog(context);
      }

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted) return;

        if (success) {
          // Refresh the list data before navigating to it — not the detail
          // screen being left behind, which would otherwise flash the
          // updated order for a frame before the navigation away completes.
          await refreshCurrentView(context);
          if (!context.mounted) return;

          context.refreshDashboard();
          context.refreshRentalSchedule();
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(
              builder: (_) => const HomeScreen(initialIndex: 1),
            ),
            (_) => false,
          );

          final message = isPickup
              ? 'Order picked up successfully'
              : 'Items returned successfully';
          CustomSnackbar.showSuccess(context, message);
        } else {
          CustomSnackbar.showError(
            context,
            isPickup
                ? 'Failed to validate pickup${failureMessage != null ? ': $failureMessage' : ''}'
                : 'Failed to validate return${failureMessage != null ? ': $failureMessage' : ''}',
          );
        }
      });
    }
  }

  /// [_validateThroughRentalWizard] without the dialogs and navigation that
  /// surround it in [nextStageOnOrder], so the wizard can be run on its own.
  @visibleForTesting
  Future<bool> validateThroughRentalWizardForTesting({
    required int orderId,
    required String currentStatus,
  }) => _validateThroughRentalWizard(
    orderId: orderId,
    currentStatus: currentStatus,
  );

  /// Drives Odoo's actual rental pickup/return wizard over RPC, so the order
  /// lines' qty_delivered/qty_returned get updated exactly as the web
  /// client's own Validate button would, instead of only flipping the
  /// header status.
  ///
  /// Verified line-for-line against the real `sale_renting` module source
  /// for Odoo 17, 18 and 19 (`wizard/rental_processing.py` /
  /// `_views.xml` in each): the model (`rental.order.wizard`), the
  /// `action_open_pickup`/`action_open_return` context keys
  /// (`order_line_ids`, `default_status`, `default_order_id`), and the
  /// "Validate" button's method (`apply`) are byte-identical across all
  /// three versions — this is not a guess. Odoo 20 keeps all three too, which
  /// `test/live/live_orders_test.dart` confirms by running pickup and return
  /// through here on it.
  ///
  /// One thing that isn't obvious from the button alone: the wizard's lines
  /// are populated by `@api.onchange('order_id')` in every one of those
  /// versions, and onchange handlers never run for a plain RPC `create()` —
  /// only the Odoo web client triggers them, by calling `onchange`
  /// explicitly as part of rendering the form. A `create()` that only sets
  /// `order_id`/`status` would therefore make a wizard with zero lines, and
  /// `apply()` would run "successfully" while doing nothing at all. So the
  /// lines are built here instead, using the exact same formula as the
  /// server's own `_default_wizard_line_vals()`.
  Future<bool> _validateThroughRentalWizard({
    required int orderId,
    required String currentStatus,
  }) async {
    final isPickup = currentStatus == 'pickup' || currentStatus == 'sale';
    final actionMethod = isPickup ? 'action_open_pickup' : 'action_open_return';
    final status = isPickup ? 'pickup' : 'return';
    const wizardModel = 'rental.order.wizard';

    try {
      final action = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': actionMethod,
        'args': [
          [orderId],
        ],
        'kwargs': {},
      });

      // res_model is asserted rather than just read, so a server where this
      // action was customised to point elsewhere is refused rather than
      // fed the vals shape below, which is specific to rental.order.wizard.
      if (action is! Map || action['res_model'] != wizardModel) return false;

      final context = (action['context'] is Map)
          ? Map<String, dynamic>.from(action['context'] as Map)
          : <String, dynamic>{};

      // The exact set of order lines Odoo's own button determined are
      // eligible (is_rental, not a combo line, still something outstanding)
      // — reusing this instead of re-deriving the filter client-side keeps
      // it exact even where the server-side rule has more nuance than what
      // this app fetches per line.
      final eligibleLineIds = (context['order_line_ids'] is List)
          ? (context['order_line_ids'] as List).whereType<int>().toSet()
          : <int>{};
      if (eligibleLineIds.isEmpty) return false;

      final lineCommands = <List<dynamic>>[];
      for (final line in fetchOrderline) {
        if (!eligibleLineIds.contains(line.orderLineId)) continue;

        // _default_wizard_line_vals(): pickup's "Picked-up" defaults to what
        // is still outstanding against the order; return's "Returned"
        // defaults to what is still outstanding against what was delivered.
        final qtyDeliveredOnLine = isPickup
            ? (line.quantity - line.qtyDelivered)
            : line.qtyDelivered;
        final qtyReturnedOnLine = isPickup
            ? line.qtyReturned
            : (line.qtyDelivered - line.qtyReturned);

        lineCommands.add([
          0,
          0,
          {
            'order_line_id': line.orderLineId,
            'product_id': line.productId,
            'qty_reserved': line.quantity,
            'qty_delivered': qtyDeliveredOnLine,
            'qty_returned': qtyReturnedOnLine,
          },
        ]);
      }

      if (lineCommands.isEmpty) return false;

      final wizardId = await OdooSessionManager.callKwWithCompany({
        'model': wizardModel,
        'method': 'create',
        'args': [
          {
            'order_id': orderId,
            'status': status,
            'rental_wizard_line_ids': lineCommands,
          },
        ],
        'kwargs': {},
      });

      if (wizardId is! int) return false;

      await OdooSessionManager.callKwWithCompany({
        'model': wizardModel,
        'method': 'apply',
        'args': [
          [wizardId],
        ],
        'kwargs': {},
      });

      return true;
    } catch (_) {
      return false;
    }
  }

  /// A one-day rental period starting at the next whole hour, in the UTC
  /// `yyyy-MM-dd HH:mm:ss` form Odoo stores datetimes in.
  static Map<String, String> _defaultRentalPeriod() {
    final now = DateTime.now().toUtc();
    final start = DateTime.utc(now.year, now.month, now.day, now.hour + 1);
    final end = start.add(const Duration(days: 1));
    final format = DateFormat('yyyy-MM-dd HH:mm:ss');
    return {
      'rental_start_date': format.format(start),
      'rental_return_date': format.format(end),
    };
  }

  /// Converts a standard sale order to a rental order.
  Future<void> convertToRental(BuildContext context, int orderId) async {
    final compat = await OdooCompat.current();

    await OdooSessionManager.callKwWithCompany({
      'model': 'sale.order',
      'method': 'write',
      'args': [
        [orderId],
        compat.usesRentPeriodicity
            // Odoo 20 computes `is_rental_order` from the dates — it is
            // read-only, and writing it is silently ignored — so an order
            // becomes a rental by being given a period. The default is the one
            // Odoo's own web client offers: from the next whole hour, for a day.
            ? _defaultRentalPeriod()
            : {'is_rental_order': true},
      ],
      'kwargs': {},
    });

    if (!context.mounted) return;

    // Refresh the list data before navigating to it — not the detail screen
    // being left behind, which would otherwise flash the updated order for
    // a frame before the navigation away completes.
    await refreshCurrentView(context);
    if (!context.mounted) return;

    context.refreshDashboard();
    context.refreshRentalSchedule();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen(initialIndex: 1)),
      (_) => false,
    );

    CustomSnackbar.showSuccess(
      context,
      'Converted to rental order successfully',
    );
  }

  /// Confirms a rental quotation as a sale order.
  Future<void> confirmOrder(BuildContext context, int orderId) async {
    await OdooSessionManager.callKwWithCompany({
      'model': 'sale.order',
      'method': 'action_confirm',
      'args': [
        [orderId],
      ],
      'kwargs': {},
    });

    if (!context.mounted) return;

    // Refresh the list data before navigating to it — not the detail screen
    // being left behind, which would otherwise flash the updated order for
    // a frame before the navigation away completes.
    await refreshCurrentView(context);
    if (!context.mounted) return;

    context.refreshDashboard();
    context.refreshRentalSchedule();
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const HomeScreen(initialIndex: 1)),
      (_) => false,
    );

    CustomSnackbar.showSuccess(context, 'Order confirmed successfully');
  }

  bool convertingPdf = false;

  /// Downloads the PDF report for a rental order.
  Future<File> downloadRentalOrderPdf(
    int orderId, {
    required SalePdfType pdfType,
    bool openAfterDownload = false,
  }) async {
    convertingPdf = true;
    notifyListeners();

    try {
      final service = SalePdfService();
      return await service.downloadRentalOrderPdf(
        orderId,
        pdfType: pdfType,
        openAfterDownload: openAfterDownload,
      );
    } finally {
      convertingPdf = false;
      notifyListeners();
    }
  }

  Future<void> downloadQuotationWithDialog(
    BuildContext context,
    int orderId,
  ) async {
    final pdfType = await showSalePdfTypeSheet(context);
    if (pdfType == null) return;
    var dialogHidden = false;

    loadingDialog(
      context,
      'Preparing print...',
      'Please hold for a moment!',
      DownloadingIcon(color: Theme.of(context).colorScheme.primary),
    );

    try {
      final file = await downloadRentalOrderPdf(orderId, pdfType: pdfType);
      // Close the spinner before the system print preview opens over it.
      if (context.mounted) hideLoadingDialog(context);
      dialogHidden = true;
      // Hand the bytes to the platform print dialog (preview, printer choice,
      // save as PDF) rather than just dropping a file and opening a viewer.
      await Printing.layoutPdf(
        name: file.uri.pathSegments.last,
        onLayout: (_) => file.readAsBytes(),
      );
    } catch (e) {
      if (context.mounted) {
        CustomSnackbar.showError(context, 'Failed to print PDF');
      }
    } finally {
      if (!dialogHidden && context.mounted) {
        hideLoadingDialog(context);
      }
    }
  }

  bool sendingEmail = false;

  /// Initiates an email send for the rental order (quotation).
  Future<void> sendRentalOrderByEmail(BuildContext context, int orderId) async {
    sendingEmail = true;
    notifyListeners();

    loadingDialog(
      context,
      'Sending Email...',
      'Please hold for a moment!',
      LoadingAnimationWidget.fourRotatingDots(
        color: Theme.of(context).colorScheme.primary,
        size: 30,
      ),
    );
    bool isOperationSuccessful = false;

    try {
      final client = await OdooSessionManager.getClient();

      // 1. Version: `res_ids` is a JSON string from Odoo 19 on.
      final bool isOdoo19 = (await OdooCompat.current()).major >= 19;

      // 2. Get the Email Template Context
      final responseContext = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'action_quotation_send',
        'args': [
          [orderId],
        ],
        'kwargs': {},
      });

      final contextData = responseContext['context'];
      int? templateId = contextData?['default_template_id'];

      if (templateId == null) {
        if (context.mounted) Navigator.pop(context);
        return;
      }

      // Only 'partner_id' is actually read below. The other two were fetched
      // on a per-version guess about which server had them —
      // 'available_product_document_ids' and 'quotation_document_ids' belong
      // to the optional sale_pdf_quote_builder module, and whether it is
      // installed is not implied by the major version at all: it crashed on
      // an Odoo 19 server once already ("Odoo 19 crashed on
      // 'available_product_document_ids'") and, since neither value is ever
      // used, fetching them was pure risk for no benefit.
      List<String> fieldsToRead = ['partner_id'];

      final saleOrderResponse = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'read',
        'args': [
          [orderId],
        ],
        'kwargs': {'fields': fieldsToRead},
      });

      if (saleOrderResponse.isEmpty ||
          saleOrderResponse[0]['partner_id'] == null) {
        if (context.mounted) Navigator.pop(context);
        return;
      }

      int partnerId = saleOrderResponse[0]['partner_id'][0] as int;

      // Odoo's own Send button is hidden when the recipient has no email —
      // `partner_ids_all_have_email` in mail.compose.message — but
      // action_send_mail itself does not enforce that; it is a view-layer
      // guard only. Calling it anyway for an emailless partner used to
      // return successfully with nothing actually delivered, so this
      // enforces the same rule the button visibility does.
      final partnerResponse = await OdooSessionManager.callKwWithCompany({
        'model': 'res.partner',
        'method': 'read',
        'args': [
          [partnerId],
          ['email'],
        ],
        'kwargs': {},
      });

      final partnerEmail = partnerResponse.isNotEmpty
          ? partnerResponse[0]['email'] as String?
          : null;

      if (partnerEmail == null || partnerEmail.trim().isEmpty) {
        if (context.mounted) Navigator.pop(context);
        sendingEmail = false;
        notifyListeners();
        if (context.mounted) {
          CustomSnackbar.showError(
            context,
            'This customer has no email address on file.',
          );
        }
        return;
      }

      // 4. Handle 'res_ids' format (String for 19, List for others)
      dynamic resIdsValue = isOdoo19
          ? jsonEncode([orderId]) // Odoo 19 requires String: "[100]"
          : [orderId]; // Odoo 17/18 requires List: [100]

      // 'mark_so_as_sent' is what flips draft -> sent: sale.order overrides
      // message_post() to check `self.env.context.get('mark_so_as_sent')`
      // and only then writes state='sent'. action_quotation_send() puts this
      // key in the context it hands the compose wizard, and Odoo's own
      // client keeps it attached to every call made within that wizard
      // session. Each call here is a separate RPC with its own context, so
      // without passing it explicitly on the call that actually posts the
      // message, the state never moves — which is why it stayed on 'draft'.
      const sentContext = {'mark_so_as_sent': true};

      final mailComposeId = await OdooSessionManager.callKwWithCompany({
        'model': 'mail.compose.message',
        'method': 'create',
        'args': [
          {
            'model': 'sale.order',
            'res_ids': resIdsValue,
            'template_id': templateId,
            'composition_mode': 'comment',
            'force_send': true,
            'email_layout_xmlid':
                'mail.mail_notification_layout_with_responsible_signature',
            'partner_ids': [partnerId],
          },
        ],
        'kwargs': {'context': sentContext},
      });

      await client!.callKw({
        'model': 'mail.compose.message',
        'method': 'action_send_mail',
        'args': [
          [mailComposeId],
        ],
        'kwargs': {'context': sentContext},
      });

      isOperationSuccessful = true;

      // The same reliability pattern as confirmOrder, cancelOrder and the
      // rest: the state just flipped on the server (draft -> sent), and
      // every place that shows it has to be told, not just this screen.
      if (context.mounted) {
        // This screen's own copy.
        await fetchOrderById(context, orderId);
      }
      if (context.mounted) {
        // The list this order is shown in, so its badge stops reading
        // "Quotation" once the order is actually "Quotation Sent".
        await refreshCurrentView(context);
      }
      if (context.mounted) context.refreshDashboard();
    } catch (error) {
    } finally {
      sendingEmail = false;
      notifyListeners();

      hideLoadingDialog(context);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;

        if (isOperationSuccessful) {
          CustomSnackbar.showSuccess(context, 'Email sent successfully');
        } else {
          CustomSnackbar.showError(context, 'Failed to send email');
        }
      });
    }
  }

  bool deletingOrder = false;
  bool isProcessingStageChange = false;

  Future<void> deleteOrder(BuildContext context, int orderId) async {
    deletingOrder = true;
    notifyListeners();

    loadingDialog(
      context,
      'Deleting order...',
      'Please hold for a moment!',
      LoadingAnimationWidget.fourRotatingDots(
        color: Theme.of(context).colorScheme.primary,
        size: 30,
      ),
    );
    bool success = false;

    try {
      await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'unlink',
        'args': [
          [orderId],
        ],
        'kwargs': {},
      });

      success = true;
    } catch (e) {
    } finally {
      deletingOrder = false;
      notifyListeners();

      hideLoadingDialog(context);

      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted) return;

        if (success) {
          // The deleted order is still in the cached list until this runs.
          await refreshCurrentView(context);
          if (!context.mounted) return;

          context.refreshDashboard();
          context.refreshRentalSchedule();
          Navigator.of(context).pushAndRemoveUntil(
            MaterialPageRoute(
              builder: (_) => const HomeScreen(initialIndex: 1),
            ),
            (_) => false,
          );

          CustomSnackbar.showSuccess(context, 'Order deleted successfully');
        } else {
          CustomSnackbar.showError(context, 'Failed to delete order');
        }
      });
    }
  }

  Future<void> confirmDeleteOrder(
    BuildContext context,
    int orderId,
    RentalOrderProvider provider,
  ) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: isDark
              ? Colors.grey[900]
              : Theme.of(context).colorScheme.secondary,
          title: Text(
            'Delete Order',
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: isDark
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
          content: Text(
            'This action cannot be undone.\nAre you sure you want to delete this order?',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: isDark
                  ? Colors.grey[300]
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          actions: [
            MoboButtonRow(
              secondaryLabel: 'Cancel',
              onSecondary: () => Navigator.pop(ctx, false),
              primaryLabel: 'Delete',
              onPrimary: () => Navigator.pop(ctx, true),
            ),
          ],
        );
      },
    );

    if (result == true) {
      await provider.deleteOrder(context, orderId);
    }
  }

  Future<void> shareRentalOrderViaWhatsapp(
    BuildContext context,
    int orderId,
  ) async {
    loadingDialog(
      context,
      'Preparing PDF...',
      'Please hold for a sec!',
      LoadingAnimationWidget.fourRotatingDots(
        color: Theme.of(context).colorScheme.primary,
        size: 30,
      ),
    );

    try {
      final file = await downloadRentalOrderPdf(
        orderId,
        pdfType: SalePdfType.quotation,
        openAfterDownload: false,
      );

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: 'Please find the rental quotation attached.',
        ),
      );
    } catch (e) {
      if (context.mounted) {
        CustomSnackbar.showError(context, 'Failed to share rental quotation');
      }
    } finally {
      if (context.mounted) {
        hideLoadingDialog(context);
      }
    }
  }

  QuoteBuilderData? quoteBuilderData;

  Future<void> fetchQuoteBuilderParams(
    BuildContext context,
    int orderId,
  ) async {
    try {
      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'get_update_included_pdf_params',
        'args': [orderId],
        'kwargs': {'context': {}},
      });

      if (response != null) {
        QuoteBuilderData data = QuoteBuilderData();

        if (response['headers'] != null &&
            response['headers']['files'] != null) {
          data.headers = (response['headers']['files'] as List)
              .map((f) => QuoteDocument.fromJson(f))
              .toList();
        }
        if (response['footers'] != null &&
            response['footers']['files'] != null) {
          data.footers = (response['footers']['files'] as List)
              .map((f) => QuoteDocument.fromJson(f))
              .toList();
        }
        if (response['lines'] != null) {
          data.lines = (response['lines'] as List)
              .map((l) => QuoteLine.fromJson(l))
              .toList();
        }
        quoteBuilderData = data;
        notifyListeners();
      }
    } catch (e) {}
  }

  void toggleDocumentSelection(int id, bool isHeader) {
    if (quoteBuilderData == null) return;

    void toggleInList(List<QuoteDocument> list) {
      for (var doc in list) {
        if (doc.id == id) {
          doc.isSelected = !doc.isSelected;
        }
      }
    }

    if (isHeader) {
      toggleInList(quoteBuilderData!.headers);
    } else {
      toggleInList(quoteBuilderData!.footers);
    }
    notifyListeners();
  }

  void toggleLineDocumentSelection(int lineId, int fileId) {
    if (quoteBuilderData == null) return;

    for (var line in quoteBuilderData!.lines) {
      if (line.lineId == lineId) {
        for (var file in line.files) {
          if (file.id == fileId) {
            file.isSelected = !file.isSelected;
          }
        }
      }
    }
    notifyListeners();
  }

  /// Flips a header/footer and saves straight away. The tick is shown at once;
  /// if the save fails it is put back so the UI matches the server.
  Future<void> toggleDocumentAndSave(
    BuildContext context,
    int orderId,
    int id,
    bool isHeader,
  ) async {
    if (savingQuote) return;
    toggleDocumentSelection(id, isHeader);
    final saved = await saveAllQuoteBuilderChanges(context, orderId);
    if (!saved) toggleDocumentSelection(id, isHeader);
  }

  bool savingQuote = false;
  Future<bool> saveAllQuoteBuilderChanges(
    BuildContext context,
    int orderId,
  ) async {
    if (quoteBuilderData == null) return false;

    try {
      savingQuote = true;
      notifyListeners();

      List<int> globalSelectedIds = [];
      List<dynamic> orderLineUpdates = [];

      Map<String, dynamic> formFieldsJson = {
        "header": {},
        "line": {},
        "footer": {},
      };

      for (var doc in quoteBuilderData!.headers) {
        if (doc.isSelected) {
          globalSelectedIds.add(doc.id);
          formFieldsJson["header"]["${doc.id}"] = {
            "document_name": doc.name,
            "custom_form_fields": {},
          };
        }
      }
      for (var doc in quoteBuilderData!.footers) {
        if (doc.isSelected) {
          globalSelectedIds.add(doc.id);
          formFieldsJson["footer"]["${doc.id}"] = {
            "document_name": doc.name,
            "custom_form_fields": {},
          };
        }
      }

      for (var line in quoteBuilderData!.lines) {
        List<int> lineFileIds = [];

        for (var file in line.files) {
          if (file.isSelected) {
            lineFileIds.add(file.id);

            formFieldsJson["line"] ??= {};
            if (formFieldsJson["line"]["${line.lineId}"] == null) {
              formFieldsJson["line"]["${line.lineId}"] = {};
            }
            formFieldsJson["line"]["${line.lineId}"]["${file.id}"] = {
              "document_name": file.name,
              "custom_form_fields": {},
            };
          }
        }
        orderLineUpdates.add([
          1,
          line.lineId,
          {
            'product_document_ids': [
              [6, 0, lineFileIds],
            ],
          },
        ]);
      }

      final companyProvider = Provider.of<CompanyProvider>(
        context,
        listen: false,
      );
      final mainId = companyProvider.selectedCompanyId;
      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'web_save',
        'args': [
          [orderId],
          {
            'quotation_document_ids': [
              [6, 0, globalSelectedIds],
            ],
            'order_line': orderLineUpdates,
            'customizable_pdf_form_fields': jsonEncode(formFieldsJson),
          },
        ],
        'kwargs': {
          'specification': {'display_name': {}},
          'context': {
            // 'lang': 'en_US',
            // 'tz': 'Asia/Calcutta',
            // 'allowed_company_ids': [activeCompanyId],
            'in_rental_app': 1,
            'active_id': orderId,
            'active_model': 'sale.order',
          },
        },
      });

      await fetchQuoteBuilderParams(context, orderId);
      savingQuote = false;
      CustomSnackbar.showSuccess(context, 'Succefully Applied Quote');

      notifyListeners();
      return true;
    } catch (e) {
      savingQuote = false;
      notifyListeners();
      CustomSnackbar.showError(context, 'Failed to save changes');
      return false;
    }
  }

  List<FetchedOrderLineModel> fetchOrderline = [];
  Future<void> fetchOrderLine(
    BuildContext context,
    List<int> orderLineIds,
  ) async {
    if (orderLineIds.isEmpty) return;

    try {
      final compat = await OdooCompat.current();
      final String taxFieldName = compat.saleLineTaxField;

      // 'product_document_ids' used to be added here for Odoo 18, on the same
      // per-version guess as above — and FetchedOrderLineModel never reads
      // it. It belongs to the optional sale_pdf_quote_builder module, which
      // is not guaranteed by the major version, and requesting a field the
      // server does not have fails the whole read rather than that one field
      // ("Invalid field 'product_document_ids' on model 'sale.order.line'").
      List<String> fieldsToFetch = [
        'id',
        // Odoo 20 keeps only the description in `name` ("48 Hours"); the text a
        // line is shown by — product name included — moved to `label`.
        compat.saleLineTextField,
        'product_id',
        'price_unit',
        'price_total',
        'qty_delivered',
        'qty_returned',
        'product_uom_qty',
        'price_tax',
        taxFieldName,
      ];

      final response = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order.line',
        'method': 'search_read',
        'args': [
          [
            ['id', 'in', orderLineIds],
          ],
        ],
        'kwargs': {'fields': fieldsToFetch},
      });

      if (response is List && selectedOrder != null) {
        for (var item in response) {
          if (item is! Map<String, dynamic>) continue;
          // The model reads `tax_ids` and `name`, whatever this release called
          // them.
          if (taxFieldName != 'tax_ids') item['tax_ids'] = item[taxFieldName];
          if (compat.saleLineTextField != 'name') {
            item['name'] = item[compat.saleLineTextField];
          }
        }

        fetchOrderline = response
            .map<FetchedOrderLineModel>(
              (json) => FetchedOrderLineModel.fromJson(json),
            )
            .toList();

        Set<int> allTaxIds = {};
        for (var lineJson in response) {
          final taxIds = lineJson['tax_ids'];
          if (taxIds != null && taxIds is List) {
            allTaxIds.addAll(taxIds.cast<int>());
          }
        }

        if (allTaxIds.isNotEmpty) {
          final List<TaxModel> allFetchedTaxes = await fetchTaxesByIds(
            context,
            allTaxIds.toList(),
          );
          final Map<int, TaxModel> taxMap = {
            for (var tax in allFetchedTaxes) tax.id: tax,
          };
          for (int i = 0; i < fetchOrderline.length; i++) {
            final rawTaxIds = response[i]['tax_ids'] as List?;
            if (rawTaxIds != null) {
              fetchOrderline[i].taxes = rawTaxIds
                  .map((id) => taxMap[id])
                  .whereType<TaxModel>()
                  .toList();
            }
          }
        }
      }
    } catch (e) {}
    notifyListeners();
  }

  Future<List<TaxModel>> fetchTaxesByIds(
    BuildContext context,
    List<int> taxIds,
  ) async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'account.tax',
        'method': 'search_read',
        'args': [
          [
            ['id', 'in', taxIds],
          ],
        ],
        'kwargs': {
          'fields': ['id', 'display_name', 'amount'],
        },
      });

      if (result is List) {
        return result.map<TaxModel>((json) => TaxModel.fromJson(json)).toList();
      }
      return [];
    } catch (e) {
      return [];
    }
  }

  bool savingSignature = false;
  Future<void> saveSignature(
    BuildContext context,
    int orderId,
    Uint8List signatureBytes,
    String signedBy,
    DateTime signedOn,
  ) async {
    try {
      savingSignature = true;
      notifyListeners();

      String base64Signature = base64Encode(signatureBytes);
      String formattedDate = DateFormat('yyyy-MM-dd HH:mm:ss').format(signedOn);

      await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order',
        'method': 'write',
        'args': [
          [orderId],
          {
            'signed_by': signedBy,
            'signed_on': formattedDate,
            'signature': base64Signature,
          },
        ],
        'kwargs': {
          'context': {'in_rental_app': 1},
        },
      });

      // The loaded order is what the signature tab is rebuilt from. Without
      // this it would come back showing what the order held before the save,
      // as if nothing had been saved, until the order was fetched again.
      if (selectedOrder?.id == orderId) {
        selectedOrder = selectedOrder!.copyWith(
          signedBy: signedBy,
          signedOn: formattedDate,
          signatureBytes: base64Signature,
        );
      }

      savingSignature = false;
      notifyListeners();
      CustomSnackbar.showSuccess(context, "Signature saved successfully!");
    } catch (e) {
      CustomSnackbar.showError(context, "Failed to save signature: $e");
    }
  }

  void clearRentalOrderProviderState() {
    tempFilters.clear();
    appliedFilters.clear();
    error = null;
    tempStartDate = null;
    tempEndDate = null;
    appliedStartDate = null;
    appliedEndDate = null;
    startDate = null;
    endDate = null;

    tempStartDateLabel = 'Select Start Date';
    tempEndDateLabel = 'Select End Date';
    appliedStartDateLabel = 'Select Start Date';
    appliedEndDateLabel = 'Select End Date';

    // True, not false — see the matching comment in
    // ProductProvider.clearData. The orders tab refetches as soon as this
    // list is empty, but only after its first build already rendered; false
    // here would show the empty state for that one frame before the refetch
    // corrects it. True is this field's own fresh-provider default.
    isRentalOrderScreenLoading = true;
    rentalOrderScreenList.clear();

    _totalCount = 0;
    _currentPage = 0;

    selectedOrder = null;
    totalTaxamount = 0.0;
    isViewOrderLoading = false;

    convertingPdf = false;
    sendingEmail = false;
    deletingOrder = false;
    savingQuote = false;
    savingSignature = false;

    quoteBuilderData = null;
    fetchOrderline.clear();

    notifyListeners();
  }
}

/// One section of the grouped rental order list.
class RentalOrderGroup {
  const RentalOrderGroup({
    required this.key,
    required this.label,
    required this.count,
    required this.domain,
  });

  final String key;
  final String label;

  /// The server's own count for the whole group, not the page loaded.
  final int count;

  /// Odoo's `__domain` for this group, used to fetch its records.
  final List<dynamic> domain;
}
