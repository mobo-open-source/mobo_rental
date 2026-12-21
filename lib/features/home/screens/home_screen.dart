import 'package:flutter/material.dart';
import 'package:flutter_snake_navigationbar/flutter_snake_navigationbar.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_rental/Core/Widgets/common/snack_bar.dart';
import 'package:mobo_rental/Core/Widgets/common/text_styles.dart';
import 'package:mobo_rental/features/customer/providers/customer_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';
import 'package:mobo_rental/features/dashboard/providers/user_provider.dart';

import 'package:mobo_rental/features/company/providers/company_provider.dart';
import 'package:mobo_rental/features/company/widgets/company_selector_widget.dart';
import 'package:mobo_rental/features/profile/pages/profile_screen.dart';
import 'package:mobo_rental/features/profile/providers/profile_provider.dart';
import 'package:mobo_rental/features/products/provider/product_provider.dart';
import 'package:mobo_rental/features/home/provider/navigation_provider.dart';
import 'package:mobo_rental/features/customer/screens/customer_screen.dart';
import 'package:mobo_rental/features/dashboard/screens/dashboard_screen.dart';
import 'package:mobo_rental/features/products/screen/products_screen.dart';
import 'package:mobo_rental/features/rental_orders/providers/rental_order_provider.dart';
import 'package:mobo_rental/features/rental_orders/screens/rental_orders_screen.dart';
import 'package:mobo_rental/features/routing/page_transition.dart';
import 'package:mobo_rental/features/schedule_rental/provider/rental_schedule_provider.dart';
import 'package:mobo_rental/features/schedule_rental/screens/scheduled_rental.dart';
import 'package:mobo_rental/features/home/widgets/floating_action_widgets.dart';
import 'package:mobo_rental/Core/Widgets/common/textfrom.dart';
import 'package:provider/provider.dart';
import 'package:shimmer/shimmer.dart';
import '../../../Core/services/review_service.dart';
import '../../../shared/widgets/odoo_avatar.dart';
import '../../../Core/Widgets/app_update_alert.dart';

