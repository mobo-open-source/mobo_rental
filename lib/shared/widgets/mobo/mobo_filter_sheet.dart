import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hugeicons/hugeicons.dart';

import '../../design/mobo_tokens.dart';
import '../../search/mobo_search_catalog.dart';
import 'mobo_button.dart';
import '../pickers/mobo_date_picker.dart';

/// What the user chose in the sheet.
class MoboFilterResult {
  const MoboFilterResult({
    required this.filterIds,
    required this.groupBy,
    this.dateFrom,
    this.dateTo,
  });

  final Set<String> filterIds;
  final String? groupBy;
  final DateTime? dateFrom;
  final DateTime? dateTo;
}

/// A list screen's search panel: Odoo's own filters on one tab, its Group By
/// options on the other.
///
/// Both lists come from the connected server's own search view via a catalog,
/// so a 17 server offers "Can be Sold" and a 19 one offers "Sales" — whichever
/// that server actually understands.
///
/// Everything is held as a draft until Apply. Changing the grouping re-fetches
/// the whole list, so it must not happen while the user is still choosing.
Future<void> showMoboFilterSheet({
  required BuildContext context,
  required List<MoboSearchFilter> filters,
  required List<MoboGroupByOption> groupBys,
  required Set<String> selectedFilterIds,
  required String? groupBy,
  required ValueChanged<MoboFilterResult> onApply,
  required VoidCallback onClearAll,
  String title = 'Filter & Group By',

  /// Heading per separator group, keyed by [MoboSearchFilter.section]. A
  /// section with no entry renders its chips unheaded.
  Map<int, String> sectionLabels = const {},

  /// Null hides the date section entirely — a list with no date to filter on
  /// should not show two empty date buttons.
  String? dateSectionLabel,
  DateTime? dateFrom,
  DateTime? dateTo,
}) {
  final size = MediaQuery.sizeOf(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Transparent route + an inner Container for the top-only rounding, as the
    // events app's sheet does.
    backgroundColor: Colors.transparent,
    constraints: BoxConstraints(
      minWidth: size.width,
      maxHeight: size.height * 0.85,
    ),
    builder: (sheetContext) => _MoboFilterSheet(
      filters: filters,
      groupBys: groupBys,
      selectedFilterIds: selectedFilterIds,
      groupBy: groupBy,
      onApply: onApply,
      onClearAll: onClearAll,
      title: title,
      sectionLabels: sectionLabels,
      dateSectionLabel: dateSectionLabel,
      dateFrom: dateFrom,
      dateTo: dateTo,
    ),
  );
}

/// Bottom sheet with the filters and group-by choices of a list.
class _MoboFilterSheet extends StatefulWidget {
  const _MoboFilterSheet({
    required this.filters,
    required this.groupBys,
    required this.selectedFilterIds,
    required this.groupBy,
    required this.onApply,
    required this.onClearAll,
    required this.title,
    required this.sectionLabels,
    required this.dateSectionLabel,
    required this.dateFrom,
    required this.dateTo,
  });

  final List<MoboSearchFilter> filters;
  final List<MoboGroupByOption> groupBys;
  final Set<String> selectedFilterIds;
  final String? groupBy;
  final ValueChanged<MoboFilterResult> onApply;
  final VoidCallback onClearAll;
  final String title;
  final Map<int, String> sectionLabels;
  final String? dateSectionLabel;
  final DateTime? dateFrom;
  final DateTime? dateTo;

  @override
  State<_MoboFilterSheet> createState() => _MoboFilterSheetState();
}

