import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_typeahead/flutter_typeahead.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/features/rental_orders/models/product_model.dart';
import 'package:mobo_rental/features/rental_orders/models/tax_model.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/Core/Widgets/common/paddings.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:mobo_rental/features/rental_orders/widgets/product_conteiner.dart';
import 'package:mobo_rental/shared/design/mobo_tokens.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_field_shell.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/shared/widgets/snackbars/custom_snackbar.dart';

// --- REUSABLE WIDGETS ---

/// A standard card widget with a title and child content.
Widget mainCard({
  required String title,
  required Widget child,
  required bool isDark,
}) {
  return Container(
    width: double.infinity,
    decoration: BoxDecoration(
      boxShadow: isDark ? const [] : MoboShadows.faded,
      color: isDark ? Colors.grey[900] : Colors.white,
      // The sale create-quotation form's section-card radius.
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: CustomText(
            text: title,
            size: 18,
            fontweight: FontWeight.bold,
            textcolor: isDark ? Colors.white : Colors.black,
          ),
        ),
        // The grey rule under the card heading (events' formCardDivider).
        Divider(
          height: 1,
          color: isDark ? Colors.grey[700] : Colors.grey.shade200,
        ),
        // 23 below, not 16: the heading's line box adds ~5px of leading above
        // its glyphs, so the top of the card reads as ~21px. Matching it keeps
        // the space above the heading and below the last field equal.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 23),
          child: child,
        ),
      ],
    ),
  );
}

/// A standard text field widget used in the rental creation flow.
///
/// Drawn by the Mobo design system, like every other create/edit form field.
Widget commonTextField({
  TextEditingController? controller,
  required String hint,
  IconData? icon,
  VoidCallback? ontap,
  ValueChanged<String>? onchange,
  required bool readonly,
  bool? showCursor,
  VoidCallback? onTapSuffix,
  bool? isDropShown,
  VoidCallback? unfocus,
  FocusNode? focusNode,
  required BuildContext ctx,
}) {
  return _MoboCommonField(
    controller: controller,
    hint: hint,
    icon: icon,
    onTap: ontap,
    onChanged: onchange,
    readOnly: readonly,
    showCursor: showCursor,
    onTapSuffix: onTapSuffix,
    isDropShown: isDropShown,
    unfocus: unfocus,
    focusNode: focusNode,
  );
}

/// Owns the focus node so the shell can draw the focus border, which a plain
/// helper function cannot do.
class _MoboCommonField extends StatefulWidget {
  const _MoboCommonField({
    required this.hint,
    required this.readOnly,
    this.controller,
    this.icon,
    this.onTap,
    this.onChanged,
    this.showCursor,
    this.onTapSuffix,
    this.isDropShown,
    this.unfocus,
    this.focusNode,
  });

  final TextEditingController? controller;
  final String hint;
  final IconData? icon;
  final VoidCallback? onTap;
  final ValueChanged<String>? onChanged;
  final bool readOnly;
  final bool? showCursor;
  final VoidCallback? onTapSuffix;
  final bool? isDropShown;
  final VoidCallback? unfocus;
  final FocusNode? focusNode;

  @override
  State<_MoboCommonField> createState() => _MoboCommonFieldState();
}

class _MoboCommonFieldState extends State<_MoboCommonField> {
  FocusNode? _ownedFocusNode;

  FocusNode get _focusNode =>
      widget.focusNode ?? (_ownedFocusNode ??= FocusNode());

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;

