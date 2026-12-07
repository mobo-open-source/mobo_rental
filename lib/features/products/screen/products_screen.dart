import 'dart:convert';
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/shared/widgets/snackbars/custom_snackbar.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/products/screen/product_detail_screen.dart';
import 'package:mobo_rental/features/products/screen/product_edit_screen.dart';
import 'package:mobo_rental/features/products/widgets/permission_error_view.dart';
import 'package:mobo_rental/features/products/widgets/prodcut_tile.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_search_filter_bar.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_filter_sheet.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_list_empty_state.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_grouped_list.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';

import '../../../shared/widgets/empty_state.dart';
import 'package:mobo_rental/shared/search/product_search_catalog.dart';

class ProductsScreen extends StatefulWidget {
  final bool autoFocusSearch;
  final bool isTest;
  const ProductsScreen({
    super.key,
    this.autoFocusSearch = false,
    this.isTest = false,
  });

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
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
    if (widget.isTest) {
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final provider = context.read<ProductProvider>();
        if (provider.products.isEmpty) {
          _loadData();
          if (widget.autoFocusSearch) {
            _searchFocusNode.requestFocus();
          }
        }
      });
    }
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
    final provider = Provider.of<ProductProvider>(context, listen: false);
    provider.checkStockModuleInstalled();
    provider.loadPermissions();

    provider.loadProducts();
    provider.fetchGroupByOptions();
  }

  // Added Refresh Logic
  Future<void> _refreshData() async {
    final provider = Provider.of<ProductProvider>(context, listen: false);
    // Trigger loads. Using Future.wait to run them in parallel.
    await Future.wait([
      provider.loadProducts(),
      provider.loadPermissions(),

      provider.fetchGroupByOptions(),
    ]);
  }

  void _onSearchChanged(String query) {
    setState(() {}); // update clear button visibility
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      final provider = Provider.of<ProductProvider>(context, listen: false);
      if (query.isEmpty) {
        provider.loadProducts();
      } else {
        provider.searchProducts(query);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      floatingActionButton: Consumer<ProductProvider>(
        builder: (context, provider, _) {
          if (provider.error != null ||
              provider.isLoading ||
              !provider.permissionsLoaded ||
              !provider.canCreateProduct) {
            return const SizedBox.shrink();
          }

          return FloatingActionButton(
            heroTag: 'fab_create_product',
            onPressed: () async {
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      ProductEditScreen(isTest: widget.isTest),
                ),
              );
              if (result == true) {
                _loadData();
                if (mounted) {
                  CustomSnackbar.showSuccess(
                    context,
                    'Product created successfully',
                  );
                }
              }
            },
            // Brand red with a white icon in both themes, as in events.
            backgroundColor: Theme.of(context).primaryColor,
            tooltip: 'Create Product',
            child: const HugeIcon(
              icon: HugeIcons.strokeRoundedAdd01,
              color: Colors.white,
            ),
          );
        },
      ),

      body: Consumer<ProductProvider>(
        builder: (context, provider, child) {
          return Column(
            children: [
              _buildSearchFilterBar(provider),

              Expanded(
                child: RefreshIndicator(
                  onRefresh: _refreshData,
                  child: Builder(
                    builder: (context) {
                      if (provider.isLoading) {
                        return _buildProductListShimmer();
                      } else if (provider.error != null) {
                        final errorTitle =
                            provider.error!.toLowerCase().contains('permission')
                            ? 'Access Error'
                            : 'Something went wrong';
                        // Make error state scrollable for refresh
                        return RefreshIndicator(
                          onRefresh: () async {
                            await provider.loadProducts();
                          },
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              EmptyState(
                                title: errorTitle,
                                subtitle:
                                    'Server side is not responding please check',
                                lottieAsset: 'assets/lotties/Error 404.json',
                                onAction: () async {
                                  await provider.loadProducts();
                                },
                                actionLabel: 'Retry',
                              ),
                            ],
                          ),
                        );
                      } else if (provider.products.isEmpty &&
                          !provider.isGrouped) {
                        return MoboListEmptyState(
                          entityPlural: 'Products',
                          isFiltered:
                              provider.activeFiltersCount > 0 ||
                              _searchController.text.trim().isNotEmpty,
                          onClearFilters: () {
                            _searchController.clear();
                            provider.clearFilters();
                            provider.setGroupBy(null);
                          },
                          onRetry: () => provider.loadProducts(),
                        );
                      } else {
                        return _buildProductList(provider.products, provider);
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
  Widget _buildSearchFilterBar(ProductProvider provider) {
    return MoboSearchFilterBar(
      title: 'product',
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
      trailing: provider.error != null
          ? const SizedBox.shrink()
          : _buildTopPaginationBar(provider),
    );
  }

  Widget _buildTopPaginationBar(ProductProvider provider) {
    if (!provider.isLoading &&
        provider.products.isEmpty &&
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

  Widget _buildProductList(List<dynamic> products, ProductProvider provider) {
    if (provider.isGrouped) {
      final groups = provider.groupSummary.entries.toList();

      if (groups.isEmpty) {
        // Grouped, so a filter or grouping is always in force here.
        return MoboListEmptyState(
          entityPlural: 'Products',
          isFiltered: true,
          onClearFilters: () {
            _searchController.clear();
            provider.clearFilters();
            provider.setGroupBy(null);
          },
        );
      }

      // The same sectioned list the orders and customers screens use, so a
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
        recordKey: (product) => '${product['id']}',
        onExpand: (group) async {
          if (provider.loadedGroups.containsKey(group.key)) return;
          setState(() => _loadingGroupKeys.add(group.key));
          await provider.loadGroupProducts({'key': group.key});
          if (mounted) setState(() => _loadingGroupKeys.remove(group.key));
        },
        itemBuilder: (context, product) => _buildProductCard(product),
      );
    }

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      controller: _scrollController,
      padding: const EdgeInsets.only(bottom: 80),
      itemCount: products.length,
      itemBuilder: (context, index) {
        final product = products[index];
        return _buildProductCard(product);
      },
    );
  }

  Widget _buildProductCard(dynamic product) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Helper to convert Odoo's false to null for string fields
    String? _getStringOrNull(dynamic value) {
      if (value == null || value == false || value.toString() == 'false') {
        return null;
      }
      return value.toString();
    }

    return ProductListTile(
      id: product['id']?.toString() ?? '',
      name: product['name'] ?? 'Unknown',
      defaultCode: _getStringOrNull(product['default_code']),
      price:
          product['display_price']?.toString() ??
          product['list_price']?.toString() ??
          '',
      currencyId: product['currency_id'],
      category: (product['categ_id'] is List && product['categ_id'].length > 1)
          ? product['categ_id'][1].toString()
          : null,
      stockQuantity: (product['qty_available'] ?? 0.0).toInt(),
      imageBase64: _getStringOrNull(product['image_128']),
      variantCount: product['variant_count'],
      isDark: isDark,
      onTap: () async {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => ProductDetailsScreen(product: product),
          ),
        );
        if (result != null) {
          _loadData();
          if (mounted) {
            if (result == true) {
              CustomSnackbar.showSuccess(
                context,
                'Product archived successfully',
              );
            } else if (result == 'updated') {
              CustomSnackbar.showSuccess(
                context,
                'Product updated successfully',
              );
            }
          }
        }
      },
    );
  }

  /// Odoo's own product filters and Group By options.
  ///
  /// Both lists come from [ProductSearchCatalog], which mirrors
  /// `product_template_search_view` for the connected server's version — so a
  /// 17 server offers "Can be Sold" and a 19 one offers "Sales".
  void _showFilterBottomSheet() {
    final provider = Provider.of<ProductProvider>(context, listen: false);

    showMoboFilterSheet(
      context: context,
      filters: provider.availableFilters,
      groupBys: provider.availableGroupBys,
      selectedFilterIds: provider.selectedFilterIds,
      groupBy: provider.selectedGroupBy,
      sectionLabels: ProductSearchCatalog.sectionLabels(),
      onClearAll: () {
        provider.clearFilters();
        // clearFilters only resets state; setGroupBy(null) is what refetches.
        provider.setGroupBy(null);
      },
      onApply: (result) {
        provider.setFilters(result.filterIds);
        // Handles both branches: a field fetches the group summary, null
        // refetches the flat list.
        provider.setGroupBy(result.groupBy);
      },
    );
  }

  Widget _buildOdooStyleGroupTile(
    String groupTitle,
    int count,
    bool isExpanded,
    ProductProvider provider,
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
      margin: const EdgeInsets.only(bottom: 8, left: 10, right: 10),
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
                        '$count product${count != 1 ? 's' : ''}',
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

  Widget _buildProductListShimmer() {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final baseColor = isDark ? Colors.grey[850]! : Colors.grey[300]!;
    final highlightColor = isDark ? Colors.grey[700]! : Colors.grey[100]!;

    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 80, top: 8),
      itemCount: 6,
      itemBuilder: (context, index) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Shimmer.fromColors(
            baseColor: baseColor,
            highlightColor: highlightColor,
            child: Container(
              height: 84,
              decoration: BoxDecoration(
                color: baseColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: baseColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 14,
                          width: double.infinity,
                          color: baseColor,
                        ),
                        const SizedBox(height: 8),
                        Container(height: 12, width: 120, color: baseColor),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