class _MoboFilterSheetState extends State<_MoboFilterSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(
    length: 2,
    vsync: this,
  )..addListener(_onTabChanged);

  late Set<String> _filterIds = {...widget.selectedFilterIds};
  late String? _groupBy = widget.groupBy;
  late DateTime? _dateFrom = widget.dateFrom;
  late DateTime? _dateTo = widget.dateTo;

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  /// Only the selected tab is built, so the sheet can size itself to that
  /// tab's content. A `TabBarView` needs a bounded height, which is what forced
  /// the fixed 70% and left a dead gap above the buttons on the shorter tab.
  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  /// Ticked filters, in the catalog's own order rather than tap order — a
  /// row that reshuffles itself as you tap is hard to aim at.
  List<MoboSearchFilter> get _activeFilters =>
      widget.filters.where((f) => _filterIds.contains(f.id)).toList();

  void _toggle(String id) {
    setState(() {
      if (!_filterIds.remove(id)) _filterIds.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final isDark = colors.isDark;
    final keyboard = MediaQuery.of(context).viewInsets.bottom;

    // Lifted by the keyboard so both buttons stay reachable.
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? _darkSurface : Colors.grey[50],
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        ),
        // One side inset for everything in the sheet — title, tabs, chips,
        // headings, Group By rows and footer all start on the same line.
        padding: const EdgeInsets.symmetric(horizontal: _sheetInset),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(isDark),
              Flexible(
                child: SingleChildScrollView(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    // AnimatedSwitcher centres its child in a Stack, so a tab
                    // narrower than the sheet (a few short chips) floated in
                    // the middle. Left-align instead, so every section starts
                    // on the sheet's side inset, as in events.
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.topLeft,
                      children: [...previous, if (current != null) current],
                    ),
                    child: _tabController.index == 0
                        ? KeyedSubtree(
                            key: const ValueKey('filter'),
                            child: _buildFilterTab(colors, isDark),
                          )
                        : KeyedSubtree(
                            key: const ValueKey('groupBy'),
                            child: _buildGroupByTab(isDark),
                          ),
                  ),
                ),
              ),
              _buildActions(isDark),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ header

  Widget _buildHeader(bool isDark) {
    final ink = isDark ? Colors.white : _ink;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Drag handle.
        Center(
          child: Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            decoration: BoxDecoration(
              color: isDark ? Colors.grey[700] : Colors.grey[300],
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(context),
              icon: HugeIcon(icon: HugeIcons.strokeRoundedCancel01, color: ink),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildTabBar(isDark),
      ],
    );
  }

  Widget _buildTabBar(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[850] : Colors.grey[100],
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        controller: _tabController,
        indicator: BoxDecoration(
          color: context.mobo.primary,
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorPadding: const EdgeInsets.all(4),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        labelColor: Colors.white,
        unselectedLabelColor: isDark ? Colors.grey[400] : Colors.grey[600],
        // Manrope set explicitly: a TabBar takes its label font from the
        // theme's *primary* text theme, which here is not Manrope, so the tabs
        // drew in the platform font — thinner and sitting differently from the
        // title above them. (Events sets the family on the whole theme.)
        labelStyle: GoogleFonts.manrope(
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: GoogleFonts.manrope(
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        tabs: const [
          Tab(height: 48, text: 'Filter'),
          Tab(height: 48, text: 'Group By'),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- filter tab

  Widget _buildFilterTab(MoboColors colors, bool isDark) {
    // Odoo's separators, kept because they are what decides whether two filters
    // widen the list or narrow it.
    final sections = <int, List<MoboSearchFilter>>{};
    for (final filter in widget.filters) {
      sections.putIfAbsent(filter.section, () => []).add(filter);
    }
    final sectionKeys = sections.keys.toList()..sort();

    // The first heading in the tab sits closer to the tabs.
    var first = true;
    double nextTop() {
      final top = first ? 16.0 : 24.0;
      first = false;
      return top;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.filters.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Center(
              child: Text(
                'No filters for this list',
                style: MoboType.body(colors.textSecondary),
              ),
            ),
          ),
        // What is on, before what could be.
        if (_activeFilters.isNotEmpty) ...[
          _SectionTitle(
            'Active Filters',
            top: nextTop(),
            color: colors.primary,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final filter in _activeFilters)
                _ActiveFilterChip(
                  label: filter.label,
                  onRemove: () => _toggle(filter.id),
                ),
            ],
          ),
        ],
        for (final key in sectionKeys) ...[
          if (widget.sectionLabels[key] != null)
            _SectionTitle(widget.sectionLabels[key]!, top: nextTop()),
          if (widget.sectionLabels[key] == null && !first)
            const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final filter in sections[key]!)
                _FilterChip(
                  label: filter.label,
                  selected: _filterIds.contains(filter.id),
                  onTap: () => _toggle(filter.id),
                ),
            ],
          ),
        ],
        if (widget.dateSectionLabel != null) ...[
          _SectionTitle(widget.dateSectionLabel!, top: nextTop()),
          Row(
            children: [
              Expanded(
                child: _DateButton(
                  label: 'Start Date',
                  value: _dateFrom,
                  onPicked: (value) => setState(() => _dateFrom = value),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _DateButton(
                  label: 'End Date',
                  value: _dateTo,
                  onPicked: (value) => setState(() => _dateTo = value),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  // ------------------------------------------------------------ group-by tab

  /// Spaced as the events app's Group By tab: 20 above the heading and below
  /// it, 16 above and below each option's text, and 10 either side of the rule
  /// under None.
  Widget _buildGroupByTab(bool isDark) {
    final divider = isDark ? Colors.grey[700] : Colors.grey[300];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          'Group by',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.grey[200] : Colors.grey[800],
          ),
        ),
        const SizedBox(height: 20),
        _GroupOption(
          title: 'None',
          description: 'Show every record in one list',
          selected: _groupBy == null,
          onTap: () => setState(() => _groupBy = null),
        ),
        // A rule under None alone: it is the absence of grouping, not one of
        // the fields to group on.
        const SizedBox(height: 10),
        Divider(height: 1, thickness: 1, color: divider),
        const SizedBox(height: 10),
        for (final option in widget.groupBys)
          _GroupOption(
            title: option.label,
            description: option.description,
            selected: _groupBy == option.field,
            onTap: () => setState(() => _groupBy = option.field),
          ),
        const SizedBox(height: 20),
      ],
    );
  }

  // ------------------------------------------------------------------ footer

  Widget _buildActions(bool isDark) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(
          height: 1,
          thickness: 1,
          color: isDark ? Colors.grey[800] : Colors.grey.shade200,
        ),
        // Two-button footer: 48 tall, 16 above and below.
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: MoboButtonRow(
            height: 48,
            radius: 12,
            secondaryLabel: 'Clear All',
            onSecondary: () {
              setState(() {
                _filterIds = {};
                _groupBy = null;
                _dateFrom = null;
                _dateTo = null;
              });
              widget.onClearAll();
              Navigator.pop(context);
            },
            primaryLabel: 'Apply',
            onPrimary: () {
              widget.onApply(
                MoboFilterResult(
                  filterIds: {..._filterIds},
                  groupBy: _groupBy,
                  dateFrom: _dateFrom,
                  dateTo: _dateTo,
                ),
              );
              Navigator.pop(context);
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

// ---------------------------------------------------------------- constants

const double _sheetInset = 16;
const Color _darkSurface = Color(0xFF1E1E1E);
const Color _ink = Color(0xFF101010);

/// The brand wash laid over white (events' `primaryTintSolid`): opaque, so a
/// chip never glows on a dark sheet.
Color _tintSolid(Color primary) =>
    Color.alphaBlend(primary.withValues(alpha: 0.08), Colors.white);

/// A heading inside the filter tab: 14px w600 grey, [top] above and 12 below.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.top = 24, this.color});

  final String text;
  final double top;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final isDark = context.mobo.isDark;
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: 12),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: color ?? (isDark ? Colors.grey[400] : Colors.grey[600]),
        ),
      ),
    );
  }
}

