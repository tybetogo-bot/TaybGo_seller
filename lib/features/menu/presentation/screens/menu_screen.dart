import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../restaurant/application/restaurant_state.dart';
import '../../../tour/utils/tour_keys.dart';
import '../../application/menu_notifier.dart';
import '../widgets/swipeable_menu_item_card.dart';

/// Menu management screen - connected to API
class MenuScreen extends ConsumerWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(translationsLoadedProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final menuState = ref.watch(menuProvider);
    final categories = menuState.categories;
    final items = menuState.filteredItems;
    ref.watch(selectedRestaurantProvider);

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      appBar: AppBar(
        title: Text('menu.title'.tr),
        centerTitle: true,
        backgroundColor:
            isDark ? DarkColors.background : LightColors.background,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.folder_outlined),
            onPressed: () => context.push(Routes.categories),
            tooltip: 'menu.categories'.tr,
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => context.push(Routes.addMenuItem),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.maxWideContentWidth,
          ),
          child: RefreshIndicator(
            onRefresh: () async {
              final restaurant = ref.read(selectedRestaurantProvider);
              if (restaurant != null) {
                await ref
                    .read(restaurantProvider.notifier)
                    .fetchRestaurantById(restaurant.id);
              }
              await ref.read(menuProvider.notifier).refresh();
            },
            child: Column(
              children: [
            // Category filter
            if (categories.isNotEmpty) ...[
              SizedBox(
                key: TourKeys.menuCategoriesKey,
                height: 44.h,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  itemCount: categories.length + 1, // +1 for "All" option
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      // "All" category
                      final isSelected = menuState.selectedCategoryId == null;
                      return Padding(
                        padding: EdgeInsets.only(right: 8.w),
                        child: GestureDetector(
                          onTap: () {
                            ref.read(menuProvider.notifier).selectCategory(null);
                          },
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 16.w,
                              vertical: 8.h,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? primaryColor
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(20.r),
                              border: isSelected
                                  ? null
                                  : Border.all(
                                      color: isDark
                                          ? DarkColors.border
                                          : LightColors.border,
                                    ),
                            ),
                            child: Text(
                              'menuCategories.all'.tr,
                              style: TextStyle(
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w500,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark
                                        ? DarkColors.textSecondary
                                        : LightColors.textSecondary),
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    final category = categories[index - 1];
                    final isSelected = menuState.selectedCategoryId == category.id;
                    final itemCount = menuState.getItemCountForCategory(category.id);

                    return Padding(
                      padding: EdgeInsets.only(right: 8.w),
                      child: GestureDetector(
                        onTap: () {
                          ref.read(menuProvider.notifier).selectCategory(category.id);
                        },
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 8.h,
                          ),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? primaryColor
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(20.r),
                            border: isSelected
                                ? null
                                : Border.all(
                                    color: isDark
                                        ? DarkColors.border
                                        : LightColors.border,
                                  ),
                          ),
                          child: Text(
                            '${category.name} ($itemCount)',
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : (isDark
                                      ? DarkColors.textSecondary
                                      : LightColors.textSecondary),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SizedBox(height: 12.h),
            ],

            // Public menu share card (hidden)
            // if (selectedRestaurant != null) ...[
            //   Padding(
            //     padding: EdgeInsets.symmetric(horizontal: 16.w),
            //     child: PublicMenuShareCard(restaurantId: selectedRestaurant.id),
            //   ),
            //   SizedBox(height: 12.h),
            // ],

            // Loading state
            if (menuState.isLoading && items.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const CircularProgressIndicator(),
                      SizedBox(height: 16.h),
                      Text(
                        'common.loading'.tr,
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            // Error state
            else if (menuState.error != null && items.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 64.w,
                        color: AppColors.error,
                      ),
                      SizedBox(height: 16.h),
                      Text(
                        menuState.error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: AppColors.error,
                        ),
                      ),
                      SizedBox(height: 16.h),
                      ElevatedButton(
                        onPressed: () {
                          ref.read(menuProvider.notifier).refresh();
                        },
                        child: Text('common.retry'.tr),
                      ),
                    ],
                  ),
                ),
              )
            // Empty state
            else if (items.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.restaurant_menu_outlined,
                        size: 64.w,
                        color: isDark
                            ? DarkColors.textSecondary
                            : LightColors.textSecondary,
                      ),
                      SizedBox(height: 16.h),
                      Text(
                        'menu.noItems'.tr,
                        style: TextStyle(
                          fontSize: 16.sp,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? DarkColors.textPrimary
                              : LightColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 8.h),
                      Text(
                        'Tap + to add your first menu item',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14.sp,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            // Menu items list
            else
              Expanded(
                child: ResponsiveListGrid(
                  key: TourKeys.menuItemsListKey,
                  padding: EdgeInsets.symmetric(horizontal: 16.w),
                  minItemWidth: 380,
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return SwipeableMenuItemCard(
                      key: index == 0 ? TourKeys.firstMenuItemKey : ValueKey(item.id),
                      item: item,
                      onTap: () => context.push(Routes.menuItemPath(item.id)),
                    );
                  },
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

