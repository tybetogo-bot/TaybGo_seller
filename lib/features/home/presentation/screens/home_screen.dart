import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/router/routes.dart';
import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../../features/tour/application/tour_notifier.dart';
import '../../../../features/tour/presentation/widgets/tour_section_widget.dart';
import '../../../../features/tour/utils/tour_keys.dart';
import '../../../menu/application/menu_notifier.dart';
import '../../../notifications/application/notifications_notifier.dart';
import '../../../notifications/presentation/widgets/unread_notification_button.dart';
import '../../../orders/application/orders_notifier.dart';
import '../../../orders/data/models/order_model.dart';
import '../../../orders/presentation/widgets/animated_order_card.dart';
import '../../../restaurant/application/restaurant_state.dart';
import '../../../restaurant/data/models/restaurant_model.dart';

/// Home screen - Manager Dashboard
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  OrderStatusEnum? _newOrdersStatusFilter;
  Timer? _refreshCountdownTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startHomeOrdersPolling();
    });
  }

  void _startHomeOrdersPolling() {
    if (!mounted) return;

    ref.read(ordersPollingProvider.notifier).start();
    _refreshCountdownTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _stopHomeOrdersPolling() {
    _refreshCountdownTimer?.cancel();
    _refreshCountdownTimer = null;
    ref.read(ordersPollingProvider.notifier).stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startHomeOrdersPolling();
    } else if (state == AppLifecycleState.paused) {
      _stopHomeOrdersPolling();
    }
  }

  @override
  void dispose() {
    _stopHomeOrdersPolling();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  int? _secondsUntilRefresh(DateTime? nextPollAt, bool isPolling) {
    if (!isPolling || nextPollAt == null) return null;

    final remainingMilliseconds = nextPollAt
        .difference(DateTime.now())
        .inMilliseconds;
    if (remainingMilliseconds <= 0) return 1;
    return (remainingMilliseconds + 999) ~/ 1000;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(translationsLoadedProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ordersState = ref.watch(ordersProvider);
    final pollingState = ref.watch(ordersPollingProvider);
    final secondsUntilRefresh = _secondsUntilRefresh(
      pollingState.nextPollAt,
      pollingState.isEnabled,
    );
    final wasJustRefreshed =
        pollingState.lastPollAt != null &&
        DateTime.now().difference(pollingState.lastPollAt!).inMilliseconds <
            1200;
    final newOrders = ordersState.orders
        .where(
          (order) =>
              order.status == OrderStatusEnum.pending ||
              order.status == OrderStatusEnum.accepted ||
              order.status == OrderStatusEnum.searchingForDriver ||
              order.status == OrderStatusEnum.driverNotificationSent,
        )
        .toList();
    final expiredOrders = ordersState.expiredOrders;
    final availableNewOrderStatuses = newOrders
        .map((order) => order.status)
        .toSet()
        .toList();
    final selectedNewOrderStatus =
        availableNewOrderStatuses.contains(_newOrdersStatusFilter)
        ? _newOrdersStatusFilter
        : null;
    final visibleNewOrders = selectedNewOrderStatus == null
        ? newOrders
        : newOrders
              .where((order) => order.status == selectedNewOrderStatus)
              .toList();

    // Use restaurant stats from API if available, fallback to calculated values
    final selectedRestaurant = ref.watch(selectedRestaurantProvider);
    final isGeneralMarket = selectedRestaurant?.isGeneralMarket == true;
    final activePickupCount = ordersState.currentOrders
        .where((o) => o.isPickup)
        .length;
    final todayStats = selectedRestaurant?.todayStats;

    // Cache DateTime.now() to avoid multiple allocations
    final double todayTotal;
    final int totalOrdersToday;
    if (todayStats != null) {
      todayTotal = todayStats.totalRevenue;
      totalOrdersToday = todayStats.totalOrders;
    } else {
      // Fallback calculation - only done when API stats unavailable
      final today = DateTime.now().day;
      var total = 0.0;
      var count = 0;
      for (final o in ordersState.orders) {
        if (o.createdAt.day == today) {
          total += o.total;
          count++;
        }
      }
      todayTotal = total;
      totalOrdersToday = count;
    }

    final primaryColor = Theme.of(context).colorScheme.primary;

    return Scaffold(
      backgroundColor: isDark ? DarkColors.background : LightColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: Breakpoints.maxContentWidth,
            ),
            child: RefreshIndicator(
              onRefresh: () async {
                await ref.read(ordersProvider.notifier).refreshOrders();
                if (selectedRestaurant != null) {
                  await ref
                      .read(restaurantProvider.notifier)
                      .fetchRestaurantById(selectedRestaurant.id);
                }
              },
              color: primaryColor,
              child: CustomScrollView(
                slivers: [
                  // Header
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 16.h, 12.w, 0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  selectedRestaurant?.name ??
                                      'profile.yourRestaurant'.tr,
                                  style: TextStyle(
                                    fontSize: 20.sp,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? DarkColors.textPrimary
                                        : LightColors.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (selectedRestaurant != null) ...[
                                  SizedBox(height: 6.h),
                                  GestureDetector(
                                    onTap: () =>
                                        context.push(Routes.restaurantSettings),
                                    child: Wrap(
                                      spacing: 6.w,
                                      runSpacing: 6.h,
                                      children: [
                                        _HeaderStorePill(
                                          icon: isGeneralMarket
                                              ? Icons
                                                    .local_grocery_store_outlined
                                              : Icons.storefront_outlined,
                                          label: isGeneralMarket
                                              ? 'store.typeGeneralMarket'.tr
                                              : 'store.typeRestaurant'.tr,
                                          isDark: isDark,
                                          highlight: isGeneralMarket,
                                          primaryColor: primaryColor,
                                        ),
                                        if (selectedRestaurant.minimumOrder > 0)
                                          _HeaderStorePill(
                                            icon: Icons.shopping_bag_outlined,
                                            label:
                                                'Min €${selectedRestaurant.minimumOrder.toStringAsFixed(2)}',
                                            isDark: isDark,
                                            highlight: false,
                                            primaryColor: primaryColor,
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (pollingState.isEnabled &&
                                    (pollingState.isSyncing ||
                                        secondsUntilRefresh != null)) ...[
                                  SizedBox(height: 3.h),
                                  _NextRefreshLabel(
                                    seconds: secondsUntilRefresh,
                                    isDark: isDark,
                                    isSyncing: pollingState.isSyncing,
                                    wasJustRefreshed: wasJustRefreshed,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _RefreshButton(isDark: isDark),
                              const _NotificationIconButton(),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Stats Row
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
                      child: Row(
                        key: TourKeys.homeStatsCardKey,
                        children: [
                          _StatBox(
                            value: newOrders.length.toString(),
                            label: 'orders.new'.tr,
                            color: AppColors.warning,
                            isDark: isDark,
                            onTap: () => context.go(Routes.orders),
                          ),
                          SizedBox(width: 12.w),
                          _StatBox(
                            value: '€${todayTotal.toStringAsFixed(0)}',
                            label: 'profile.today'.tr,
                            color: AppColors.success,
                            isDark: isDark,
                          ),
                          SizedBox(width: 12.w),
                          _StatBox(
                            value: totalOrdersToday.toString(),
                            label: 'navigation.orders'.tr,
                            color: primaryColor,
                            isDark: isDark,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // General Market Inventory Health Card
                  if (isGeneralMarket)
                    SliverToBoxAdapter(
                      child: Consumer(
                        builder: (context, ref, _) {
                          final menuState = ref.watch(menuProvider);
                          if (menuState.items.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: EdgeInsets.fromLTRB(20.w, 14.h, 20.w, 0),
                            child: _InventoryHealthCard(
                              menuState: menuState,
                              isDark: isDark,
                              primaryColor: primaryColor,
                              onFilterTap: (filter) {
                                ref
                                    .read(menuProvider.notifier)
                                    .setStockFilter(filter);
                                context.go(Routes.menu);
                              },
                              onSeeAll: () => context.go(Routes.menu),
                            ),
                          );
                        },
                      ),
                    ),

                  // Quick Actions
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 20.h, 20.w, 0),
                      child: _PrimaryAction(
                        icon: Icons.add,
                        label: 'orders.createOrder'.tr,
                        onTap: () => context.push(Routes.createOrder),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 0),
                      child: Wrap(
                        spacing: 8.w,
                        runSpacing: 8.h,
                        children: [
                          if (expiredOrders.isNotEmpty)
                            _CompactAction(
                              icon: Icons.timer_off_outlined,
                              label: 'orders.expiredAction'.trParams({
                                'count': expiredOrders.length.toString(),
                              }),
                              isDark: isDark,
                              accentColor: AppColors.warning,
                              onTap: () =>
                                  context.go(Routes.ordersPath(tab: 'expired')),
                            ),
                          if (activePickupCount > 0)
                            _CompactAction(
                              icon: Icons.storefront_rounded,
                              label:
                                  '${'orders.filterPickup'.tr} ($activePickupCount)',
                              isDark: isDark,
                              accentColor: AppColors.info,
                              onTap: () => context.go(Routes.orders),
                            ),
                          _CompactAction(
                            icon: Icons.picture_as_pdf_outlined,
                            label: 'monthlyExports.title'.tr,
                            isDark: isDark,
                            onTap: () => context.push(Routes.monthlyExports),
                          ),
                          _CompactAction(
                            icon: Icons.support_agent_outlined,
                            label: 'support.title'.tr,
                            isDark: isDark,
                            onTap: () => context.push(Routes.support),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Tour section - only show before the seller has any orders.
                  if (!ordersState.isLoading &&
                      ordersState.orders.isEmpty &&
                      !ref.watch(tourProvider).isDismissedFromHome)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20.w, 12.h, 20.w, 0),
                        child: const TourSectionWidget(),
                      ),
                    ),

                  // New Orders Header
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(20.w, 28.h, 20.w, 12.h),
                      child: Row(
                        key: TourKeys.homePendingOrdersKey,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'orders.pending'.tr,
                            style: TextStyle(
                              fontSize: 15.sp,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? DarkColors.textPrimary
                                  : LightColors.textPrimary,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (availableNewOrderStatuses.length > 1) ...[
                                _NewOrdersStatusFilter(
                                  statuses: availableNewOrderStatuses,
                                  selectedStatus: selectedNewOrderStatus,
                                  isDark: isDark,
                                  onSelected: (status) {
                                    setState(
                                      () => _newOrdersStatusFilter = status,
                                    );
                                  },
                                ),
                                SizedBox(width: 10.w),
                              ],
                              GestureDetector(
                                onTap: () => context.go(Routes.orders),
                                child: Text(
                                  'common.seeAll'.tr,
                                  style: TextStyle(
                                    fontSize: 13.sp,
                                    color: primaryColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Orders List
                  if (visibleNewOrders.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(40.w),
                        child: Column(
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 48.w,
                              color: AppColors.success,
                            ),
                            SizedBox(height: 12.h),
                            Text(
                              'orders.noPendingOrders'.tr,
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
                  else
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: 20.w),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final order = visibleNewOrders[index];
                          return RepaintBoundary(
                            child: AnimatedOrderCard(
                              key: ValueKey(order.id),
                              order: order,
                              onTap: () => context.push(
                                Routes.orderDetailsPath(order.id),
                              ),
                            ),
                          );
                        }, childCount: visibleNewOrders.length.clamp(0, 5)),
                      ),
                    ),

                  SliverToBoxAdapter(child: SizedBox(height: 100.h)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewOrdersStatusFilter extends StatelessWidget {
  const _NewOrdersStatusFilter({
    required this.statuses,
    required this.selectedStatus,
    required this.isDark,
    required this.onSelected,
  });

  final List<OrderStatusEnum> statuses;
  final OrderStatusEnum? selectedStatus;
  final bool isDark;
  final ValueChanged<OrderStatusEnum?> onSelected;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final borderColor = isDark ? DarkColors.border : LightColors.border;
    final textColor = selectedStatus == null
        ? primaryColor
        : (isDark ? DarkColors.textPrimary : LightColors.textPrimary);

    return PopupMenuButton<String>(
      initialValue: selectedStatus?.name ?? 'all',
      onSelected: (value) {
        if (value == 'all') {
          onSelected(null);
          return;
        }
        onSelected(statuses.firstWhere((status) => status.name == value));
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(value: 'all', child: Text('orders.all'.tr)),
        for (final status in statuses)
          PopupMenuItem<String>(
            value: status.name,
            child: Text(_newOrderStatusLabel(status)),
          ),
      ],
      color: isDark ? DarkColors.surface : LightColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12.r)),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
        decoration: BoxDecoration(
          color: selectedStatus == null
              ? primaryColor.withValues(alpha: 0.08)
              : (isDark ? DarkColors.surface : LightColors.surface),
          borderRadius: BorderRadius.circular(999.r),
          border: Border.all(
            color: selectedStatus == null
                ? primaryColor.withValues(alpha: 0.35)
                : borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune_rounded, size: 14.w, color: textColor),
            SizedBox(width: 5.w),
            Text(
              selectedStatus == null
                  ? 'orders.all'.tr
                  : _newOrderStatusLabel(selectedStatus!),
              style: TextStyle(
                fontSize: 11.sp,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
            SizedBox(width: 2.w),
            Icon(Icons.arrow_drop_down_rounded, size: 16.w, color: textColor),
          ],
        ),
      ),
    );
  }
}

String _newOrderStatusLabel(OrderStatusEnum status) {
  return switch (status) {
    OrderStatusEnum.pending => 'orders.status.pending'.tr,
    OrderStatusEnum.accepted => 'orders.status.accepted'.tr,
    OrderStatusEnum.searchingForDriver => 'orders.status.searchingForDriver'.tr,
    OrderStatusEnum.driverNotificationSent =>
      'orders.status.driverNotificationSent'.tr,
    _ => status.displayName,
  };
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.value,
    required this.label,
    required this.color,
    required this.isDark,
    this.onTap,
  });

  final String value;
  final String label;
  final Color color;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 14.h, horizontal: 12.w),
          decoration: BoxDecoration(
            color: isDark
                ? DarkColors.surface
                : LightColors.backgroundSecondary,
            borderRadius: BorderRadius.circular(10.r),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 20.sp,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
              SizedBox(height: 2.h),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.sp,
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

class _PrimaryAction extends StatelessWidget {
  const _PrimaryAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 14.h),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(10.r),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18.w, color: Colors.white),
            SizedBox(width: 8.w),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14.sp,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactAction extends StatelessWidget {
  const _CompactAction({
    required this.icon,
    required this.label,
    required this.isDark,
    required this.onTap,
    this.accentColor,
  });

  final IconData icon;
  final String label;
  final bool isDark;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final actionColor = accentColor ?? Theme.of(context).colorScheme.primary;
    final maxWidth = MediaQuery.sizeOf(context).width - 40.w;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999.r),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Ink(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: actionColor.withValues(alpha: isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(999.r),
              border: Border.all(color: actionColor.withValues(alpha: 0.22)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16.w, color: actionColor),
                SizedBox(width: 6.w),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                    ),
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

class _NextRefreshLabel extends StatelessWidget {
  const _NextRefreshLabel({
    required this.seconds,
    required this.isDark,
    required this.isSyncing,
    required this.wasJustRefreshed,
  });

  final int? seconds;
  final bool isDark;
  final bool isSyncing;
  final bool wasJustRefreshed;

  @override
  Widget build(BuildContext context) {
    final color = isDark ? DarkColors.textSecondary : LightColors.textSecondary;
    final String label;
    final IconData icon;
    if (isSyncing) {
      label = 'orders.refreshing'.tr;
      icon = Icons.sync_rounded;
    } else if (wasJustRefreshed) {
      label = 'orders.checkedJustNow'.tr;
      icon = Icons.check_rounded;
    } else {
      label = 'orders.nextRefreshIn'.trParams({'seconds': '$seconds'});
      icon = Icons.sync_rounded;
    }

    return Semantics(
      label: label,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: Row(
          key: ValueKey(label),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSyncing)
              SizedBox(
                width: 13.w,
                height: 13.w,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  valueColor: AlwaysStoppedAnimation(AppColors.primary),
                ),
              )
            else
              Icon(icon, size: 13.w, color: AppColors.primary),
            SizedBox(width: 4.w),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.sp,
                fontWeight: FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RefreshButton extends ConsumerStatefulWidget {
  const _RefreshButton({required this.isDark});

  final bool isDark;

  @override
  ConsumerState<_RefreshButton> createState() => _RefreshButtonState();
}

class _RefreshButtonState extends ConsumerState<_RefreshButton> {
  bool _isRefreshing = false;

  Future<void> _handleRefresh() async {
    if (_isRefreshing) return;

    setState(() => _isRefreshing = true);

    try {
      await ref.read(ordersProvider.notifier).refreshOrders();
      final selectedRestaurant = ref.read(selectedRestaurantProvider);
      if (selectedRestaurant != null) {
        await ref
            .read(restaurantProvider.notifier)
            .fetchRestaurantById(selectedRestaurant.id);
      }
    } finally {
      if (mounted) {
        setState(() => _isRefreshing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: _isRefreshing ? null : _handleRefresh,
      icon: _isRefreshing
          ? SizedBox(
              width: 20.w,
              height: 20.w,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: widget.isDark
                    ? DarkColors.textPrimary
                    : LightColors.textSecondary,
              ),
            )
          : Icon(
              Icons.refresh_rounded,
              color: widget.isDark
                  ? DarkColors.textPrimary
                  : LightColors.textPrimary,
            ),
    );
  }
}

class _NotificationIconButton extends ConsumerWidget {
  const _NotificationIconButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = ref.watch(unreadNotificationsCountProvider);
    return UnreadNotificationButton(
      unreadCount: unreadCount,
      label: unreadCount > 0
          ? 'notifications.unreadCount'.trParams({'count': '$unreadCount'})
          : 'notifications.noUnread'.tr,
      onPressed: () => context.push(Routes.notifications),
    );
  }
}

class _HeaderStorePill extends StatelessWidget {
  const _HeaderStorePill({
    required this.icon,
    required this.label,
    required this.isDark,
    required this.highlight,
    required this.primaryColor,
  });

  final IconData icon;
  final String label;
  final bool isDark;
  final bool highlight;
  final Color primaryColor;

  @override
  Widget build(BuildContext context) {
    final fg = highlight
        ? primaryColor
        : (isDark ? DarkColors.textSecondary : LightColors.textSecondary);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 3.5.h),
      decoration: BoxDecoration(
        color: highlight
            ? primaryColor.withValues(alpha: isDark ? 0.16 : 0.1)
            : (isDark ? DarkColors.surface : LightColors.backgroundSecondary),
        borderRadius: BorderRadius.circular(8.r),
        border: Border.all(
          color: highlight
              ? primaryColor.withValues(alpha: 0.3)
              : (isDark ? DarkColors.border : LightColors.border).withValues(
                  alpha: 0.65,
                ),
          width: 0.7,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.w, color: fg),
          SizedBox(width: 4.w),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.sp,
              fontWeight: highlight ? FontWeight.w600 : FontWeight.w500,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class _InventoryHealthCard extends StatelessWidget {
  const _InventoryHealthCard({
    required this.menuState,
    required this.isDark,
    required this.primaryColor,
    required this.onFilterTap,
    required this.onSeeAll,
  });

  final MenuState menuState;
  final bool isDark;
  final Color primaryColor;
  final ValueChanged<MenuStockFilter> onFilterTap;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.all(14.w),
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
              GestureDetector(
                onTap: onSeeAll,
                child: Text(
                  'common.seeAll'.tr,
                  style: TextStyle(
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w600,
                    color: primaryColor,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 10.h),
          Row(
            children: [
              _InventoryKpiCell(
                value: '${menuState.outOfStockCount}',
                label: 'menu.stockOutOfStockShort'.tr,
                color: menuState.outOfStockCount > 0
                    ? AppColors.error
                    : (isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary),
                highlighted: menuState.outOfStockCount > 0,
                isDark: isDark,
                onTap: () => onFilterTap(MenuStockFilter.outOfStock),
              ),
              SizedBox(width: 8.w),
              _InventoryKpiCell(
                value: '${menuState.lowStockCount}',
                label: 'menu.stockLowStock'.tr,
                color: menuState.lowStockCount > 0
                    ? AppColors.warningDark
                    : (isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary),
                highlighted: menuState.lowStockCount > 0,
                isDark: isDark,
                onTap: () => onFilterTap(MenuStockFilter.lowStock),
              ),
              SizedBox(width: 8.w),
              _InventoryKpiCell(
                value: '${menuState.trackedCount}/${menuState.items.length}',
                label: 'navigation.catalog'.tr,
                color: primaryColor,
                highlighted: true,
                isDark: isDark,
                onTap: () => onFilterTap(MenuStockFilter.all),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InventoryKpiCell extends StatelessWidget {
  const _InventoryKpiCell({
    required this.value,
    required this.label,
    required this.color,
    required this.highlighted,
    required this.isDark,
    required this.onTap,
  });

  final String value;
  final String label;
  final Color color;
  final bool highlighted;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10.r),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 9.h),
            decoration: BoxDecoration(
              color: highlighted
                  ? color.withValues(alpha: isDark ? 0.14 : 0.08)
                  : (isDark
                        ? DarkColors.background
                        : LightColors.backgroundSecondary),
              borderRadius: BorderRadius.circular(10.r),
              border: Border.all(
                color: highlighted
                    ? color.withValues(alpha: 0.28)
                    : (isDark ? DarkColors.border : LightColors.border)
                          .withValues(alpha: 0.5),
                width: 0.7,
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
                    fontSize: 16.sp,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5.sp,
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
