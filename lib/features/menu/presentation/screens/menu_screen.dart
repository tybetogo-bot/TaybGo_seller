import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../application/general_market_prefs.dart';
import '../../application/menu_notifier.dart';
import '../widgets/compact_menu_grid_tile.dart';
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

  Future<void> _runBulkAction(BulkStockAction action, {int? value}) async {
    final result = await ref
        .read(menuProvider.notifier)
        .bulkAdjustStock(action: action, value: value);
    if (!mounted) return;
    if (result.succeeded == 0 && result.failed == 0) return;

    final message = result.failed == 0
        ? 'menu.bulkUpdatedSuccess'.trParams({'count': '${result.succeeded}'})
        : 'menu.bulkUpdatedPartial'.trParams({
            'done': '${result.succeeded}',
            'total': '${result.succeeded + result.failed}',
            'failed': '${result.failed}',
          });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: result.failed == 0
            ? AppColors.success
            : AppColors.warningDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openBulkCustomDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final quantityController = TextEditingController(text: '10');
    var addMode = true;
    String? errorText;

    final outcome = await showDialog<({BulkStockAction action, int quantity})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('menu.bulkCustomTitle'.tr),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8.w,
                runSpacing: 6.h,
                children: [
                  ChoiceChip(
                    label: Text('menu.bulkCustomAddMode'.tr),
                    selected: addMode,
                    onSelected: (_) => setDialogState(() => addMode = true),
                  ),
                  ChoiceChip(
                    label: Text('menu.bulkCustomSetMode'.tr),
                    selected: !addMode,
                    onSelected: (_) => setDialogState(() => addMode = false),
                  ),
                ],
              ),
              SizedBox(height: 14.h),
              TextField(
                controller: quantityController,
                keyboardType: TextInputType.number,
                autofocus: true,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'menu.stockQuantity'.tr,
                  errorText: errorText,
                  filled: true,
                  fillColor: isDark
                      ? DarkColors.background
                      : LightColors.background,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10.r),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text('common.cancel'.tr),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: primaryColor),
              onPressed: () {
                final parsed = int.tryParse(quantityController.text.trim());
                if (parsed == null || parsed < 0) {
                  setDialogState(
                    () => errorText = 'validation.invalidQuantity'.tr,
                  );
                  return;
                }
                Navigator.of(dialogContext).pop((
                  action: addMode
                      ? BulkStockAction.addDelta
                      : BulkStockAction.setExact,
                  quantity: parsed,
                ));
              },
              child: Text('menu.bulkApply'.tr),
            ),
          ],
        ),
      ),
    );
    quantityController.dispose();

    if (outcome != null && mounted) {
      await _runBulkAction(outcome.action, value: outcome.quantity);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(translationsLoadedProvider);
    ref.listen<String?>(selectedRestaurantIdProvider, (prev, next) {
      if (prev != next) {
        _searchController.clear();
      }
    });
    ref.listen<String>(menuProvider.select((s) => s.searchQuery), (prev, next) {
      if (next.isEmpty && _searchController.text.isNotEmpty) {
        _searchController.clear();
      }
    });
    ref.listen<int>(
      menuProvider.select((s) => s.stockSyncErrorVersion),
      (prev, next) {
        if (prev == next) return;
        final err = ref.read(menuProvider).stockSyncError;
        if (err == null || err.isEmpty || !mounted) return;
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(err),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        ref.read(menuProvider.notifier).clearStockSyncError();
      },
    );

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final menuState = ref.watch(menuProvider);
    final gmPrefs = ref.watch(generalMarketPrefsProvider);
    final viewMode = gmPrefs.catalogViewMode;
    final categories = menuState.categories;
    final items = menuState.filteredItems;
    final selectedRestaurant = ref.watch(selectedRestaurantProvider);
    final isGeneralMarket = selectedRestaurant?.isGeneralMarket == true;
    final allFilteredSelected =
        items.isNotEmpty &&
        items.every((item) => menuState.selectedItemIds.contains(item.id));
    final showDigest =
        isGeneralMarket &&
        menuState.items.isNotEmpty &&
        !gmPrefs.isDigestDismissedToday() &&
        (menuState.outOfStockCount > 0 || menuState.lowStockCount > 0);

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      appBar: menuState.isBulkMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close_rounded),
                tooltip: 'common.cancel'.tr,
                onPressed: menuState.isBulkUpdating
                    ? null
                    : () => ref.read(menuProvider.notifier).exitBulkMode(),
              ),
              title: Text(
                'menu.bulkSelectedCount'.trParams({
                  'count': '${menuState.selectedCount}',
                }),
              ),
              centerTitle: true,
              backgroundColor: isDark
                  ? DarkColors.background
                  : LightColors.background,
              elevation: 0,
              actions: [
                TextButton(
                  key: const ValueKey('menu-bulk-select-all'),
                  onPressed: menuState.isBulkUpdating || items.isEmpty
                      ? null
                      : () {
                          if (allFilteredSelected) {
                            ref.read(menuProvider.notifier).clearSelection();
                          } else {
                            ref.read(menuProvider.notifier).selectAllFiltered();
                          }
                        },
                  child: Text(
                    allFilteredSelected
                        ? 'menu.bulkClear'.tr
                        : 'menu.bulkSelectAll'.tr,
                  ),
                ),
              ],
            )
          : AppBar(
              title: Text(
                isGeneralMarket ? 'menu.catalogTitle'.tr : 'menu.title'.tr,
              ),
              centerTitle: true,
              backgroundColor: isDark
                  ? DarkColors.background
                  : LightColors.background,
              elevation: 0,
              actions: [
                if (isGeneralMarket && menuState.items.isNotEmpty)
                  IconButton(
                    key: const ValueKey('menu-bulk-mode-toggle'),
                    icon: const Icon(Icons.checklist_rounded),
                    tooltip: 'menu.bulkRestock'.tr,
                    onPressed: () =>
                        ref.read(menuProvider.notifier).enterBulkMode(),
                  ),
                IconButton(
                  icon: const Icon(Icons.folder_outlined),
                  onPressed: () => context.push(Routes.categories),
                  tooltip: 'menu.categories'.tr,
                ),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: isGeneralMarket
                      ? 'menu.addProduct'.tr
                      : 'menu.addItem'.tr,
                  onPressed: () => context.push(Routes.addMenuItem),
                ),
              ],
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.maxWideContentWidth,
          ),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16.w, 6.h, 16.w, 10.h),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('menu-search-input'),
                            controller: _searchController,
                            onChanged: (value) {
                              ref
                                  .read(menuProvider.notifier)
                                  .setSearchQuery(value);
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
                              suffixIcon:
                                  (_searchController.text.isNotEmpty ||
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
                              fillColor: isDark
                                  ? DarkColors.surface
                                  : LightColors.surface,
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
                                      : LightColors.border.withValues(
                                          alpha: 0.7,
                                        ),
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12.r),
                                borderSide: BorderSide(
                                  color: primaryColor,
                                  width: 1.4,
                                ),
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
                        SizedBox(width: 8.w),
                        _ViewModeToggleButton(
                          key: const ValueKey('catalog-view-mode-toggle'),
                          isGrid: viewMode == CatalogViewMode.grid,
                          isDark: isDark,
                          primaryColor: primaryColor,
                          onTap: () => ref
                              .read(generalMarketPrefsProvider.notifier)
                              .toggleCatalogViewMode(),
                        ),
                      ],
                    ),
                    if (categories.isNotEmpty) ...[
                      SizedBox(height: 10.h),
                      _CategoryPickerBar(
                        key: TourKeys.menuCategoriesKey,
                        menuState: menuState,
                        isDark: isDark,
                        primaryColor: primaryColor,
                        onOpenPicker: () => _showCategoryPickerSheet(
                          context,
                          ref,
                          menuState,
                        ),
                        onClearCategory: () => ref
                            .read(menuProvider.notifier)
                            .selectCategory(null),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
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
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if ((isGeneralMarket ||
                              menuState.availableOutOfStockCount > 0) &&
                          menuState.items.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 12.h),
                            child: Column(
                              children: [
                                if (menuState.availableOutOfStockCount > 0) ...[
                                  _ZeroStockAvailableBanner(
                                    key: const ValueKey(
                                      'zero-stock-available-banner',
                                    ),
                                    count: menuState.availableOutOfStockCount,
                                    isDark: isDark,
                                    onReviewTap: () => ref
                                        .read(menuProvider.notifier)
                                        .setStockFilter(
                                          MenuStockFilter.outOfStock,
                                        ),
                                  ),
                                  SizedBox(height: 10.h),
                                ],
                                if (isGeneralMarket && showDigest) ...[
                                  _CatalogLowStockDigestBanner(
                                    key: const ValueKey(
                                      'low-stock-digest-banner',
                                    ),
                                    outOfStockCount: menuState.outOfStockCount,
                                    lowStockCount: menuState.lowStockCount,
                                    threshold: menuState.lowStockThreshold,
                                    isDark: isDark,
                                    onReviewTap: () => ref
                                        .read(menuProvider.notifier)
                                        .setStockFilter(
                                          menuState.outOfStockCount > 0
                                              ? MenuStockFilter.outOfStock
                                              : MenuStockFilter.lowStock,
                                        ),
                                    onDismissTap: () => ref
                                        .read(
                                          generalMarketPrefsProvider.notifier,
                                        )
                                        .dismissDigestForToday(),
                                  ),
                                  SizedBox(height: 10.h),
                                ],
                                if (isGeneralMarket)
                                  _CatalogInventoryHealthCard(
                                  key: const ValueKey(
                                    'catalog-inventory-health-card',
                                  ),
                                  menuState: menuState,
                                  isDark: isDark,
                                  primaryColor: primaryColor,
                                  onThresholdTap: () =>
                                      _showLowStockThresholdSheet(context),
                                  onFilterSelected: (filter) {
                                    final nextFilter =
                                        filter != MenuStockFilter.all &&
                                            menuState.stockFilter == filter
                                        ? MenuStockFilter.all
                                        : filter;
                                    ref
                                        .read(menuProvider.notifier)
                                        .setStockFilter(nextFilter);
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (menuState.isLoading && items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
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
                      else if (menuState.error != null && items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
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
                      else if (items.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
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
                                        ref
                                            .read(menuProvider.notifier)
                                            .clearFilters();
                                      },
                                      icon: const Icon(
                                        Icons.filter_alt_off_outlined,
                                      ),
                                      label: Text('menu.clearFilters'.tr),
                                    )
                                  else
                                    Text(
                                      'menu.tapPlusToAddFirstItem'.tr,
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
                      else if (viewMode == CatalogViewMode.grid)
                        SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final crossAxisCount =
                                (constraints.crossAxisExtent / 172)
                                    .floor()
                                    .clamp(2, 4);
                            return SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                16.w,
                                0,
                                16.w,
                                16.h,
                              ),
                              sliver: SliverGrid(
                                key: const ValueKey('menu-items-grid'),
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: crossAxisCount,
                                      crossAxisSpacing: 10.w,
                                      mainAxisSpacing: 10.h,
                                      mainAxisExtent: isGeneralMarket
                                          ? 216.h
                                          : 186.h,
                                    ),
                                delegate: SliverChildBuilderDelegate((
                                  context,
                                  index,
                                ) {
                                  final item = items[index];
                                  return CompactMenuGridTile(
                                    key: index == 0
                                        ? TourKeys.firstMenuItemKey
                                        : ValueKey('grid-item-${item.id}'),
                                    item: item,
                                    isGeneralMarket: isGeneralMarket,
                                    lowStockThreshold:
                                        menuState.lowStockThreshold,
                                    isSelectionMode: menuState.isBulkMode,
                                    isSelected: menuState.selectedItemIds
                                        .contains(item.id),
                                    onSelectionToggle: () => ref
                                        .read(menuProvider.notifier)
                                        .toggleItemSelection(item.id),
                                    onLongPress: isGeneralMarket
                                        ? () => ref
                                              .read(menuProvider.notifier)
                                              .enterBulkMode(
                                                initialItemId: item.id,
                                              )
                                        : null,
                                    onTap: () => context.push(
                                      Routes.menuItemPath(item.id),
                                    ),
                                  );
                                }, childCount: items.length),
                              ),
                            );
                          },
                        )
                      else
                        SliverLayoutBuilder(
                          builder: (context, constraints) {
                            final columns = (constraints.crossAxisExtent / 380)
                                .floor()
                                .clamp(1, 3);
                            Widget buildCard(int index) {
                              final item = items[index];
                              return SwipeableMenuItemCard(
                                key: index == 0
                                    ? TourKeys.firstMenuItemKey
                                    : ValueKey(item.id),
                                item: item,
                                isSelectionMode: menuState.isBulkMode,
                                isSelected: menuState.selectedItemIds.contains(
                                  item.id,
                                ),
                                onSelectionToggle: () => ref
                                    .read(menuProvider.notifier)
                                    .toggleItemSelection(item.id),
                                onLongPress: isGeneralMarket
                                    ? () => ref
                                          .read(menuProvider.notifier)
                                          .enterBulkMode(
                                            initialItemId: item.id,
                                          )
                                    : null,
                                onTap: () => context.push(
                                  Routes.menuItemPath(item.id),
                                ),
                              );
                            }

                            if (columns <= 1) {
                              return SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  16.w,
                                  0,
                                  16.w,
                                  16.h,
                                ),
                                sliver: SliverList(
                                  key: TourKeys.menuItemsListKey,
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) => buildCard(index),
                                    childCount: items.length,
                                  ),
                                ),
                              );
                            }

                            final rowCount =
                                (items.length + columns - 1) ~/ columns;
                            return SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                16.w,
                                0,
                                16.w,
                                16.h,
                              ),
                              sliver: SliverList(
                                key: TourKeys.menuItemsListKey,
                                delegate: SliverChildBuilderDelegate((
                                  context,
                                  rowIndex,
                                ) {
                                  final start = rowIndex * columns;
                                  return Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (
                                        var col = 0;
                                        col < columns;
                                        col++
                                      ) ...[
                                        if (col > 0) SizedBox(width: 12.w),
                                        Expanded(
                                          child: start + col < items.length
                                              ? buildCard(start + col)
                                              : const SizedBox.shrink(),
                                        ),
                                      ],
                                    ],
                                  );
                                }, childCount: rowCount),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
              if (menuState.isBulkMode)
                _BulkRestockBar(
                  key: const ValueKey('bulk-restock-bar'),
                  menuState: menuState,
                  isDark: isDark,
                  primaryColor: primaryColor,
                  onAddTen: () =>
                      _runBulkAction(BulkStockAction.addDelta, value: 10),
                  onCustom: _openBulkCustomDialog,
                  onSetZero: () =>
                      _runBulkAction(BulkStockAction.setOutOfStock),
                  onSetUnlimited: () =>
                      _runBulkAction(BulkStockAction.setUnlimited),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewModeToggleButton extends StatelessWidget {
  const _ViewModeToggleButton({
    super.key,
    required this.isGrid,
    required this.isDark,
    required this.primaryColor,
    required this.onTap,
  });

  final bool isGrid;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: isGrid ? 'menu.viewList'.tr : 'menu.viewGrid'.tr,
      child: Material(
        color: isDark ? DarkColors.surface : LightColors.surface,
        borderRadius: BorderRadius.circular(12.r),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12.r),
          child: Container(
            width: 44.w,
            height: 44.h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12.r),
              border: Border.all(
                color: (isDark ? DarkColors.border : LightColors.border)
                    .withValues(alpha: 0.7),
              ),
            ),
            child: Icon(
              isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
              size: 20.w,
              color: primaryColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _BulkRestockBar extends StatelessWidget {
  const _BulkRestockBar({
    super.key,
    required this.menuState,
    required this.isDark,
    required this.primaryColor,
    required this.onAddTen,
    required this.onCustom,
    required this.onSetZero,
    required this.onSetUnlimited,
  });

  final MenuState menuState;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onAddTen;
  final VoidCallback onCustom;
  final VoidCallback onSetZero;
  final VoidCallback onSetUnlimited;

  @override
  Widget build(BuildContext context) {
    final enabled = menuState.selectedCount > 0 && !menuState.isBulkUpdating;

    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(16.w, 10.h, 16.w, 12.h),
        decoration: BoxDecoration(
          color: isDark ? DarkColors.surface : LightColors.surface,
          border: Border(
            top: BorderSide(
              color: isDark ? DarkColors.border : LightColors.border,
              width: 0.8,
            ),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
              blurRadius: 12,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: menuState.isBulkUpdating
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(
                    value: menuState.bulkTotalCount > 0
                        ? menuState.bulkCompletedCount /
                              menuState.bulkTotalCount
                        : null,
                    color: primaryColor,
                  ),
                  SizedBox(height: 8.h),
                  Text(
                    'menu.bulkUpdatingProgress'.trParams({
                      'done': '${menuState.bulkCompletedCount}',
                      'total': '${menuState.bulkTotalCount}',
                    }),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary,
                    ),
                  ),
                ],
              )
            : SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('bulk-action-add-10'),
                      onPressed: enabled ? onAddTen : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: primaryColor,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 10.h,
                        ),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: Text('menu.bulkAddTen'.tr),
                    ),
                    SizedBox(width: 8.w),
                    OutlinedButton.icon(
                      key: const ValueKey('bulk-action-custom'),
                      onPressed: enabled ? onCustom : null,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 10.h,
                        ),
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: Text('menu.bulkCustom'.tr),
                    ),
                    SizedBox(width: 8.w),
                    OutlinedButton(
                      key: const ValueKey('bulk-action-zero'),
                      onPressed: enabled ? onSetZero : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 10.h,
                        ),
                      ),
                      child: Text('menu.markOutOfStock'.tr),
                    ),
                    SizedBox(width: 8.w),
                    OutlinedButton(
                      key: const ValueKey('bulk-action-unlimited'),
                      onPressed: enabled ? onSetUnlimited : null,
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: 12.w,
                          vertical: 10.h,
                        ),
                      ),
                      child: Text('menu.setUnlimited'.tr),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _CategoryPickerBar extends StatelessWidget {
  const _CategoryPickerBar({
    super.key,
    required this.menuState,
    required this.isDark,
    required this.primaryColor,
    required this.onOpenPicker,
    required this.onClearCategory,
  });

  final MenuState menuState;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onOpenPicker;
  final VoidCallback onClearCategory;

  @override
  Widget build(BuildContext context) {
    final selectedCategory = menuState.selectedCategoryId == null
        ? null
        : menuState.categories
              .where((c) => c.id == menuState.selectedCategoryId)
              .firstOrNull;
    final hasSelection = selectedCategory != null;
    final count = selectedCategory != null
        ? menuState.getItemCountForCategory(selectedCategory.id)
        : menuState.items.length;

    return Material(
      color: isDark ? DarkColors.surface : LightColors.surface,
      borderRadius: BorderRadius.circular(12.r),
      child: InkWell(
        key: const ValueKey('catalog-category-picker'),
        onTap: onOpenPicker,
        borderRadius: BorderRadius.circular(12.r),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 9.h),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12.r),
            color: hasSelection
                ? primaryColor.withValues(alpha: isDark ? 0.14 : 0.06)
                : Colors.transparent,
            border: Border.all(
              color: hasSelection
                  ? primaryColor.withValues(alpha: 0.45)
                  : (isDark ? DarkColors.border : LightColors.border)
                        .withValues(alpha: 0.7),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.category_outlined,
                size: 17.w,
                color: hasSelection
                    ? primaryColor
                    : (isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary),
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  selectedCategory?.name ?? 'menu.allCategories'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: hasSelection
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: hasSelection
                        ? primaryColor
                        : (isDark
                              ? DarkColors.textPrimary
                              : LightColors.textPrimary),
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 2.h),
                decoration: BoxDecoration(
                  color: hasSelection
                      ? primaryColor.withValues(alpha: 0.15)
                      : (isDark
                            ? DarkColors.background
                            : LightColors.backgroundSecondary),
                  borderRadius: BorderRadius.circular(999.r),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w700,
                    color: hasSelection
                        ? primaryColor
                        : (isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary),
                  ),
                ),
              ),
              if (hasSelection) ...[
                SizedBox(width: 4.w),
                GestureDetector(
                  onTap: onClearCategory,
                  child: Icon(
                    Icons.close_rounded,
                    size: 17.w,
                    color: primaryColor,
                  ),
                ),
              ] else ...[
                SizedBox(width: 4.w),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 19.w,
                  color: isDark
                      ? DarkColors.textSecondary
                      : LightColors.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _showCategoryPickerSheet(
  BuildContext context,
  WidgetRef ref,
  MenuState menuState,
) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? DarkColors.surface
        : LightColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
    ),
    builder: (sheetContext) {
      final isDark = Theme.of(sheetContext).brightness == Brightness.dark;
      final primaryColor = Theme.of(sheetContext).colorScheme.primary;
      return SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20.w, 18.h, 20.w, 10.h),
              child: Text(
                'menu.selectCategory'.tr,
                style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w700,
                  color: isDark
                      ? DarkColors.textPrimary
                      : LightColors.textPrimary,
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: Icon(
                      Icons.apps_rounded,
                      color: menuState.selectedCategoryId == null
                          ? primaryColor
                          : (isDark
                                ? DarkColors.textSecondary
                                : LightColors.textSecondary),
                    ),
                    title: Text(
                      'menu.allCategories'.tr,
                      style: TextStyle(
                        fontWeight: menuState.selectedCategoryId == null
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${menuState.items.length}',
                          style: TextStyle(
                            fontSize: 12.5.sp,
                            color: isDark
                                ? DarkColors.textSecondary
                                : LightColors.textSecondary,
                          ),
                        ),
                        if (menuState.selectedCategoryId == null) ...[
                          SizedBox(width: 8.w),
                          Icon(Icons.check_rounded, color: primaryColor),
                        ],
                      ],
                    ),
                    onTap: () {
                      ref.read(menuProvider.notifier).selectCategory(null);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                  for (final category in menuState.categories)
                    ListTile(
                      leading: Icon(
                        Icons.folder_outlined,
                        color: menuState.selectedCategoryId == category.id
                            ? primaryColor
                            : (isDark
                                  ? DarkColors.textSecondary
                                  : LightColors.textSecondary),
                      ),
                      title: Text(
                        category.name,
                        style: TextStyle(
                          fontWeight: menuState.selectedCategoryId == category.id
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${menuState.getItemCountForCategory(category.id)}',
                            style: TextStyle(
                              fontSize: 12.5.sp,
                              color: isDark
                                  ? DarkColors.textSecondary
                                  : LightColors.textSecondary,
                            ),
                          ),
                          if (menuState.selectedCategoryId == category.id) ...[
                            SizedBox(width: 8.w),
                            Icon(Icons.check_rounded, color: primaryColor),
                          ],
                        ],
                      ),
                      onTap: () {
                        ref
                            .read(menuProvider.notifier)
                            .selectCategory(category.id);
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _CatalogInventoryHealthCard extends StatelessWidget {
  const _CatalogInventoryHealthCard({
    super.key,
    required this.menuState,
    required this.isDark,
    required this.primaryColor,
    required this.onThresholdTap,
    required this.onFilterSelected,
  });

  final MenuState menuState;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onThresholdTap;
  final ValueChanged<MenuStockFilter> onFilterSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(12.w),
      decoration: BoxDecoration(
        color: isDark ? DarkColors.surface : LightColors.surface,
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(
          color: (isDark ? DarkColors.border : LightColors.border).withValues(
            alpha: 0.75,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: 17.w, color: primaryColor),
              SizedBox(width: 6.w),
              Expanded(
                child: Text(
                  'menu.inventoryHealth'.tr,
                  style: TextStyle(
                    fontSize: 13.5.sp,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
              ),
              InkWell(
                key: const ValueKey('catalog-threshold-button'),
                onTap: onThresholdTap,
                borderRadius: BorderRadius.circular(8.r),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.5.h),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8.r),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.3),
                      width: 0.7,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '≤${menuState.lowStockThreshold}',
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: AppColors.warningDark,
                        ),
                      ),
                      SizedBox(width: 3.w),
                      Icon(
                        Icons.tune_rounded,
                        size: 11.w,
                        color: AppColors.warningDark,
                      ),
                    ],
                  ),
                ),
              ),
              if (menuState.stockFilter != MenuStockFilter.all) ...[
                SizedBox(width: 8.w),
                GestureDetector(
                  onTap: () => onFilterSelected(MenuStockFilter.all),
                  child: Text(
                    'menu.stockAll'.tr,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: primaryColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: 10.h),
          Row(
            children: [
              _CatalogInventoryKpiCell(
                key: const ValueKey('catalog-kpi-all'),
                value: '${menuState.items.length}',
                label: 'menu.stockAll'.tr,
                color: primaryColor,
                isSelected: menuState.stockFilter == MenuStockFilter.all,
                hasAlert: false,
                isDark: isDark,
                onTap: () => onFilterSelected(MenuStockFilter.all),
              ),
              SizedBox(width: 6.w),
              _CatalogInventoryKpiCell(
                key: const ValueKey('catalog-kpi-out'),
                value: '${menuState.outOfStockCount}',
                label: 'menu.stockOutOfStockShort'.tr,
                color: menuState.outOfStockCount > 0
                    ? AppColors.error
                    : (isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary),
                isSelected: menuState.stockFilter == MenuStockFilter.outOfStock,
                hasAlert: menuState.outOfStockCount > 0,
                isDark: isDark,
                onTap: () => onFilterSelected(MenuStockFilter.outOfStock),
              ),
              SizedBox(width: 6.w),
              _CatalogInventoryKpiCell(
                key: const ValueKey('catalog-kpi-low'),
                value: '${menuState.lowStockCount}',
                label: 'menu.stockLowStock'.tr,
                color: menuState.lowStockCount > 0
                    ? AppColors.warningDark
                    : (isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary),
                isSelected: menuState.stockFilter == MenuStockFilter.lowStock,
                hasAlert: menuState.lowStockCount > 0,
                isDark: isDark,
                onTap: () => onFilterSelected(MenuStockFilter.lowStock),
              ),
              SizedBox(width: 6.w),
              _CatalogInventoryKpiCell(
                key: const ValueKey('catalog-kpi-unlimited'),
                value: '${menuState.untrackedCount}',
                label: 'menu.stockUnlimited'.tr,
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
                isSelected: menuState.stockFilter == MenuStockFilter.untracked,
                hasAlert: false,
                isDark: isDark,
                onTap: () => onFilterSelected(MenuStockFilter.untracked),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CatalogInventoryKpiCell extends StatelessWidget {
  const _CatalogInventoryKpiCell({
    super.key,
    required this.value,
    required this.label,
    required this.color,
    required this.isSelected,
    required this.hasAlert,
    required this.isDark,
    required this.onTap,
  });

  final String value;
  final String label;
  final Color color;
  final bool isSelected;
  final bool hasAlert;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final activeColor = isSelected && !hasAlert
        ? Theme.of(context).colorScheme.primary
        : color;
    final bgColor = isSelected
        ? activeColor.withValues(alpha: isDark ? 0.22 : 0.12)
        : (hasAlert
              ? color.withValues(alpha: isDark ? 0.12 : 0.07)
              : (isDark
                    ? DarkColors.background
                    : LightColors.backgroundSecondary));
    final borderColor = isSelected
        ? activeColor
        : (hasAlert
              ? color.withValues(alpha: 0.30)
              : (isDark ? DarkColors.border : LightColors.border)
                    .withValues(alpha: 0.55));

    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10.r),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(10.r),
              border: Border.all(
                color: borderColor,
                width: isSelected ? 1.5 : 0.7,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: isSelected ? activeColor : color,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.sp,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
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

class _CatalogLowStockDigestBanner extends StatelessWidget {
  const _CatalogLowStockDigestBanner({
    super.key,
    required this.outOfStockCount,
    required this.lowStockCount,
    required this.threshold,
    required this.isDark,
    required this.onReviewTap,
    required this.onDismissTap,
  });

  final int outOfStockCount;
  final int lowStockCount;
  final int threshold;
  final bool isDark;
  final VoidCallback onReviewTap;
  final VoidCallback onDismissTap;

  @override
  Widget build(BuildContext context) {
    final accent = outOfStockCount > 0 ? AppColors.error : AppColors.warningDark;
    final summary = outOfStockCount > 0 && lowStockCount > 0
        ? 'menu.dailyStockDigestSummary'.trParams({
            'out': '$outOfStockCount',
            'low': '$lowStockCount',
            'threshold': '$threshold',
          })
        : (outOfStockCount > 0
              ? 'menu.dailyStockDigestOutOnly'.trParams({
                  'out': '$outOfStockCount',
                })
              : 'menu.dailyStockDigestLowOnly'.trParams({
                  'low': '$lowStockCount',
                  'threshold': '$threshold',
                }));

    return Container(
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 8.w, 10.h),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.15 : 0.08),
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: accent.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(7.w),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9.r),
            ),
            child: Icon(
              outOfStockCount > 0
                  ? Icons.error_outline_rounded
                  : Icons.warning_amber_rounded,
              size: 18.w,
              color: accent,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'menu.dailyStockDigestTitle'.tr,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  summary,
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
                SizedBox(height: 6.h),
                TextButton(
                  key: const ValueKey('low-stock-digest-review'),
                  onPressed: onReviewTap,
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'menu.reviewStock'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('low-stock-digest-dismiss'),
            onPressed: onDismissTap,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            icon: Icon(
              Icons.close_rounded,
              size: 18.w,
              color: isDark
                  ? DarkColors.textSecondary
                  : LightColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ZeroStockAvailableBanner extends StatelessWidget {
  const _ZeroStockAvailableBanner({
    super.key,
    required this.count,
    required this.isDark,
    required this.onReviewTap,
  });

  final int count;
  final bool isDark;
  final VoidCallback onReviewTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(12.w, 10.h, 12.w, 10.h),
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: isDark ? 0.16 : 0.08),
        borderRadius: BorderRadius.circular(14.r),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.42)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(7.w),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(9.r),
            ),
            child: Icon(
              Icons.inventory_2_outlined,
              size: 18.w,
              color: AppColors.error,
            ),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'menu.zeroStockAvailableBannerTitle'.tr,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: AppColors.error,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  'menu.zeroStockAvailableBannerBody'.trParams({
                    'count': '$count',
                  }),
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
                SizedBox(height: 6.h),
                TextButton(
                  key: const ValueKey('zero-stock-available-review'),
                  onPressed: onReviewTap,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.error,
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    'menu.reviewStock'.tr,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showLowStockThresholdSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? DarkColors.surface
        : LightColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22.r)),
    ),
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final primaryColor = Theme.of(context).colorScheme.primary;
        final threshold = ref.watch(
          generalMarketPrefsProvider.select((p) => p.lowStockThreshold),
        );
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.all(20.w),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'store.lowStockThreshold'.tr,
                  style: TextStyle(
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
                SizedBox(height: 4.h),
                Text(
                  'store.lowStockThresholdHelper'.tr,
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
                SizedBox(height: 16.h),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton.filledTonal(
                      onPressed:
                          threshold <=
                              GeneralMarketPrefs.minLowStockThreshold
                          ? null
                          : () => ref
                                .read(generalMarketPrefsProvider.notifier)
                                .setLowStockThreshold(threshold - 1),
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    SizedBox(width: 16.w),
                    Text(
                      'store.lowStockUnits'.trParams({'count': '$threshold'}),
                      style: TextStyle(
                        fontSize: 16.sp,
                        fontWeight: FontWeight.w700,
                        color: primaryColor,
                      ),
                    ),
                    SizedBox(width: 16.w),
                    IconButton.filledTonal(
                      onPressed:
                          threshold >=
                              GeneralMarketPrefs.maxLowStockThreshold
                          ? null
                          : () => ref
                                .read(generalMarketPrefsProvider.notifier)
                                .setLowStockThreshold(threshold + 1),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                SizedBox(height: 14.h),
                Wrap(
                  spacing: 8.w,
                  runSpacing: 6.h,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final preset in const [3, 5, 10, 15, 20])
                      ChoiceChip(
                        label: Text('$preset'),
                        selected: threshold == preset,
                        showCheckmark: false,
                        onSelected: (_) => ref
                            .read(generalMarketPrefsProvider.notifier)
                            .setLowStockThreshold(preset),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
