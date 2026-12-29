import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:mobo_rental/features/schedule_rental/provider/rental_schedule_provider.dart';

/// Refreshes the rental schedule from anywhere in the app.
extension ScheduleRefresh on BuildContext {
  /// Refetches the rental schedule (Gantt view) for its currently selected
  /// month.
  ///
  /// Mirrors [DashboardRefresh.refreshDashboard]: a status change on an order
  /// (confirm, pickup/return, cancel, convert to rental, delete) can move it
  /// in or out of the schedule's `rental_status` domain, and the schedule
  /// screen only refetches on its own when it has never loaded anything —
  /// otherwise it keeps showing whatever it last fetched. The refetch is
  /// deliberately not awaited, same as the dashboard's, so callers on their
  /// way to popping the screen are not held up by it.
  void refreshRentalSchedule() {
    final RentalScheduleProvider provider;
    try {
      provider = read<RentalScheduleProvider>();
    } on ProviderNotFoundException {
      // Called from somewhere outside the app's provider scope; there is no
      // schedule to refresh.
      return;
    }

    provider.fetchRentalSchedule(this).catchError((Object error) {
    });
  }
}
