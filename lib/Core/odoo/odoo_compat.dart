import '../services/odoo_session_manager.dart';
import 'odoo_schema.dart';
import 'odoo_version.dart';

/// Version-dependent field names and write rules for Odoo 16 through 20.
///
/// Each member records the release that changed it, so supporting a new
/// version means reviewing these rather than hunting through call sites.
///
/// Members come in two kinds. Most follow from the [release] alone. The few
/// that decide which *field* a request may name — where naming a field the
/// server lacks fails the whole request — are checked against the server
/// itself by [OdooSchema], and the release is only the answer until the server
/// has given its own. That is what keeps the `19.5` pre-release series of
/// Odoo 20, SaaS builds between the numbered releases, and a session stored
/// before a server upgrade all correct.
class OdooCompat {
  /// The release this instance describes, e.g. `17.0`.
  final OdooRelease release;

  // What the server itself reported, where it could be asked; null means "not
  // known" and the release decides. Set only by [current] and [cached].
  final bool? _rentPeriodicityProbe;
  final bool? _partnerCompanyFieldsProbe;
  final bool? _saleLineLabelProbe;

  const OdooCompat(
    this.release, {
    bool? rentPeriodicity,
    bool? partnerCompanyFields,
    bool? saleLineLabel,
  }) : _rentPeriodicityProbe = rentPeriodicity,
       _partnerCompanyFieldsProbe = partnerCompanyFields,
       _saleLineLabelProbe = saleLineLabel;

  /// Compat table for a bare major version, e.g. `OdooCompat.forMajor(17)`.
  OdooCompat.forMajor(int major) : this(OdooRelease(major));

  /// Major version this instance describes, e.g. `16`.
  int get major => release.major;

  /// Fields probed for each model; kept in one place so [current] and
  /// [cached] cannot drift apart.
  static const _rentFields = ['rent_periodicity', 'rent_ok'];
  static const _partnerField = 'company_name';
  static const _lineField = 'label';

  /// Compat table for the currently connected server.
  ///
  /// Asks the server about the handful of fields in question the first time,
  /// and answers from [OdooSchema]'s per-account cache afterwards. Holds no
  /// cache of its own: [OdooVersion.release] reads the live session every call,
  /// so switching or adding an account is picked up immediately.
  ///
  /// A probe that could not be answered leaves that member on the release's
  /// own answer rather than failing — compat must never be the reason a screen
  /// does not load.
  static Future<OdooCompat> current() async {
    final release = await OdooVersion.release();
    final answers = await Future.wait([
      OdooSchema.probe('product.template', _rentFields),
      OdooSchema.probe('res.partner', [_partnerField]),
      OdooSchema.probe('sale.order.line', [_lineField]),
    ]);
    return OdooCompat(
      release,
      rentPeriodicity: _rentVerdict(
        periodicity: answers[0]?['rent_periodicity'],
        legacy: answers[0]?['rent_ok'],
      ),
      partnerCompanyFields: answers[1]?[_partnerField],
      saleLineLabel: answers[2]?[_lineField],
    );
  }

  /// The same table without waiting for anything — for code that builds its
  /// answer synchronously, such as the search catalogs a screen reads while it
  /// is still laying out.
  ///
  /// Version-derived until [current] has run for this account, then verified
  /// against the server. For every released version the two agree, so the only
  /// window in which this can be wrong is a SaaS build between releases, before
  /// the first request of the session has finished.
  static OdooCompat get cached {
    final release =
        OdooVersion.parseRelease(OdooSessionManager.serverVersionString) ??
        OdooVersion.resolvedRelease ??
        const OdooRelease(OdooVersion.fallbackMajor);
    return OdooCompat(
      release,
      rentPeriodicity: _rentVerdict(
        periodicity: OdooSchema.known('product.template', 'rent_periodicity'),
        legacy: OdooSchema.known('product.template', 'rent_ok'),
      ),
      partnerCompanyFields: OdooSchema.known('res.partner', _partnerField),
      saleLineLabel: OdooSchema.known('sale.order.line', _lineField),
    );
  }

  /// Which rental model a product template has, from its two candidate fields.
  ///
  /// Null when neither exists — `sale_renting` is not installed, or the probe
  /// has not run — so the release decides instead of a wrong guess either way.
  static bool? _rentVerdict({bool? periodicity, bool? legacy}) {
    if (periodicity == true) return true;
    if (legacy == true) return false;
    return null;
  }

  // --------------------------------------------------------------- rental