/// A ticked filter in the Active Filters row — a removable capsule with a
/// trailing ×. Light: pale brand box, brand @ 30% outline, brand text. Dark: a
/// deep brand box with the text lightened to stay readable.
class _ActiveFilterChip extends StatelessWidget {
  const _ActiveFilterChip({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final isDark = colors.isDark;
    final primary = colors.primary;

    final fill = isDark
        ? Color.alphaBlend(primary.withValues(alpha: 0.3), _darkSurface)
        : _tintSolid(primary);
    final outline = isDark
        ? primary.withValues(alpha: 0.6)
        : primary.withValues(alpha: 0.3);
    final text = isDark
        ? HSLColor.fromColor(primary).withLightness(0.62).toColor()
        : primary;

    return GestureDetector(
      onTap: onRemove,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: outline, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: text,
              ),
            ),
            const SizedBox(width: 6),
            HugeIcon(
              icon: HugeIcons.strokeRoundedMultiplicationSign,
              color: text,
              size: 14,
            ),
          ],
        ),
      ),
    );
  }
}

/// A selectable filter option: a rounded square (radius 8), no checkmark.
/// Picked, it is solid brand colour with white w600 text. At rest it is a pale
/// brand box with a grey outline in light mode and a neutral grey box in dark.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final isDark = colors.isDark;

    final Color fill;
    final Color outline;
    final Color text;
    if (selected) {
      fill = colors.primary;
      outline = colors.primary;
      text = Colors.white;
    } else if (isDark) {
      fill = Colors.grey[700]!;
      outline = Colors.grey[600]!;
      text = Colors.white;
    } else {
      fill = _tintSolid(colors.primary);
      outline = Colors.grey[300]!;
      text = Colors.black87;
    }

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        // 1px less than the 8×12 inset, to make room for the outline.
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 11),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: outline),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: text,
            fontSize: 13,
            fontWeight: selected || isDark ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

