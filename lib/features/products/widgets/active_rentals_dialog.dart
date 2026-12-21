import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:mobo_rental/Core/services/odoo_session_manager.dart';

/// The rentals behind a product's calendar badge, in the layout of the Mobo
/// Helpdesk "Activities" popup: a centred dialog with a title and subtitle, a
/// close button, and collapsible Overdue / Today / Planned groups of cards.
///
/// Rows are confirmed rental lines for [productId] that have gone out and not
/// yet come back (`qty_delivered` above `qty_returned`) — the figure Odoo sums
/// into `qty_in_rent`. Grouped by the day they are due back.
class ActiveRentalsDialog extends StatefulWidget {
  const ActiveRentalsDialog({
    super.key,
    required this.productId,
    required this.productName,
  });

  final int productId;
  final String productName;

  @override
  State<ActiveRentalsDialog> createState() => _ActiveRentalsDialogState();
}

class _ActiveRentalsDialogState extends State<ActiveRentalsDialog> {
  static const _overdueColor = Colors.red;
  static const _todayColor = Color(0xFFB89300);
  static const _plannedColor = Color(0xFF228B22);

  final Map<String, bool> _expanded = {
    'Overdue': false,
    'Today': false,
    'Planned': false,
  };

  List<Map<String, dynamic>>? _rows;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await OdooSessionManager.callKwWithCompany({
        'model': 'sale.order.line',
        'method': 'search_read',
        'args': [
          [
            ['product_id', '=', widget.productId],
            ['is_rental', '=', true],
            ['state', '=', 'sale'],
          ],
        ],
        'kwargs': {
          'fields': [
            'order_id',
            'order_partner_id',
            'qty_delivered',
            'qty_returned',
            'return_date',
          ],
          'order': 'return_date asc',
          'limit': 100,
        },
      });
      final rows = result is List
          ? result
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .where(
                  (m) =>
                      ((m['qty_delivered'] as num?) ?? 0) >
                      ((m['qty_returned'] as num?) ?? 0),
                )
                .toList()
          : <Map<String, dynamic>>[];
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _rows = [];
        });
      }
    }
  }

  String _label(dynamic many2one) =>
      many2one is List && many2one.length > 1 ? many2one[1].toString() : '';

  /// `YYYY-MM-DD` of an Odoo datetime, or '' when there is none.
  String _day(dynamic value) =>
      value is String && value.length >= 10 ? value.substring(0, 10) : '';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rows = _rows;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final overdue = <Map<String, dynamic>>[];
    final dueToday = <Map<String, dynamic>>[];
    final planned = <Map<String, dynamic>>[];
    for (final row in rows ?? const <Map<String, dynamic>>[]) {
      final date = DateTime.tryParse(_day(row['return_date']));
      if (date == null) continue;
      final due = DateTime(date.year, date.month, date.day);
      if (due == today) {
        dueToday.add(row);
      } else if (due.isAfter(today)) {
        planned.add(row);
      } else {
        overdue.add(row);
      }
    }
    final hasRows =
        overdue.isNotEmpty || dueToday.isNotEmpty || planned.isNotEmpty;

    return Dialog(
      backgroundColor: isDark ? Colors.grey[900] : Colors.white,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: MediaQuery.of(context).size.width * 0.9,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.7,
          maxWidth: 400,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // HEADER
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Currently Rented Out',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : Colors.black87,
                          ),
                        ),
                        Text(
                          widget.productName,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  // Lifted so the X sits level with the title line, not centred
                  // against the title and subtitle together.
                  Transform.translate(
                    offset: const Offset(0, -9),
                    child: IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: HugeIcon(
                        icon: HugeIcons.strokeRoundedCancel01,
                        size: 22,
                        color: isDark ? Colors.white70 : Colors.black54,
                      ),
                      style: IconButton.styleFrom(
                        padding: const EdgeInsets.all(8),
                        minimumSize: const Size(40, 40),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: rows == null
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Center(
                        child: LoadingAnimationWidget.fourRotatingDots(
                          color: Theme.of(context).primaryColor,
                          size: 30,
                        ),
                      ),
                    )
                  : hasRows
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _section('Overdue', overdue, isDark, _overdueColor),
                          _section('Today', dueToday, isDark, _todayColor),
                          _section('Planned', planned, isDark, _plannedColor),
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HugeIcon(
                            icon: HugeIcons.strokeRoundedCalendar03,
                            size: 48,
                            color: Theme.of(context).primaryColor,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _failed
                                ? 'Could not load the rentals'
                                : 'No rentals are out',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? Colors.grey[400]
                                  : Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(
    String title,
    List<Map<String, dynamic>> list,
    bool isDark,
    Color color,
  ) {
    if (list.isEmpty) return const SizedBox.shrink();
    final expanded = _expanded[title] ?? false;

    // The helpdesk list group: a bordered 12px card, its heading in the
    // group's colour with a count beneath and a chevron, cards below when open.
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.grey[900] : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded[title] = !expanded),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${list.length} ${list.length != 1 ? 'rentals' : 'rental'}',
                          style: TextStyle(
                            fontSize: 14,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            // The grey rule under the group heading, edge to edge, as in the
            // events dashboard's group cards.
            Divider(
              height: 1,
              thickness: 1,
              color: isDark ? Colors.grey[700] : Colors.grey.shade200,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
              child: Column(
                children: [for (final row in list) _tile(row, isDark)],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tile(Map<String, dynamic> row, bool isDark) {
    final primary = Theme.of(context).primaryColor;
    final out =
        ((row['qty_delivered'] as num?) ?? 0) -
        ((row['qty_returned'] as num?) ?? 0);
    final outText = out % 1 == 0 ? out.toInt().toString() : out.toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            isDark ? Colors.grey[800]! : Colors.grey.shade50,
            isDark ? Colors.grey[900]! : Colors.white,
          ],
        ),
        border: Border.all(
          color: isDark ? Colors.grey[700]! : Colors.grey[200]!,
          width: 0.5,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF000000).withValues(alpha: 0.05),
            offset: const Offset(0, 6),
            blurRadius: 16,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: isDark ? Colors.grey[700] : Colors.grey[200],
                  borderRadius: BorderRadius.circular(12),
                ),
                // The Mobo calendar glyph (HugeIcons Calendar03), as the events
                // app draws it, in place of the Material one.
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: HugeIcon(
                    icon: HugeIcons.strokeRoundedCalendar03,
                    size: 24,
                    color: isDark ? Colors.grey[400]! : Colors.grey[500]!,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _label(row['order_id']),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : Colors.black87,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _label(row['order_partner_id']),
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Due back ${_day(row['return_date'])}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Status-style pill at the right, like the order cards' badge:
              // 12% tint, fully rounded, 11px w600 in the brand colour.
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Text(
                  '$outText out',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: primary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
