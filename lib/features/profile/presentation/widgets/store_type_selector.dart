import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../core/i18n/i18n.dart';
import '../../../../core/theme/theme.dart';

/// Visual 2-card selector for switching between Restaurant and General Market.
class StoreTypeSelector extends StatelessWidget {
  const StoreTypeSelector({
    super.key,
    required this.value,
    required this.isDark,
    required this.onChanged,
  });

  final String value;
  final bool isDark;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final normalized = value.trim().toUpperCase() == 'GENERAL_MARKET'
        ? 'GENERAL_MARKET'
        : 'RESTAURANT';
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'store.storeType'.tr,
          style: TextStyle(
            fontSize: 13.sp,
            fontWeight: FontWeight.w600,
            color:
                isDark ? DarkColors.textSecondary : LightColors.textSecondary,
          ),
        ),
        SizedBox(height: 8.h),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _StoreTypeCard(
                  key: const ValueKey('store-type-card-RESTAURANT'),
                  icon: Icons.restaurant_rounded,
                  title: 'store.typeRestaurant'.tr,
                  description: 'store.restaurantDesc'.tr,
                  isSelected: normalized == 'RESTAURANT',
                  isDark: isDark,
                  primaryColor: primaryColor,
                  onTap: () => onChanged('RESTAURANT'),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: _StoreTypeCard(
                  key: const ValueKey('store-type-card-GENERAL_MARKET'),
                  icon: Icons.local_grocery_store_rounded,
                  title: 'store.typeGeneralMarket'.tr,
                  description: 'store.generalMarketDesc'.tr,
                  isSelected: normalized == 'GENERAL_MARKET',
                  isDark: isDark,
                  primaryColor: primaryColor,
                  onTap: () => onChanged('GENERAL_MARKET'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StoreTypeCard extends StatelessWidget {
  const _StoreTypeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.isSelected,
    required this.isDark,
    required this.primaryColor,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final bool isSelected;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final background = isSelected
        ? primaryColor.withValues(alpha: isDark ? 0.16 : 0.08)
        : (isDark ? DarkColors.background : LightColors.background);
    final border = isSelected
        ? primaryColor
        : (isDark ? DarkColors.border : LightColors.border);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14.r),
        child: Container(
          padding: EdgeInsets.all(12.w),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(14.r),
            border: Border.all(color: border, width: isSelected ? 1.5 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(7.w),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? primaryColor.withValues(alpha: 0.16)
                          : (isDark
                                ? DarkColors.surface
                                : LightColors.surface),
                      borderRadius: BorderRadius.circular(9.r),
                    ),
                    child: Icon(
                      icon,
                      size: 18.w,
                      color: isSelected
                          ? primaryColor
                          : (isDark
                                ? DarkColors.textSecondary
                                : LightColors.textSecondary),
                    ),
                  ),
                  const Spacer(),
                  if (isSelected)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 18.w,
                      color: primaryColor,
                    )
                  else
                    Icon(
                      Icons.radio_button_unchecked_rounded,
                      size: 18.w,
                      color: isDark
                          ? DarkColors.textTertiary
                          : LightColors.textTertiary,
                    ),
                ],
              ),
              SizedBox(height: 10.h),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w700,
                  color: isSelected
                      ? primaryColor
                      : (isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary),
                ),
              ),
              SizedBox(height: 4.h),
              Text(
                description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.sp,
                  height: 1.3,
                  color: isDark
                      ? DarkColors.textSecondary
                      : LightColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
