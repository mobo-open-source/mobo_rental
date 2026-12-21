import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobo_rental/features/products/model/rental_periodicity.dart';

void main() {
  group('RentalPeriodicity', () {
    test('reads the values Odoo stores', () {
      expect(RentalPeriodicity.fromOdoo('hours'), RentalPeriodicity.hours);
      expect(RentalPeriodicity.fromOdoo('days'), RentalPeriodicity.days);
      expect(RentalPeriodicity.fromOdoo('nights'), RentalPeriodicity.nights);
      expect(RentalPeriodicity.fromOdoo('weeks'), RentalPeriodicity.weeks);
    });

    test('a product that is not for rent has none', () {
      // Odoo sends `false` for an empty selection.
      expect(RentalPeriodicity.fromOdoo(false), isNull);
      expect(RentalPeriodicity.fromOdoo(null), isNull);
      expect(RentalPeriodicity.fromOdoo('fortnights'), isNull);
    });

    test('round-trips through its stored value', () {
      for (final periodicity in RentalPeriodicity.values) {
        expect(RentalPeriodicity.fromOdoo(periodicity.value), periodicity);
      }
    });

    test('labels the unit in singular and plural', () {
      expect(RentalPeriodicity.days.singular, 'Day');
      expect(RentalPeriodicity.days.plural, 'Days');
      expect(RentalPeriodicity.nights.singular, 'Night');
      expect(RentalPeriodicity.weeks.plural, 'Weeks');
    });

    test('a new product starts on days, as Odoo\'s own action does', () {
      expect(RentalPeriodicity.defaultForNewProduct, RentalPeriodicity.days);
    });

    test('only hourly rentals have no pickup and return time of day', () {
      expect(RentalPeriodicity.hours.usesPickupAndReturnTimes, isFalse);
      for (final p in [
        RentalPeriodicity.days,
        RentalPeriodicity.nights,
        RentalPeriodicity.weeks,
      ]) {
        expect(p.usesPickupAndReturnTimes, isTrue, reason: p.value);
      }
    });

    test('nights and weeks return earlier in the day than they were taken', () {
      expect(RentalPeriodicity.nights.returnsBeforePickup, isTrue);
      expect(RentalPeriodicity.weeks.returnsBeforePickup, isTrue);
      expect(RentalPeriodicity.days.returnsBeforePickup, isFalse);
      expect(RentalPeriodicity.hours.returnsBeforePickup, isFalse);
    });

    test('defaults to 09:00 → 18:00, swapped where return comes first', () {
      expect(RentalPeriodicity.days.defaultPickupTime, 9);
      expect(RentalPeriodicity.days.defaultReturnTime, 18);
      expect(RentalPeriodicity.nights.defaultPickupTime, 18);
      expect(RentalPeriodicity.nights.defaultReturnTime, 9);
    });
  });

  group('adjustTimes — Odoo\'s _onchange_rent_periodicity', () {
    test('switching a daytime rental to nights swaps the pair', () {
      expect(RentalPeriodicity.nights.adjustTimes(9, 18), (18.0, 9.0));
    });

    test('switching a nightly rental to days swaps it back', () {
      expect(RentalPeriodicity.days.adjustTimes(18, 9), (9.0, 18.0));
    });

    test('a pair that already suits the periodicity is left alone', () {
      expect(RentalPeriodicity.nights.adjustTimes(18, 9), (18.0, 9.0));
      expect(RentalPeriodicity.days.adjustTimes(9, 18), (9.0, 18.0));
      expect(RentalPeriodicity.weeks.adjustTimes(14, 10), (14.0, 10.0));
    });

    test('equal times stay equal', () {
      expect(RentalPeriodicity.days.adjustTimes(9, 9), (9.0, 9.0));
    });

    test('is idempotent', () {
      for (final p in RentalPeriodicity.values) {
        final once = p.adjustTimes(9, 18);
        expect(p.adjustTimes(once.$1, once.$2), once, reason: p.value);
      }
    });
  });

  group('validateTimes — the constraints Odoo enforces', () {
    test('a nightly rental must be picked up after it is returned', () {
      expect(RentalPeriodicity.nights.validateTimes(15, 10), isNull);
      expect(RentalPeriodicity.nights.validateTimes(12, 12), isNull);
      expect(
        RentalPeriodicity.nights.validateTimes(9, 18),
        contains('pickup time must be later'),
      );
    });

    test('other periodicities accept either order', () {
      for (final p in [RentalPeriodicity.days, RentalPeriodicity.weeks]) {
        expect(p.validateTimes(9, 18), isNull, reason: p.value);
        expect(p.validateTimes(18, 9), isNull, reason: p.value);
      }
    });

    test('both times must be within the day', () {
      expect(RentalPeriodicity.days.validateTimes(24, 10), isNotNull);
      expect(RentalPeriodicity.days.validateTimes(9, 24), isNotNull);
      expect(RentalPeriodicity.days.validateTimes(-1, 10), isNotNull);
      expect(RentalPeriodicity.days.validateTimes(23.99, 0), isNull);
    });

    test('hourly rentals have no times to check', () {
      expect(RentalPeriodicity.hours.validateTimes(99, -4), isNull);
    });
  });

  group('RentalTimeOfDay', () {
    test('formats the float hours Odoo stores as clock time', () {
      expect(RentalTimeOfDay.format(9), '09:00');
      expect(RentalTimeOfDay.format(9.5), '09:30');
      expect(RentalTimeOfDay.format(18.25), '18:15');
      expect(RentalTimeOfDay.format(0), '00:00');
      expect(RentalTimeOfDay.format(23.99), '23:59');
    });

    test('does not roll over into an impossible 24:00', () {
      expect(RentalTimeOfDay.format(23.999), '00:00');
    });

    test('converts to and from a TimeOfDay', () {
      expect(
        RentalTimeOfDay.toTimeOfDay(14.5),
        const TimeOfDay(hour: 14, minute: 30),
      );
      expect(
        RentalTimeOfDay.fromTimeOfDay(const TimeOfDay(hour: 14, minute: 30)),
        14.5,
      );
      for (final hours in [0.0, 9.0, 10.25, 18.5, 23.75]) {
        expect(
          RentalTimeOfDay.fromTimeOfDay(RentalTimeOfDay.toTimeOfDay(hours)),
          hours,
        );
      }
    });
  });
}
