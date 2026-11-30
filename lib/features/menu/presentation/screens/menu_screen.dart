import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../restaurant/application/restaurant_state.dart';
import '../../../restaurant/data/models/restaurant_model.dart';
import '../../../tour/utils/tour_keys.dart';
import '../../application/menu_notifier.dart';
import '../widgets/swipeable_menu_item_card.dart';

/// Menu / Catalog management screen - connected to API
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final initialQuery = ref.read(menuProvider).searchQuery;
    if (initialQuery.isNotEmpty) {
      _searchController.text = initialQuery;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(translationsLoadedProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final menuState = ref.watch(menuProvider);
    final categories = menuState.categories;
    final items = menuState.filteredItems;
    final selectedRestaurant = ref.watch(selectedRestaurantProvider);
    final isGeneralMarket = selectedRestaurant?.isGeneralMarket == true;

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      appBar: AppBar(
        title: Text(
          isGeneralMarket ? 'menu.catalogTitle'.tr : 'menu.title'.tr,
        ),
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
            tooltip: isGeneralMarket ? 'menu.addProduct'.tr : 'menu.addItem'.tr,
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
                Padding(
                  padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 10.h),
                  child: TextField(
                    key: const Key('menu-search-input'),
                    controller: _searchController,
                    onChanged: (value) {
                      ref.read(menuProvider.notifier).setSearchQuery(value);
                    },
                    decoration: InputDecoration(
                      hintText: 'menu.searchHint'.tr,
                      hintStyle: TextStyle(
                        fontSize: 13.5.sp,
                        color: isDark
                            ? DarkColors.textTertiary
                            : LightColors.textTertiary,
                      ),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        size: 20.w,
                        color: isDark
                            ? DarkColors.textSecondary
                            : LightColors.textSecondary,
                      ),
                      suffixIcon: (_searchController.text.isNotEmpty ||
                              menuState.searchQuery.isNotEmpty)
                          ? IconButton(
                              icon: Icon(
                                Icons.clear_rounded,
                                size: 18.w,
                                color: isDark
                                    ? DarkColors.textSecondary
                                    : LightColors.textSecondary,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                ref
                                    .read(menuProvider.notifier)
                                    .setSearchQuery('');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor:
                          isDark ? DarkColors.surface : LightColors.surface,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: 14.w,
                        vertical: 10.h,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide(
                          color: isDark
                              ? DarkColors.border.withValues(alpha: 0.6)
                              : LightColors.border.withValues(alpha: 0.7),
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12.r),
                        borderSide: BorderSide(color: primaryColor, width: 1.4),
                      ),
                    ),
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                    ),
                  ),
                ),
                if (isGeneralMarket && menuState.items.isNotEmpty) ...[
                  SizedBox(
                    height: 36.h,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: 16.w),
                      child: Row(
                        children: [
                          _StockFilterPill(
                            label:
                                '${'menu.stockAll'.tr} (${menuState.items.length})',
                            isSelected:
                                menuState.stockFilter == MenuStockFilter.all,
                            accentColor: primaryColor,
                            isDark: isDark,
                            onTap: () => ref
                                .read(menuProvider.notifier)
                                .setStockFilter(MenuStockFilter.all),
                          ),
                          SizedBox(width: 8.w),
                          _StockFilterPill(
                            label:
                                '${'menu.stockOutOfStockShort'.tr} (${menuState.outOfStockCount})',
                            isSelected:
                                menuState.stockFilter ==
                                MenuStockFilter.outOfStock,
                            accentColor: AppColors.error,
                            highlightBorder: menuState.outOfStockCount > 0,
                            isDark: isDark,
                            onTap: () => ref
                                .read(menuProvider.notifier)
                                .setStockFilter(MenuStockFilter.outOfStock),
                          ),
                          SizedBox(width: 8.w),
                          _StockFilterPill(
                            label:
                                '${'menu.stockLowStock'.tr} (${menuState.lowStockCount})',
                            isSelected:
                                menuState.stockFilter ==
                                MenuStockFilter.lowStock,
                            accentColor: AppColors.warningDark,
                            highlightBorder: menuState.lowStockCount > 0,
                            isDark: isDark,
                            onTap: () => ref
                                .read(menuProvider.notifier)
                                .setStockFilter(MenuStockFilter.lowStock),
                          ),
                          SizedBox(width: 8.w),
                          _StockFilterPill(
                            label:
                                '${'menu.stockInStock'.tr} (${menuState.inStockCount})',
                            isSelected:
                                menuState.stockFilter ==
                                MenuStockFilter.inStock,
                            accentColor: AppColors.success,
                            isDark: isDark,
                            onTap: () => ref
                                .read(menuProvider.notifier)
                                .setStockFilter(MenuStockFilter.inStock),
                          ),
                          SizedBox(width: 8.w),
                          _StockFilterPill(
                            label:
                                '${'menu.stockUnlimited'.tr} (${menuState.untrackedCount})',
                            isSelected:
                                menuState.stockFilter ==
                                MenuStockFilter.untracked,
                            accentColor: primaryColor,
                            isDark: isDark,
                            onTap: () => ref
                                .read(menuProvider.notifier)
                                .setStockFilter(MenuStockFilter.untracked),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 10.h),
                ],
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
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24.w),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          isGeneralMarket
                              ? Icons.inventory_2_outlined
                              : Icons.restaurant_menu_outlined,
                          size: 64.w,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                        SizedBox(height: 16.h),
                        Text(
                          menuState.items.isNotEmpty
                              ? 'orders.noSearchResults'.tr
                              : 'menu.noItems'.tr,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? DarkColors.textPrimary
                                : LightColors.textPrimary,
                          ),
                        ),
                        SizedBox(height: 10.h),
                        if (menuState.items.isNotEmpty &&
                            menuState.hasActiveFilters)
                          OutlinedButton.icon(
                            onPressed: () {
                              _searchController.clear();
                              ref.read(menuProvider.notifier).clearFilters();
                            },
                            icon: const Icon(Icons.filter_alt_off_outlined),
                            label: Text('menu.clearFilters'.tr),
                          )
                        else
                          Text(
                            'Tap + to add your first item',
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

class _StockFilterPill extends StatelessWidget {
  const _StockFilterPill({
    required this.label,
    required this.isSelected,
    required this.accentColor,
    required this.isDark,
    required this.onTap,
    this.highlightBorder = false,
  });

  final String label;
  final bool isSelected;
  final Color accentColor;
  final bool isDark;
  final VoidCallback onTap;
  final bool highlightBorder;

  @override
  Widget build(BuildContext context) {
    final borderColor = isSelected
        ? accentColor
        : (highlightBorder
              ? accentColor.withValues(alpha: 0.45)
              : (isDark ? DarkColors.border : LightColors.border));
    final backgroundColor = isSelected
        ? accentColor
        : (highlightBorder
              ? accentColor.withValues(alpha: isDark ? 0.12 : 0.06)
              : (isDark ? DarkColors.surface : LightColors.surface));
    final foregroundColor = isSelected
        ? Colors.white
        : (highlightBorder
              ? accentColor
              : (isDark ? DarkColors.textSecondary : LightColors.textSecondary));

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 7.h),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(999.r),
          border: Border.all(color: borderColor),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.sp,
              fontWeight: isSelected || highlightBorder
                  ? FontWeight.w600
                  : FontWeight.w500,
              color: foregroundColor,
            ),
          ),
        ),
      ),
    );
  }
}

