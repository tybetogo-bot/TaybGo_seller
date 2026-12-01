import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/i18n/i18n.dart';
import '../../../../core/theme/theme.dart';
import '../../application/menu_notifier.dart';
import '../../data/models/menu_item_model.dart';
import 'stock_editor_sheet.dart';

/// Compact 2+ column grid tile tailored for dense General Market catalogs.
class CompactMenuGridTile extends ConsumerWidget {
  const CompactMenuGridTile({
    super.key,
    required this.item,
    required this.isGeneralMarket,
    required this.lowStockThreshold,
    required this.onTap,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.onSelectionToggle,
    this.onLongPress,
  });

  final MenuItemModel item;
  final bool isGeneralMarket;
  final int lowStockThreshold;
  final VoidCallback onTap;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback? onSelectionToggle;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final showStockControls = isGeneralMarket || item.stockQuantity != null;
    final stockBadge = showStockControls
        ? resolveStockBadgeStyle(
            item,
            isDark: isDark,
            primaryColor: primaryColor,
            lowStockThreshold: lowStockThreshold,
          )
        : null;

    final borderColor = isSelectionMode && isSelected
        ? primaryColor
        : item.isAvailable
        ? (isDark ? DarkColors.border : LightColors.border)
        : AppColors.warning.withValues(alpha: 0.4);

    return Material(
      color: isDark ? DarkColors.surface : LightColors.surface,
      borderRadius: BorderRadius.circular(14.r),
      child: InkWell(
        onTap: isSelectionMode ? onSelectionToggle : onTap,
        onLongPress: isSelectionMode ? onSelectionToggle : onLongPress,
        borderRadius: BorderRadius.circular(14.r),
        child: Container(
          padding: EdgeInsets.all(8.w),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14.r),
            color: isSelectionMode && isSelected
                ? primaryColor.withValues(alpha: isDark ? 0.14 : 0.06)
                : Colors.transparent,
            border: Border.all(
              color: borderColor,
              width: isSelectionMode && isSelected ? 1.5 : 0.7,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 84.h,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10.r),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Container(
                        color: isDark
                            ? DarkColors.background
                            : LightColors.background,
                        child:
                            item.imageUrl != null && item.imageUrl!.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: item.imageUrl!,
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => Icon(
                                  isGeneralMarket
                                      ? Icons.inventory_2_outlined
                                      : Icons.restaurant,
                                  color: isDark
                                      ? DarkColors.textSecondary
                                      : LightColors.textSecondary,
                                  size: 26.w,
                                ),
                              )
                            : Icon(
                                isGeneralMarket
                                    ? Icons.inventory_2_outlined
                                    : Icons.restaurant,
                                color: isDark
                                    ? DarkColors.textSecondary
                                    : LightColors.textSecondary,
                                size: 26.w,
                              ),
                      ),
                      if (!item.isAvailable)
                        Container(
                          color: Colors.black.withValues(alpha: 0.45),
                          child: Center(
                            child: Icon(
                              Icons.block_rounded,
                              color: Colors.white,
                              size: 22.w,
                            ),
                          ),
                        ),
                      if (stockBadge != null)
                        Positioned(
                          top: 6.h,
                          left: 6.w,
                          right: isSelectionMode ? 32.w : 6.w,
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: 6.w,
                                vertical: 3.h,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    (isDark
                                            ? DarkColors.surface
                                            : Colors.white)
                                        .withValues(alpha: 0.92),
                                borderRadius: BorderRadius.circular(999.r),
                                border: Border.all(
                                  color: stockBadge.borderColor,
                                  width: 0.7,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    stockBadge.icon,
                                    size: 11.w,
                                    color: stockBadge.color,
                                  ),
                                  SizedBox(width: 3.w),
                                  Flexible(
                                    child: Text(
                                      stockBadge.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 9.5.sp,
                                        fontWeight: FontWeight.w700,
                                        color: stockBadge.color,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (isSelectionMode)
                        Positioned(
                          top: 6.h,
                          right: 6.w,
                          child: Container(
                            width: 22.w,
                            height: 22.w,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? primaryColor
                                  : Colors.black.withValues(alpha: 0.45),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            child: isSelected
                                ? Icon(
                                    Icons.check_rounded,
                                    color: Colors.white,
                                    size: 14.w,
                                  )
                                : null,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              SizedBox(height: 8.h),
              Text(
                item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: item.isAvailable
                      ? (isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary)
                      : (isDark
                            ? DarkColors.textTertiary
                            : LightColors.textTertiary),
                ),
              ),
              SizedBox(height: 4.h),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '€${item.price.toStringAsFixed(2)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        color: item.isAvailable
                            ? primaryColor
                            : primaryColor.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  if (item.preparationTime > 0)
                    Text(
                      '${item.preparationTime}m',
                      style: TextStyle(
                        fontSize: 10.5.sp,
                        color: isDark
                            ? DarkColors.textTertiary
                            : LightColors.textTertiary,
                      ),
                    ),
                ],
              ),
              if (item.isAvailable &&
                  item.stockQuantity != null &&
                  item.stockQuantity! <= 0) ...[
                SizedBox(height: 4.h),
                Container(
                  key: ValueKey('grid-zero-stock-available-${item.id}'),
                  padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4.r),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    'menu.zeroStockStillAvailable'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.sp,
                      fontWeight: FontWeight.w700,
                      color: AppColors.error,
                    ),
                  ),
                ),
              ],
              const Spacer(),
              if (showStockControls && !isSelectionMode)
                Container(
                  height: 32.h,
                  decoration: BoxDecoration(
                    color: isDark
                        ? DarkColors.background
                        : LightColors.background,
                    borderRadius: BorderRadius.circular(9.r),
                    border: Border.all(
                      color: (isDark ? DarkColors.border : LightColors.border)
                          .withValues(alpha: 0.8),
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed:
                            (item.stockQuantity == null ||
                                item.stockQuantity! <= 0)
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                ref
                                    .read(menuProvider.notifier)
                                    .stepItemStock(item.id, -1);
                              },
                        icon: Icon(Icons.remove_rounded, size: 15.w),
                      ),
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => showStockEditorSheet(context, ref, item),
                          child: Center(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 110),
                              child: Text(
                                item.stockQuantity == null
                                    ? '∞'
                                    : '${item.stockQuantity}',
                                key: ValueKey(item.stockQuantity),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5.sp,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                  color: item.stockQuantity == null
                                      ? (isDark
                                            ? DarkColors.textSecondary
                                            : LightColors.textSecondary)
                                      : (item.isOutOfStock
                                            ? AppColors.error
                                            : (isDark
                                                  ? DarkColors.textPrimary
                                                  : LightColors.textPrimary)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          ref
                              .read(menuProvider.notifier)
                              .stepItemStock(item.id, 1);
                        },
                        icon: Icon(Icons.add_rounded, size: 15.w),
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
