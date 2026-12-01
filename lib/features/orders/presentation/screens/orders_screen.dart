import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../profile/application/user_profile_notifier.dart';
import '../../../restaurant/application/restaurant_state.dart';
import '../../../restaurant/data/models/restaurant_model.dart';
import '../../../tour/application/tour_notifier.dart';
import '../../../tour/utils/tour_keys.dart';
import '../../application/orders_notifier.dart';
import '../../data/models/order_model.dart';
import '../widgets/animated_order_card.dart';

enum OrdersScreenTab {
  current,
  done,
  expired;

  static OrdersScreenTab fromQueryParam(String? value) {
    switch (value?.toLowerCase()) {
      case 'done':
        return OrdersScreenTab.done;
      case 'expired':
        return OrdersScreenTab.expired;
      case 'current':
      default:
        return OrdersScreenTab.current;
    }
  }
}

enum CurrentOrdersFilter {
  newOnly,
  activeOnly,
  pickupOnly,
  withAttachments,
  all;

  static CurrentOrdersFilter? fromQueryParam(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'pickup':
        return CurrentOrdersFilter.pickupOnly;
      case 'attachments':
        return CurrentOrdersFilter.withAttachments;
      case 'new':
        return CurrentOrdersFilter.newOnly;
      case 'active':
        return CurrentOrdersFilter.activeOnly;
      case 'all':
        return CurrentOrdersFilter.all;
      default:
        return null;
    }
  }
}

enum DoneOrdersFilter { all, rejected }

