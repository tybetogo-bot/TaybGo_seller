import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/i18n/i18n.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/widgets.dart';
import '../../data/models/order_model.dart';

class ChangeRequestHistoryCard extends StatelessWidget {
  const ChangeRequestHistoryCard({
    super.key,
    required this.requests,
    required this.isDark,
  });

  final List<OrderChangeRequestSummary> requests;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    if (requests.isEmpty) return const SizedBox.shrink();

    return AppCard(
      key: const ValueKey('change-request-history-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < requests.length; i++) ...[
            if (i > 0)
              Divider(
                height: 22.h,
                color: isDark ? DarkColors.divider : LightColors.divider,
              ),
            _ChangeRequestHistoryEntry(
              entry: requests[i],
              isDark: isDark,
            ),
          ],
        ],
      ),
    );
  }
}

class _ChangeRequestHistoryEntry extends StatelessWidget {
  const _ChangeRequestHistoryEntry({
    required this.entry,
    required this.isDark,
  });

  final OrderChangeRequestSummary entry;
  final bool isDark;

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '—';
    final local = dt.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$y-$m-$d $hh:$mm';
  }

  String _formatItems(List<OrderChangeItemSnapshot> items) {
    return items.map((item) => '${item.quantity}x ${item.name}').join(', ');
  }

  ({String label, Color color, IconData icon}) _statusBadge() {
    switch (entry.normalizedStatus) {
      case 'APPLIED':
        if (entry.appliedBySellerOverride) {
          return (
            label: 'orders.changeRequest.statusSellerOverride'.tr,
            color: AppColors.warningDark,
            icon: Icons.bolt_rounded,
          );
        }
        return (
          label: 'orders.changeRequest.statusAccepted'.tr,
          color: AppColors.success,
          icon: Icons.check_circle_outline_rounded,
        );
      case 'DECLINED':
        return (
          label: 'orders.changeRequest.statusDeclined'.tr,
          color: AppColors.error,
          icon: Icons.cancel_outlined,
        );
      case 'CANCELLED':
        return (
          label: 'orders.changeRequest.statusCancelled'.tr,
          color: AppColors.warningDark,
          icon: Icons.undo_rounded,
        );
      case 'EXPIRED':
        return (
          label: 'orders.changeRequest.statusExpired'.tr,
          color: AppColors.error,
          icon: Icons.timer_off_outlined,
        );
      case 'PAYMENT_REQUIRED':
        return (
          label: 'orders.awaitingCustomerPayment'.tr,
          color: AppColors.warningDark,
          icon: Icons.payment_rounded,
        );
      default:
        return (
          label: 'orders.awaitingCustomerApproval'.tr,
          color: AppColors.warningDark,
          icon: Icons.hourglass_top_rounded,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final badge = _statusBadge();
    final textPrimary = isDark ? DarkColors.textPrimary : LightColors.textPrimary;
    final textSecondary =
        isDark ? DarkColors.textSecondary : LightColors.textSecondary;
    final prev = entry.previousTotal;
    final prop = entry.proposedTotal;
    final delta = entry.deltaAmount;
    final signedDelta = delta == null
        ? null
        : '${delta > 0.005 ? '+' : (delta < -0.005 ? '-' : '')}€${delta.abs().toStringAsFixed(2)}';
    final eventTime = entry.appliedAt ?? entry.decidedAt ?? entry.createdAt;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8.w,
            runSpacing: 6.h,
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: badge.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(badge.icon, size: 14.w, color: badge.color),
                    SizedBox(width: 5.w),
                    Flexible(
                      child: Text(
                        badge.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.w700,
                          color: badge.color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (eventTime != null)
                Text(
                  _formatDateTime(eventTime),
                  style: TextStyle(
                    fontSize: 11.sp,
                    color: textSecondary,
                  ),
                ),
            ],
          ),
        ),
        if (prev != null && prop != null) ...[
          SizedBox(height: 8.h),
          Text(
            '€${prev.toStringAsFixed(2)} -> €${prop.toStringAsFixed(2)}'
            '${signedDelta != null ? ' ($signedDelta)' : ''}',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w700,
              color: textPrimary,
            ),
          ),
        ],
        if (entry.reason != null && entry.reason!.isNotEmpty) ...[
          SizedBox(height: 4.h),
          Text(
            '${'orders.changeReason'.tr}: ${entry.reason}',
            style: TextStyle(fontSize: 12.sp, color: textPrimary),
          ),
        ],
        if (entry.originalItems.isNotEmpty || entry.proposedItems.isNotEmpty) ...[
          SizedBox(height: 6.h),
          if (entry.originalItems.isNotEmpty)
            Text(
              '${'orders.changeRequest.originalItems'.tr}: ${_formatItems(entry.originalItems)}',
              style: TextStyle(fontSize: 11.5.sp, color: textSecondary),
            ),
          if (entry.proposedItems.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: 2.h),
              child: Text(
                '${'orders.changeRequest.proposedItems'.tr}: ${_formatItems(entry.proposedItems)}',
                style: TextStyle(
                  fontSize: 11.5.sp,
                  fontWeight: FontWeight.w600,
                  color: textPrimary,
                ),
              ),
            ),
        ],
        if (entry.decidedByName != null && entry.decidedByName!.isNotEmpty) ...[
          SizedBox(height: 4.h),
          Text(
            '${'orders.changeRequest.decidedBy'.tr}: ${entry.decidedByName}',
            style: TextStyle(fontSize: 11.5.sp, color: textSecondary),
          ),
        ],
        if (entry.customerNote != null && entry.customerNote!.isNotEmpty) ...[
          SizedBox(height: 8.h),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(10.w),
            decoration: BoxDecoration(
              color: AppColors.info.withValues(alpha: isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(10.r),
              border: Border.all(
                color: AppColors.info.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.chat_bubble_outline_rounded,
                    size: 15.w, color: AppColors.info),
                SizedBox(width: 8.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'orders.changeRequest.customerNoteLabel'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: AppColors.info,
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        entry.customerNote!,
                        style: TextStyle(fontSize: 12.5.sp, color: textPrimary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