  /// Odoo 20 rebuilt rentals around a per-product *periodicity*.
  ///
  /// Before it a product was rentable when `rent_ok` was set, and was priced by
  /// `product.pricing` rows (each an amount for a `sale.temporal.recurrence`
  /// period, so one product could carry "$20 an hour, $120 a day"). In 20 both
  /// models and `rent_ok` are gone: a product has one `rent_periodicity`
  /// (hours, days, nights or weeks), `pickup_time` and `return_time`, and its
  /// `list_price` is the price of one period. The order's price is that times
  /// the number of periods the rental spans.
  ///
  /// The same release made `sale.order.is_rental_order` a computed, read-only
  /// field — an order is a rental exactly when it has rental dates — so it can
  /// no longer be written, and "convert to rental" means giving it dates.
  bool get usesRentPeriodicity =>
      _rentPeriodicityProbe ?? release.isTwentyOrLater;

  /// Domain for the products this app lists and lets an order be built from.
  ///
  /// Mirrors the "Rental" filter Odoo's own product search view carries on the
  /// connected release. 20 also requires `sale_ok`, since a rental product that
  /// cannot be sold cannot be put on an order either.
  List<List<dynamic>> get rentableProductDomain => usesRentPeriodicity
      ? const [
          ['sale_ok', '=', true],
          ['rent_periodicity', '!=', false],
        ]
      : const [
          ['rent_ok', '=', true],
        ];

  /// The many2many of taxes on a sale order line, renamed from `tax_id` to
  /// `tax_ids` in Odoo 19.
  String get saleLineTaxField => major >= 19 ? 'tax_ids' : 'tax_id';

  /// Odoo 20 split an order line's text in two. `name` is the *description*
  /// alone — for a rental, just the period ("48 Hours") — and the new `label`
  /// is the product's name followed by that description, which is what `name`
  /// used to hold. Reading `name` on 20 therefore shows a line with no
  /// product name at all.
  bool get saleLineHasLabel => _saleLineLabelProbe ?? release.isTwentyOrLater;

  /// The field to read for the text shown for an order line.
  String get saleLineTextField => saleLineHasLabel ? 'label' : 'name';

  // -------------------------------------------------------------- partners

  /// Whether `res.partner` still has `company_type`, `company_name` and
  /// `company_registry`.
  ///
  /// Odoo 20 removed all three. A partner is now a company when it is its own
  /// commercial entity *and has a VAT number* (`is_company` became a computed,
  /// stored field over `has_vat`), and an employer is the `parent_id` many2one
  /// rather than a free-text name. Naming any of them in a read, a write or a
  /// domain fails the whole request.
  bool get partnerHasCompanyFields =>
      _partnerCompanyFieldsProbe ?? !release.isTwentyOrLater;

  /// Odoo 19 removed `mobile` from `res.partner`, merging it into `phone`.
  bool get hasMobileField => major < 19;

  // ----------------------------------------------------------------- users

  /// Whether `phone` can be written on the user's own `res.users` record.
  ///
  /// `res.users.write` bypasses access rights only when every key of the write
  /// is in `SELF_WRITEABLE_FIELDS`. Odoo 19 added `phone` to that list — its
  /// Preferences form edits `phone` on `res.users` — while 16/17/18 must write
  /// the number on `res.partner`, which needs `base.group_partner_manager`.
  /// (20 dropped the list, but still takes `phone` on `res.users`.)
  bool get userPhoneIsSelfWritable => major >= 19;

  /// Fields a user may write on their own `res.users` record on this release.
  ///
  /// Anything outside this set has to be written on `res.partner`, where
  /// `base.group_user` grants read only — see [userPhoneIsSelfWritable].
  Set<String> get userSelfWritableFields => {
    'signature',
    'action_id',
    'company_id',
    'email',
    'name',
    'image_1920',
    'lang',
    'tz',
    if (userPhoneIsSelfWritable) 'phone',
  };

  // ------------------------------------------------------------------- orm

  /// Odoo 19 added `formatted_read_group`, the grouping call meant for clients:
  /// it takes `groupby` / `aggregates` and answers with `__count` and
  /// `__extra_domain`. Odoo 20 *replaced* `read_group` — the old method of that
  /// name, which took `fields` and answered `<field>_count` and `__domain`, is
  /// now an internal one returning tuples — so a client has to switch.
  bool get usesFormattedReadGroup => major >= 19;

  /// Odoo 18 added `has_access`, and deprecated `check_access_rights` in its
  /// favour; Odoo 20 removed `check_access_rights` altogether.
  bool get hasHasAccess => major >= 18;

  /// True when the server is outside the range this app was built against.
  /// Calls still go through using the nearest supported behaviour.
  bool get isUntested =>
      major < OdooVersion.minSupported || major > OdooVersion.maxSupported;

  @override
  String toString() => 'OdooCompat(release: $release)';
}