/// Orders screen
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({
    super.key,
    this.initialTab = OrdersScreenTab.current,
    this.initialFilter,
  });

  final OrdersScreenTab initialTab;
  final CurrentOrdersFilter? initialFilter;

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late TabController _tabController;
  final _searchController = TextEditingController();
  bool _isRefreshing = false;
  CurrentOrdersFilter _currentOrdersFilter = CurrentOrdersFilter.all;
  DoneOrdersFilter _doneOrdersFilter = DoneOrdersFilter.all;
  Timer? _searchDebounce;
  OrdersPollingNotifier? _ordersPollingNotifier;
  UserProfilePollingNotifier? _profilePollingNotifier;

  @override
  void initState() {
    super.initState();
    debugPrint('[OrdersScreen] initState() called');
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.index,
    );
    _currentOrdersFilter = widget.initialFilter ?? CurrentOrdersFilter.all;
    WidgetsBinding.instance.addObserver(this);

    // Start polling when screen is initialized (skip during tour)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tourActive = ref.read(tourProvider).isActive;
      if (!tourActive) {
        debugPrint('[OrdersScreen] starting all polling services');

        _ordersPollingNotifier = ref.read(ordersPollingProvider.notifier);
        _ordersPollingNotifier!.start();

        _profilePollingNotifier = ref.read(userProfilePollingProvider.notifier);
        _profilePollingNotifier!.start();
      } else {
        debugPrint('[OrdersScreen] skipping polling because tour is active');
      }
    });
  }

  @override
  void didUpdateWidget(covariant OrdersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialTab != widget.initialTab &&
        _tabController.index != widget.initialTab.index) {
      _tabController.animateTo(widget.initialTab.index);
    }
    if (widget.initialFilter != null &&
        widget.initialFilter != oldWidget.initialFilter &&
        _currentOrdersFilter != widget.initialFilter) {
      setState(() => _currentOrdersFilter = widget.initialFilter!);
    }
  }

  Future<void> _handleRefresh() async {
    if (_isRefreshing) return;

    setState(() => _isRefreshing = true);

    try {
      await ref.read(ordersProvider.notifier).refreshOrders();
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  @override
  void dispose() {
    debugPrint('[OrdersScreen] dispose() called');
    _ordersPollingNotifier?.stop();
    _profilePollingNotifier?.stop();
    WidgetsBinding.instance.removeObserver(this);
    _searchDebounce?.cancel();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(ordersPollingProvider.notifier).start();
      ref.read(userProfilePollingProvider.notifier).start();
    } else if (state == AppLifecycleState.paused) {
      ref.read(ordersPollingProvider.notifier).stop();
      ref.read(userProfilePollingProvider.notifier).stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(translationsLoadedProvider);
    ref.listen<String?>(selectedRestaurantIdProvider, (prev, next) {
      if (prev != next &&
          _currentOrdersFilter != CurrentOrdersFilter.all &&
          mounted) {
        setState(() => _currentOrdersFilter = CurrentOrdersFilter.all);
      }
    });
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final ordersState = ref.watch(ordersProvider);

    debugPrint(
      '[OrdersScreen] build() -> '
      'isLoading=${ordersState.isLoading}, '
      'orders=${ordersState.orders.length}, '
      'current=${ordersState.currentOrders.length}, '
      'pending=${ordersState.pendingOrders.length}, '
      'active=${ordersState.activeOrders.length}, '
      'expired=${ordersState.expiredOrders.length}, '
      'error=${ordersState.error}',
    );

    final isGeneralMarket =
        ref.watch(selectedRestaurantProvider)?.isGeneralMarket == true;
    final pickupOrders = ordersState.currentOrders
        .where((order) => order.isPickup)
        .toList();
    final attachmentOrders = ordersState.currentOrders
        .where((order) => order.hasAttachments)
        .toList();
    final filteredCurrentOrders = switch (_currentOrdersFilter) {
      CurrentOrdersFilter.newOnly => ordersState.pendingOrders,
      CurrentOrdersFilter.activeOnly => ordersState.activeOrders,
      CurrentOrdersFilter.pickupOnly => pickupOrders,
      CurrentOrdersFilter.withAttachments => attachmentOrders,
      CurrentOrdersFilter.all => ordersState.currentOrders,
    };
    final currentEmptyMessage = switch (_currentOrdersFilter) {
      CurrentOrdersFilter.newOnly => 'orders.noPendingOrders'.tr,
      CurrentOrdersFilter.activeOnly => 'orders.noActiveOrders'.tr,
      CurrentOrdersFilter.pickupOnly => 'orders.noPickupOrders'.tr,
      CurrentOrdersFilter.withAttachments => 'orders.noAttachmentOrders'.tr,
      CurrentOrdersFilter.all => 'orders.noCurrentOrders'.tr,
    };
    final filteredDoneOrders = switch (_doneOrdersFilter) {
      DoneOrdersFilter.all => ordersState.completedOrders,
      DoneOrdersFilter.rejected =>
        ordersState.completedOrders
            .where((order) => order.status == OrderStatusEnum.rejected)
            .toList(),
    };
    final doneEmptyMessage = switch (_doneOrdersFilter) {
      DoneOrdersFilter.all => 'orders.noCompletedOrders'.tr,
      DoneOrdersFilter.rejected => 'orders.noRejectedOrders'.tr,
    };

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      appBar: AppBar(
        title: Text('orders.title'.tr),
        centerTitle: true,
        backgroundColor: isDark
            ? DarkColors.background
            : LightColors.background,
        elevation: 0,
        actions: [
          IconButton(
            icon: _isRefreshing
                ? SizedBox(
                    width: 20.w,
                    height: 20.w,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textSecondary,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: _isRefreshing ? null : _handleRefresh,
          ),
          IconButton(
            key: TourKeys.createOrderButtonKey,
            icon: const Icon(Icons.add),
            onPressed: () => context.push(Routes.createOrder),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          labelColor: primaryColor,
          unselectedLabelColor: isDark
              ? DarkColors.textSecondary
              : LightColors.textSecondary,
          indicatorColor: primaryColor,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: Colors.transparent,
          tabs: [
            Tab(
              key: TourKeys.activeOrdersTabKey,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('orders.current'.tr),
                  if (ordersState.currentOrders.isNotEmpty) ...[
                    SizedBox(width: 4.w),
                    _TabBadge(count: ordersState.currentOrders.length),
                  ],
                ],
              ),
            ),
            Tab(
              key: TourKeys.pendingOrdersTabKey,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('orders.done'.tr),
                  if (ordersState.completedOrders.isNotEmpty) ...[
                    SizedBox(width: 4.w),
                    _TabBadge(count: ordersState.completedOrders.length),
                  ],
                ],
              ),
            ),
            Tab(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('orders.expired'.tr),
                  if (ordersState.expiredOrders.isNotEmpty) ...[
                    SizedBox(width: 4.w),
                    _TabBadge(count: ordersState.expiredOrders.length),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      body: ordersState.isLoading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: Breakpoints.maxWideContentWidth,
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(16.w, 12.h, 16.w, 8.h),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (value) {
                          _searchDebounce?.cancel();
                          _searchDebounce = Timer(
                            const Duration(milliseconds: 300),
                            () {
                              ref
                                  .read(ordersProvider.notifier)
                                  .setSearchQuery(value);
                            },
                          );
                        },
                        decoration: InputDecoration(
                          hintText: 'orders.searchHint'.tr,
                          hintStyle: TextStyle(
                            color: isDark
                                ? DarkColors.textTertiary
                                : LightColors.textTertiary,
                            fontSize: 14.sp,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: isDark
                                ? DarkColors.textSecondary
                                : LightColors.textSecondary,
                            size: 20.w,
                          ),
                          suffixIcon: ordersState.searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: Icon(
                                    Icons.clear_rounded,
                                    color: isDark
                                        ? DarkColors.textSecondary
                                        : LightColors.textSecondary,
                                    size: 20.w,
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    ref
                                        .read(ordersProvider.notifier)
                                        .clearSearch();
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: isDark
                              ? DarkColors.surface
                              : LightColors.surface,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 16.w,
                            vertical: 12.h,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12.r),
                            borderSide: BorderSide(
                              color: primaryColor,
                              width: 1.5,
                            ),
                          ),
                        ),
                        style: TextStyle(
                          color: isDark
                              ? DarkColors.textPrimary
                              : LightColors.textPrimary,
                          fontSize: 14.sp,
                        ),
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabController,
                        children: [
                          _CurrentOrdersTab(
                            orders: filteredCurrentOrders,
                            selectedFilter: _currentOrdersFilter,
                            onFilterSelected: (filter) {
                              setState(() => _currentOrdersFilter = filter);
                            },
                            showPickupFilter:
                                isGeneralMarket ||
                                pickupOrders.isNotEmpty ||
                                _currentOrdersFilter ==
                                    CurrentOrdersFilter.pickupOnly,
                            pickupCount: pickupOrders.length,
                            attachmentsCount: attachmentOrders.length,
                            isDark: isDark,
                            emptyMessage: ordersState.searchQuery.isNotEmpty
                                ? 'orders.noSearchResults'.tr
                                : currentEmptyMessage,
                          ),
                          _DoneOrdersTab(
                            orders: filteredDoneOrders,
                            selectedFilter: _doneOrdersFilter,
                            onFilterSelected: (filter) {
                              setState(() => _doneOrdersFilter = filter);
                            },
                            isDark: isDark,
                            emptyMessage: ordersState.searchQuery.isNotEmpty
                                ? 'orders.noSearchResults'.tr
                                : doneEmptyMessage,
                            listKey: TourKeys.activeOrdersListKey,
                          ),
                          _OrdersList(
                            orders: ordersState.expiredOrders,
                            isDark: isDark,
                            emptyMessage: ordersState.searchQuery.isNotEmpty
                                ? 'orders.noSearchResults'.tr
                                : 'orders.noExpiredOrders'.tr,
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

class _CurrentOrdersTab extends StatelessWidget {
  const _CurrentOrdersTab({
    required this.orders,
    required this.selectedFilter,
    required this.onFilterSelected,
    required this.showPickupFilter,
    required this.pickupCount,
    required this.attachmentsCount,
    required this.isDark,
    required this.emptyMessage,
  });

  final List<OrderModel> orders;
  final CurrentOrdersFilter selectedFilter;
  final ValueChanged<CurrentOrdersFilter> onFilterSelected;
  final bool showPickupFilter;
  final int pickupCount;
  final int attachmentsCount;
  final bool isDark;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 8.h),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _FilterChip(
                    label: 'orders.new'.tr,
                    isSelected: selectedFilter == CurrentOrdersFilter.newOnly,
                    isDark: isDark,
                    primaryColor: primaryColor,
                    onSelected: () =>
                        onFilterSelected(CurrentOrdersFilter.newOnly),
                  ),
                  SizedBox(width: 8.w),
                  _FilterChip(
                    label: 'orders.active'.tr,
                    isSelected:
                        selectedFilter == CurrentOrdersFilter.activeOnly,
                    isDark: isDark,
                    primaryColor: primaryColor,
                    onSelected: () =>
                        onFilterSelected(CurrentOrdersFilter.activeOnly),
                  ),
                  if (showPickupFilter) ...[
                    SizedBox(width: 8.w),
                    _FilterChip(
                      label: pickupCount > 0
                          ? '${'orders.filterPickup'.tr} ($pickupCount)'
                          : 'orders.filterPickup'.tr,
                      isSelected:
                          selectedFilter == CurrentOrdersFilter.pickupOnly,
                      isDark: isDark,
                      primaryColor: AppColors.info,
                      onSelected: () =>
                          onFilterSelected(CurrentOrdersFilter.pickupOnly),
                    ),
                  ],
                  if (attachmentsCount > 0 ||
                      selectedFilter == CurrentOrdersFilter.withAttachments) ...[
                    SizedBox(width: 8.w),
                    _FilterChip(
                      label: attachmentsCount > 0
                          ? '${'orders.filterAttachments'.tr} ($attachmentsCount)'
                          : 'orders.filterAttachments'.tr,
                      isSelected:
                          selectedFilter == CurrentOrdersFilter.withAttachments,
                      isDark: isDark,
                      primaryColor: primaryColor,
                      onSelected: () =>
                          onFilterSelected(CurrentOrdersFilter.withAttachments),
                    ),
                  ],
                  SizedBox(width: 8.w),
                  _FilterChip(
                    label: 'orders.all'.tr,
                    isSelected: selectedFilter == CurrentOrdersFilter.all,
                    isDark: isDark,
                    primaryColor: primaryColor,
                    onSelected: () => onFilterSelected(CurrentOrdersFilter.all),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: _OrdersList(
            key: TourKeys.pendingOrdersListKey,
            orders: orders,
            isDark: isDark,
            emptyMessage: emptyMessage,
          ),
        ),
      ],
    );
  }
}

class _DoneOrdersTab extends StatelessWidget {
  const _DoneOrdersTab({
    required this.orders,
    required this.selectedFilter,
    required this.onFilterSelected,
    required this.isDark,
    required this.emptyMessage,
    this.listKey,
  });

  final List<OrderModel> orders;
  final DoneOrdersFilter selectedFilter;
  final ValueChanged<DoneOrdersFilter> onFilterSelected;
  final bool isDark;
  final String emptyMessage;
  final Key? listKey;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16.w, 4.h, 16.w, 8.h),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 8.w,
              runSpacing: 8.h,
              children: [
                _FilterChip(
                  label: 'orders.all'.tr,
                  isSelected: selectedFilter == DoneOrdersFilter.all,
                  isDark: isDark,
                  primaryColor: primaryColor,
                  onSelected: () => onFilterSelected(DoneOrdersFilter.all),
                ),
                _FilterChip(
                  label: 'orders.status.rejected'.tr,
                  isSelected: selectedFilter == DoneOrdersFilter.rejected,
                  isDark: isDark,
                  primaryColor: primaryColor,
                  onSelected: () => onFilterSelected(DoneOrdersFilter.rejected),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: _OrdersList(
            key: listKey,
            orders: orders,
            isDark: isDark,
            emptyMessage: emptyMessage,
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.isSelected,
    required this.isDark,
    required this.primaryColor,
    required this.onSelected,
  });

  final String label;
  final bool isSelected;
  final bool isDark;
  final Color primaryColor;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onSelected(),
      showCheckmark: false,
      labelStyle: TextStyle(
        color: isSelected
            ? Colors.white
            : (isDark ? DarkColors.textSecondary : LightColors.textSecondary),
        fontSize: 12.sp,
        fontWeight: FontWeight.w600,
      ),
      selectedColor: primaryColor,
      backgroundColor: isDark ? DarkColors.surface : LightColors.surface,
      side: BorderSide(
        color: isSelected
            ? primaryColor
            : (isDark ? DarkColors.border : LightColors.border),
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999.r)),
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
    );
  }
}

class _TabBadge extends StatelessWidget {
  const _TabBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary,
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: Text(
        count > 99 ? '99+' : count.toString(),
        style: TextStyle(
          fontSize: 10.sp,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _OrdersList extends StatelessWidget {
  const _OrdersList({
    super.key,
    required this.orders,
    required this.isDark,
    required this.emptyMessage,
  });

  final List<OrderModel> orders;
  final bool isDark;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 64.w,
              color: isDark
                  ? DarkColors.textTertiary
                  : LightColors.textTertiary,
            ),
            SizedBox(height: 16.h),
            Text(
              emptyMessage,
              style: TextStyle(
                fontSize: 14.sp,
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.all(16.w),
      itemCount: orders.length,
      itemBuilder: (context, index) {
        final order = orders[index];
        return RepaintBoundary(
          child: AnimatedOrderCard(
            key: index == 0 ? TourKeys.firstOrderCardKey : ValueKey(order.id),
            order: order,
            onTap: () => context.push(Routes.orderDetailsPath(order.id)),
          ),
        );
      },
    );
  }
}
