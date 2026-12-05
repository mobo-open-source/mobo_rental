import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:intl/intl.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/shared/widgets/loaders/detail_skeleton.dart';
import 'package:mobo_rental/Core/Widgets/common/alert_dialog.dart';
import 'package:mobo_rental/Core/Widgets/common/icons.dart';
import 'package:mobo_rental/Core/Widgets/common/loading_dialog.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/screens/create_rental_order.dart';
import 'package:mobo_rental/features/rental_orders/service/pdf_service_custom.dart';
import 'package:mobo_rental/features/rental_orders/widgets/orde_line.dart';
import 'package:mobo_rental/features/rental_orders/widgets/other_info.dart';
import 'package:mobo_rental/features/rental_orders/widgets/quoute_builder_widget.dart';
import 'package:mobo_rental/features/rental_orders/widgets/signature_tab.dart';
import 'package:mobo_rental/shared/widgets/dialogs/common_dialog.dart';
import 'package:mobo_rental/features/rental_orders/models/rental_order_item.dart';
import 'package:mobo_rental/features/rental_orders/widgets/smart_button.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/shared/search/rental_order_search_catalog.dart';

class ViewRentalOrder extends StatefulWidget {
  final int orderID;
  final String states;
  const ViewRentalOrder({
    super.key,
    required this.orderID,
    required this.states,
  });

  @override
  State<ViewRentalOrder> createState() => _ViewRentalOrderState();
}