    return MoboFieldShell(
      isFocused: _focusNode.hasFocus,
      child: Row(
        children: [
          if (widget.icon != null) ...[
            Icon(widget.icon, size: 20, color: colors.textSecondary),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              readOnly: widget.readOnly,
              showCursor: widget.showCursor,
              onTap: widget.onTap,
              onChanged: widget.onChanged,
              onTapOutside: (_) {
                FocusManager.instance.primaryFocus?.unfocus();
                widget.unfocus?.call();
              },
              cursorColor: colors.primary,
              style: MoboType.fieldValue(colors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                isCollapsed: true,
                hintText: widget.hint,
                hintStyle: MoboType.hint(
                  colors.isDark ? Colors.grey[400]! : Colors.grey[600]!,
                  size: 15,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
              ),
            ),
          ),
          GestureDetector(
            onTap: widget.onTapSuffix,
            child: HugeIcon(
              icon: widget.isDropShown == false
                  ? HugeIcons.strokeRoundedArrowDown01
                  : HugeIcons.strokeRoundedArrowUp01,
              size: 22,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

/// A dropdown field widget used in the rental creation flow.
Widget dropdownField({
  required String hint,
  IconData? icon,
  required VoidCallback onTap,
  VoidCallback? showList,
}) {
  return Builder(
    builder: (context) {
      final colors = context.mobo;

      return MoboFieldShell(
        onTap: onTap,
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: colors.textSecondary),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoboType.hint(
                  colors.isDark ? Colors.grey[400]! : Colors.grey[600]!,
                  size: 15,
                ),
              ),
            ),
            GestureDetector(
              onTap: showList,
              child: HugeIcon(
                icon: HugeIcons.strokeRoundedArrowDown01,
                size: 22,
                color: colors.textSecondary,
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget notesField(String text, TextEditingController controller) {
  return Builder(
    builder: (context) {
      final colors = context.mobo;

      return MoboFieldShell(
        child: TextField(
          controller: controller,
          minLines: 3,
          maxLines: 6,
          cursorColor: colors.primary,
          style: MoboType.fieldValue(colors.textPrimary),
          decoration: InputDecoration(
            isDense: true,
            isCollapsed: true,
            hintText: text,
            hintStyle: MoboType.hint(
              colors.isDark ? Colors.grey[400]! : Colors.grey[600]!,
              size: 15,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
        ),
      );
    },
  );
}

final SuggestionsController<TaxModel> taxSuggestionsController =
    SuggestionsController<TaxModel>();

/// A date picker field widget.
///
/// [isdark] is ignored — the shell resolves light and dark from the theme.
Widget dateField(String dateText, VoidCallback onTap, bool isdark) {
  return Builder(
    builder: (context) {
      final colors = context.mobo;

      return MoboFieldShell(
        onTap: onTap,
        child: Row(
          children: [
            HugeIcon(
              icon: HugeIcons.strokeRoundedCalendar03,
              size: 18,
              color: colors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                dateText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MoboType.fieldValue(colors.textPrimary),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// A card widget that displays information about the selected customer.
/// A label above a form control, with the design system's red asterisk when
/// the field is required.
///
/// Which fields carry one comes from Odoo, not from taste: `partner_id` is
/// `required=True` on `sale.order`, and the rental view marks
/// `rental_start_date` / `rental_return_date` `required="has_rented_products"`.
/// Expiration date, quotation date and payment terms are not required, so they
/// do not get a star.
Widget fieldLabel(
  BuildContext context,
  String text, {
  bool isRequired = false,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        text,
        style: TextStyle(
          fontSize: 14,
          color: isDark ? Colors.white.withAlpha(200) : Colors.black54,
        ),
      ),
      // A separate Text rather than a rich span, so the label is still
      // findable by its own words — same as MoboFieldShell does it.
      if (isRequired)
        Text(' *', style: TextStyle(fontSize: 14, color: context.mobo.error)),
    ],
  );
}

/// The product thumbnail in the picker.
///
/// Square with a soft radius rather than a circle — a product is a thing, not
/// a person — and falls back to a package glyph on the brand tint when Odoo
/// has no picture for it.
Widget productThumbnail(
  BuildContext context, {
  required Uint8List? imageBytes,
  double size = 34,
}) {
  final colors = context.mobo;
  final hasImage = imageBytes != null && imageBytes.isNotEmpty;

  return Container(
    height: size,
    width: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: colors.primaryTint,
      borderRadius: BorderRadius.circular(8),
      image: hasImage
          ? DecorationImage(image: MemoryImage(imageBytes), fit: BoxFit.cover)
          : null,
    ),
    child: hasImage
        ? null
        : Icon(
            Icons.inventory_2_outlined,
            size: size * 0.55,
            color: colors.primary,
          ),
  );
}

/// The round customer avatar, shared by the picker rows and the selected card.
///
/// Falls back to the initial rather than a generic person glyph — in a list of
/// ten customers with no photos, ten identical icons identify nobody.
Widget customerAvatar(
  BuildContext context, {
  required Uint8List? imageBytes,
  required String name,
  double size = 48,
}) {
  final colors = context.mobo;
  final hasImage = imageBytes != null && imageBytes.isNotEmpty;
  final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

  return Container(
    height: size,
    width: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: colors.primaryTint,
      image: hasImage
          ? DecorationImage(image: MemoryImage(imageBytes), fit: BoxFit.cover)
          : null,
    ),
    child: hasImage
        ? null
        : Text(
            initial,
            style: MoboType.fieldValue(
              colors.primary,
            ).copyWith(fontSize: size * 0.4, fontWeight: FontWeight.w600),
          ),
  );
}

/// The tile under the customer field once a customer is chosen — the billing
/// app's create-invoice "selected customer" tile: avatar, name (with a Company
/// badge), address, a × to remove, and the contact details as chips.
Widget CustomerCardWidget({
  required bool isTrailing,
  Widget? trailingIcon,
  VoidCallback? trailingFunction,
  required BuildContext context,
}) {
  final provider = Provider.of<CreateRentalProvider>(context, listen: false);
  final customer = provider.selectedCustomer;
  if (customer == null) return const SizedBox.shrink();

  final isDark = Theme.of(context).brightness == Brightness.dark;

  bool valid(String? f) =>
      f != null &&
      f.isNotEmpty &&
      f.toLowerCase() != 'false' &&
      f.toLowerCase() != 'null';

  Widget chip(List<List<dynamic>> icon, String value) => Container(
    margin: const EdgeInsets.only(right: 8, bottom: 8),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: isDark ? Colors.grey[850] : Colors.grey[100],
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HugeIcon(
          icon: icon,
          size: 14,
          color: isDark ? Colors.grey[400] : Colors.grey[600],
        ),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            color: isDark ? Colors.grey[300] : Colors.grey[700],
          ),
        ),
      ],
    ),
  );

  return Card(
    // Flat, as in the billing app: no card surface, shadow or border.
    margin: EdgeInsets.zero,
    elevation: 0,
    color: Colors.transparent,
    shadowColor: Colors.transparent,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              customerAvatar(
                context,
                imageBytes: customer.imageBytes,
                name: customer.name,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            customer.name,
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 16,
                              color: isDark ? Colors.white : Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (isTrailing)
                IconButton(
                  icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01),
                  onPressed: trailingFunction,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            children: [
              if (valid(customer.email))
                chip(HugeIcons.strokeRoundedMail01, customer.email!),
              if (valid(customer.phone))
                chip(HugeIcons.strokeRoundedCall, customer.phone!),
            ],
          ),
        ],
      ),
    ),
  );
}

// --- ADD A PRODUCT TO THE ORDER ---

/// Adds [product] straight to the order's lines — no dialog in between.
///
/// Quantity, unit price and taxes are then edited in place on the line's card
/// (see `productShowing`), the way the billing app's invoice form works.
Future<void> addProductToOrder(
  BuildContext context,
  ProductModel product, {
  int? specificVariantId,
}) async {
  final provider = Provider.of<CreateRentalProvider>(context, listen: false);
  try {
    // The card's tax picker needs the list; skipped once it is loaded.
    if (provider.taxesList.isEmpty) await provider.fetchTaxes(context);

    final variantId =
        specificVariantId ??
        await provider.fetchSingleVariantId(templateId: product.id);

    if (!context.mounted) return;
    final lineId = await provider.createOrderLine(
      context: context,
      productId: variantId,
      showGlobalLoader: false,
      productName: product.name,
    );

    if (lineId == null && context.mounted) {
      CustomSnackbar.showError(context, 'Failed to add product');
    }
  } catch (e) {
    if (context.mounted) {
      CustomSnackbar.showError(context, 'Failed to add product');
    }
  }
}

// --- BOTTOM SHEET LIST ---

openProduct(BuildContext context) {
  final TextEditingController searchController = TextEditingController();
  final mediaQuery = MediaQuery.of(context);
  final height = mediaQuery.size.height;
  final width = mediaQuery.size.width;
  final isDark = Theme.of(context).brightness == Brightness.dark;

  showModalBottomSheet(
    isDismissible: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(25.0)),
    ),
    backgroundColor: isDark ? Colors.grey[900] : Colors.white,
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    barrierColor: Colors.black38,
    constraints: BoxConstraints.expand(height: height * 0.85),
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: pagePadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    HugeIcon(
                      icon: HugeIcons.strokeRoundedPackage,
                      color: isDark
                          ? Colors.white
                          : Theme.of(context).primaryColor,
                    ),
                    SizedBox(width: width * 0.02),
                    CustomText(
                      text: 'Select Products',
                      size: 26,
                      textcolor: isDark ? Colors.white : Colors.black87,
                      fontweight: FontWeight.w700,
                    ),
                    const Spacer(),
                    GestureDetector(
                      onTap: () => Navigator.pop(context),
                      child: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancelCircleHalfDot,
                        color: isDark ? Colors.white54 : Colors.black45,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: height * 0.02),
                // The design system's search box, so the picker matches the
                // search in every dropdown panel and filter sheet.
                MoboPanelSearchBox(
                  controller: searchController,
                  hintText: 'Search rented products...',
                  onChanged: (val) => Provider.of<CreateRentalProvider>(
                    context,
                    listen: false,
                  ).fetchProducts(context, val),
                ),
                SizedBox(height: height * 0.02),
                Consumer<CreateRentalProvider>(
                  builder: (context, provider, child) {
                    return Text(
                      'Fetched ${provider.prductsList.length} products',
                      style: TextStyle(
                        color: isDark ? Colors.grey[300] : Colors.black87,
                      ),
                    );
                  },
                ),
                SizedBox(height: height * 0.02),
              ],
            ),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollUpdateNotification) {
                  final metrics = notification.metrics;
                  if (metrics.pixels >= metrics.maxScrollExtent - 50) {
                    final provider = context.read<CreateRentalProvider>();
                    if (!provider.isFetchingMoreProduct &&
                        provider.hasMoreProduct) {
                      provider.fetchProducts(
                        context,
                        searchController.text,
                        isLoadMore: true,
                      );
                    }
                  }
                }
                return true;
              },
              child: Consumer<CreateRentalProvider>(
                builder: (context, provider, child) {
                  if (provider.productLoading) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          LoadingAnimationWidget.fourRotatingDots(
                            color: Theme.of(context).primaryColor,
                            size: 40,
                          ),
                          const SizedBox(height: 10),
                          CustomText(
                            text: 'Loading Products',
                            textcolor: isDark ? Colors.white70 : Colors.black54,
                          ),
                        ],
                      ),
                    );
                  } else if (provider.prductsList.isEmpty) {
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CustomText(
                            text: 'No products available',
                            textcolor: isDark ? Colors.white70 : Colors.black54,
                          ),
                        ],
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: EdgeInsets.symmetric(horizontal: pagePadding),
                    itemCount:
                        provider.prductsList.length +
                        (provider.isFetchingMoreProduct ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == provider.prductsList.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: SizedBox(
                              height: 25,
                              width: 25,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            ),
                          ),
                        );
                      }

                      final item = provider.prductsList[index];
                      return ProductConteiner(
                        title: item.name,
                        price: item.displayPrice,
                        qty: item.qty,
                        variants: item.variantCount,
                        ontap: () {
                          if (item.variantCount > 1) {
                            provider.fetchVariantsAndOpenDialog(
                              context,
                              templateId: item.id,
                              templateName: item.name,
                            );
                          } else {
                            // 1. Close keyboard if open
                            FocusScope.of(context).unfocus();

                            // 2. Open Standard Dialog
                            addProductToOrder(context, item);
                          }
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
