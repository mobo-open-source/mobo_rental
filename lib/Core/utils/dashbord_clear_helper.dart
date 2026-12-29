import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/features/dashboard/providers/dashboard_provider.dart';

/// Refreshes the dashboard from anywhere in the app.
extension DashboardRefresh on BuildContext {
  /// Clears the dashboard's cached panels and fetches them again.
  ///
  /// This used to clear and stop there, which emptied every card and left it
  /// empty until something else happened to refetch — so confirming an order
  /// blanked the dashboard instead of updating it. Clearing first is still
  /// right: it is what makes the panels show their loading state rather than
  /// last company's numbers while the new ones are on the way.
  ///
  /// The fetch is deliberately not awaited. Callers run this straight after a
  /// save, on their way to popping the screen, and must not be held up by it.
  void refreshDashboard() {
    final DashboardProvider provider;
    try {
      provider = read<DashboardProvider>();
    } on ProviderNotFoundException {
      // Called from somewhere outside the app's provider scope; there is no
      // dashboard to refresh.
      return;
    }

    provider.clearAll();
    // Errors belong to the provider's own state, which the dashboard renders;
    // this catch only stops an unawaited future from reaching the zone handler.
    provider.refreshAll().catchError((Object error) {
    });
  }
}
