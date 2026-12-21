import 'package:flutter/material.dart';
import 'package:mobo_rental/shared/widgets/dialogs/loading_dialog.dart';
import 'package:mobo_rental/shared/widgets/mobo/mobo_button.dart';
import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/features/profile/providers/profile_provider.dart';
import 'package:mobo_rental/Core/Widgets/common/loading_dialog.dart';
import 'package:mobo_rental/features/routing/page_transition.dart';
import 'package:mobo_rental/app_entry.dart';
import 'package:mobo_rental/features/settings/providers/settings_provider.dart';
import 'package:mobo_rental/features/customer/providers/customer_form_provider.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';
import 'package:mobo_rental/features/home/provider/navigation_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/create_rental_provider.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/schedule_rental/provider/rental_schedule_provider.dart';
import 'package:mobo_rental/features/schedule_rental/screens/scheduled_rental.dart';
import 'package:provider/provider.dart';
import '../Widgets/common/snack_bar.dart';
import '../services/session_service.dart';

/// View model for managing the logout process.
class LogoutViewModel extends ChangeNotifier {
  /// Shows a confirmation dialog and initiates logout if confirmed.
  Future<void> confirmLogout(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        elevation: isDark ? 0 : 8,
        backgroundColor: isDark ? Colors.grey[900] : Colors.white,
        title: Text(
          'Confirm Logout',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: isDark
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface,
          ),
        ),
        content: Text(
          'Are you sure you want to log out? Your session will be ended.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: isDark
                ? Colors.grey[300]
                : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        actions: [
          MoboButtonRow(
            secondaryLabel: 'Cancel',
            onSecondary: () => Navigator.of(ctx).pop(false),
            primaryLabel: 'Log Out',
            onPrimary: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await _performLogout(context);
    }
  }

  Future<void> _performLogout(BuildContext context) async {
    BuildContext? dialogContext;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        dialogContext = ctx;

        return WillPopScope(
          onWillPop: () async => false,
          child: MoboLoadingDialogBox(
            title: 'Logging out...',
            subtitle: 'Please wait while we process your request.',
          ),
        );
      },
    );

    // Let the dialog paint, and keep it up long enough to be seen: logout can
    // finish within a frame or two, and on iOS the loader was never visible.
    await WidgetsBinding.instance.endOfFrame;
    final session = context.read<SessionService>();
    await Future.wait([
      session.logout(),
      Future<void>.delayed(const Duration(milliseconds: 800)),
    ]);

    if (dialogContext != null && dialogContext!.mounted) {
      Navigator.of(dialogContext!).pop();
    }

    if (!context.mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      dynamicRoute(context, const AppEntry()),
      (route) => false,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CompanyProvider>().resetCompanyProvider();
      context.read<ProfileProvider>().resetState();
      context.read<CustomerFormProvider>().reset();
      context.read<DashboardProvider>().clearAll();
      context.read<UserProvider>().resetUser();
      context.read<CreateRentalProvider>().clearRentalQutationStates();
      context.read<RentalOrderProvider>().clearRentalOrderProviderState();
      context.read<ProductProvider>().clearData();
      context.read<CustomerProvider>().clearData();
      context.read<RentalScheduleProvider>().resetProvider();
      context.read<NavigationProvider>().resetScreenIndex();
    });

    CustomSnackbar.showSuccess(context, 'Logged out successfully');
  }
}
