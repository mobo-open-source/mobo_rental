import 'package:flutter/material.dart';

import '../../design/mobo_tokens.dart';

/// The header of a list screen: a search field, a separate filter button, and
/// a summary row underneath.
///
/// The field and the button are deliberately separate widgets — a filter icon
/// tucked inside the field makes the search box look unusable, when the field
/// is for typing and the button is for tapping.
///
/// [leading] and [trailing] are slots rather than things this bar builds, so a
/// screen keeps its own badge and pagination and no second, competing chip
/// style appears. Supply neither and the summary row is skipped entirely,
/// rather than leaving a blank strip on screens that keep those in the body.
///
/// Mount it as `AppBar.bottom` with `toolbarHeight: 0` when the screen already
/// sits under a parent title bar.
class MoboSearchFilterBar extends StatefulWidget {
  const MoboSearchFilterBar({
    super.key,
    required this.title,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onFilterTap,
    this.isLoading = false,
    this.leading,
    this.trailing,
  });

  /// Completes the unfocused hint: `Search by <title>`.
  final String title;

  final TextEditingController? controller;

  /// Supply one to drive focus from the screen — an "open with the search
  /// focused" entry point, for instance. Otherwise the bar owns its own.
  final FocusNode? focusNode;

  final ValueChanged<String>? onChanged;

  /// Null disables the filter button, which is always rendered so the bar
  /// keeps its shape.
  final VoidCallback? onFilterTap;

  final bool isLoading;

  /// Summary row, left side — typically the active-filters badge and the
  /// group-by pill.
  final Widget? leading;

  /// Summary row, right side — typically pagination.
  final Widget? trailing;

  @override
  State<MoboSearchFilterBar> createState() => _MoboSearchFilterBarState();
}

class _MoboSearchFilterBarState extends State<MoboSearchFilterBar> {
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

  void _onFocusChanged() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final hasSummary = widget.leading != null || widget.trailing != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(child: _buildSearchField(colors)),
              const SizedBox(width: 10),
              _buildFilterButton(colors),
            ],
          ),
        ),
        if (hasSummary)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                // Never overflows on a narrow phone, and still lets the two
                // sides sit at opposite ends on a wide one.
                constraints: BoxConstraints(
                  minWidth: MediaQuery.sizeOf(context).width - 32,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    widget.leading ?? const SizedBox.shrink(),
                    widget.trailing ?? const SizedBox.shrink(),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSearchField(MoboColors colors) {
    return Container(
      height: MoboSpacing.fieldMinHeight,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(MoboRadius.field),
        boxShadow: MoboShadows.search,
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        onChanged: widget.onChanged,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        style: TextStyle(
          color: colors.isDark ? Colors.white : const Color(0xFF1E1E1E),
          fontWeight: FontWeight.w400,
          fontSize: 15,
          letterSpacing: 0,
        ),
        decoration: InputDecoration(
          isCollapsed: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 14,
          ),
          // The hint is a prompt, not a label: once the field has focus the
          // user knows what it is for, and the words are in the way.
          hintText: _focusNode.hasFocus ? '' : 'Search by ${widget.title}',
          hintStyle: TextStyle(
            color: colors.isDark ? Colors.grey[400]! : Colors.grey[600]!,
            fontWeight: FontWeight.w400,
            fontSize: 15,
            letterSpacing: 0,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 14, right: 8),
            child: Icon(
              Icons.search,
              size: 22,
              color: colors.isDark ? Colors.grey[400]! : Colors.grey[600]!,
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 0,
            minHeight: 0,
          ),
          suffixIcon: widget.isLoading
              ? Padding(
                  padding: const EdgeInsets.all(14),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.primary,
                    ),
                  ),
                )
              : null,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }

  Widget _buildFilterButton(MoboColors colors) {
    return Container(
      width: MoboSpacing.iconButton,
      height: MoboSpacing.iconButton,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(MoboRadius.field),
        boxShadow: MoboShadows.search,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onFilterTap,
          borderRadius: BorderRadius.circular(MoboRadius.field),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          // Material's outlined filter funnel.
          //
          // Centred explicitly so the icon sits in the middle of the button
          // rather than pinned to a corner by its tight constraints.
          child: Center(
            // Exactly the events app's filter icon: Material's outlined funnel,
            // 22px.
            child: Icon(
              Icons.filter_alt_outlined,
              size: 22,
              color: colors.isDark ? Colors.white70 : const Color(0xFF5F5F5F),
            ),
          ),
        ),
      ),
    );
  }
}

/// How many filters the user has ticked.
///
/// Count what was ticked, not the length of the generated query — one filter
/// can contribute several clauses.
class MoboActiveFiltersBadge extends StatelessWidget {
  const MoboActiveFiltersBadge({
    super.key,
    required this.count,
    this.hasGroupBy = false,
  });

  final int count;

  /// "No filters applied" beside a group-by pill reads as a contradiction, so
  /// the empty state is suppressed when the list is grouped.
  final bool hasGroupBy;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;

    if (count <= 0) {
      if (hasGroupBy) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          'No filters applied',
          style: MoboType.meta(
            Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7),
          ).copyWith(fontWeight: FontWeight.w500),
        ),
      );
    }

    final fill = colors.isDark ? Colors.white70 : Colors.black;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(MoboRadius.pill),
      ),
      child: Text(
        '$count Active',
        style: MoboType.meta(
          colors.isDark ? Colors.black : Colors.white,
        ).copyWith(fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// The only on-screen proof that the list is grouped.
class MoboGroupByPill extends StatelessWidget {
  const MoboGroupByPill({super.key, required this.label});

  /// The grouped field's own label.
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final fill = colors.isDark ? Colors.white70 : Colors.black;
    final onFill = colors.isDark ? Colors.black : Colors.white;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: fill,
        // Sits next to the active-filters badge, so it takes the same shape.
        borderRadius: BorderRadius.circular(MoboRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.layers, size: 14, color: onFill),
          const SizedBox(width: 4),
          Text(
            label,
            style: MoboType.meta(onFill).copyWith(fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
