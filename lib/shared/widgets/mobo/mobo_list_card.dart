import 'package:flutter/material.dart';

import '../../design/mobo_tokens.dart';
import 'mobo_status_badge.dart';

/// The standard record card in a list.
///
/// ```
/// ┌──────────────────────────────────────────────┐
/// │ Title                         ┌───────────┐  │
/// │ Secondary line                │  status   │  │
/// │ Date                          └───────────┘  │
/// │                                              │
/// │ Meta line                          $ 123.00  │
/// └──────────────────────────────────────────────┘
/// ```
///
/// The whole card is one tap target. Pass [statusColor] on to the detail
/// screen so the two always agree about what colour a status is.
class MoboListCard extends StatelessWidget {
  const MoboListCard({
    super.key,
    required this.title,
    this.secondaryLine,
    this.date,
    this.statusLabel,
    this.statusColor = MoboStatusColors.grey,
    this.metaLabel,
    this.amount,
    this.onTap,
  });

  final String title;
  final String? secondaryLine;
  final String? date;

  final String? statusLabel;
  final Color statusColor;

  /// Bottom-left meta line.
  final String? metaLabel;

  /// Bottom-right amount, already formatted by the caller.
  final String? amount;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.mobo;
    final hasBottomRow = metaLabel != null || amount != null;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: MoboSpacing.listGap),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: colors.isDark
              ? Colors.white.withValues(alpha: 0.11)
              : Colors.white,
          borderRadius: BorderRadius.circular(MoboRadius.card),
          boxShadow: MoboShadows.soft,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: MoboType.body(
                          colors.isDark ? Colors.white : colors.primary,
                        ).copyWith(fontWeight: FontWeight.w600),
                      ),
                      if (secondaryLine != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            secondaryLine!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: MoboType.meta(Colors.grey.shade500),
                          ),
                        ),
                      if (date != null)
                        Padding(
                          padding: EdgeInsets.only(
                            top: secondaryLine == null ? 4 : 2,
                          ),
                          child: Text(
                            date!,
                            style: MoboType.meta(Colors.grey.shade500),
                          ),
                        ),
                    ],
                  ),
                ),
                if (statusLabel != null) ...[
                  const SizedBox(width: 12),
                  MoboStatusBadge(label: statusLabel!, color: statusColor),
                ],
              ],
            ),
            if (hasBottomRow) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Text(
                      metaLabel ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoboType.meta(Colors.grey.shade500),
                    ),
                  ),
                  if (amount != null)
                    Text(
                      amount!,
                      style: MoboType.body(
                        colors.textPrimary,
                      ).copyWith(fontWeight: FontWeight.w700),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