/// A group-by choice: a radio, a title and a line saying what it does. The
/// whole row is the target, not just the radio.
class _GroupOption extends StatelessWidget {
  const _GroupOption({
    required this.title,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String description;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = context.mobo.isDark;

    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            children: [
              _Radio(selected: selected),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The radio mark: a grey ring until picked, then brand-coloured with a centre
/// dot.
class _Radio extends StatelessWidget {
  const _Radio({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final grey = colors.isDark ? Colors.grey[400]! : Colors.grey[600]!;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeInOut,
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.primary : grey,
          width: selected ? 2 : 1.5,
        ),
      ),
      child: AnimatedScale(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeInOut,
        scale: selected ? 1 : 0,
        child: Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.primary,
          ),
        ),
      ),
    );
  }
}

/// A date-range end, shown as the picked date once there is one.
///
/// Empty it is a quiet outlined field; once a date is picked the border, icon
/// and text all turn brand colour and an × appears to clear just this end —
/// without it the only way to drop a date was Clear All, which also throws away
/// every filter and the grouping.
class _DateButton extends StatelessWidget {
  const _DateButton({
    required this.label,
    required this.value,
    required this.onPicked,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onPicked;

  Future<void> _pick(BuildContext context) async {
    final picked = await showMoboDatePicker(
      context,
      initialDate: value,
      helpText: 'Select $label',
    );
    // Null means the picker was dismissed, which must leave the range be.
    if (picked != null) onPicked(picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final isDark = colors.isDark;
    final current = value;
    final isSet = current != null;

    // The billing app's date-range field: an empty one reads like an
    // unselected option chip, a picked one like an Active Filters chip.
    final primary = colors.primary;
    final iconColor = isDark ? Colors.white70 : Colors.grey[600]!;
    final activeColor = isDark
        ? HSLColor.fromColor(primary).withLightness(0.62).toColor()
        : primary;
    final fill = !isDark
        ? _tintSolid(primary)
        : (isSet
              ? Color.alphaBlend(primary.withValues(alpha: 0.3), _darkSurface)
              : Colors.grey[700]!);
    final outline = isSet
        ? (isDark
              ? primary.withValues(alpha: 0.6)
              : primary.withValues(alpha: 0.3))
        : (isDark ? Colors.grey[600]! : Colors.grey[300]!);
    final radius = BorderRadius.circular(8);

    return Material(
      color: fill,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: outline),
      ),
      child: InkWell(
        onTap: () => _pick(context),
        borderRadius: radius,
        // A fixed height, so the field is the same size empty or filled.
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.only(left: 14, right: 6),
            child: Row(
              children: [
                HugeIcon(
                  icon: HugeIcons.strokeRoundedCalendar03,
                  size: 16,
                  color: isSet ? activeColor : iconColor,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    isSet
                        ? '${current.day}-${current.month}-${current.year}'
                        : label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: isSet ? FontWeight.w500 : FontWeight.w400,
                      color: isSet ? activeColor : iconColor,
                    ),
                  ),
                ),
                if (isSet)
                  InkResponse(
                    onTap: () => onPicked(null),
                    radius: 18,
                    child: SizedBox.square(
                      dimension: 32,
                      child: Icon(
                        Icons.clear,
                        size: 16,
                        color: isDark ? activeColor : iconColor,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
