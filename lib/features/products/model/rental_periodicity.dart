import 'package:flutter/material.dart';

/// How a rental product is charged on Odoo 20: one period, repeated.
///
/// Before 20 a product carried a list of `product.pricing` rows, each an amount
/// for a duration. Now it has exactly one periodicity, its `list_price` is the
/// price of one period, and a rental is charged that price times the number of
/// periods it spans. See `OdooCompat.usesRentPeriodicity`.
enum RentalPeriodicity {
  hours('hours', 'Hours', 'Hour'),
  days('days', 'Days', 'Day'),
  nights('nights', 'Nights', 'Night'),
  weeks('weeks', 'Weeks', 'Week');

  const RentalPeriodicity(this.value, this.plural, this.singular);

  /// What Odoo stores in `product.template.rent_periodicity`.
  final String value;

  /// "Days" — the selection label, and the unit in "3 Days".
  final String plural;

  /// "Day" — the unit in "$20.00 / Day".
  final String singular;

  /// The periodicity Odoo's own "new rental product" action starts a product
  /// on (`default_rent_periodicity`).
  static const RentalPeriodicity defaultForNewProduct = days;

  /// Reads the value Odoo sends for `rent_periodicity`: one of the four names,
  /// or `false` when the product is not for rent.
  static RentalPeriodicity? fromOdoo(dynamic raw) {
    if (raw is! String) return null;
    for (final periodicity in values) {
      if (periodicity.value == raw) return periodicity;
    }
    return null;
  }

  /// Whether a pickup and a return *time of day* mean anything. An hourly
  /// rental starts and ends at the moment chosen, so Odoo hides both fields.
  bool get usesPickupAndReturnTimes => this != hours;

  /// Nights and weeks are handed back earlier in the day than they were taken
  /// — a hotel room is let from 15:00 and vacated by 10:00 — so for them the
  /// pickup time is the later of the two. Days and hours are the other way
  /// round.
  bool get returnsBeforePickup => this == nights || this == weeks;

  /// Odoo's default pickup and return times for a new product (09:00 and
  /// 18:00), swapped for the periodicities that return earlier in the day.
  double get defaultPickupTime => returnsBeforePickup ? 18.0 : 9.0;
  double get defaultReturnTime => returnsBeforePickup ? 9.0 : 18.0;

  /// What Odoo's `_onchange_rent_periodicity` does when a product's periodicity
  /// is changed to this one: swaps pickup and return whenever their order no
  /// longer suits it, so the pair stays plausible without the user redoing both.
  (double pickup, double returned) adjustTimes(double pickup, double returned) {
    return returnsBeforePickup == (pickup < returned)
        ? (returned, pickup)
        : (pickup, returned);
  }

  /// Why [pickup] and [returned] cannot be saved with this periodicity, or null
  /// when they can.
  ///
  /// Odoo enforces two constraints on `product.template`: both times are within
  /// the day, and a nightly rental's pickup is not before its return. Checking
  /// them here puts the explanation next to the field instead of in a server
  /// error.
  String? validateTimes(double pickup, double returned) {
    if (!usesPickupAndReturnTimes) return null;
    if (pickup < 0 || pickup >= 24 || returned < 0 || returned >= 24) {
      return 'Pickup and return times must be between 00:00 and 23:59.';
    }
    if (this == nights && pickup < returned) {
      return 'For nightly rentals, the pickup time must be later than the '
          'return time.';
    }
    return null;
  }
}

/// Odoo stores a time of day as a float number of hours: 9.5 is 09:30.
abstract final class RentalTimeOfDay {
  /// `09:30`, as Odoo's own `float_time` widget shows it.
  static String format(double hours) {
    final total = (hours * 60).round();
    final h = (total ~/ 60) % 24;
    final m = total % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  static TimeOfDay toTimeOfDay(double hours) {
    final total = (hours * 60).round();
    return TimeOfDay(hour: (total ~/ 60) % 24, minute: total % 60);
  }

  static double fromTimeOfDay(TimeOfDay time) => time.hour + time.minute / 60;
}
