import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/shared/widgets/dialogs/common_dialog.dart';
import 'package:mobo_rental/Core/Widgets/common/alert_dialog.dart';
import 'package:mobo_rental/Core/Widgets/common/snack_bar.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/rental_orders/models/customer_model.dart';
import 'package:mobo_rental/features/rental_orders/models/payment_term_model.dart';
import 'package:mobo_rental/features/home/screens/home_screen.dart';
import 'package:mobo_rental/Core/Widgets/common/icons.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/widgets/create_rental_order_widgets.dart';
import 'package:mobo_rental/features/rental_orders/widgets/rental_order_widget.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/Core/utils/dashbord_clear_helper.dart';
import 'package:mobo_rental/Core/utils/data_loss_warning.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:shimmer/shimmer.dart';
import 'package:mobo_rental/shared/refresh/mobo_refresh.dart';
import 'package:mobo_rental/shared/widgets/pickers/mobo_date_picker.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_select_field.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_bottom_action_bar.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_button.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_submit_button.dart';

class CreateRentalOrder extends StatefulWidget {
  const CreateRentalOrder({super.key});

  @override
  State<CreateRentalOrder> createState() => _CreateRentalOrderState();
}

class _CreateRentalOrderState extends State<CreateRentalOrder>
    with DataLossWarningMixin {
  /// True from the tap on Create/Update Rental until the form is replaced.
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Consumer<CreateRentalProvider>(
      builder: (context, createRentalProvider, child) {
        return PopScope(
          canPop: !hasUnsavedData,
          onPopInvoked: (didPop) async {
            if (didPop) return;

            final shouldPop = await handleWillPop();
            if (!shouldPop || !mounted) return;

            // Leaving without confirming must not leave the draft behind.
            await createRentalProvider.discardDraftOrderIfAbandoned();
            if (!mounted) return;

            Navigator.of(context).pop();
          },
          child: Scaffold(
            appBar: CustomAppBar(
              // isEditingExistingOrder, not isEditMode: the latter is true as
              // soon as a draft exists, so adding a product to a brand new
              // order used to rename this screen "Edit S00123".
              title: createRentalProvider.isEditingExistingOrder
                  ? 'Edit ${createRentalProvider.editingOrderName}'
                  : 'Create Rental Order',
            ),
            body: SingleChildScrollView(
              // Bottom is 8, not 16: the pinned action bar adds its own 12 above the
              // button, so the last card sits 20 above it — the same gap as
              // between two cards.
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: createRentalProvider.editRentalLoading
                  ? SingleChildScrollView(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Shimmer.fromColors(
                          // The events app's shimmer colours: dark greys in dark
                          // mode instead of the light ones.
                          baseColor: isDark
                              ? Colors.grey.shade800
                              : Colors.grey.shade300,
                          highlightColor: isDark
                              ? Colors.grey.shade700
                              : Colors.grey.shade100,
                          period: const Duration(milliseconds: 1200),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildShimmerCard(height: 180),
                              const SizedBox(height: 20),
                              _buildShimmerCard(height: 180),
                              const SizedBox(height: 20),
                              _buildShimmerCard(height: 300),
                              const SizedBox(height: 20),
                              _buildShimmerCard(height: 180),
                            ],
                          ),
                        ),
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        mainCard(
                          title: "Customer Information",
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              fieldLabel(context, 'Customer', isRequired: true),
                              SizedBox(height: 8),

                              MoboSelectField<int>(
                                options: [
                                  for (final customer
                                      in createRentalProvider.customerList)
                                    MoboOption(
                                      value: customer.id,
                                      label: customer.name,
                                      subtitle:
                                          customer.email?.trim().isNotEmpty ==
                                              true
                                          ? customer.email
                                          : null,
                                      leading: customerAvatar(
                                        context,
                                        imageBytes: customer.imageBytes,
                                        name: customer.name,
                                        size: 34,
                                      ),
                                    ),
                                ],
                                value:
                                    createRentalProvider.selectedCustomer?.id,
                                valueLabel:
                                    createRentalProvider.selectedCustomer?.name,
                                // No clear (×) here: the tile below has
                                // its own × to remove the customer.
                                allowClear: false,
                                hintText: 'Search customers...',
                                prefixIcon: Icons.person_outline,
                                emptyText: 'No customers found',
                                // Shows a spinner instead of "no
                                // customers" while the fetch is in
                                // flight.
                                isLoading:
                                    createRentalProvider.isCustomerloading,
                                // Keyed on id: the list is rebuilt from
                                // scratch on every keystroke, so an
                                // object-keyed value would not match it.
                                onSearchChanged: (pattern) =>
                                    createRentalProvider.searchCustomers(
                                      context,
                                      pattern,
                                    ),
                                onChanged: (id) {
                                  if (id == null) return;
                                  final customer = createRentalProvider
                                      .customerList
                                      .firstWhere((c) => c.id == id);
                                  createRentalProvider.setCustomer(customer);
                                },
                              ),
                              if (createRentalProvider.customerIsSelected) ...[
                                const SizedBox(height: 16),
                                CustomerCardWidget(
                                  isTrailing: true,
                                  context: context,
                                  trailingFunction: () {
                                    createRentalProvider.removeCustomer();
                                  },
                                ),
                              ],
                            ],
                          ),
                          isDark: isDark,
                        ),
                        SizedBox(height: 12),
                        mainCard(
                          isDark: isDark,
                          title: "Rental Details",
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              fieldLabel(context, 'Expiration Date'),
                              SizedBox(height: 8),
                              dateField(
                                DateFormat(
                                  'MMM dd, yyyy',
                                ).format(createRentalProvider.expirationDate),
                                () => chooseExpirationDate(context),
                                isDark,
                              ),
                              SizedBox(height: 16),

                              fieldLabel(context, 'Quotation Date'),
                              SizedBox(height: 8),
                              dateField(
                                DateFormat(
                                  'MMM dd, yyyy',
                                ).format(createRentalProvider.quotationDate),
                                () => chooseQuotationDate(context),
                                isDark,
                              ),
                              SizedBox(height: 16),

                              fieldLabel(context, 'Payment Terms'),
                              SizedBox(height: 8),

                              MoboSelectField<int>(
                                options: [
                                  for (final term
                                      in createRentalProvider.paymentTermsList)
                                    MoboOption(
                                      value: term.id,
                                      label: term.name,
                                    ),
                                ],
                                value: createRentalProvider
                                    .selectedPaymentTerm
                                    ?.id,
                                // The order's own term is not in a search's
                                // results, so the field is told what to call it.
                                valueLabel: createRentalProvider
                                    .selectedPaymentTerm
                                    ?.name,
                                hintText: 'Select Payment Term',
                                prefixIcon: Icons.credit_card_outlined,
                                emptyText: 'No Payment Term Available',
                                isLoading:
                                    createRentalProvider.paymentTermLoading,
                                // Keyed on id, not the model: each fetch builds
                                // fresh PaymentTerm objects, and PaymentTerm has
                                // no `==`, so an object-keyed value would stop
                                // matching the list the moment it reloaded.
                                onSearchChanged: (query) => createRentalProvider
                                    .fetchPaymentTerms(context, query),
                                onChanged: (id) {
                                  if (id == null) {
                                    createRentalProvider.clearPaymentTerm();
                                    return;
                                  }
                                  final term = createRentalProvider
                                      .paymentTermsList
                                      .firstWhere((t) => t.id == id);
                                  createRentalProvider.setPaymentTerm(term);
                                },
                              ),
                              SizedBox(height: 16),

                              fieldLabel(
                                context,
                                'Rental period',
                                isRequired: true,
                              ),
                              SizedBox(height: 8),
                              fieldLabel(context, 'From:'),
                              SizedBox(height: 8),
                              dateField(
                                DateFormat(
                                  'MMM dd, yyyy – hh:mm a',
                                ).format(createRentalProvider.fromDate),
                                () => chooseFromDateTime(context),
                                isDark,
                              ),
                              SizedBox(height: 16),
                              fieldLabel(context, 'To:'),
                              SizedBox(height: 8),
                              dateField(
                                DateFormat(
                                  'MMM dd, yyyy – hh:mm a',
                                ).format(createRentalProvider.toDate),
                                () => chooseToDateTime(context),
                                isDark,
                              ),

                              SizedBox(height: 16),
                              Text(
                                "Duration:",
                                style: TextStyle(
                                  fontSize: 14,
                                  color: isDark
                                      ? Colors.white.withAlpha(200)
                                      : Colors.black54,
                                ),
                              ),
                              SizedBox(height: 8),
                              dateField(
                                createRentalProvider.duration,
                                () {},
                                isDark,
                              ),
                              Consumer<CreateRentalProvider>(
                                builder: (context, provider, _) {
                                  if (!provider.rentalDatesChanged ||
                                      provider.selectedProducts.isEmpty) {
                                    return const SizedBox.shrink();
                                  }

                                  return Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: ElevatedButton(
                                      onPressed: provider.updatingRentalPrices
                                          ? null
                                          : () => _confirmUpdateRentalPrices(
                                              context,
                                            ),
                                      child: const Text('Update Rental Prices'),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: 12),
                        mainCard(
                          isDark: isDark,
                          title: "Products",
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Text(
                                  'Search Product to Add',
                                  style: TextStyle(
                                    fontSize: 14,
                                    color: isDark
                                        ? Colors.white.withAlpha(200)
                                        : Colors.black54,
                                  ),
                                ),
                              ),
                              SizedBox(height: 8),
                              // Picked inline rather than through a button and
                              // a full-screen sheet: the list is right here,
                              // and the search is the field itself.
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: MoboSelectField<int>(
                                  options: [
                                    for (final product
                                        in createRentalProvider.prductsList)
                                      MoboOption(
                                        value: product.id,
                                        label: product.name,
                                        subtitle: product.sku.isEmpty
                                            ? 'Price: ${product.displayPrice}'
                                            : 'SKU: ${product.sku}  ·  '
                                                  'Price: ${product.displayPrice}',
                                        leading: productThumbnail(
                                          context,
                                          imageBytes: product.imageBytes,
                                        ),
                                        trailing:
                                            createRentalProvider.hasStockModule
                                            ? Text(
                                                'Stock: '
                                                '${product.qty.toStringAsFixed(0)}',
                                                style: MoboType.meta(
                                                  product.qty > 0
                                                      ? MoboStatusColors.green
                                                      : context.mobo.error,
                                                ),
                                              )
                                            : null,
                                      ),
                                  ],
                                  // Nothing stays selected: picking adds a line
                                  // and the field goes back to being a search.
                                  value: null,
                                  hintText: 'Search products...',
                                  prefixHugeIcon:
                                      HugeIcons.strokeRoundedBlockchain01,
                                  emptyText: 'No rentable products found',
                                  isLoading:
                                      createRentalProvider.productLoading,
                                  onSearchChanged: (query) =>
                                      createRentalProvider.fetchProducts(
                                        context,
                                        query,
                                      ),
                                  onChanged: (id) {
                                    if (id == null) return;
                                    if (createRentalProvider.selectedCustomer ==
                                        null) {
                                      CustomSnackbar.showWarning(
                                        context,
                                        "Please select  Customer",
                                      );
                                      return;
                                    }

                                    final product = createRentalProvider
                                        .prductsList
                                        .firstWhere((p) => p.id == id);

                                    createRentalProvider.fetchTaxes(context);
                                    FocusScope.of(context).unfocus();

                                    // Variants still need their own picker —
                                    // adding a template with several variants
                                    // would not say which one was meant.
                                    if (product.variantCount > 1) {
                                      createRentalProvider
                                          .fetchVariantsAndOpenDialog(
                                            context,
                                            templateId: product.id,
                                            templateName: product.name,
                                          );
                                    } else {
                                      addProductToOrder(context, product);
                                    }
                                  },
                                ),
                              ),
                              SizedBox(height: 20),
                              createRentalProvider.selectedProducts.isNotEmpty
                                  ? productShowing(context)
                                  : Container(
                                      width: double.infinity,
                                      padding: EdgeInsets.symmetric(
                                        vertical: 40,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? Colors.grey[800]
                                            : const Color.fromARGB(
                                                255,
                                                245,
                                                245,
                                                245,
                                              ),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Column(
                                        children: [
                                          HugeIcon(
                                            icon: HugeIcons
                                                .strokeRoundedShoppingBasket02,
                                            color: isDark
                                                ? Colors.grey.withAlpha(180)
                                                : Colors.grey.withAlpha(100),
                                            size: 50,
                                          ),
                                          SizedBox(height: 12),
                                          Text(
                                            "No products added yet",
                                            style: TextStyle(
                                              fontSize: 16,
                                              color: isDark
                                                  ? Colors.white70
                                                  : Colors.black54,
                                            ),
                                          ),
                                          SizedBox(height: 6),
                                          Text(
                                            // Names the control that is
                                            // actually on screen: the "Add
                                            // Product" button this used to
                                            // point at was replaced by the
                                            // search field above.
                                            'Search above to add your first '
                                            'product',
                                            style: TextStyle(
                                              fontSize: 14,
                                              color: isDark
                                                  ? Colors.white54
                                                  : Colors.black38,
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
            // Pinned, not the last item of the form: with three cards above it
            // the button used to be a full scroll away. Absent while the order
            // being edited is still loading — there is nothing to submit yet.
            bottomNavigationBar: createRentalProvider.editRentalLoading
                ? null
                : MoboBottomActionBar(
                    child: MoboSubmitButton(
                      label: createRentalProvider.isEditingExistingOrder
                          ? 'Update Rental'
                          : 'Create Rental',
                      loadingLabel:
                          createRentalProvider.isEditingExistingOrder
                          ? 'Updating Rental Order'
                          : 'Creating Rental Order',
                      isLoading:
                          _isSubmitting ||
                          createRentalProvider.isCreatingRental ||
                          createRentalProvider.isUpdatingRental,
                      // Dead until there is a customer and a product — the
                      // two things the form marks as required — rather than
                      // live and answering with an error.
                      onPressed: createRentalProvider.canSubmitOrder
                          ? () => _submit(context, createRentalProvider)
                          : null,
                    ),
                  ),
          ),
        );
      },
    );
  }

  /// Creates the order, or updates it when an existing one is being edited.
  Future<void> _submit(
    BuildContext context,
    CreateRentalProvider createRentalProvider,
  ) async {
    if (createRentalProvider.canSubmitOrder) {
      bool success;

      // The button itself shows the progress (animated dots) from the tap
      // until the screen is replaced or the save fails. Held here, not read off
      // the provider, because the provider's flag drops as soon as the save
      // returns — before the orders list has been refreshed — and the button
      // would flash back to idle. It also blocks a second tap.
      setState(() => _isSubmitting = true);
      try {
        // A new order must be confirmed, not "updated".
        // Keying this off isEditMode meant that once a
        // draft existed — which happens on the first
        // product — this took the update path, which
        // writes state 'draft'. New orders were never
        // being confirmed at all.
        if (createRentalProvider.isEditingExistingOrder) {
          success = await createRentalProvider.updateRentalOrder(context);
        } else {
          success = await createRentalProvider.createRentalOrder(context);
        }

        if (success && context.mounted) {
          // Awaited, not fired and forgotten: this
          // pushes straight onto the orders list,
          // which would otherwise arrive showing the
          // list as it was before this order existed.
          // Still on the loading button: the order is saved, but the
          // form is not yet gone.
          await MoboRefresh.after(context, MoboEntity.rentalOrder);
        }
      } finally {
        if (mounted) setState(() => _isSubmitting = false);
      }

      if (success && context.mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen(initialIndex: 1)),
        );

        CustomSnackbar.showSuccess(
          context,
          createRentalProvider.isEditingExistingOrder
              ? 'Rental Order updated successfully'
              // Says what actually happened: it is a
              // quotation until someone confirms it.
              : 'Quotation created successfully',
        );
      }
    } else {
      CustomSnackbar.showError(
        context,
        'Some required fields are missing or invalid',
      );
    }
  }

  Widget _buildShimmerCard({required double height}) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
    );
  }

  Future<void> chooseExpirationDate(BuildContext context) async {
    final provider = Provider.of<CreateRentalProvider>(context, listen: false);

    final DateTime? pickedDate = await showMoboDatePicker(
      context,
      initialDate: provider.expirationDate,
    );

    if (pickedDate != null) {
      provider.setExpirationDate(pickedDate);
    }
  }

  Future<void> chooseQuotationDate(BuildContext context) async {
    final provider = Provider.of<CreateRentalProvider>(context, listen: false);

    final DateTime? pickedDate = await showMoboDatePicker(
      context,
      initialDate: provider.quotationDate,
    );

    if (pickedDate != null) {
      provider.setQuotationDate(pickedDate);
    }
  }

  Future<void> chooseFromDateTime(BuildContext context) async {
    final provider = Provider.of<CreateRentalProvider>(context, listen: false);

    final DateTime? pickedDate = await showMoboDatePicker(
      context,
      initialDate: provider.fromDate,
    );

    if (pickedDate != null) {
      final TimeOfDay? pickedTime = await showMoboTimePicker(
        context,
        initialTime: TimeOfDay.fromDateTime(provider.fromDate),
      );

      if (pickedTime != null) {
        final DateTime finalDateTime = DateTime(
          pickedDate.year,
          pickedDate.month,
          pickedDate.day,
          pickedTime.hour,
          pickedTime.minute,
        );
        provider.setFromDate(finalDateTime, context);
      }
    }
  }

  Future<void> chooseToDateTime(BuildContext context) async {
    final provider = Provider.of<CreateRentalProvider>(context, listen: false);

    final DateTime? pickedDate = await showMoboDatePicker(
      context,
      initialDate: provider.toDate,
    );

    if (pickedDate != null) {
      final TimeOfDay? pickedTime = await showMoboTimePicker(
        context,
        initialTime: TimeOfDay.fromDateTime(provider.toDate),
      );

      if (pickedTime != null) {
        final DateTime finalDateTime = DateTime(
          pickedDate.year,
          pickedDate.month,
          pickedDate.day,
          pickedTime.hour,
          pickedTime.minute,
        );
        provider.setToDate(finalDateTime, context);
      }
    }
  }

  @override
  bool get hasUnsavedData {
    final provider = context.read<CreateRentalProvider>();
    return provider.hasUnsavedChanges;
  }

  void _confirmUpdateRentalPrices(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => CommonDialog(
        title: 'Update Rental Prices',
        message:
            'This will update the unit price of all rental products based on the new period.',
        icon: HugeIcons.strokeRoundedRefresh,
        primaryLabel: 'Update',
        secondaryLabel: 'Cancel',
        onPrimary: () {
          Navigator.of(ctx).pop();
          _showRentalUpdateLoading(context);
        },
        onSecondary: () => Navigator.of(ctx).pop(),
        topIconCentered: true,
      ),
    );
  }

  Future<void> _showRentalUpdateLoading(BuildContext context) async {
    loadingDialog(
      context,
      'Updating rental prices',
      'Please hold for a moment!',
      LoadingAnimationWidget.fourRotatingDots(
        color: Theme.of(context).colorScheme.primary,
        size: 30,
      ),
    );

    try {
      await context.read<CreateRentalProvider>().actionUpdateRentalPrices(
        context,
      );
    } finally {
      hideLoadingDialog(context);
    }
  }
}
