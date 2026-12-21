import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mobo_rental/Core/odoo/odoo_compat.dart';
import 'package:mobo_rental/shared/widgets/snackbars/custom_snackbar.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/customer/screens/customer_detail_screen.dart';
import 'package:mobo_rental/features/customer/widgets/customer_list_tile.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/products/widgets/date_picker_utils.dart';
import 'package:mobo_rental/Core/utils/constants/colors.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_search_filter_bar.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_filter_sheet.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_list_empty_state.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_grouped_list.dart';
import 'package:provider/provider.dart';
import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../shared/widgets/empty_state.dart';
import 'customer_form_screen.dart';
import 'package:intl/intl.dart';
import 'package:mobo_rental/shared/search/customer_search_catalog.dart';

class CustomersScreen extends StatefulWidget {
  final bool autoFocusSearch;

  const CustomersScreen({super.key, this.autoFocusSearch = false});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  final Map<String, Uint8List> _imageCache = {};

  /// Groups whose records are being fetched. The provider exposes no
  /// per-group loading flag, so the screen tracks it around the call.
  final Set<String> _loadingGroupKeys = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final provider = Provider.of<CustomerProvider>(context, listen: false);

      if (provider.customers.isEmpty) {
        _loadData();
        if (widget.autoFocusSearch) {
          _searchFocusNode.requestFocus();
        }
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _searchFocusNode.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _loadData() {
    final provider = Provider.of<CustomerProvider>(context, listen: false);
    provider.loadCustomers();
    provider.fetchGroupByOptions();
  }

  Future<void> _refreshData() async {
    final provider = Provider.of<CustomerProvider>(context, listen: false);
    // Trigger loads in parallel
    await Future.wait([
      provider.loadCustomers(),
      provider.fetchGroupByOptions(),
    ]);
  }

  void _onSearchChanged(String query) {
    setState(() {}); // update clear button visibility
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final provider = Provider.of<CustomerProvider>(context, listen: false);
      if (query.isEmpty) {
        provider.loadCustomers();
      } else {
        provider.searchCustomers(query);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,

      floatingActionButton: Consumer<CustomerProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const SizedBox.shrink();
          }
          return FloatingActionButton(
            heroTag: 'fab_create_customer',
            onPressed: () async {
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const CustomerFormScreen(),
                ),
              );
              if (result == true) {
                _loadData();
              }
            },
            // Brand red with a white icon in both themes, as in events.
            backgroundColor: Theme.of(context).primaryColor,
            tooltip: 'Create Customer',
            child: const HugeIcon(
              icon: HugeIcons.strokeRoundedUserAdd01,
              color: Colors.white,
            ),
          );
        },
      ),
      body: Consumer<CustomerProvider>(
        builder: (context, provider, _) {
          return Column(
            children: [
              _buildSearchFilterBar(provider),

              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refreshData,
                  child: Builder(
                    builder: (context) {
                      if (provider.isLoading) {
                        return _buildCustomerListShimmer();
                      } else if (provider.error != null) {
                        // A failed request, which is worth retrying.
                        return ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: [
                            EmptyState(
                              title:
                                  provider.error!.toLowerCase().contains(
                                    'permission',
                                  )
                                  ? 'Access Error'
                                  : 'Something Went Wrong!',
                              subtitle:
                                  'Server side is not responding please check',
                              lottieAsset: 'assets/lotties/Error 404.json',
                              onAction: () async {
                                await provider.loadCustomers();
                              },
                              actionLabel: 'Retry',
                            ),
                          ],
                        );
                      } else if (provider.customers.isEmpty &&
                          !provider.isGrouped) {
                        return MoboListEmptyState(
                          entityPlural: 'Customers',
                          isFiltered:
                              provider.activeFiltersCount > 0 ||
                              _searchController.text.trim().isNotEmpty,
                          onClearFilters: () {
                            _searchController.clear();
                            provider.clearFilters();
                            provider.setGroupBy(null);
                          },
                          onRetry: () => provider.loadCustomers(),
                        );
                      } else {
                        return _buildCustomerList(provider.customers, provider);
                      }
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Search and filter header, from the Mobo design system.
  ///
  /// The filter button is a separate control rather than an icon inside the
  /// field: a field carrying a button reads as un-typeable.
  Widget _buildSearchFilterBar(CustomerProvider provider) {
    return MoboSearchFilterBar(
      title: 'customer',
      controller: _searchController,
      focusNode: _searchFocusNode,
      onChanged: _onSearchChanged,
      onFilterTap: _showFilterBottomSheet,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoboActiveFiltersBadge(
            count: provider.activeFiltersCount,
            hasGroupBy: provider.isGrouped,
          ),
          if (provider.isGrouped) ...[
            if (provider.activeFiltersCount > 0) const SizedBox(width: 6),
            MoboGroupByPill(
              label:
                  provider.groupByOptions[provider.selectedGroupBy] ??
                  provider.selectedGroupBy ??
                  '',
            ),
          ],
        ],
      ),
      trailing: _buildTopPaginationBar(provider),
    );
  }

  Widget _buildTopPaginationBar(CustomerProvider provider) {
    if (!provider.isLoading &&
        provider.customers.isEmpty &&
        provider.totalCount == 0) {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paginationText =
        '${provider.startRecord}-${provider.endRecord}/${provider.totalCount}';

    return Container(
      // The search bar already insets 16 each side; an extra right inset
      // here pushed the pill 16px in from the filter button's edge.
      padding: EdgeInsets.zero,
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Container(
            height: 36,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[800] : Colors.grey[100],
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: isDark ? Colors.grey[700]! : Colors.grey[300]!,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  paginationText,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey[300] : Colors.grey[700],
                  ),
                ),
              ],
            ),
          ),
          if (provider.hasPreviousPage || provider.hasNextPage) ...[
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 4.0),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: (provider.hasPreviousPage && !provider.isLoading)
                      ? provider.goToPreviousPage
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8.0,
                      horizontal: 4,
                    ),
                    child: HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowLeft01,
                      size: 20,
                      color: (provider.hasPreviousPage && !provider.isLoading)
                          ? (isDark ? Colors.white : Colors.black87)
                          : (isDark ? Colors.grey[600] : Colors.grey[400]),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 4.0),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: (provider.hasNextPage && !provider.isLoading)
                      ? provider.goToNextPage
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8.0,
                      horizontal: 4,
                    ),
                    child: HugeIcon(
                      icon: HugeIcons.strokeRoundedArrowRight01,
                      size: 20,
                      color: (provider.hasNextPage && !provider.isLoading)
                          ? (isDark ? Colors.white : Colors.black87)
                          : (isDark ? Colors.grey[600] : Colors.grey[400]),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCustomerList(
    List<dynamic> customers,
    CustomerProvider provider,
  ) {
    if (provider.isGrouped) {
      final groups = provider.groupSummary.entries.toList();

      if (groups.isEmpty) {
        return MoboListEmptyState(
          entityPlural: 'Customers',
          isFiltered: true,
          onClearFilters: () {
            _searchController.clear();
            provider.clearFilters();
            provider.setGroupBy(null);
          },
        );
      }

      // The same sectioned list the orders and products screens use, so a
      // grouped list looks identical whichever screen you are on.
      return MoboGroupedList<dynamic>(
        padding: const EdgeInsets.only(bottom: 80, top: 8),
        groups: [
          for (final group in groups)
            MoboListGroup<dynamic>(
              key: group.key,
              label: group.key,
              count: group.value,
              records: provider.loadedGroups[group.key],
            ),
        ],
        loadingKeys: _loadingGroupKeys,
        recordKey: (customer) => '${customer['id']}',
        onExpand: (group) async {
          if (provider.loadedGroups.containsKey(group.key)) return;
          setState(() => _loadingGroupKeys.add(group.key));
          await provider.loadGroupContacts(group.key);
          if (mounted) setState(() => _loadingGroupKeys.remove(group.key));
        },
        itemBuilder: (context, customer) => _buildCustomerCard(customer),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: customers.length,
      itemBuilder: (context, index) {
        final customer = customers[index];
        return _buildCustomerCard(customer);
      },
    );
  }

  Widget _buildCustomerCard(dynamic customer) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final provider = context.read<ProductProvider>();

    return CustomerListTile(
      customer: customer,
      isDark: isDark,
      imageCache: _imageCache,
      onTap: () async {
        // // Track as last opened (Customer)
        // try {
        //       context,
        //     ).trackCustomerAccess(
        //       customerId: id,
        //       customerName: name,
        //       customerType: type,
        //       customerData: Map<String, dynamic>.from(customer),
        // } catch (_) {}

        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => CustomerDetailsScreen(
              customer: Map<String, dynamic>.from(customer),
            ),
          ),
        );
        if (result == true) {
          _loadData();
        }
      },
      onCall: () => _makePhoneCall(customer['phone']),
      onMessage: () => _sendMessage(customer['phone']),
      onEmail: () => _sendEmail(customer['email']),
      onLocation: () => _viewLocation(customer),
    );
  }

  Future<void> _makePhoneCall(String? phoneNumber) async {
    if (phoneNumber == null || phoneNumber.isEmpty || phoneNumber == 'false') {
      CustomSnackbar.showInfo(context, 'No phone number available');
      return;
    }

    final phoneUrl = 'tel:$phoneNumber';
    if (await canLaunchUrl(Uri.parse(phoneUrl))) {
      await launchUrl(Uri.parse(phoneUrl));
    }
  }

  Future<void> _sendMessage(String? phoneNumber) async {
    if (phoneNumber == null || phoneNumber.isEmpty || phoneNumber == 'false') {
      CustomSnackbar.showInfo(context, 'No phone number available');
      return;
    }

    final smsUrl = 'sms:$phoneNumber';
    if (await canLaunchUrl(Uri.parse(smsUrl))) {
      await launchUrl(Uri.parse(smsUrl));
    }
  }

  Future<void> _sendEmail(String? email) async {
    if (email == null || email.isEmpty || email == 'false') {
      CustomSnackbar.showInfo(context, 'No email address available');
      return;
    }

    final emailUrl = 'mailto:$email';
    if (await canLaunchUrl(Uri.parse(emailUrl))) {
      await launchUrl(Uri.parse(emailUrl));
    }
  }

  void _viewLocation(dynamic customer) {
    // Check if coordinates are available
    final lat = customer['partner_latitude'];
    final lng = customer['partner_longitude'];

    if (lat != null && lng != null && lat != 0.0 && lng != 0.0) {
      // Has GPS coordinates - open in maps
      _openInMaps(lat, lng);
    } else {
      // No coordinates - show message
      CustomSnackbar.showInfo(
        context,
        'No location data available for this customer',
      );
    }
  }

  Future<void> _openInMaps(double lat, double lng) async {
    final url = 'https://www.google.com/maps/search/?api=1&query=$lat,$lng';
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }
  }

  /// Odoo's own partner filters and Group By options.
  ///
  /// Both lists come from [CustomerSearchCatalog], which mirrors
  /// `view_res_partner_filter` for the connected server's version — so 17 and
  /// 18 offer "Individuals" where 19 offers "Persons", and only 19 offers the
  /// Properties grouping.
  void _showFilterBottomSheet() {
    final provider = Provider.of<CustomerProvider>(context, listen: false);

    showMoboFilterSheet(
      context: context,
      filters: provider.availableFilters,
      groupBys: provider.availableGroupBys,
      selectedFilterIds: provider.selectedFilterIds,
      groupBy: provider.selectedGroupBy,
      sectionLabels: CustomerSearchCatalog.sectionLabels(OdooCompat.cached),
      dateSectionLabel: 'Created On',
      dateFrom: provider.startDate,
      dateTo: provider.endDate,
      onClearAll: () {
        provider.clearFilters();
        // clearFilters only resets state; setGroupBy(null) is what refetches.
        provider.setGroupBy(null);
      },
      onApply: (result) {
        provider.setFilters(
          result.filterIds,
          from: result.dateFrom,
          to: result.dateTo,
        );
        // Handles both branches: a field fetches the group summary, null
        // refetches the flat list.
        provider.setGroupBy(result.groupBy);
      },
    );
  }

  Widget _buildOdooStyleGroupTile(
    BuildContext context,
    String groupTitle,
    int count,
    bool isExpanded,
    VoidCallback onTap,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withOpacity(0.08)
              : Colors.black.withOpacity(0.06),
        ),
        boxShadow: [
          if (!isDark)
            BoxShadow(
              blurRadius: 16,
              spreadRadius: 2,
              offset: const Offset(0, 6),
              color: Colors.black.withOpacity(0.08),
            ),
        ],
      ),
      margin: const EdgeInsets.only(bottom: 8, left: 0, right: 0),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        groupTitle,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black87,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$count customer${count != 1 ? 's' : ''}',
                        style: TextStyle(
                          fontSize: 14,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  isExpanded ? Icons.expand_less : Icons.expand_more,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerListShimmer() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 80, top: 8),
      itemCount: 8,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Shimmer.fromColors(
            baseColor: isDark ? Colors.grey[800]! : Colors.grey[300]!,
            highlightColor: isDark ? Colors.grey[700]! : Colors.grey[100]!,
            child: Container(
              height: 84,
              decoration: BoxDecoration(
                color: isDark ? Colors.grey[850] : Colors.white,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        );
      },
    );
  }
}