class HomeScreen extends StatefulWidget {
  final int initialIndex;
  final bool isTest;
  const HomeScreen({
    super.key,
    required this.initialIndex,
    this.isTest = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Counts the avatar's swaps between loading and loaded, and goes into the
  /// keys of the [AnimatedSwitcher] that shows it.
  ///
  /// With fixed keys, loaded → loading → loaded inside the 200 ms transition
  /// (a sign-out resets the profile while this screen is still up) handed the
  /// switcher a new child with the same key as the one still fading out, and
  /// Flutter threw "Duplicate keys found".
  int _avatarSwaps = 0;
  bool? _avatarWasLoading;

  static final List<Widget> mainScreens = [
    DashboardScreen(),
    RentalOrdersScreen(),
    ProductsScreen(),
    CustomersScreen(),
    ScheduledRental(),
  ];
  static const List<String> appBarTitles = [
    'Dashboard',
    'Rental Orders',
    'Products',
    'Customers',
    'Scheduled Rentals',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.isTest) {
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        context.read<NavigationProvider>().updateMainScreen(
          widget.initialIndex,
        );
        context.read<UserProvider>().getCurrentUserDetails(context);
        context.read<CompanyProvider>().refreshCompaniesList();
        context.read<CompanyProvider>().initialize();

        // Track app open for review system after the UI is stable
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) {
            ReviewService().trackAppOpen(context);
          }
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomNavProvider = Provider.of<NavigationProvider>(context);
    int index = bottomNavProvider.index;

    // The update check sits on this screen: it is reached only after sign-in
    // and the app lock, so the dialog never covers either.
    return AppUpdateAlert(
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: isDark
              ? Colors.grey[900]
              : Theme.of(context).colorScheme.secondary,
          automaticallyImplyLeading: false,
          title: Text(
            appBarTitles[index],
            style: CommonTextStyles().appBarStyle.copyWith(
              color: isDark
                  ? Theme.of(context).colorScheme.secondary
                  : Colors.black,
            ),
          ),
          actionsPadding: const EdgeInsets.only(right: 10),
          actions: widget.isTest ? const [] : _buildProfileActions(context),
          elevation: 0,
        ),
        body: widget.isTest ? const SizedBox() : mainScreens[index],
        // The CRM app's bottom bar: a rounded, softly shadowed surface with the
        // snake indicator, 22px icons, brand colour when selected and grey 500
        // otherwise, and the theme's own label style.
        bottomNavigationBar: PhysicalModel(
          color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          shadowColor: Colors.black12,
          // Reserves the device's bottom inset (gesture bar) in the same colour,
          // and keeps the labels clear of rounded corners when none is reported.
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 8),
            child: SnakeNavigationBar.color(
              elevation: 0,
              height: 70,
              backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white,
              behaviour: SnakeBarBehaviour.pinned,
              snakeShape: SnakeShape.indicator,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(0),
              ),
              snakeViewColor: Theme.of(context).primaryColor,
              selectedItemColor: Theme.of(context).primaryColor,
              unselectedItemColor: Colors.grey.shade500,
              showSelectedLabels: true,
              showUnselectedLabels: true,
              // Explicit sizes: unset, labels fall back to 14px and
              // "Customers" wraps to two lines on narrow phones.
              selectedLabelStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
              currentIndex: bottomNavProvider.index,
              onTap: (index) => bottomNavProvider.updateMainScreen(index),
              items: [
                BottomNavigationBarItem(
                  icon: _navIcon(
                    HugeIcons.strokeRoundedDashboardSquare02,
                    0,
                    bottomNavProvider.index,
                  ),
                  label: 'Dashboard',
                ),
                BottomNavigationBarItem(
                  icon: _navIcon(
                    HugeIcons.strokeRoundedFiles01,
                    1,
                    bottomNavProvider.index,
                  ),
                  label: 'Orders',
                ),
                BottomNavigationBarItem(
                  icon: _navIcon(
                    HugeIcons.strokeRoundedPackageOpen,
                    2,
                    bottomNavProvider.index,
                  ),
                  label: 'Products',
                ),
                BottomNavigationBarItem(
                  icon: _navIcon(
                    HugeIcons.strokeRoundedContactBook,
                    3,
                    bottomNavProvider.index,
                  ),
                  label: 'Customers',
                ),
                BottomNavigationBarItem(
                  icon: _navIcon(
                    HugeIcons.strokeRoundedDateTime,
                    4,
                    bottomNavProvider.index,
                  ),
                  label: 'Schedule',
                ),
              ],
            ),
          ),
        ),
        // floatingActionButton: buildFab(bottomNavProvider.index),
      ),
    );
  }

  Widget _navIcon(List<List<dynamic>> icon, int index, int selected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: HugeIcon(
        icon: icon,
        size: 22,
        color: selected == index
            ? Theme.of(context).primaryColor
            : Colors.grey.shade500,
      ),
    );
  }

  List<Widget> _buildProfileActions(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return [
      CompanySelectorWidget(
        onCompanyChanged: () async {
          if (!mounted) return;
          final navigationProvider = context.read<NavigationProvider>();

          final provider = context.read<CompanyProvider>();
          final companyName =
              provider.selectedCompany?['name']?.toString() ?? 'company';

          await context.read<ProfileProvider>().fetchUserProfile();

          await context.read<DashboardProvider>().dashboardCompanySwitch();
          await context.read<RentalOrderProvider>().searchRentalOrders(
            context,
            searchQuery: null,
          );
          context.read<CustomerProvider>().loadCustomers();
          context.read<RentalScheduleProvider>().scheduleScreenCompanySwitch(
            context,
          );
          context.read<ProductProvider>().loadProducts();
          CustomSnackbar.showSuccess(context, 'Switched to $companyName');
        },
      ),
      Container(
        margin: const EdgeInsets.only(right: 8),
        child: Consumer<ProfileProvider>(
          builder: (context, profileProvider, child) {
            final userAvatar = profileProvider.userAvatar;
            final isLoading = profileProvider.isLoading && userAvatar == null;
            if (_avatarWasLoading != null && _avatarWasLoading != isLoading) {
              _avatarSwaps++;
            }
            _avatarWasLoading = isLoading;

            return IconButton(
              icon: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: isLoading
                    ? SizedBox(
                        key: ValueKey('avatar_loading_$_avatarSwaps'),
                        width: 32,
                        height: 32,
                        child: Shimmer.fromColors(
                          baseColor: isDark
                              ? Colors.grey[700]!
                              : Colors.grey[300]!,
                          highlightColor: isDark
                              ? Colors.grey[600]!
                              : Colors.grey[200]!,
                          child: Container(
                            decoration: BoxDecoration(
                              color: isDark ? Colors.grey[800] : Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      )
                    : SizedBox(
                        key: ValueKey('avatar_with_image_$_avatarSwaps'),
                        width: 32,
                        height: 32,
                        child: ClipOval(
                          child: OdooAvatar(
                            imageBase64: profileProvider.userData?['image_1920']
                                ?.toString(),
                            size: 32,
                            iconSize: 18,
                            placeholderColor: isDark
                                ? Colors.grey[800]
                                : Colors.grey[300],
                            iconColor: isDark ? Colors.white70 : Colors.black54,
                          ),
                        ),
                      ),
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  dynamicRoute(context, const ProfileScreen()),
                ).then((_) {
                  // Refresh profile data after returning from profile screen
                  if (mounted) {
                    context.read<ProfileProvider>().fetchUserProfile();
                  }
                });
              },
            );
          },
        ),
      ),
    ];
  }

  Widget buildFab(int index) {
    switch (index) {
      case 1:
        return ordersFab(context);

      default:
        return SizedBox.shrink();
    }
  }
}
