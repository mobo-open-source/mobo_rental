import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

/// What can be done with a rental order from its menu.
enum RentalSmartAction {
  confirmOrder,
  returnOrder,
  cancelOrder,
  convertToRental,
  downloadQuotation,
  deleteOrder,
  sendByEmail,
  shareViaWhatsapp,
}

/// Menu with the actions that fit the order's status.
class SmartButton extends StatelessWidget {
  final String state;
  final bool isRental;
  final void Function(RentalSmartAction action) onSelected;

  const SmartButton({
    super.key,
    required this.state,
    required this.isRental,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = <PopupMenuEntry<RentalSmartAction>>[];

    // 1. QUOTATION — draft, and 'sent' once it has been emailed.
    //
    // Odoo's RENTAL_STATUS is draft / sent / pickup / return / returned /
    // cancel, and 'sent' was missing here: a quotation that had been emailed
    // matched no branch, so the menu was built empty and tapping it did
    // nothing. A sent quotation can still be confirmed or cancelled, so it
    // offers exactly what a draft does.
    if (state == 'draft' || state == 'sent') {
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.confirmOrder,
          HugeIcons.strokeRoundedRecycle03,
          'Confirm Order',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.cancelOrder,
          HugeIcons.strokeRoundedCancel01,
          'Cancel Quotation',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.deleteOrder,
          HugeIcons.strokeRoundedDelete02,
          'Delete',
          isDeletable: true,
        ),
      );

      // Common actions
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.downloadQuotation,
          HugeIcons.strokeRoundedFileDownload,
          'Print Quotation',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.sendByEmail,
          HugeIcons.strokeRoundedShare01,
          'Send by Email',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.shareViaWhatsapp,
          HugeIcons.strokeRoundedWhatsapp,
          'Share via WhatsApp',
        ),
      );
    } else if (isRental && (state == 'sale' || state == 'pickup')) {
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.returnOrder,
          HugeIcons.strokeRoundedContainerTruck01,
          'Pickup',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.cancelOrder,
          HugeIcons.strokeRoundedCancel01,
          'Cancel Order',
        ),
      );

      // Common actions
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.downloadQuotation,
          HugeIcons.strokeRoundedFileDownload,
          'Print Order',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.sendByEmail,
          HugeIcons.strokeRoundedShare01,
          'Send by Email',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.shareViaWhatsapp,
          HugeIcons.strokeRoundedWhatsapp,
          'Share via WhatsApp',
        ),
      );
    } else if (state == 'return') {
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.returnOrder,
          HugeIcons.strokeRoundedReturnRequest,
          'Return Items',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.cancelOrder,
          HugeIcons.strokeRoundedCancel01,
          'Cancel Order',
        ),
      );

      // Common actions
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.downloadQuotation,
          HugeIcons.strokeRoundedFileDownload,
          'Print Order',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.sendByEmail,
          HugeIcons.strokeRoundedShare01,
          'Send by Email',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.shareViaWhatsapp,
          HugeIcons.strokeRoundedWhatsapp,
          'Share via WhatsApp',
        ),
      );
    }
    // 4. RETURNED
    else if (state == 'returned') {
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.cancelOrder,
          HugeIcons.strokeRoundedCancel01,
          'Cancel Order',
        ),
      );

      // Common actions
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.downloadQuotation,
          HugeIcons.strokeRoundedFileDownload,
          'Print Order',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.sendByEmail,
          HugeIcons.strokeRoundedShare01,
          'Send by Email',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.shareViaWhatsapp,
          HugeIcons.strokeRoundedWhatsapp,
          'Share via WhatsApp',
        ),
      );
    }
    // 5. CANCELLED
    else if (state == 'cancel') {
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.deleteOrder,
          HugeIcons.strokeRoundedDelete02,
          'Delete Order',
          isDeletable: true,
        ),
      );

      // Common actions
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.downloadQuotation,
          HugeIcons.strokeRoundedFileDownload,
          'Print Order',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.sendByEmail,
          HugeIcons.strokeRoundedShare01,
          'Send by Email',
        ),
      );
      items.add(
        _item(
          context,
          isDark,
          RentalSmartAction.shareViaWhatsapp,
          HugeIcons.strokeRoundedWhatsapp,
          'Share via WhatsApp',
        ),
      );
    }

    // An unrecognised state would otherwise render a button that opens an
    // empty menu — indistinguishable from a broken tap. Better to not offer
    // the control at all.
    if (items.isEmpty) return const SizedBox.shrink();

    // Cancel is the destructive action: it goes last, below the share and
    // print entries, however the state-specific lists above order it.
    final cancelItems = items
        .where(
          (i) =>
              i is PopupMenuItem<RentalSmartAction> &&
              i.value == RentalSmartAction.cancelOrder,
        )
        .toList();
    items.removeWhere(
      (i) =>
          i is PopupMenuItem<RentalSmartAction> &&
          i.value == RentalSmartAction.cancelOrder,
    );
    items.addAll(cancelItems);

    final mediaQuery = MediaQuery.of(context);
    final width = mediaQuery.size.width;

    return PopupMenuButton<RentalSmartAction>(
      constraints: BoxConstraints(maxWidth: width * 0.6),
      onSelected: onSelected,
      color: isDark
          ? Colors.grey[900]
          : Theme.of(context).colorScheme.secondary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      itemBuilder: (_) => items,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: isDark
              ? Colors.grey[900]
              : Theme.of(context).colorScheme.secondary,
        ),
        child: Icon(
          Icons.more_vert,
          // Billing's invoice-detail menu icon: 20px, soft grey.
          size: 20,
          color: isDark ? Colors.grey[400] : Colors.grey[600],
        ),
      ),
    );
  }

  PopupMenuItem<RentalSmartAction> _item(
    BuildContext context,
    bool isDark,
    RentalSmartAction value,
    List<List<dynamic>> icon,
    String label, {
    bool isDeletable = false,
  }) {
    // Billing's invoice menu: 20px icons in soft grey, 15px medium text, a
    // 12px gap; delete in the status red (#EF4444).
    const red = Color(0xFFEF4444);
    final bool destructive =
        isDeletable || value == RentalSmartAction.cancelOrder;
    final Color iconColor = destructive
        ? red
        : (isDark ? Colors.grey[300]! : Colors.grey[800]!);
    final Color textColor = destructive
        ? red
        : (isDark ? Colors.white : Colors.black87);

    return PopupMenuItem<RentalSmartAction>(
      value: value,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          HugeIcon(icon: icon, size: 20, color: iconColor),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }
}