class _ViewRentalOrderState extends State<ViewRentalOrder>
    with TickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    // 3 is the minimum — Order Lines, Other Info, Signature — Quote Builder
    // is added once the order is loaded and says it has one. The tab row is
    // not built before that, so this value is never actually seen.
    _tabController = TabController(length: 3, vsync: this);

    final provider = Provider.of<RentalOrderProvider>(context, listen: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      provider.fetchOrderById(context, widget.orderID);
    });
  }

  /// Swaps in a same-vsync controller of the right length when the number of
  /// tabs changes — which happens exactly once, the first time an order's
  /// `isQuoteAvailable` is known. A stale index is clamped rather than lost.
  void _ensureTabController(int length) {
    if (_tabController.length == length) return;
    final index = _tabController.index.clamp(0, length - 1);
    final old = _tabController;
    _tabController = TabController(
      length: length,
      vsync: this,
      initialIndex: index,
    );
    old.dispose();
  }

  /// One key per tab chip, so the chip row can be scrolled to a given chip.
  final Map<int, GlobalKey> _chipKeys = {};

  GlobalKey _chipKey(int index) => _chipKeys.putIfAbsent(index, GlobalKey.new);

  /// Scrolls the chip row so the chip after [index] — the next one to the
  /// right, if there is one — comes into view, as tapping the last visible
  /// chip is a sign the user is heading that way. Only as far as needed: a
  /// chip that is already fully visible does not move the row.
  void _revealNextChip(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final next = _chipKeys[index + 1]?.currentContext;
      final target = next ?? _chipKeys[index]?.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Future<void> _refreshOrder() async {
    await context.read<RentalOrderProvider>().fetchOrderById(
      context,
      widget.orderID,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  final GlobalKey _viewKey = GlobalKey();
  final GlobalKey _contentKey = GlobalKey();
  final GlobalKey _boxKey = GlobalKey();

  /// Height for the tabs box so that, with the page scrolled to the top, it
  /// ends exactly 24px above the totals bar — the same 24 as between the tab
  /// chips and the box. The totals bar is the scaffold's bottomNavigationBar, so
  /// the page above it is exactly the visible area and no screen coordinates
  /// are needed. Null until measured.
  double? _boxHeight;

  void _measureBar() {
    if (!mounted) return;
    final viewBox = _viewKey.currentContext?.findRenderObject();
    final contentBox = _contentKey.currentContext?.findRenderObject();
    final boxBox = _boxKey.currentContext?.findRenderObject();
    if (viewBox is! RenderBox ||
        contentBox is! RenderBox ||
        boxBox is! RenderBox ||
        !viewBox.hasSize ||
        !boxBox.attached) {
      return;
    }

    // Where the box starts inside the scrolled content (so how far the page is
    // scrolled does not matter), and the room the page has down to the bar.
    final top = boxBox.localToGlobal(Offset.zero, ancestor: contentBox).dy;
    final available = viewBox.size.height - top - 24;

    if (available > 200 &&
        (_boxHeight == null || (available - _boxHeight!).abs() > 0.5)) {
      setState(() => _boxHeight = available);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final mediaQuery = MediaQuery.of(context);
    final height = mediaQuery.size.height;
    // A Scaffold lifts its bottomSheet above the keyboard, so the totals bar
    // would sit on top of the field being typed into — the signature's
    // "Signed By" — and leave a sliver of screen to type in.
    final keyboardOpen = mediaQuery.viewInsets.bottom > 0;

    return Consumer<RentalOrderProvider>(
      builder: (context, provider, _) {
        // Here, not in State.build: when the order finishes loading only this
        // builder runs again (State.build does not), and that is the frame in
        // which the box first exists to be measured.
        WidgetsBinding.instance.addPostFrameCallback((_) => _measureBar());
        if (provider.isViewOrderLoading) {
          return Scaffold(
            appBar: CustomAppBar(title: 'Rental Order'),
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                // The same one-shimmer skeleton as the product and customer
                // detail pages.
                child: const DetailSkeleton(
                  cards: [
                    SkeletonCard(180, radius: 16, gapAfter: 20),
                    SkeletonCard(180, radius: 16, gapAfter: 20),
                    SkeletonCard(300, radius: 16, gapAfter: 20),
                    SkeletonCard(180, radius: 16),
                  ],
                ),
              ),
            ),
            bottomSheet: const SizedBox(),
          );
        }

        if (provider.selectedOrder == null) {
          return const Scaffold(body: Center(child: Text('Order not found')));
        }

        final order = provider.selectedOrder!;
        // Not offered at all when the order has none — rather than a tab
        // that opens on an explanation of why it is empty.
        final showQuoteBuilder = order.isQuoteAvailable == true;
        _ensureTabController(showQuoteBuilder ? 4 : 3);
        double totalTax = 0.0;
        for (var line in provider.fetchOrderline) {
          totalTax += line.taxAmount;
        }

        double totalAmount = order.amount;
        double untaxedAmount = totalAmount - totalTax;

        final orderDate = DateFormat(
          'MMM dd,yyyy',
        ).format(order.orderDate as DateTime);

        final String orderLength = provider.fetchOrderline.length.toString();

        return Scaffold(
          backgroundColor: isDark
              ? Colors.grey[900]
              : Theme.of(context).colorScheme.secondary,
          appBar: CustomAppBar(
            backgroundColor: isDark
                ? Colors.grey[900]
                : Theme.of(context).colorScheme.secondary,
            title: 'Rental Order',
            actions: [
              // Quotations only. A confirmed order is locked by Odoo — its
              // lines cannot be removed at all — and a cancelled one is not
              // something to carry on editing, so the action is not offered
              // rather than offered and then refused.
              if (order.isEditable)
                IconButton(
                  tooltip: 'Edit quotation',
                  onPressed: () {
                    final createProvider = context.read<CreateRentalProvider>();
                    final viewProvider = context.read<RentalOrderProvider>();

                    createProvider.loadFromExistingOrder(
                      context: context,
                      order: viewProvider.selectedOrder!,
                      orderLines: viewProvider.fetchOrderline,
                    );

                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CreateRentalOrder(),
                      ),
                    );
                  },
                  icon: HugeIcon(
                    icon: HugeIcons.strokeRoundedPencilEdit02,
                    color: isDark ? Colors.grey[400]! : Colors.grey[600]!,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: SmartButton(
                  isRental: true,
                  state: order.status,
                  onSelected: (action) {
                    switch (action) {
                      case RentalSmartAction.confirmOrder:
                        provider.confirmOrder(context, order.id);
                        break;
                      case RentalSmartAction.returnOrder:
                        provider.confirmAndAdvanceStage(
                          context,
                          order.id,
                          order.status,
                        );
                        break;
                      case RentalSmartAction.cancelOrder:
                        _confirmCancelOrder(context, provider, order);
                        break;
                      case RentalSmartAction.convertToRental:
                        provider.convertToRental(context, order.id);
                        break;
                      case RentalSmartAction.downloadQuotation:
                        provider.downloadQuotationWithDialog(context, order.id);
                        break;

                      case RentalSmartAction.deleteOrder:
                        provider.confirmDeleteOrder(
                          context,
                          order.id,
                          provider,
                        );
                        break;
                      case RentalSmartAction.sendByEmail:
                        provider.sendRentalOrderByEmail(context, order.id);
                        break;
                      case RentalSmartAction.shareViaWhatsapp:
                        provider.shareRentalOrderViaWhatsapp(context, order.id);
                        break;
                    }
                  },
                ),
              ),
            ],
          ),
          body: SingleChildScrollView(
            key: _viewKey,
            child: RefreshIndicator(
              onRefresh: _refreshOrder,

              child: Padding(
                key: _contentKey,
                // 24 under the box, the same as between the tab chips and the
                // box above it.
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: NotificationListener<SizeChangedLayoutNotification>(
                  // The top card can change height after the first frame (a long
                  // address, data arriving), which moves the box without any
                  // rebuild; measure again whenever the content resizes.
                  onNotification: (_) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => _measureBar(),
                    );
                    return false;
                  },
                  child: SizeChangedLayoutNotifier(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Top Card Info
                        Container(
                          // 24 all round, as on the billing app's detail card.
                          padding: const EdgeInsets.all(24),
                          margin: const EdgeInsets.only(bottom: 24),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[850] : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: isDark
                                ? []
                                : [
                                    BoxShadow(
                                      color: Colors.black.withAlpha(30),
                                      offset: const Offset(0, 2),
                                      blurRadius: 10,
                                    ),
                                  ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    order.code,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                      fontSize: 18,
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                      horizontal: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: statusColor(
                                        order.status,
                                      ).withAlpha(40),
                                      borderRadius: BorderRadius.circular(16),
                                    ),

                                    child: Text(
                                      state(order.status),
                                      style: TextStyle(
                                        color: statusColor(order.status),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                order.customer,
                                style: TextStyle(
                                  color: isDark ? Colors.white : Colors.black,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (order.street.isNotEmpty) ...[
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "${[order.street, if (order.street2.isNotEmpty) order.street2, order.city, order.state].where((s) => s.isNotEmpty).join(', ')},",
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : Colors.grey[600],
                                        height: 1.4,
                                      ),
                                    ),
                                    if (order.zip.isNotEmpty)
                                      Text(
                                        order.zip,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: isDark
                                              ? Colors.grey[400]
                                              : Colors.grey[600],
                                          height: 1.4,
                                        ),
                                      ),
                                    if (order.country.isNotEmpty)
                                      Text(
                                        order.country,
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: isDark
                                              ? Colors.grey[400]
                                              : Colors.grey[600],
                                          height: 1.4,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 5),
                              Text(
                                'Payment Terms: ${order.paymentTerm ?? 'Immediate'}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : Colors.black,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                orderDate,
                                style: TextStyle(
                                  color: isDark
                                      ? Colors.blue[300]
                                      : Colors.blueAccent,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        ),

                        GestureDetector(
                          // Swipe the chips/card area left or right to move between
                          // the cards. A fling (or a drag past ~a fifth of a
                          // second's worth of speed) changes one tab, animated.
                          // Scrollables inside (the lines table, the chip row)
                          // still claim their own drags first.
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragEnd: (details) {
                            final velocity = details.primaryVelocity ?? 0;
                            if (velocity.abs() < 250) return;
                            final last = _tabController.length - 1;
                            // The signature pad draws with drags, so swiping is off
                            // while it is the open card.
                            if (_tabController.index == last) return;
                            final target =
                                (_tabController.index + (velocity < 0 ? 1 : -1))
                                    .clamp(0, last);
                            if (target != _tabController.index) {
                              _tabController.animateTo(
                                target,
                                duration: const Duration(milliseconds: 250),
                                curve: Curves.easeOutCubic,
                              );
                              _revealNextChip(target);
                            }
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: [
                                    _buildTabItem(
                                      "Order Lines $orderLength",
                                      0,
                                      isDark,
                                    ),
                                    const SizedBox(width: 8),
                                    if (showQuoteBuilder) ...[
                                      _buildTabItem("Quote Builder", 1, isDark),
                                      const SizedBox(width: 8),
                                    ],
                                    _buildTabItem(
                                      "Other Info",
                                      showQuoteBuilder ? 2 : 1,
                                      isDark,
                                    ),
                                    const SizedBox(width: 8),
                                    _buildTabItem(
                                      "Signature",
                                      showQuoteBuilder ? 3 : 2,
                                      isDark,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              Container(
                                key: _boxKey,
                                constraints: BoxConstraints(
                                  maxHeight: _boxHeight ?? height * 0.40,
                                ),
                                // No padding on the card itself: each page insets its
                                // own content by 10, so the Quote Builder heading's
                                // rule can reach both edges.
                                padding: EdgeInsets.zero,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? Colors.grey[850]
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: isDark
                                      ? []
                                      : [
                                          BoxShadow(
                                            color: Colors.black.withAlpha(30),
                                            offset: const Offset(1, 2),
                                            blurRadius: 10,
                                          ),
                                        ],
                                ),
                                child: TabBarView(
                                  controller: _tabController,
                                  // Tabs change from the chips above only. A swipe
                                  // across the card also changed tab, which fought
                                  // the signature pad and the horizontally
                                  // scrolling tables inside the pages.
                                  physics: const NeverScrollableScrollPhysics(),
                                  children: [
                                    SingleChildScrollView(
                                      // 10 + 6 = billing's 16px inset around the
                                      // lines table.
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: OrderLineTable(
                                          orderItems: provider.fetchOrderline,
                                        ),
                                      ),
                                    ),
                                    if (showQuoteBuilder)
                                      quoteBuilderContainer(
                                        order: order,
                                        height: height,
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: OtherInfoView(
                                        height: height,
                                        order: order,
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: SignatureTab(
                                        orderID: widget.orderID,
                                        existingSignedBy: order.signedBy,
                                        existingSignedOn: order.signedOn,
                                        signatureBytes: order.signatureBytes,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          bottomNavigationBar: provider.isViewOrderLoading || keyboardOpen
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.black : const Color(0xFFFCE4EC),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(13),
                        offset: const Offset(0, -2),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 10, 24, 10),
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "Untaxed Amount",
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                                Text(
                                  "\$ ${untaxedAmount.toStringAsFixed(2)}",
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "Tax",
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                  ),
                                ),
                                Text(
                                  "\$ ${totalTax.toStringAsFixed(2)}",
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: isDark
                                        ? Colors.white
                                        : Colors.black87,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 18,
                        ),
                        color: Theme.of(context).colorScheme.primary,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              "Total",
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              "\$ ${totalAmount.toStringAsFixed(2)}",
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  /// Asks before cancelling — it is not something to do with one stray tap in
  /// the ⋮ menu. The Mobo confirm popup, red primary button.
  Future<void> _confirmCancelOrder(
    BuildContext context,
    RentalOrderProvider provider,
    RentalOrderItem order,
  ) async {
    final isQuotation = order.status == 'draft' || order.status == 'sent';
    final noun = isQuotation ? 'quotation' : 'order';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => CommonDialog(
        title: 'Cancel ${isQuotation ? 'Quotation' : 'Order'}?',
        message:
            'Are you sure you want to cancel ${order.code}? '
            'This $noun will be marked as cancelled.',
        icon: HugeIcons.strokeRoundedAlert02,
        topIconCentered: true,
        secondaryLabel: 'No, Keep It',
        onSecondary: () => Navigator.pop(ctx, false),
        primaryLabel: 'Yes, Cancel',
        destructivePrimary: true,
        onPrimary: () => Navigator.pop(ctx, true),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    provider.cancelOrder(context, order.id);
  }

  Widget _buildTabItem(String text, int index, bool isDark) {
    return AnimatedBuilder(
      animation: _tabController,
      builder: (context, child) {
        final isCurrentlySelected = _tabController.index == index;

        return GestureDetector(
          key: _chipKey(index),
          onTap: () {
            _tabController.animateTo(index);
            _revealNextChip(index);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            decoration: BoxDecoration(
              color: isCurrentlySelected
                  ? (isDark ? Colors.grey[850] : Colors.black)
                  : (isDark ? Colors.transparent : Colors.white),

              border: Border.all(
                color: isCurrentlySelected
                    ? (isDark ? Colors.grey[850]! : Colors.black)
                    : (isDark ? Colors.grey[700]! : Colors.grey[300]!),
                width: 1,
              ),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Text(
              text,
              style: TextStyle(
                color: isCurrentlySelected
                    ? Colors.white
                    : (isDark ? Colors.grey[400] : Colors.grey[700]),
                fontSize: 14,
                fontWeight: isCurrentlySelected
                    ? FontWeight.bold
                    : FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
          ),
        );
      },
    );
  }

  // The status capsule's label and colour used to be their own hand-copied
  // switch statement here — the same one duplicated in the order card and
  // three dashboard widgets — and, like all of them, it had no 'sent' case.
  // Its default fell through to Colors.white, which on this screen's white
  // card made a 'sent' order's capsule render with no visible text or fill
  // at all: present, just invisible. Both now come from
  // RentalOrderSearchCatalog, the one place this is defined.
  String state(String state) => RentalOrderSearchCatalog.statusLabel(state);

  Color statusColor(String status) =>
      RentalOrderSearchCatalog.statusColor(status);
}
