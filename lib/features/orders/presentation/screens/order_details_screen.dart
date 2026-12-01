import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/i18n/i18n.dart';
import '../../../../core/responsive/responsive.dart';
import '../../../../core/theme/theme.dart';
import '../../../../shared/widgets/widgets.dart';
import '../../../menu/application/menu_notifier.dart';
import '../../../menu/data/models/menu_item_model.dart';
import '../../../restaurant/application/restaurant_state.dart';
import '../../../restaurant/data/models/restaurant_model.dart';
import '../../../tour/utils/tour_keys.dart';
import '../../application/orders_notifier.dart';
import '../../data/models/order_model.dart';
import '../widgets/change_request_history_card.dart';
import '../widgets/driver_dispatch_selector.dart';
import '../widgets/incoming_order_item_editor.dart';
import '../widgets/incoming_order_timer.dart';
import '../widgets/order_api_debug_inspector.dart';
import '../../data/services/pdf_receipt_service.dart';

/// Order details screen
class OrderDetailsScreen extends ConsumerStatefulWidget {
  const OrderDetailsScreen({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<OrderDetailsScreen> createState() => _OrderDetailsScreenState();
}

class _OrderDetailsScreenState extends ConsumerState<OrderDetailsScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  bool _isProcessing = false;
  bool _isLoadingDebugData = false;
  OrderModel? _loadedOrder;
  bool _isLoadingOrder = true;
  bool _hasStartedOrderLoad = false;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );
    _animationController.forward();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOrder();
    });
  }

  @override
  void didUpdateWidget(covariant OrderDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId == widget.orderId) return;

    _loadedOrder = null;
    _isLoadingOrder = true;
    _hasStartedOrderLoad = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadOrder();
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _handleStatusAction(OrderModel order) async {
    if (_isProcessing) return;

    final primaryAction = ref
        .read(ordersProvider.notifier)
        .getPrimaryAllowedAction(order);
    if (order.hasActiveChangeRequest &&
        primaryAction?.normalizedValue != 'REJECTED' &&
        primaryAction?.normalizedValue != 'CANCELLED') {
      await _showPendingChangeRequestProceedDialog(order);
      return;
    }
    if (primaryAction != null &&
        _isServerAction(primaryAction.normalizedValue)) {
      await _handleServerAction(order, primaryAction);
      return;
    }

    // Get the target status for confirmation
    final targetStatus = primaryAction?.status ?? _getTargetStatus(order);
    if (targetStatus == null) return;

    final currentStatusLabel = _getOrderStatusDisplayName(order, order.status);
    final targetStatusLabel =
        primaryAction?.normalizedValue == 'COMPLETED' && order.isPickup
        ? 'orders.completePickup'.tr
        : primaryAction?.normalizedValue == 'RESTAURANT_DELIVERED' &&
              order.isPickup
        ? 'orders.markReadyForPickup'.tr
        : _getOrderStatusDisplayName(order, targetStatus);

    // Show confirmation dialog
    final confirmed = await _showStatusConfirmationDialog(
      order.status,
      targetStatus,
      currentStatusLabel: currentStatusLabel,
      targetStatusLabel: targetStatusLabel,
    );
    if (confirmed != true) return;

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();

    final success = await ref
        .read(ordersProvider.notifier)
        .moveToNextStatus(order.id);

    if (mounted) {
      if (success) {
        _showSuccessSnackBar(
          'orders.statusUpdatedTo'.tr.replaceAll(
            '{status}',
            targetStatusLabel,
          ),
        );
      } else {
        final error = ref.read(ordersProvider).error;
        _showErrorSnackBar(error ?? 'orders.statusUpdateFailed'.tr);
      }
      setState(() => _isProcessing = false);
    }
  }

  bool _isServerAction(String value) {
    return value == 'ACCEPTED' ||
        value == 'REQUEST_DRIVER_NOW' ||
        value == 'SCHEDULE_DRIVER' ||
        value == 'RESCHEDULE_DRIVER' ||
        value == 'REJECTED' ||
        value == 'CANCELLED';
  }

  Future<void> _handleServerAction(
    OrderModel order,
    OrderAllowedAction action,
  ) async {
    if (order.hasActiveChangeRequest &&
        action.normalizedValue != 'REJECTED' &&
        action.normalizedValue != 'CANCELLED') {
      await _showPendingChangeRequestProceedDialog(order);
      return;
    }
    switch (action.normalizedValue) {
      case 'ACCEPTED':
        await _handleAccept(order);
      case 'REQUEST_DRIVER_NOW':
        await _handleDriverDispatch(order, DriverDispatchAction.requestNow);
      case 'SCHEDULE_DRIVER':
        await _handleDriverDispatch(order, DriverDispatchAction.schedule);
      case 'RESCHEDULE_DRIVER':
        await _handleDriverDispatch(order, DriverDispatchAction.reschedule);
      case 'REJECTED':
        await _handleReject(order);
      case 'CANCELLED':
        await _handleCancel(order);
    }
  }

  Future<void> _handleAccept(OrderModel order) async {
    int? delayMinutes;
    final notifier = ref.read(ordersProvider.notifier);
    if (notifier.isDriverDispatchAvailableForOrder(order)) {
      delayMinutes = await showDriverDispatchDelaySelector(
        context,
        order: order,
        preparationTiming: order.canSetPreparationTime,
        preparationMaximum: order.preparationMaxMinutes,
        leadMinutes: order.driverDispatchLeadMinutes ?? 5,
      );
      if (!mounted || delayMinutes == null) return;
    }

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();
    final success = await notifier.acceptOrder(
      order.id,
      driverDispatchDelayMinutes: order.canSetPreparationTime
          ? null
          : delayMinutes,
      preparationTimeMinutes: order.canSetPreparationTime ? delayMinutes : null,
    );
    if (!mounted) return;

    if (success) {
      _showSuccessSnackBar(
        order.canSetPreparationTime && delayMinutes != null
            ? 'orders.preparation.saved'.tr
            : delayMinutes != null && delayMinutes > 0
            ? 'orders.driverRequestScheduled'.tr
            : 'orders.orderAcceptedSuccess'.tr,
      );
    } else {
      _showErrorSnackBar(
        ref.read(ordersProvider).error ?? 'orders.statusUpdateFailed'.tr,
      );
    }
    setState(() => _isProcessing = false);
  }

  Future<void> _handleProposeItemChanges(OrderModel order) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      final orderRestaurantId =
          order.restaurantId ?? order.restaurant?.id.toString();
      final selectedRestaurantId = ref.read(selectedRestaurantIdProvider);
      final targetRestaurantId =
          (orderRestaurantId != null && orderRestaurantId.isNotEmpty)
          ? orderRestaurantId
          : selectedRestaurantId;

      var menuItems = ref.read(menuProvider).items;
      final canReuseLoadedMenu =
          menuItems.isNotEmpty &&
          (orderRestaurantId == null ||
              orderRestaurantId.isEmpty ||
              orderRestaurantId == selectedRestaurantId);
      if (!canReuseLoadedMenu) {
        if (targetRestaurantId != null && targetRestaurantId.isNotEmpty) {
          final res = await ref
              .read(menuRepositoryProvider)
              .getMenuItems(targetRestaurantId);
          menuItems = res.data ?? const <MenuItemModel>[];
        } else {
          menuItems = const <MenuItemModel>[];
        }
      }
      if (!mounted) return;
      final editResult = await showIncomingOrderItemEditorWithReason(
        context,
        order: order,
        menuItems: menuItems,
      );
      if (!mounted || editResult == null) {
        setState(() => _isProcessing = false);
        return;
      }
      final usesChangeRequest =
          order.allowsAction('CHANGE_REQUEST') ||
          (!order.allowsAction('EDIT') && !order.isManual);
      final ok = await ref
          .read(ordersProvider.notifier)
          .editPendingOrderItems(
            order.id,
            editResult.items,
            reason: editResult.reason,
          );
      if (!mounted) return;
      if (ok) {
        _showSuccessSnackBar(
          usesChangeRequest
              ? 'orders.changeRequestSent'.tr
              : 'orders.incoming.itemsUpdated'.tr,
        );
      } else {
        _showErrorSnackBar(
          ref.read(ordersProvider).error ?? 'orders.incoming.editItemsFailed'.tr,
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  String? _customerDialNumber(OrderModel order) {
    final phone = order.phoneNumber.trim();
    if (phone.isEmpty) return null;
    final code = order.countryCode.trim();
    if (phone.startsWith('+') || (code.isNotEmpty && phone.startsWith(code))) {
      return phone;
    }
    return '$code$phone';
  }

  Future<void> _handleOverrideChangeRequest(OrderModel order) async {
    final summary = order.pendingChangeRequest;
    if (_isProcessing || summary == null) return;
    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();
    final ok = await ref
        .read(ordersProvider.notifier)
        .overrideChangeRequest(order.id, summary.id);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    if (ok) {
      _showSuccessSnackBar('orders.changeRequest.overrideApplied'.tr);
    } else {
      _showErrorSnackBar(
        ref.read(ordersProvider).error ??
            'orders.changeRequest.overrideFailed'.tr,
      );
    }
  }

  Future<void> _handleDiscardChangeRequest(OrderModel order) async {
    final summary = order.pendingChangeRequest;
    if (_isProcessing || summary == null) return;
    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();
    final ok = await ref
        .read(ordersProvider.notifier)
        .cancelChangeRequest(order.id, summary.id);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    if (ok) {
      _showSuccessSnackBar('orders.changeRequest.discardSuccess'.tr);
    } else {
      _showErrorSnackBar(
        ref.read(ordersProvider).error ??
            'orders.changeRequest.discardFailed'.tr,
      );
    }
  }

  Future<void> _handleCancelOrderWithConfirmation(OrderModel order) async {
    if (_isProcessing) return;
    if (order.status == OrderStatusEnum.pending) {
      await _handleReject(order);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('orders.changeRequest.cancelRefundTitle'.tr),
        content: Text(
          (order.isCardPayment || order.isPaid)
              ? 'orders.changeRequest.cancelRefundConfirmPaid'.tr
              : 'orders.changeRequest.cancelRefundConfirmUnpaid'.tr,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('common.cancel'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text('orders.cancelOrder'.tr),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _handleCancel(order);
    }
  }

  Future<void> _showPendingChangeRequestProceedDialog(OrderModel order) async {
    final summary = order.pendingChangeRequest;
    final dialNumber = _customerDialNumber(order);
    final canOverride = order.canApplyChangeOverride && summary != null;
    final prev = summary?.previousTotal;
    final prop = summary?.proposedTotal;
    final priceSummary = (prev != null && prop != null)
        ? '€${prev.toStringAsFixed(2)} -> €${prop.toStringAsFixed(2)}'
        : '';

    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.warningDark),
            SizedBox(width: 8.w),
            Expanded(child: Text('orders.changeRequest.noResponseTitle'.tr)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('orders.changeRequest.noResponseBody'.tr),
              SizedBox(height: 10.h),
              Text(
                'orders.changeRequest.suggestCallCustomer'.tr,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              SizedBox(height: 10.h),
              if (canOverride)
                Text(
                  'orders.changeRequest.cashOverrideWarning'.trParams({
                    'totals': priceSummary,
                  }),
                )
              else
                Text('orders.changeRequest.cardMustWaitWarning'.tr),
            ],
          ),
        ),
        actions: [
          if (dialNumber != null)
            TextButton.icon(
              onPressed: () {
                launchUrl(Uri(scheme: 'tel', path: dialNumber));
              },
              icon: const Icon(Icons.call_outlined),
              label: Text('orders.changeRequest.callCustomer'.tr),
            ),
          if (summary != null)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('discard'),
              child: Text('orders.changeRequest.discardKeepOriginal'.tr),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('cancel_order'),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text('orders.changeRequest.cancelAndRefund'.tr),
          ),
          if (canOverride)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('override'),
              child: Text('orders.changeRequest.applyOverrideProceed'.tr),
            )
          else
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop('wait'),
              child: Text('orders.changeRequest.waitCustomer'.tr),
            ),
        ],
      ),
    );

    if (!mounted || choice == null || choice == 'wait') return;
    switch (choice) {
      case 'override':
        await _handleOverrideChangeRequest(order);
      case 'discard':
        await _handleDiscardChangeRequest(order);
      case 'cancel_order':
        await _handleCancelOrderWithConfirmation(order);
    }
  }

  Future<void> _handleDriverDispatch(
    OrderModel order,
    DriverDispatchAction action,
  ) async {
    int? delayMinutes;
    if (action != DriverDispatchAction.requestNow) {
      delayMinutes = await showDriverDispatchDelaySelector(
        context,
        order: order,
        preparationTiming: order.canSetPreparationTime,
        preparationMaximum: order.preparationMaxMinutes,
        leadMinutes: order.driverDispatchLeadMinutes ?? 5,
      );
      if (!mounted || delayMinutes == null) return;
      if (delayMinutes == 0 && !order.canSetPreparationTime) {
        action = DriverDispatchAction.requestNow;
      }
    }

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();
    final notifier = ref.read(ordersProvider.notifier);
    final success = switch (action) {
      DriverDispatchAction.requestNow => await notifier.requestDriverNow(
        order.id,
      ),
      DriverDispatchAction.schedule => await notifier.scheduleDriver(
        order.id,
        delayMinutes!,
        preparationTiming: order.canSetPreparationTime,
      ),
      DriverDispatchAction.reschedule => await notifier.rescheduleDriver(
        order.id,
        delayMinutes!,
        preparationTiming: order.canSetPreparationTime,
      ),
    };
    if (!mounted) return;

    if (success) {
      _showSuccessSnackBar(
        action == DriverDispatchAction.requestNow
            ? 'orders.driverRequestStarted'.tr
            : order.canSetPreparationTime
            ? 'orders.preparation.saved'.tr
            : 'orders.driverRequestScheduled'.tr,
      );
    } else {
      _showErrorSnackBar(
        ref.read(ordersProvider).error ?? 'orders.statusUpdateFailed'.tr,
      );
    }
    setState(() => _isProcessing = false);
  }

  Future<void> _handleCancel(OrderModel order) async {
    setState(() => _isProcessing = true);
    final success = await ref
        .read(ordersProvider.notifier)
        .cancelOrder(order.id);
    if (!mounted) return;
    if (success) {
      _showSuccessSnackBar('orders.orderCancelled'.tr);
    } else {
      _showErrorSnackBar(
        ref.read(ordersProvider).error ?? 'orders.statusUpdateFailed'.tr,
      );
    }
    setState(() => _isProcessing = false);
  }

  Future<void> _handleReject(OrderModel order) async {
    if (_isProcessing) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('orders.rejectOrder'.tr),
        content: Text('orders.rejectConfirmMessage'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('orders.cancel'.tr),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text('orders.rejectOrder'.tr),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();
    final success = await ref
        .read(ordersProvider.notifier)
        .rejectOrder(order.id);
    if (!mounted) return;

    if (success) {
      _showSuccessSnackBar('orders.orderRejectedSuccess'.tr);
    } else {
      _showErrorSnackBar(
        ref.read(ordersProvider).error ?? 'orders.orderRejectFailed'.tr,
      );
    }
    setState(() => _isProcessing = false);
  }

  Future<void> _handleReorder(OrderModel order) async {
    if (_isProcessing) return;

    setState(() => _isProcessing = true);
    HapticFeedback.mediumImpact();

    final createdOrder = await ref
        .read(ordersProvider.notifier)
        .reorderExpiredOrder(order.id);

    if (mounted) {
      if (createdOrder != null) {
        _showSuccessSnackBar('orders.orderCreated'.tr);
      } else {
        final error = ref.read(ordersProvider).error;
        _showErrorSnackBar(error ?? 'errors.unexpected'.tr);
      }

      setState(() => _isProcessing = false);
    }
  }

  OrderStatusEnum? _getTargetStatus(OrderModel order) {
    return ref.read(ordersProvider.notifier).getNextStatusForOrder(order);
  }

  String _getOrderStatusDisplayName(OrderModel order, OrderStatusEnum status) {
    if (order.isPickup) {
      if (status == OrderStatusEnum.restaurantDelivered) {
        return 'orders.statusDesc.ready'.tr;
      }
      if (status == OrderStatusEnum.delivered) {
        return 'orders.completePickup'.tr;
      }
    }
    return _getStatusDisplayName(status);
  }

  String _getStatusDisplayName(OrderStatusEnum status) {
    switch (status) {
      case OrderStatusEnum.pending:
        return 'orders.status.pending'.tr;
      case OrderStatusEnum.searchingForDriver:
        return 'orders.status.searchingForDriver'.tr;
      case OrderStatusEnum.accepted:
        return 'orders.status.accepted'.tr;
      case OrderStatusEnum.driverNotificationSent:
        return 'orders.status.driverNotificationSent'.tr;
      case OrderStatusEnum.onTheWay:
        return 'orders.status.onTheWay'.tr;
      case OrderStatusEnum.delivered:
        return 'orders.status.delivered'.tr;
      case OrderStatusEnum.restaurantDelivered:
        return 'orders.status.restaurantDelivered'.tr;
      case OrderStatusEnum.expired:
        return 'coupons.expired'.tr;
      case OrderStatusEnum.rejected:
        return 'orders.status.rejected'.tr;
      case OrderStatusEnum.cancelled:
        return 'orders.status.cancelled'.tr;
    }
  }

  Future<bool?> _showStatusConfirmationDialog(
    OrderStatusEnum currentStatus,
    OrderStatusEnum targetStatus, {
    String? currentStatusLabel,
    String? targetStatusLabel,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final primaryColor = Theme.of(dialogContext).colorScheme.primary;
        return AlertDialog(
          title: Text('orders.updateStatus'.tr),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('orders.confirmStatusUpdate'.tr),
              SizedBox(height: 16.h),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(12.w),
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8.r),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'orders.from'.tr,
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: Colors.grey,
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            currentStatusLabel ??
                                _getStatusDisplayName(currentStatus),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8.w),
                    child: Icon(Icons.arrow_forward, color: primaryColor),
                  ),
                  Expanded(
                    child: Container(
                      padding: EdgeInsets.all(12.w),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8.r),
                        border: Border.all(
                          color: primaryColor.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            'orders.to'.tr,
                            style: TextStyle(
                              fontSize: 11.sp,
                              color: primaryColor,
                            ),
                          ),
                          SizedBox(height: 4.h),
                          Text(
                            targetStatusLabel ??
                                _getStatusDisplayName(targetStatus),
                            style: TextStyle(
                              fontSize: 13.sp,
                              fontWeight: FontWeight.w600,
                              color: primaryColor,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('common.cancel'.tr),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
              ),
              child: Text('orders.update'.tr),
            ),
          ],
        );
      },
    );
  }

  void _showSuccessSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.check_circle, color: Colors.white, size: 20.w),
            SizedBox(width: 8.w),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(Icons.error_outline, color: Colors.white, size: 20.w),
            SizedBox(width: 8.w),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: AppColors.error,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _loadOrder() async {
    if (_hasStartedOrderLoad) return;

    _hasStartedOrderLoad = true;
    final requestedOrderId = widget.orderId;
    final cachedOrder = ref.read(orderByIdProvider(requestedOrderId));

    if (cachedOrder != null) {
      if (!mounted || widget.orderId != requestedOrderId) return;
      setState(() {
        _loadedOrder = cachedOrder;
        _isLoadingOrder = false;
      });
      return;
    }

    if (mounted) {
      setState(() => _isLoadingOrder = true);
    }

    OrderModel? fetchedOrder;
    try {
      fetchedOrder = await ref
          .read(ordersProvider.notifier)
          .fetchOrderById(requestedOrderId);
    } catch (_) {
      // The notifier normally converts failures to a null result. Keep the
      // screen in a settled state even if a future implementation throws.
    }

    if (!mounted || widget.orderId != requestedOrderId) return;

    setState(() {
      _loadedOrder = fetchedOrder;
      _isLoadingOrder = false;
    });
  }

  void _retryLoadOrder() {
    if (_isLoadingOrder) return;

    setState(() {
      _loadedOrder = null;
      _isLoadingOrder = true;
      _hasStartedOrderLoad = false;
    });
    _loadOrder();
  }

  Future<void> _refreshOrder() async {
    final requestedOrderId = widget.orderId;
    final refreshed = await ref
        .read(ordersProvider.notifier)
        .fetchOrderById(requestedOrderId);
    if (!mounted || widget.orderId != requestedOrderId) return;
    if (refreshed != null) {
      setState(() {
        _loadedOrder = refreshed;
      });
    }
  }

  bool _isOrderGeneralMarket(OrderModel order) {
    final embedded = order.restaurant;
    if (embedded?.storeType != null) {
      return embedded!.isGeneralMarket;
    }
    final orderRestaurantId = order.restaurantId ?? embedded?.id.toString();
    if (orderRestaurantId != null && orderRestaurantId.isNotEmpty) {
      final restaurantState = ref.read(restaurantProvider);
      if (restaurantState is RestaurantLoaded) {
        for (final restaurant in restaurantState.restaurants) {
          if (restaurant.id == orderRestaurantId) {
            return restaurant.isGeneralMarket;
          }
        }
        if (restaurantState.selectedRestaurant?.id == orderRestaurantId) {
          return restaurantState.selectedRestaurant!.isGeneralMarket;
        }
      }
    }
    if (order.restaurantId == null && order.restaurant == null) {
      return ref.read(selectedRestaurantProvider)?.isGeneralMarket == true;
    }
    return false;
  }

  Widget _buildOrderUnavailable({required bool isDark}) {
    return AppScaffold(
      appBar: AppAppBar(title: 'orders.orderDetails'.tr),
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24.w),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isLoadingOrder) ...[
                SizedBox(
                  width: 32.w,
                  height: 32.w,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                SizedBox(height: 16.h),
                Text(
                  'common.loading'.tr,
                  style: TextStyle(
                    fontSize: 16.sp,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
              ] else ...[
                Icon(Icons.error_outline, size: 48.w, color: AppColors.error),
                SizedBox(height: 16.h),
                Text(
                  'orderNotFound'.tr,
                  style: TextStyle(
                    fontSize: 16.sp,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
                SizedBox(height: 12.h),
                TextButton.icon(
                  onPressed: _retryLoadOrder,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text('common.retry'.tr),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(translationsLoadedProvider);
    ref.watch(restaurantProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cachedOrder = ref.watch(orderByIdProvider(widget.orderId));
    final order = cachedOrder ?? _loadedOrder;

    if (order == null) {
      return _buildOrderUnavailable(isDark: isDark);
    }

    final isGeneralMarket = _isOrderGeneralMarket(order);
    final notifier = ref.read(ordersProvider.notifier);
    final primaryAction = notifier.getPrimaryAllowedAction(order);
    final canAccept = notifier.canAcceptOrder(order);
    final showsPickupHandoff =
        order.isPickup &&
        order.status != OrderStatusEnum.rejected &&
        order.status != OrderStatusEnum.cancelled &&
        order.status != OrderStatusEnum.expired;
    final hasCustomerInfo =
        order.customerName.trim().isNotEmpty ||
        order.phoneNumber.trim().isNotEmpty;
    final hasNotes = order.notes != null && order.notes!.trim().isNotEmpty;

    return AppScaffold(
      appBar: AppAppBar(
        title: '${'orders.orderDetails'.tr} #${order.id}',
        actions: [
          IconButton(
            tooltip: 'common.refresh'.tr,
            onPressed: _isProcessing ? null : _refreshOrder,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const ValueKey('order-print-receipt-button'),
            tooltip: 'orders.printReceipt'.tr,
            onPressed: _isProcessing
                ? null
                : () {
                    PdfReceiptService.showReceiptOptions(
                      context,
                      order,
                      restaurantName: order.restaurant?.name,
                      restaurantAddress: order.restaurant?.address,
                      restaurantPhone: order.restaurant?.phone,
                    );
                  },
            icon: const Icon(Icons.print_outlined),
          ),
          if (showOrderApiDebugTools)
            IconButton(
              tooltip: 'Show API debug data',
              onPressed: _isLoadingDebugData
                  ? null
                  : () async {
                      setState(() => _isLoadingDebugData = true);
                      try {
                        await showOrderApiDebugInspector(
                          context: context,
                          ref: ref,
                          order: order,
                        );
                      } catch (e) {
                        if (mounted) {
                          _showErrorSnackBar('Debug fetch failed: $e');
                        }
                      } finally {
                        if (mounted) {
                          setState(() => _isLoadingDebugData = false);
                        }
                      }
                    },
              icon: _isLoadingDebugData
                  ? SizedBox(
                      width: 18.w,
                      height: 18.w,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.primary,
                      ),
                    )
                  : const Icon(Icons.data_object_rounded),
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: Breakpoints.maxContentWidth,
          ),
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: RefreshIndicator(
              onRefresh: _refreshOrder,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppSpacing.screenPadding,
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Status timeline
                  KeyedSubtree(
                    key: TourKeys.orderStatusTimelineKey,
                    child: _OrderStatusTimeline(
                      order: order,
                      isDark: isDark,
                      isGeneralMarket: isGeneralMarket,
                    ),
                  ),
                  if (showsPickupHandoff) ...[
                    SizedBox(height: 16.h),
                    _PickupCounterHandoffCard(
                      key: const ValueKey('pickup-handoff-strip'),
                      order: order,
                      isDark: isDark,
                      primaryActionValue: primaryAction?.normalizedValue,
                      canAccept: canAccept,
                      isProcessing: _isProcessing,
                      onPrimaryAction: () => _handleStatusAction(order),
                    ),
                  ],
                  SizedBox(height: 24.h),

                  // Order info (type, fulfillment, payment, manual indicator)
                  _OrderInfoCard(
                    key: const ValueKey('order-details-info-card'),
                    order: order,
                    isDark: isDark,
                    isGeneralMarket: isGeneralMarket,
                  ),
                  SizedBox(height: 20.h),

                  if (!showsPickupHandoff && hasCustomerInfo) ...[
                    _SectionTitle(
                      title: 'orders.customerInfo'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    _CustomerInfoCard(
                      key: const ValueKey('order-customer-card'),
                      order: order,
                      isDark: isDark,
                    ),
                    SizedBox(height: 20.h),
                  ],

                  if (hasNotes) ...[
                    _SectionTitle(
                      title: order.isPickup
                          ? 'orders.pickupNotes'.tr
                          : 'orders.deliveryInstructions'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    _OrderNotesCard(
                      key: const ValueKey('order-notes-card'),
                      notes: order.notes!.trim(),
                      isPickup: order.isPickup,
                      isDark: isDark,
                    ),
                    SizedBox(height: 20.h),
                  ],

                  if (order.hasActiveChangeRequest) ...[
                    _PendingChangeRequestBanner(
                      summary: order.pendingChangeRequest,
                      isDark: isDark,
                      onExpired: _refreshOrder,
                      onResolve: () =>
                          _showPendingChangeRequestProceedDialog(order),
                      canCallCustomer: _customerDialNumber(order) != null,
                      onCallCustomer: _customerDialNumber(order) != null
                          ? () => launchUrl(
                                Uri(
                                  scheme: 'tel',
                                  path: _customerDialNumber(order),
                                ),
                              )
                          : null,
                    ),
                    SizedBox(height: 20.h),
                  ],

                  // Backend-owned driver dispatch state and countdown
                  if (!order.isPickup &&
                      !order.isCompleted &&
                      order.status != OrderStatusEnum.onTheWay &&
                      (order.driverDispatchStatus != null ||
                          order.hasDriverDispatchTimer ||
                          order.showPreparationEstimate)) ...[
                    _SectionTitle(
                      title: order.hasPreparationEstimate
                          ? 'orders.preparation.timingSection'.tr
                          : 'orders.driverDispatch'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    IncomingOrderTimer(
                      order: order,
                      textPrimary: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                      textSecondary: isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary,
                      onRefresh: () async {
                        await ref
                            .read(ordersProvider.notifier)
                            .fetchOrderById(order.id);
                      },
                    ),
                    SizedBox(height: 20.h),
                  ],

                  // Pickup location / Delivery addresses
                  _SectionTitle(
                    title: order.isPickup
                        ? 'orders.pickupLocation'.tr
                        : 'orders.addresses'.tr,
                    isDark: isDark,
                  ),
                  SizedBox(height: 12.h),
                  _AddressesCard(order: order, isDark: isDark),
                  SizedBox(height: 20.h),

                  // Driver info (if assigned on delivery orders)
                  if (!order.isPickup && order.driver != null) ...[
                    _SectionTitle(
                      title: 'orders.driverInfo'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    _DriverCard(driver: order.driver!, isDark: isDark),
                    SizedBox(height: 20.h),
                  ],

                  // Delivery options (vehicle type)
                  if (!order.isPickup &&
                      order.requestedVehicleType != null) ...[
                    _SectionTitle(
                      title: 'orders.deliveryOptions'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    _DeliveryOptionsCard(order: order, isDark: isDark),
                    SizedBox(height: 20.h),
                  ],

                  // Customer attachments (General Market prescriptions, notes, lists)
                  if (order.hasAttachments) ...[
                    _SectionTitle(
                      title: 'orders.attachments'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    _OrderAttachmentsCard(
                      attachments: order.attachments,
                      isDark: isDark,
                      onRefreshOrder: _refreshOrder,
                    ),
                    SizedBox(height: 20.h),
                  ],

                  // Order items
                  KeyedSubtree(
                    key: TourKeys.orderItemsSectionKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle(
                          title: 'orders.orderItems'.tr,
                          isDark: isDark,
                        ),
                        SizedBox(height: 12.h),
                        _OrderItemsCard(order: order, isDark: isDark),
                      ],
                    ),
                  ),
                  SizedBox(height: 20.h),

                  // Coupon info (if applied)
                  if (order.coupon != null) ...[
                    _SectionTitle(
                      title: 'orders.couponApplied'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    _CouponCard(coupon: order.coupon!, isDark: isDark),
                    SizedBox(height: 20.h),
                  ],

                  // Payment summary
                  KeyedSubtree(
                    key: TourKeys.orderPaymentSummaryKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _SectionTitle(
                          title: 'orders.payment'.tr,
                          isDark: isDark,
                        ),
                        SizedBox(height: 12.h),
                        _PaymentSummaryCard(order: order, isDark: isDark),
                      ],
                    ),
                  ),
                  SizedBox(height: 20.h),

                  if (order.resolvedChangeRequests.isNotEmpty) ...[
                    _SectionTitle(
                      title: 'orders.changeRequest.historyTitle'.tr,
                      isDark: isDark,
                    ),
                    SizedBox(height: 12.h),
                    ChangeRequestHistoryCard(
                      requests: order.resolvedChangeRequests,
                      isDark: isDark,
                    ),
                    SizedBox(height: 20.h),
                  ],
                  SizedBox(height: 4.h),

                  // Action buttons based on status
                  _buildActionButtons(order, isDark),
                  SizedBox(height: 24.h),
                ],
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButtons(OrderModel order, bool isDark) {
    final status = order.status;
    final notifier = ref.read(ordersProvider.notifier);
    final actionButtons = <Widget>[];

    if (status == OrderStatusEnum.expired) {
      actionButtons.add(
        AppButton(
          label: 'orders.reorder'.tr,
          icon: Icons.refresh_rounded,
          isLoading: _isProcessing,
          onPressed: () => _handleReorder(order),
          isFullWidth: true,
        ),
      );
      return _ActionButtonStack(children: actionButtons);
    }

    final primaryAction = notifier.getPrimaryAllowedAction(order);

    // Terminal orders only retain edit/reorder actions above unless the server
    // supplies a valid forward action (e.g. PICKUP Ready -> COMPLETED).
    if ((status == OrderStatusEnum.delivered ||
            status == OrderStatusEnum.restaurantDelivered ||
            status == OrderStatusEnum.rejected ||
            status == OrderStatusEnum.cancelled) &&
        primaryAction == null) {
      return _ActionButtonStack(children: actionButtons);
    }
    final canChangeItems =
        !order.isCompleted &&
        !order.hasActiveChangeRequest &&
        (order.canEditLiveOrder ||
            ((order.status == OrderStatusEnum.pending ||
                    (order.status == OrderStatusEnum.accepted &&
                        order.driver == null &&
                        (order.assignedDriverId == null ||
                            order.assignedDriverId!.isEmpty))) &&
                !order.isPaid &&
                order.isManual &&
                order.allowedActions.isEmpty));
    if (canChangeItems) {
      actionButtons.add(
        AppButton(
          label: 'orders.incoming.editItems'.tr,
          icon: Icons.edit_note_rounded,
          variant: AppButtonVariant.secondary,
          isLoading: _isProcessing,
          onPressed: () => _handleProposeItemChanges(order),
          isFullWidth: true,
        ),
      );
    }

    if (primaryAction != null) {
      final isDanger =
          primaryAction.normalizedValue == 'REJECTED' ||
          primaryAction.normalizedValue == 'CANCELLED';
      final isAcceptBlocked =
          primaryAction.normalizedValue == 'ACCEPTED' &&
          !notifier.canAcceptOrder(order);
      actionButtons.add(
        AppButton(
          label: isAcceptBlocked
              ? 'orders.awaitingCustomerApproval'.tr
              : _getActionLabel(primaryAction, order),
          icon: isAcceptBlocked
              ? Icons.hourglass_top_rounded
              : _getActionIcon(
                  primaryAction,
                  order,
                  isGeneralMarket: _isOrderGeneralMarket(order),
                ),
          variant: isDanger
              ? AppButtonVariant.danger
              : AppButtonVariant.primary,
          isLoading: _isProcessing,
          onPressed: isAcceptBlocked ? null : () => _handleStatusAction(order),
          isFullWidth: true,
        ),
      );
    }

    // A scheduled order exposes both a fast path and a deliberate reschedule
    // path. The server's allowed_actions list is the source of truth.
    if (order.allowsAction('RESCHEDULE_DRIVER') &&
        primaryAction?.normalizedValue == 'REQUEST_DRIVER_NOW') {
      actionButtons.add(
        AppButton(
          label: (order.canSetPreparationTime
              ? 'orders.preparation.title'.tr
              : 'orders.changeDriverRequestTime'.tr),
          icon: Icons.schedule_rounded,
          variant: AppButtonVariant.secondary,
          isLoading: _isProcessing,
          onPressed: () => _handleServerAction(
            order,
            const OrderAllowedAction(value: 'RESCHEDULE_DRIVER'),
          ),
          isFullWidth: true,
        ),
      );
    }

    if (notifier.canRejectOrder(order) &&
        primaryAction?.normalizedValue != 'REJECTED') {
      actionButtons.add(
        AppButton(
          label: 'orders.rejectOrder'.tr,
          icon: Icons.close_rounded,
          variant: AppButtonVariant.danger,
          isLoading: _isProcessing,
          onPressed: () => _handleReject(order),
          isFullWidth: true,
        ),
      );
    }

    if (notifier.canCancelOrder(order) &&
        primaryAction?.normalizedValue != 'CANCELLED') {
      actionButtons.add(
        AppButton(
          label: 'orders.cancelOrder'.tr,
          icon: Icons.block_rounded,
          variant: AppButtonVariant.outline,
          isLoading: _isProcessing,
          onPressed: () => _handleCancel(order),
          isFullWidth: true,
        ),
      );
    }

    return _ActionButtonStack(children: actionButtons);
  }

  String _getActionLabel(OrderAllowedAction action, OrderModel order) {
    switch (action.normalizedValue) {
      case 'ACCEPTED':
        return 'orders.acceptOrder'.tr;
      case 'REQUEST_DRIVER_NOW':
        return 'orders.requestDriverNow'.tr;
      case 'SCHEDULE_DRIVER':
        return order.canSetPreparationTime
            ? 'orders.preparation.title'.tr
            : 'orders.scheduleDriver'.tr;
      case 'RESCHEDULE_DRIVER':
        return (order.canSetPreparationTime
            ? 'orders.preparation.title'.tr
            : 'orders.changeDriverRequestTime'.tr);
      case 'REJECTED':
        return 'orders.rejectOrder'.tr;
      case 'CANCELLED':
        return 'orders.cancelOrder'.tr;
      case 'COMPLETED':
        return order.isPickup
            ? 'orders.completePickup'.tr
            : (action.label ?? action.value);
      case 'RESTAURANT_DELIVERED':
        return order.isPickup
            ? 'orders.markReadyForPickup'.tr
            : _getActionLabelForStatus(action.status!);
      default:
        return action.status == null
            ? (action.label ?? action.value)
            : _getActionLabelForStatus(action.status!, isPickup: order.isPickup);
    }
  }

  String _getActionLabelForStatus(
    OrderStatusEnum status, {
    bool isPickup = false,
  }) {
    switch (status) {
      case OrderStatusEnum.accepted:
        return 'orders.acceptOrder'.tr;
      case OrderStatusEnum.searchingForDriver:
        return 'orders.requestDriver'.tr;
      case OrderStatusEnum.onTheWay:
        return 'orders.markOnTheWay'.tr;
      case OrderStatusEnum.delivered:
        return isPickup ? 'orders.completePickup'.tr : 'orders.markDelivered'.tr;
      case OrderStatusEnum.restaurantDelivered:
        return isPickup
            ? 'orders.markReadyForPickup'.tr
            : 'orders.markRestaurantDelivered'.tr;
      default:
        return _getStatusDisplayName(status);
    }
  }

  IconData _getActionIcon(
    OrderAllowedAction action,
    OrderModel order, {
    bool isGeneralMarket = false,
  }) {
    switch (action.normalizedValue) {
      case 'ACCEPTED':
        return (order.isPickup || isGeneralMarket)
            ? Icons.shopping_bag_rounded
            : Icons.restaurant_menu_rounded;
      case 'RESTAURANT_DELIVERED':
        return order.isPickup
            ? Icons.storefront_rounded
            : Icons.check_circle_rounded;
      case 'COMPLETED':
        return order.isPickup
            ? Icons.how_to_reg_rounded
            : Icons.check_circle_rounded;
      case 'REQUEST_DRIVER_NOW':
      case 'SCHEDULE_DRIVER':
      case 'RESCHEDULE_DRIVER':
        return Icons.delivery_dining_rounded;
      case 'REJECTED':
        return Icons.close_rounded;
      case 'CANCELLED':
        return Icons.block_rounded;
      default:
        return action.status == null
            ? Icons.touch_app_rounded
            : _getStatusIcon(action.status!);
    }
  }

  IconData _getStatusIcon(OrderStatusEnum status) {
    switch (status) {
      case OrderStatusEnum.pending:
        return Icons.fiber_new_rounded; // New order indicator
      case OrderStatusEnum.searchingForDriver:
        return Icons.person_search_rounded; // Searching for driver
      case OrderStatusEnum.driverNotificationSent:
        return Icons.notifications_active_rounded; // Driver notified
      case OrderStatusEnum.accepted:
        return Icons.restaurant_menu_rounded; // Preparing food
      case OrderStatusEnum.onTheWay:
        return Icons.delivery_dining_rounded; // On delivery
      case OrderStatusEnum.delivered:
      case OrderStatusEnum.restaurantDelivered:
        return Icons.check_circle_rounded; // Delivered (final success)
      case OrderStatusEnum.expired:
        return Icons.timer_off_rounded; // Expired before completion
      case OrderStatusEnum.rejected:
        return Icons.cancel_rounded; // Rejected
      case OrderStatusEnum.cancelled:
        return Icons.block_rounded; // Cancelled
    }
  }
}

class _ActionButtonStack extends StatelessWidget {
  const _ActionButtonStack({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: 10.h),
          children[i],
        ],
      ],
    );
  }
}

class _PickupCounterHandoffCard extends StatelessWidget {
  const _PickupCounterHandoffCard({
    super.key,
    required this.order,
    required this.isDark,
    required this.primaryActionValue,
    required this.canAccept,
    required this.isProcessing,
    required this.onPrimaryAction,
  });

  final OrderModel order;
  final bool isDark;
  final String? primaryActionValue;
  final bool canAccept;
  final bool isProcessing;
  final VoidCallback onPrimaryAction;

  String _stageLabel() {
    switch (order.status) {
      case OrderStatusEnum.pending:
        return 'orders.pickupStagePending'.tr;
      case OrderStatusEnum.accepted:
      case OrderStatusEnum.searchingForDriver:
      case OrderStatusEnum.driverNotificationSent:
        return 'orders.pickupStagePreparing'.tr;
      case OrderStatusEnum.restaurantDelivered:
        return 'orders.pickupStageReady'.tr;
      case OrderStatusEnum.delivered:
      case OrderStatusEnum.onTheWay:
        return 'orders.pickupStageCompleted'.tr;
      case OrderStatusEnum.expired:
      case OrderStatusEnum.rejected:
      case OrderStatusEnum.cancelled:
        return '';
    }
  }

  String? _ctaLabel() {
    switch (primaryActionValue) {
      case 'ACCEPTED':
        return canAccept ? 'orders.pickupAcceptCta'.tr : null;
      case 'RESTAURANT_DELIVERED':
        return 'orders.pickupMarkReadyCta'.tr;
      case 'COMPLETED':
        return 'orders.pickupHandedOverCta'.tr;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalUnits = order.items.fold<int>(0, (s, item) => s + item.quantity);
    final cashDue = order.cashAmountDue ?? (order.isPaid ? 0.0 : order.total);
    final cardDue = order.cardAmountDue ?? 0.0;
    final hasUnpaidCard = !order.isPaid && cardDue > 0.0001;
    final isCashFree = !hasUnpaidCard && (order.isPaid || cashDue <= 0.0001);
    final ctaLabel = _ctaLabel();
    final phone = order.phoneNumber.trim();
    final fullPhone = '${order.countryCode}$phone'.replaceAll(' ', '');

    return AppCard(
      backgroundColor: AppColors.info.withValues(alpha: isDark ? 0.14 : 0.07),
      borderColor: AppColors.info.withValues(alpha: 0.35),
      borderWidth: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(7.w),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(9.r),
                ),
                child: Icon(
                  Icons.storefront_rounded,
                  color: AppColors.info,
                  size: 18.w,
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Text(
                  'orders.pickupCounterHandoff'.tr,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w700,
                    color: AppColors.info,
                  ),
                ),
              ),
              Container(
                padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(8.r),
                ),
                child: Text(
                  _stageLabel(),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: FontWeight.w600,
                    color: AppColors.info,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 12.h),
          Container(
            padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 10.h),
            decoration: BoxDecoration(
              color: isDark ? DarkColors.surface : Colors.white,
              borderRadius: BorderRadius.circular(10.r),
              border: Border.all(
                color: AppColors.info.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'orders.pickupCodeLabel'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                      ),
                      SizedBox(height: 2.h),
                      Text(
                        '#${order.id}',
                        style: TextStyle(
                          fontSize: 22.sp,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? DarkColors.textPrimary
                              : LightColors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'orders.pickupCodeLabel'.tr,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: '#${order.id}'));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('orders.pickupCodeCopied'.tr),
                        backgroundColor: AppColors.info,
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  icon: Icon(
                    Icons.copy_rounded,
                    size: 19.w,
                    color: AppColors.info,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 10.h),
          Row(
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 16.w,
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
              ),
              SizedBox(width: 8.w),
              Expanded(
                child: Text(
                  phone.isNotEmpty
                      ? '${order.customerName} · ${order.formattedPhone}'
                      : order.customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5.sp,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
              ),
              if (phone.isNotEmpty)
                IconButton(
                  onPressed: () {
                    final uri = Uri(scheme: 'tel', path: fullPhone);
                    launchUrl(uri);
                  },
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  icon: Icon(
                    Icons.call_outlined,
                    size: 17.w,
                    color: AppColors.info,
                  ),
                ),
            ],
          ),
          SizedBox(height: 6.h),
          Builder(
            builder: (context) {
              final IconData payIcon;
              final Color payColor;
              final String payLabel;

              if (order.isFullyPaidByGiftCard) {
                payIcon = Icons.card_giftcard_rounded;
                payColor = AppColors.success;
                payLabel =
                    '$totalUnits ${'orders.items'.tr} · ${'orders.pickupGiftCardFull'.tr}';
              } else if (order.isPartiallyPaidByGiftCard &&
                  !isCashFree &&
                  !hasUnpaidCard) {
                payIcon = Icons.card_giftcard_rounded;
                payColor = AppColors.warningDark;
                payLabel =
                    '$totalUnits ${'orders.items'.tr} · ${'orders.pickupGiftCardPlusCash'.trParams({
                      'gift': '€${order.giftCardAmountApplied!.toStringAsFixed(2)}',
                      'cash': '€${cashDue.toStringAsFixed(2)}',
                    })}';
              } else if (hasUnpaidCard) {
                payIcon = Icons.credit_card_outlined;
                payColor = AppColors.warningDark;
                payLabel =
                    '$totalUnits ${'orders.items'.tr} · ${'orders.cardDue'.tr}: €${cardDue.toStringAsFixed(2)}';
              } else if (order.isPartiallyPaidByGiftCard && isCashFree) {
                payIcon = Icons.card_giftcard_rounded;
                payColor = AppColors.success;
                payLabel =
                    '$totalUnits ${'orders.items'.tr} · ${'orders.pickupGiftCardPlusCard'.trParams({
                      'gift': '€${order.giftCardAmountApplied!.toStringAsFixed(2)}',
                    })}';
              } else if (isCashFree) {
                payIcon = Icons.verified_outlined;
                payColor = AppColors.success;
                payLabel =
                    '$totalUnits ${'orders.items'.tr} · ${'orders.pickupPaidOnline'.tr}';
              } else {
                payIcon = Icons.payments_outlined;
                payColor = AppColors.warningDark;
                payLabel =
                    '$totalUnits ${'orders.items'.tr} · ${'orders.pickupCollectCash'.trParams({'amount': '€${cashDue.toStringAsFixed(2)}'})}';
              }

              return Row(
                children: [
                  Icon(payIcon, size: 16.w, color: payColor),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      payLabel,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                        color: payColor,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (order.hasAttachments) ...[
            SizedBox(height: 6.h),
            Row(
              children: [
                Icon(
                  Icons.attach_file_rounded,
                  size: 16.w,
                  color: AppColors.info,
                ),
                SizedBox(width: 8.w),
                Expanded(
                  child: Text(
                    'orders.pickupAttachmentsChecklist'.trParams({
                      'count': '${order.attachments.length}',
                    }),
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
          ],
          if (order.hasActiveChangeRequest) ...[
            SizedBox(height: 8.h),
            Row(
              children: [
                Icon(
                  Icons.hourglass_top_rounded,
                  size: 15.w,
                  color: AppColors.warningDark,
                ),
                SizedBox(width: 6.w),
                Expanded(
                  child: Text(
                    'orders.changeRequestPendingShort'.tr,
                    style: TextStyle(
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.w600,
                      color: AppColors.warningDark,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (ctaLabel != null) ...[
            SizedBox(height: 12.h),
            FilledButton.icon(
              key: const ValueKey('pickup-handoff-cta'),
              onPressed: isProcessing ? null : onPrimaryAction,
              style: FilledButton.styleFrom(
                backgroundColor: primaryActionValue == 'COMPLETED'
                    ? AppColors.success
                    : AppColors.info,
                padding: EdgeInsets.symmetric(vertical: 11.h),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10.r),
                ),
              ),
              icon: isProcessing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      primaryActionValue == 'COMPLETED'
                          ? Icons.how_to_reg_rounded
                          : (primaryActionValue == 'RESTAURANT_DELIVERED'
                                ? Icons.storefront_rounded
                                : Icons.check_circle_outline_rounded),
                      size: 18,
                    ),
              label: Text(ctaLabel),
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.isDark});

  final String title;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 16.sp,
        fontWeight: FontWeight.w600,
        color: isDark ? DarkColors.textPrimary : LightColors.textPrimary,
      ),
    );
  }
}

/// Animated status timeline showing order progress
class _OrderStatusTimeline extends StatelessWidget {
  const _OrderStatusTimeline({
    required this.order,
    required this.isDark,
    this.isGeneralMarket = false,
  });

  final OrderModel order;
  final bool isDark;
  final bool isGeneralMarket;

  @override
  Widget build(BuildContext context) {
    final isPickup = order.isPickup;
    final progress = _getProgress(order.status, isPickup: isPickup);
    final isRestaurantDelivered =
        order.status == OrderStatusEnum.restaurantDelivered;

    return Container(
      padding: EdgeInsets.all(16.w),
      decoration: BoxDecoration(
        color: isDark ? DarkColors.surface : LightColors.surface,
        borderRadius: BorderRadius.circular(12.r),
        border: Border.all(
          color: isDark ? DarkColors.border : LightColors.border,
          width: 0.5,
        ),
      ),
      child: Column(
        children: [
          // Order ID row
          Container(
            padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
            decoration: BoxDecoration(
              color: isDark
                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.1)
                  : Theme.of(
                      context,
                    ).colorScheme.primary.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(8.r),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.tag,
                  size: 16.w,
                  color: Theme.of(context).colorScheme.primary,
                ),
                SizedBox(width: 6.w),
                Text(
                  '${'orders.orderId'.tr}: ',
                  style: TextStyle(
                    fontSize: 13.sp,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
                Text(
                  '#${order.id}',
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 16.h),
          // Current status header
          Row(
            children: [
              Container(
                width: 48.w,
                height: 48.w,
                decoration: BoxDecoration(
                  color: _getStatusColor(order.status).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Icon(
                  _getStatusIcon(
                    order.status,
                    isPickup: isPickup,
                    isGeneralMarket: isGeneralMarket,
                  ),
                  color: _getStatusColor(order.status),
                  size: 24.w,
                ),
              ),
              SizedBox(width: 16.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _getStatusLabel(order.status, isPickup: isPickup),
                      style: TextStyle(
                        fontSize: 18.sp,
                        fontWeight: FontWeight.bold,
                        color: _getStatusColor(order.status),
                      ),
                    ),
                    Text(
                      _getStatusDescription(
                        order.status,
                        isPickup: isPickup,
                        isGeneralMarket: isGeneralMarket,
                      ),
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
              if (order.isPaid)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
                  decoration: BoxDecoration(
                    color: AppColors.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6.r),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle,
                        color: AppColors.success,
                        size: 14.w,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'orders.paid'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w600,
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          SizedBox(height: 20.h),

          // Simple progress timeline with 4 milestones
          if (order.status != OrderStatusEnum.rejected &&
              order.status != OrderStatusEnum.cancelled &&
              order.status != OrderStatusEnum.expired) ...[
            // Progress bar
            _SimpleProgressBar(
              progress: progress,
              isDark: isDark,
              isPickup: isPickup,
            ),
            SizedBox(height: 8.h),
            // Milestone labels
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: isPickup
                  ? [
                      _MilestoneLabel(
                        label: 'orders.statusShort.pending'.tr,
                        isActive: progress >= 0,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.statusShort.accepted'.tr,
                        isActive: progress >= 0.35,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.statusShort.ready'.tr,
                        isActive: progress >= 0.72,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.pickupHandedOverShort'.tr,
                        isActive: progress >= 1.0,
                        isDark: isDark,
                      ),
                    ]
                  : isRestaurantDelivered
                  ? [
                      _MilestoneLabel(
                        label: 'orders.statusShort.pending'.tr,
                        isActive: true,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.status.restaurantDelivered'.tr,
                        isActive: true,
                        isDark: isDark,
                      ),
                    ]
                  : [
                      _MilestoneLabel(
                        label: 'orders.statusShort.pending'.tr,
                        isActive: progress >= 0,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.statusShort.accepted'.tr,
                        isActive: progress >= 0.5,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.statusShort.onTheWay'.tr,
                        isActive: progress >= 0.75,
                        isDark: isDark,
                      ),
                      _MilestoneLabel(
                        label: 'orders.statusShort.done'.tr,
                        isActive: progress >= 1.0,
                        isDark: isDark,
                      ),
                    ],
            ),
          ] else ...[
            Container(
              padding: EdgeInsets.all(12.w),
              decoration: BoxDecoration(
                color:
                    (order.status == OrderStatusEnum.rejected
                            ? AppColors.error
                            : AppColors.warning)
                        .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: Row(
                children: [
                  Icon(
                    order.status == OrderStatusEnum.rejected
                        ? Icons.cancel
                        : order.status == OrderStatusEnum.expired
                        ? Icons.timer_off
                        : Icons.block,
                    color: order.status == OrderStatusEnum.rejected
                        ? AppColors.error
                        : AppColors.warning,
                    size: 20.w,
                  ),
                  SizedBox(width: 8.w),
                  Text(
                    order.status == OrderStatusEnum.rejected
                        ? 'orders.orderRejected'.tr
                        : order.status == OrderStatusEnum.expired
                        ? 'coupons.expired'.tr
                        : 'orders.orderCancelled'.tr,
                    style: TextStyle(
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w500,
                      color: order.status == OrderStatusEnum.rejected
                          ? AppColors.error
                          : AppColors.warning,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Calculate progress value (0.0 to 1.0) for the progress bar
  double _getProgress(OrderStatusEnum status, {bool isPickup = false}) {
    if (isPickup) {
      switch (status) {
        case OrderStatusEnum.pending:
          return 0.0;
        case OrderStatusEnum.accepted:
        case OrderStatusEnum.searchingForDriver:
        case OrderStatusEnum.driverNotificationSent:
          return 0.35;
        case OrderStatusEnum.restaurantDelivered:
          return 0.72;
        case OrderStatusEnum.delivered:
        case OrderStatusEnum.onTheWay:
          return 1.0;
        case OrderStatusEnum.expired:
        case OrderStatusEnum.rejected:
        case OrderStatusEnum.cancelled:
          return 0.0;
      }
    }
    switch (status) {
      case OrderStatusEnum.pending:
        return 0.0;
      case OrderStatusEnum.searchingForDriver:
        return 0.15;
      case OrderStatusEnum.driverNotificationSent:
        return 0.35;
      case OrderStatusEnum.accepted:
        return 0.5;
      case OrderStatusEnum.onTheWay:
        return 0.75;
      case OrderStatusEnum.delivered:
      case OrderStatusEnum.restaurantDelivered:
        return 1.0;
      case OrderStatusEnum.expired:
      case OrderStatusEnum.rejected:
      case OrderStatusEnum.cancelled:
        return 0.0;
    }
  }

  Color _getStatusColor(OrderStatusEnum status) {
    switch (status) {
      case OrderStatusEnum.pending:
        return const Color(0xFFFF9800); // Orange - New order waiting
      case OrderStatusEnum.searchingForDriver:
        return const Color(0xFF2196F3); // Blue - Searching
      case OrderStatusEnum.driverNotificationSent:
        return const Color(0xFF9C27B0); // Purple - Driver notified
      case OrderStatusEnum.accepted:
        return const Color(0xFF00BCD4); // Cyan - Accepted/Preparing
      case OrderStatusEnum.onTheWay:
        return const Color(0xFF3F51B5); // Indigo - On the way
      case OrderStatusEnum.delivered:
      case OrderStatusEnum.restaurantDelivered:
        return const Color(0xFF4CAF50); // Green - Delivered (final success)
      case OrderStatusEnum.expired:
        return AppColors.warning; // Amber - Order expired before completion
      case OrderStatusEnum.rejected:
        return const Color(0xFFF44336); // Red - Rejected
      case OrderStatusEnum.cancelled:
        return const Color(0xFF9E9E9E); // Grey - Cancelled
    }
  }

  IconData _getStatusIcon(
    OrderStatusEnum status, {
    bool isPickup = false,
    bool isGeneralMarket = false,
  }) {
    switch (status) {
      case OrderStatusEnum.pending:
        return Icons.fiber_new_rounded; // New order indicator
      case OrderStatusEnum.searchingForDriver:
        return Icons.person_search_rounded; // Searching for driver
      case OrderStatusEnum.driverNotificationSent:
        return Icons.notifications_active_rounded; // Driver notified
      case OrderStatusEnum.accepted:
        return (isPickup || isGeneralMarket)
            ? Icons.shopping_bag_rounded
            : Icons.restaurant_menu_rounded;
      case OrderStatusEnum.onTheWay:
        return Icons.delivery_dining_rounded; // On delivery
      case OrderStatusEnum.delivered:
        return Icons.check_circle_rounded;
      case OrderStatusEnum.restaurantDelivered:
        return isPickup
            ? Icons.storefront_rounded
            : Icons.check_circle_rounded;
      case OrderStatusEnum.expired:
        return Icons.timer_off_rounded; // Expired before completion
      case OrderStatusEnum.rejected:
        return Icons.cancel_rounded; // Rejected
      case OrderStatusEnum.cancelled:
        return Icons.block_rounded; // Cancelled
    }
  }

  String _getStatusLabel(OrderStatusEnum status, {bool isPickup = false}) {
    if (isPickup) {
      if (status == OrderStatusEnum.restaurantDelivered) {
        return 'orders.pickupReadyTitle'.tr;
      }
      if (status == OrderStatusEnum.delivered) {
        return 'orders.pickupCompletedTitle'.tr;
      }
    }
    switch (status) {
      case OrderStatusEnum.pending:
        return 'orders.status.pending'.tr;
      case OrderStatusEnum.searchingForDriver:
        return 'orders.status.searchingForDriver'.tr;
      case OrderStatusEnum.accepted:
        return 'orders.status.accepted'.tr;
      case OrderStatusEnum.driverNotificationSent:
        return 'orders.status.driverNotificationSent'.tr;
      case OrderStatusEnum.onTheWay:
        return 'orders.status.onTheWay'.tr;
      case OrderStatusEnum.delivered:
        return 'orders.status.delivered'.tr;
      case OrderStatusEnum.restaurantDelivered:
        return 'orders.status.restaurantDelivered'.tr;
      case OrderStatusEnum.expired:
        return 'coupons.expired'.tr;
      case OrderStatusEnum.rejected:
        return 'orders.status.rejected'.tr;
      case OrderStatusEnum.cancelled:
        return 'orders.status.cancelled'.tr;
    }
  }

  String _getStatusDescription(
    OrderStatusEnum status, {
    bool isPickup = false,
    bool isGeneralMarket = false,
  }) {
    if (isPickup) {
      if (status == OrderStatusEnum.accepted) {
        return 'orders.pickupPreparingDesc'.tr;
      }
      if (status == OrderStatusEnum.restaurantDelivered) {
        return 'orders.pickupReadyDesc'.tr;
      }
      if (status == OrderStatusEnum.delivered) {
        return 'orders.pickupCompletedDesc'.tr;
      }
    }
    switch (status) {
      case OrderStatusEnum.pending:
        return 'orders.statusDesc.pending'.tr;
      case OrderStatusEnum.searchingForDriver:
        return 'orders.statusDesc.searchingForDriver'.tr;
      case OrderStatusEnum.accepted:
        return isGeneralMarket
            ? 'orders.marketPreparingDesc'.tr
            : 'orders.statusDesc.accepted'.tr;
      case OrderStatusEnum.driverNotificationSent:
        return 'orders.statusDesc.driverNotificationSent'.tr;
      case OrderStatusEnum.onTheWay:
        return 'orders.statusDesc.onTheWay'.tr;
      case OrderStatusEnum.delivered:
        return 'orders.statusDesc.delivered'.tr;
      case OrderStatusEnum.restaurantDelivered:
        return isGeneralMarket
            ? 'orders.marketDeliveredDesc'.tr
            : 'orders.statusDesc.restaurantDelivered'.tr;
      case OrderStatusEnum.expired:
        return 'coupons.expired'.tr;
      case OrderStatusEnum.rejected:
        return 'orders.statusDesc.rejected'.tr;
      case OrderStatusEnum.cancelled:
        return 'orders.statusDesc.cancelled'.tr;
    }
  }
}

class _SimpleProgressBar extends StatelessWidget {
  const _SimpleProgressBar({
    required this.progress,
    required this.isDark,
    this.isPickup = false,
  });

  final double progress;
  final bool isDark;
  final bool isPickup;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return LayoutBuilder(
      builder: (context, constraints) {
        final progressWidth = constraints.maxWidth * progress.clamp(0.0, 1.0);

        return SizedBox(
          height: 24.h,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Background track
              Container(
                height: 4.h,
                decoration: BoxDecoration(
                  color: isDark ? DarkColors.border : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2.r),
                ),
              ),
              // Progress fill
              Align(
                alignment: isRtl ? Alignment.centerRight : Alignment.centerLeft,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 500),
                  curve: Curves.easeInOut,
                  height: 4.h,
                  width: progressWidth,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: isRtl
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      end: isRtl ? Alignment.centerLeft : Alignment.centerRight,
                      colors: [
                        Theme.of(context).colorScheme.primary,
                        Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.8),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(2.r),
                  ),
                ),
              ),
              // Milestone dots
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _MilestoneDot(isActive: progress >= 0, isDark: isDark),
                  _MilestoneDot(
                    isActive: progress >= (isPickup ? 0.35 : 0.5),
                    isDark: isDark,
                  ),
                  _MilestoneDot(
                    isActive: progress >= (isPickup ? 0.72 : 0.75),
                    isDark: isDark,
                  ),
                  _MilestoneDot(isActive: progress >= 1.0, isDark: isDark),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MilestoneDot extends StatelessWidget {
  const _MilestoneDot({required this.isActive, required this.isDark});

  final bool isActive;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: isActive ? 16.w : 12.w,
      height: isActive ? 16.w : 12.w,
      decoration: BoxDecoration(
        color: isActive
            ? Theme.of(context).colorScheme.primary
            : (isDark ? DarkColors.surface : Colors.white),
        shape: BoxShape.circle,
        border: Border.all(
          color: isActive
              ? Theme.of(context).colorScheme.primary
              : (isDark ? DarkColors.border : Colors.grey[400]!),
          width: 2,
        ),
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.3),
                  blurRadius: 4,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
      child: isActive
          ? Icon(Icons.check, size: 10.w, color: Colors.white)
          : null,
    );
  }
}

class _MilestoneLabel extends StatelessWidget {
  const _MilestoneLabel({
    required this.label,
    required this.isActive,
    required this.isDark,
  });

  final String label;
  final bool isActive;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 11.sp,
        fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
        color: isActive
            ? Theme.of(context).colorScheme.primary
            : (isDark ? DarkColors.textTertiary : LightColors.textTertiary),
      ),
    );
  }
}

class _OrderItemsCard extends ConsumerWidget {
  const _OrderItemsCard({required this.order, required this.isDark});

  final OrderModel order;
  final bool isDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = order.items;
    final menuState = ref.watch(menuProvider);

    // Helper to get price from menu if order item price is 0
    double getItemPrice(OrderItemModel item) {
      if (item.unitPrice > 0) return item.totalPrice;
      // Try to find price from menu
      final menuItem = menuState.items
          .where((m) => m.id == item.menuItemId || m.name == item.name)
          .firstOrNull;
      if (menuItem != null) {
        return menuItem.price * item.quantity;
      }
      return 0;
    }

    if (items.isEmpty) {
      return AppCard(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(16.w),
            child: Text(
              'orders.noItems'.tr,
              style: TextStyle(
                fontSize: 14.sp,
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return AppCard(
      child: Column(
        children: items.asMap().entries.map((entry) {
          final item = entry.value;
          final isLast = entry.key == items.length - 1;
          final itemPrice = getItemPrice(item);

          return Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 32.w,
                    height: 32.w,
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8.r),
                    ),
                    child: Center(
                      child: Text(
                        '${item.quantity}x',
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name.isNotEmpty
                              ? item.name
                              : 'orders.unknownItem'.tr,
                          style: TextStyle(
                            fontSize: 14.sp,
                            color: isDark
                                ? DarkColors.textPrimary
                                : LightColors.textPrimary,
                          ),
                        ),
                        if (item.isRescueDeal)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  'rescue.orderLabel'.tr,
                                  style: TextStyle(
                                    fontSize: 11.sp,
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                  ),
                                ),
                                if (item.originalUnitPrice != null &&
                                    item.originalUnitPrice! > item.unitPrice)
                                  Text(
                                    'rescue.orderOriginal'.trParams({
                                      'price':
                                          '€${item.originalUnitPrice!.toStringAsFixed(2)}',
                                    }),
                                    style: TextStyle(
                                      fontSize: 11.sp,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        // Show customizations text (e.g., "no sauce")
                        if (item.customizationsText != null &&
                            item.customizationsText!.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(top: 4.h),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.edit_note,
                                  size: 14.w,
                                  color: AppColors.warning,
                                ),
                                SizedBox(width: 4.w),
                                Expanded(
                                  child: Text(
                                    item.customizationsText!,
                                    style: TextStyle(
                                      fontSize: 12.sp,
                                      color: isDark
                                          ? DarkColors.textSecondary
                                          : LightColors.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        // Show notes if present
                        if (item.notes != null && item.notes!.isNotEmpty)
                          Padding(
                            padding: EdgeInsets.only(top: 4.h),
                            child: Text(
                              item.notes!,
                              style: TextStyle(
                                fontSize: 11.sp,
                                fontStyle: FontStyle.italic,
                                color: isDark
                                    ? DarkColors.textTertiary
                                    : LightColors.textTertiary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Only show price if available
                  if (itemPrice > 0)
                    Text(
                      '€${itemPrice.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontSize: 14.sp,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary,
                      ),
                    ),
                ],
              ),
              if (!isLast) ...[
                SizedBox(height: 12.h),
                Divider(color: isDark ? DarkColors.border : LightColors.border),
                SizedBox(height: 12.h),
              ],
            ],
          );
        }).toList(),
      ),
    );
  }
}

class _PaymentSummaryCard extends ConsumerWidget {
  const _PaymentSummaryCard({required this.order, required this.isDark});

  final OrderModel order;
  final bool isDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtotal = order.subtotal;
    final discountAmount = order.discountAmount;
    final sellerTotal = order.sellerTotalAmount;

    // Legacy orders may not have a server-calculated seller total. Never
    // derive one from customer totals or local item prices.
    final hasPaymentData =
        sellerTotal != null ||
        subtotal > 0 ||
        discountAmount > 0 ||
        order.isPaid ||
        order.hasSplitAmounts;

    if (!hasPaymentData) {
      return AppCard(
        child: Center(
          child: Padding(
            padding: EdgeInsets.all(16.w),
            child: Text(
              'orders.paymentInfoNotAvailable'.tr,
              style: TextStyle(
                fontSize: 14.sp,
                color: isDark
                    ? DarkColors.textSecondary
                    : LightColors.textSecondary,
              ),
            ),
          ),
        ),
      );
    }

    return AppCard(
      child: Column(
        children: [
          if (order.hasGiftCardPayment) ...[
            _GiftCardPaymentBanner(
              key: const ValueKey('payment-gift-card-banner'),
              order: order,
              isDark: isDark,
            ),
            SizedBox(height: 12.h),
          ],
          // Only show subtotal if available
          if (subtotal > 0) ...[
            _SummaryRow(
              label: 'orders.subtotal'.tr,
              value: '€${subtotal.toStringAsFixed(2)}',
              isDark: isDark,
            ),
            SizedBox(height: 8.h),
          ],
          // Only show discount if available
          if (discountAmount > 0) ...[
            _SummaryRow(
              label: 'orders.discount'.tr,
              value: '-€${discountAmount.toStringAsFixed(2)}',
              isDark: isDark,
              isDiscount: true,
            ),
            SizedBox(height: 8.h),
          ],
          // Show only the server-calculated seller total. It may be null for
          // legacy orders, in which case no amount is displayed.
          if (sellerTotal != null) ...[
            if (subtotal > 0 || discountAmount > 0) ...[
              Divider(color: isDark ? DarkColors.border : LightColors.border),
              SizedBox(height: 12.h),
            ],
            _SummaryRow(
              label: 'orders.total'.tr,
              value: '€${sellerTotal.toStringAsFixed(2)}',
              isDark: isDark,
              isTotal: true,
            ),
          ],
          if ((order.giftCardAmountApplied ?? 0) > 0) ...[
            SizedBox(height: 8.h),
            _SummaryRow(
              label: 'orders.paidViaGiftCard'.tr,
              value: '-€${order.giftCardAmountApplied!.toStringAsFixed(2)}',
              isDark: isDark,
              isDiscount: true,
            ),
          ],
          if ((order.cardAmountDue ?? 0) > 0) ...[
            SizedBox(height: 8.h),
            _SummaryRow(
              label: 'orders.cardDue'.tr,
              value: '€${order.cardAmountDue!.toStringAsFixed(2)}',
              isDark: isDark,
            ),
          ],
          if ((order.cashAmountDue ?? 0) > 0) ...[
            SizedBox(height: 8.h),
            _SummaryRow(
              label: 'orders.cashDue'.tr,
              value: '€${order.cashAmountDue!.toStringAsFixed(2)}',
              isDark: isDark,
            ),
          ],
          if (order.isPaid) ...[
            SizedBox(height: 12.h),
            Container(
              padding: EdgeInsets.symmetric(vertical: 8.h, horizontal: 12.w),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    order.hasGiftCardPayment
                        ? Icons.card_giftcard_rounded
                        : Icons.check_circle,
                    color: AppColors.success,
                    size: 16.w,
                  ),
                  SizedBox(width: 6.w),
                  Flexible(
                    child: Text(
                      order.isFullyPaidByGiftCard
                          ? 'orders.paidFullGiftCard'.tr
                          : order.isPartiallyPaidByGiftCard
                          ? 'orders.paidGiftCardAndCard'.tr
                          : order.isManual
                          ? 'orders.paymentReceived'.tr
                          : 'orders.paidOnline'.tr,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: AppColors.success,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            SizedBox(height: 12.h),
            Builder(
              builder: (context) {
                final hasUnpaidCard = (order.cardAmountDue ?? 0) > 0.0001;
                final hasRemainingCash =
                    order.isPartiallyPaidByGiftCard &&
                    (order.cashAmountDue ?? 0) > 0.0001;
                final footerColor = hasUnpaidCard
                    ? AppColors.warningDark
                    : (order.isPickup ? AppColors.info : AppColors.warningDark);
                final footerBgColor = hasUnpaidCard
                    ? AppColors.warning
                    : (order.isPickup ? AppColors.info : AppColors.warning);
                final footerIcon = hasUnpaidCard
                    ? Icons.credit_card_outlined
                    : (order.isPickup
                          ? Icons.storefront_rounded
                          : Icons.payments_outlined);
                final footerText = hasUnpaidCard
                    ? '${'orders.cardDue'.tr}: €${order.cardAmountDue!.toStringAsFixed(2)}'
                    : hasRemainingCash
                    ? (order.isPickup
                          ? 'orders.payRemainingAtCounter'.trParams({
                              'amount':
                                  '€${order.cashAmountDue!.toStringAsFixed(2)}',
                            })
                          : 'orders.collectRemainingCash'.trParams({
                              'amount':
                                  '€${order.cashAmountDue!.toStringAsFixed(2)}',
                            }))
                    : (order.isPickup
                          ? 'orders.payAtCounter'.tr
                          : 'orders.cashOnDelivery'.tr);

                return Container(
                  padding: EdgeInsets.symmetric(
                    vertical: 8.h,
                    horizontal: 12.w,
                  ),
                  decoration: BoxDecoration(
                    color: footerBgColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(footerIcon, color: footerColor, size: 16.w),
                      SizedBox(width: 6.w),
                      Flexible(
                        child: Text(
                          footerText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                            color: footerColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _GiftCardPaymentBanner extends StatelessWidget {
  const _GiftCardPaymentBanner({
    super.key,
    required this.order,
    required this.isDark,
  });

  final OrderModel order;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final isFull = order.isFullyPaidByGiftCard;
    final giftFormatted =
        '€${(order.giftCardAmountApplied ?? 0).toStringAsFixed(2)}';
    final cashDue = order.cashAmountDue ?? 0;
    final cardDue = order.cardAmountDue ?? 0;
    final Color accent = isFull ? AppColors.success : AppColors.primary;

    final String title = isFull
        ? 'orders.giftCardFullTitle'.tr
        : 'orders.giftCardPartialTitle'.tr;
    final String description;
    if (isFull) {
      description = 'orders.giftCardFullDesc'.trParams({
        'amount': giftFormatted,
      });
    } else if (cashDue > 0.0001) {
      description = 'orders.giftCardPartialCashDesc'.trParams({
        'gift': giftFormatted,
        'cash': '€${cashDue.toStringAsFixed(2)}',
      });
    } else if (cardDue > 0.0001) {
      description = 'orders.giftCardPartialCardPendingDesc'.trParams({
        'gift': giftFormatted,
        'card': '€${cardDue.toStringAsFixed(2)}',
      });
    } else {
      description = 'orders.giftCardPartialCardPaidDesc'.trParams({
        'gift': giftFormatted,
      });
    }

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(11.w),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: isDark ? 0.16 : 0.09),
        borderRadius: BorderRadius.circular(10.r),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(6.w),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8.r),
            ),
            child: Icon(Icons.card_giftcard_rounded, color: accent, size: 18.w),
          ),
          SizedBox(width: 10.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                SizedBox(height: 2.h),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    height: 1.35,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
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

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({
    required this.label,
    required this.value,
    required this.isDark,
    this.isTotal = false,
    this.isDiscount = false,
  });

  final String label;
  final String value;
  final bool isDark;
  final bool isTotal;
  final bool isDiscount;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: isTotal ? 16.sp : 14.sp,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.w400,
              color: isDiscount
                  ? AppColors.success
                  : (isDark ? DarkColors.textPrimary : LightColors.textPrimary),
            ),
          ),
        ),
        SizedBox(width: 12.w),
        Text(
          value,
          style: TextStyle(
            fontSize: isTotal ? 18.sp : 14.sp,
            fontWeight: isTotal ? FontWeight.bold : FontWeight.w600,
            color: isTotal
                ? Theme.of(context).colorScheme.primary
                : (isDiscount
                      ? AppColors.success
                      : (isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary)),
          ),
        ),
      ],
    );
  }
}

/// Order info card showing type, fulfillment mode, and manual indicator
class _OrderInfoCard extends StatelessWidget {
  const _OrderInfoCard({
    super.key,
    required this.order,
    required this.isDark,
    this.isGeneralMarket = false,
  });

  final OrderModel order;
  final bool isDark;
  final bool isGeneralMarket;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final isFood = order.orderType.trim().toUpperCase() == 'FOOD';
    final IconData typeIcon;
    final Color typeTint;
    final String typeLabel;

    if (!isFood) {
      typeIcon = Icons.local_shipping;
      typeTint = primaryColor;
      typeLabel = 'orders.parcelOrder'.tr;
    } else if (isGeneralMarket && order.isPickup) {
      typeIcon = Icons.storefront_rounded;
      typeTint = AppColors.info;
      typeLabel = 'orders.marketPickupOrder'.tr;
    } else if (isGeneralMarket) {
      typeIcon = Icons.shopping_bag_outlined;
      typeTint = primaryColor;
      typeLabel = 'orders.marketDeliveryOrder'.tr;
    } else if (order.isPickup) {
      typeIcon = Icons.storefront_rounded;
      typeTint = AppColors.info;
      typeLabel = 'orders.foodPickupOrder'.tr;
    } else {
      typeIcon = Icons.delivery_dining_rounded;
      typeTint = primaryColor;
      typeLabel = 'orders.foodDeliveryOrder'.tr;
    }

    return AppCard(
      child: Row(
        children: [
          // Order type
          Expanded(
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: typeTint.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8.r),
                  ),
                  child: Icon(typeIcon, color: typeTint, size: 20.w),
                ),
                SizedBox(width: 12.w),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'orders.orderType'.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.sp,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                      ),
                      Text(
                        typeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? DarkColors.textPrimary
                              : LightColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Badges column
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Payment status indicator (always visible)
              Container(
                padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
                decoration: BoxDecoration(
                  color: order.isPaid
                      ? AppColors.success.withValues(alpha: 0.1)
                      : AppColors.warning.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6.r),
                  border: Border.all(
                    color: order.isPaid
                        ? AppColors.success.withValues(alpha: 0.3)
                        : AppColors.warning.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      order.isPaid ? Icons.check_circle : Icons.pending,
                      color: order.isPaid
                          ? AppColors.success
                          : AppColors.warning,
                      size: 16.w,
                    ),
                    SizedBox(width: 4.w),
                    Text(
                      order.isPaid ? 'orders.paid'.tr : 'orders.unpaid'.tr,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w500,
                        color: order.isPaid
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                    ),
                  ],
                ),
              ),
              // Fulfillment badge (In-Store Pickup or Delivery)
              SizedBox(height: 6.h),
              if (order.isPickup)
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.info.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6.r),
                    border: Border.all(
                      color: AppColors.info.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.storefront_rounded,
                        color: AppColors.info,
                        size: 16.w,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'orders.inStorePickup'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: AppColors.info,
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(6.r),
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.30),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.delivery_dining_rounded,
                        color: primaryColor,
                        size: 16.w,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'orders.fulfillmentDelivery'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w600,
                          color: primaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              // Gift card badge (Full vs Partial)
              if (order.hasGiftCardPayment) ...[
                SizedBox(height: 6.h),
                Container(
                  key: const ValueKey('order-info-gift-card-badge'),
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color:
                        (order.isFullyPaidByGiftCard
                                ? AppColors.success
                                : primaryColor)
                            .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6.r),
                    border: Border.all(
                      color:
                          (order.isFullyPaidByGiftCard
                                  ? AppColors.success
                                  : primaryColor)
                              .withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.card_giftcard_rounded,
                        color: order.isFullyPaidByGiftCard
                            ? AppColors.success
                            : primaryColor,
                        size: 16.w,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        order.isFullyPaidByGiftCard
                            ? 'orders.giftCardFullBadge'.tr
                            : 'orders.giftCardPartialBadge'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          fontWeight: FontWeight.w700,
                          color: order.isFullyPaidByGiftCard
                              ? AppColors.success
                              : primaryColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              // Manual order indicator
              if (order.isManual) ...[
                SizedBox(height: 6.h),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 6.h,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6.r),
                    border: Border.all(
                      color: AppColors.warning.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.edit_note,
                        color: AppColors.warning,
                        size: 16.w,
                      ),
                      SizedBox(width: 4.w),
                      Text(
                        'orders.manualOrder'.tr,
                        style: TextStyle(
                          fontSize: 12.sp,
                          fontWeight: FontWeight.w500,
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Addresses card showing pickup and dropoff locations
class _AddressesCard extends StatelessWidget {
  const _AddressesCard({required this.order, required this.isDark});

  final OrderModel order;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    // Get coordinates from dropoffAddress or legacy address
    final dropoffLat = order.dropoffAddress?.lat ?? order.address.latitude;
    final dropoffLng = order.dropoffAddress?.lng ?? order.address.longitude;

    return AppCard(
      child: Column(
        children: [
          // Pickup address
          _AddressRow(
            icon: Icons.store,
            iconColor: AppColors.info,
            label: 'orders.pickupFrom'.tr,
            address:
                order.pickupAddress?.displayAddress ??
                order.restaurant?.address ??
                'orders.addressNotAvailable'.tr,
            sublabel: order.pickupAddress?.label ?? order.restaurant?.name,
            isDark: isDark,
          ),
          if (!order.isPickup) ...[
            Padding(
              padding: EdgeInsets.symmetric(vertical: 12.h),
              child: Row(
                children: [
                  SizedBox(width: 12.w),
                  Container(
                    width: 2.w,
                    height: 24.h,
                    decoration: BoxDecoration(
                      color: isDark ? DarkColors.border : LightColors.border,
                      borderRadius: BorderRadius.circular(1.r),
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Icon(
                    Icons.arrow_downward,
                    size: 16.w,
                    color: isDark
                        ? DarkColors.textTertiary
                        : LightColors.textTertiary,
                  ),
                ],
              ),
            ),
            // Dropoff address
            _AddressRow(
              icon: Icons.location_on,
              iconColor: AppColors.error,
              label: 'orders.deliverTo'.tr,
              address:
                  order.dropoffAddress?.displayAddress ?? order.address.street,
              sublabel: order.customerName != 'Customer'
                  ? order.customerName
                  : null,
              isDark: isDark,
              latitude: dropoffLat,
              longitude: dropoffLng,
            ),
          ] else ...[
            SizedBox(height: 12.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
              decoration: BoxDecoration(
                color: AppColors.info.withValues(alpha: isDark ? 0.14 : 0.08),
                borderRadius: BorderRadius.circular(10.r),
                border: Border.all(
                  color: AppColors.info.withValues(alpha: 0.25),
                  width: 0.7,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.storefront_rounded,
                    size: 16.w,
                    color: AppColors.info,
                  ),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      'orders.pickupCounterNote'.tr,
                      style: TextStyle(
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w500,
                        color: isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AddressRow extends StatelessWidget {
  const _AddressRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.address,
    required this.isDark,
    this.sublabel,
    this.latitude,
    this.longitude,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final String address;
  final String? sublabel;
  final bool isDark;
  final double? latitude;
  final double? longitude;

  bool get hasCoordinates => latitude != null && longitude != null;

  String get googleMapsUrl =>
      'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude';

  Future<void> _openInMaps() async {
    if (!hasCoordinates) return;
    final uri = Uri.parse(googleMapsUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _copyMapsLink(BuildContext context) {
    if (!hasCoordinates) return;
    Clipboard.setData(ClipboardData(text: googleMapsUrl));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('orders.linkCopied'.tr),
        backgroundColor: AppColors.success,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: EdgeInsets.all(6.w),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(6.r),
              ),
              child: Icon(icon, color: iconColor, size: 16.w),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.sp,
                      color: isDark
                          ? DarkColors.textTertiary
                          : LightColors.textTertiary,
                    ),
                  ),
                  if (sublabel != null) ...[
                    Text(
                      sublabel!,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary,
                      ),
                    ),
                  ],
                  Text(
                    address,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        // Maps buttons
        if (hasCoordinates) ...[
          SizedBox(height: 8.h),
          Row(
            children: [
              SizedBox(width: 40.w), // Align with address text
              _MapActionButton(
                icon: Icons.map_outlined,
                label: 'orders.openInMaps'.tr,
                onTap: _openInMaps,
              ),
              SizedBox(width: 8.w),
              _MapActionButton(
                icon: Icons.copy,
                label: 'orders.copyMapsLink'.tr,
                onTap: () => _copyMapsLink(context),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MapActionButton extends StatelessWidget {
  const _MapActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4.r),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(4.r),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12.w,
              color: Theme.of(context).colorScheme.primary,
            ),
            SizedBox(width: 4.w),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.sp,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Driver card showing assigned driver info
class _DriverCard extends StatelessWidget {
  const _DriverCard({required this.driver, required this.isDark});

  final OrderDriverModel driver;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 48.w,
            height: 48.w,
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12.r),
            ),
            child: Icon(
              Icons.delivery_dining,
              color: Theme.of(context).colorScheme.primary,
              size: 24.w,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driver.name,
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
                if (driver.phone != null)
                  Text(
                    driver.phone!,
                    style: TextStyle(
                      fontSize: 13.sp,
                      color: isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          if (driver.isVerified)
            Container(
              padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 4.h),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4.r),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified, color: AppColors.success, size: 14.w),
                  SizedBox(width: 4.w),
                  Text(
                    'orders.verified'.tr,
                    style: TextStyle(fontSize: 11.sp, color: AppColors.success),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Delivery options card showing vehicle and delivery type
class _PendingChangeRequestBanner extends StatefulWidget {
  const _PendingChangeRequestBanner({
    required this.summary,
    required this.isDark,
    this.onExpired,
    this.onResolve,
    this.canCallCustomer = false,
    this.onCallCustomer,
  });

  final OrderChangeRequestSummary? summary;
  final bool isDark;
  final Future<void> Function()? onExpired;
  final VoidCallback? onResolve;
  final bool canCallCustomer;
  final VoidCallback? onCallCustomer;

  @override
  State<_PendingChangeRequestBanner> createState() =>
      _PendingChangeRequestBannerState();
}

class _PendingChangeRequestBannerState
    extends State<_PendingChangeRequestBanner> {
  Timer? _countdownTimer;
  bool _didTriggerExpiryRefresh = false;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _PendingChangeRequestBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary?.id != widget.summary?.id ||
        oldWidget.summary?.expiresAt != widget.summary?.expiresAt) {
      _didTriggerExpiryRefresh = false;
      _syncTimer();
    }
  }

  void _syncTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    final expiresAt = widget.summary?.expiresAt;
    if (expiresAt != null && expiresAt.toUtc().isAfter(DateTime.now().toUtc())) {
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        final currentExpiry = widget.summary?.expiresAt;
        if (currentExpiry == null ||
            !currentExpiry.toUtc().isAfter(DateTime.now().toUtc())) {
          _countdownTimer?.cancel();
          _countdownTimer = null;
          if (!_didTriggerExpiryRefresh) {
            _didTriggerExpiryRefresh = true;
            widget.onExpired?.call();
          }
        }
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final isDark = widget.isDark;
    final expiresAt = summary?.expiresAt;
    final isPaymentRequired =
        summary?.normalizedStatus == 'PAYMENT_REQUIRED';
    final previousTotal = summary?.previousTotal;
    final proposedTotal = summary?.proposedTotal;
    final deltaAmount = summary?.deltaAmount;
    final reason = summary?.reason?.trim();
    String? remainingLabel;
    if (expiresAt != null) {
      final diff = expiresAt.toUtc().difference(DateTime.now().toUtc());
      if (!diff.isNegative) {
        final mins = diff.inMinutes;
        final secs = diff.inSeconds % 60;
        remainingLabel =
            '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
      }
    }

    String? signedDeltaLabel;
    if (deltaAmount != null) {
      final sign = deltaAmount > 0.005
          ? '+'
          : (deltaAmount < -0.005 ? '-' : '');
      signedDeltaLabel = '$sign€${deltaAmount.abs().toStringAsFixed(2)}';
    }

    return AppCard(
      key: const ValueKey('pending-change-request-banner'),
      backgroundColor: AppColors.warning.withValues(alpha: isDark ? 0.14 : 0.08),
      borderColor: AppColors.warning.withValues(alpha: 0.35),
      borderWidth: 1,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8.w),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10.r),
            ),
            child: Icon(
              Icons.hourglass_top_rounded,
              color: AppColors.warningDark,
              size: 20.w,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isPaymentRequired
                            ? 'orders.awaitingCustomerPayment'.tr
                            : 'orders.awaitingCustomerApproval'.tr,
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w700,
                          color: AppColors.warningDark,
                        ),
                      ),
                    ),
                    if (remainingLabel != null)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: 8.w,
                          vertical: 3.h,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.warning.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6.r),
                        ),
                        child: Text(
                          remainingLabel,
                          style: TextStyle(
                            fontSize: 11.sp,
                            fontWeight: FontWeight.w700,
                            color: AppColors.warningDark,
                          ),
                        ),
                      ),
                  ],
                ),
                if (previousTotal != null && proposedTotal != null) ...[
                  SizedBox(height: 5.h),
                  Text(
                    '€${previousTotal.toStringAsFixed(2)} -> €${proposedTotal.toStringAsFixed(2)}'
                    '${signedDeltaLabel != null ? ' ($signedDeltaLabel)' : ''}',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                    ),
                  ),
                ] else if (proposedTotal != null) ...[
                  SizedBox(height: 5.h),
                  Text(
                    '${'orders.proposedTotal'.tr}: €${proposedTotal.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                    ),
                  ),
                ],
                if (reason != null && reason.isNotEmpty) ...[
                  SizedBox(height: 4.h),
                  Text(
                    '${'orders.changeReason'.tr}: $reason',
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: isDark
                          ? DarkColors.textPrimary
                          : LightColors.textPrimary,
                    ),
                  ),
                ],
                SizedBox(height: 4.h),
                Text(
                  'orders.changeRequestPendingAcceptBlocked'.tr,
                  style: TextStyle(
                    fontSize: 11.5.sp,
                    color: isDark
                        ? DarkColors.textSecondary
                        : LightColors.textSecondary,
                  ),
                ),
                if (widget.onResolve != null ||
                    (widget.canCallCustomer && widget.onCallCustomer != null)) ...[
                  SizedBox(height: 10.h),
                  Wrap(
                    spacing: 8.w,
                    runSpacing: 6.h,
                    children: [
                      if (widget.onResolve != null)
                        OutlinedButton.icon(
                          key: const ValueKey('pending-cr-resolve-btn'),
                          onPressed: widget.onResolve,
                          icon: Icon(Icons.tune_rounded, size: 15.w),
                          label: Text('orders.changeRequest.proceedResolve'.tr),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.warningDark,
                            side: BorderSide(
                              color: AppColors.warningDark.withValues(alpha: 0.6),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      if (widget.canCallCustomer &&
                          widget.onCallCustomer != null)
                        TextButton.icon(
                          onPressed: widget.onCallCustomer,
                          icon: Icon(Icons.call_outlined, size: 15.w),
                          label: Text('orders.changeRequest.callCustomer'.tr),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderAttachmentsCard extends StatelessWidget {
  const _OrderAttachmentsCard({
    required this.attachments,
    required this.isDark,
    required this.onRefreshOrder,
  });

  final List<OrderAttachment> attachments;
  final bool isDark;
  final Future<void> Function() onRefreshOrder;

  Future<void> _openAttachment(
    BuildContext context,
    OrderAttachment attachment,
  ) async {
    final url = attachment.downloadUrl?.trim();
    if (url == null || url.isEmpty) return;

    if (attachment.isImage) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              InteractiveViewer(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return SizedBox(
                      height: 240.h,
                      child: const Center(child: CircularProgressIndicator()),
                    );
                  },
                  errorBuilder: (context, error, stackTrace) => Padding(
                    padding: EdgeInsets.fromLTRB(24.w, 64.h, 24.w, 28.h),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.broken_image_outlined,
                          size: 42.w,
                          color: AppColors.error,
                        ),
                        SizedBox(height: 12.h),
                        Text(
                          'errors.openLink'.tr,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.sp),
                        ),
                        SizedBox(height: 12.h),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            onRefreshOrder();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text('common.retry'.tr),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: 12.w,
                    vertical: 8.h,
                  ),
                  color: Colors.black.withValues(alpha: 0.55),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          attachment.originalFilename,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: const Icon(Icons.close, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    final uri = Uri.tryParse(url);
    var launched = false;
    if (uri != null) {
      try {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        launched = false;
      }
    }
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('errors.openLink'.tr),
          backgroundColor: AppColors.error,
          action: SnackBarAction(
            label: 'common.retry'.tr,
            textColor: Colors.white,
            onPressed: onRefreshOrder,
          ),
        ),
      );
    }
  }

  Widget _buildLeadingPreview(BuildContext context, OrderAttachment att) {
    final url = att.downloadUrl?.trim();
    if (att.isImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10.r),
        child: Container(
          width: 52.w,
          height: 52.w,
          color: AppColors.info.withValues(alpha: 0.1),
          child: url != null && url.isNotEmpty
              ? Image.network(
                  url,
                  width: 52.w,
                  height: 52.w,
                  fit: BoxFit.cover,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return Center(
                      child: SizedBox(
                        width: 18.w,
                        height: 18.w,
                        child: const CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  },
                  errorBuilder: (_, _, _) => Icon(
                    Icons.image_outlined,
                    color: AppColors.info,
                    size: 24.w,
                  ),
                )
              : Icon(
                  Icons.image_outlined,
                  color: AppColors.info,
                  size: 24.w,
                ),
        ),
      );
    }

    return Container(
      width: 44.w,
      height: 44.w,
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: Icon(
        Icons.picture_as_pdf_rounded,
        color: AppColors.error,
        size: 22.w,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        children: [
          for (var i = 0; i < attachments.length; i++) ...[
            if (i > 0)
              Divider(color: isDark ? DarkColors.border : LightColors.border),
            Builder(
              builder: (context) {
                final hasUrl =
                    attachments[i].downloadUrl?.trim().isNotEmpty ?? false;
                return Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: _buildLeadingPreview(context, attachments[i]),
                    title: Text(
                      attachments[i].originalFilename,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.sp,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? DarkColors.textPrimary
                            : LightColors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      attachments[i].isImage
                          ? 'orders.attachmentImageHint'.tr
                          : 'orders.attachmentPdfHint'.tr,
                      style: TextStyle(
                        fontSize: 11.5.sp,
                        color: isDark
                            ? DarkColors.textSecondary
                            : LightColors.textSecondary,
                      ),
                    ),
                    trailing: hasUrl
                        ? IconButton(
                            icon: Icon(
                              attachments[i].isImage
                                  ? Icons.zoom_in_rounded
                                  : Icons.open_in_new_rounded,
                            ),
                            onPressed: () =>
                                _openAttachment(context, attachments[i]),
                          )
                        : null,
                    onTap: hasUrl
                        ? () => _openAttachment(context, attachments[i])
                        : null,
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Delivery options card showing vehicle and delivery type
class _DeliveryOptionsCard extends StatelessWidget {
  const _DeliveryOptionsCard({required this.order, required this.isDark});

  final OrderModel order;
  final bool isDark;

  IconData _getVehicleIcon(String? type) {
    switch (type?.toUpperCase()) {
      case 'BIKE':
        return Icons.pedal_bike;
      case 'MOTOR':
      case 'MOTORCYCLE':
        return Icons.two_wheeler;
      case 'CAR':
        return Icons.directions_car;
      case 'VAN':
        return Icons.local_shipping;
      default:
        return Icons.local_shipping;
    }
  }

  String _getVehicleLabel(String? type) {
    switch (type?.toUpperCase()) {
      case 'BIKE':
        return 'orders.vehicleType.bike'.tr;
      case 'MOTOR':
      case 'MOTORCYCLE':
        return 'orders.vehicleType.motorcycle'.tr;
      case 'CAR':
        return 'orders.vehicleType.car'.tr;
      case 'VAN':
        return 'orders.vehicleType.van'.tr;
      default:
        return type ?? 'N/A';
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          if (order.requestedVehicleType != null) ...[
            Expanded(
              child: Row(
                children: [
                  Container(
                    padding: EdgeInsets.all(8.w),
                    decoration: BoxDecoration(
                      color: Colors.purple.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8.r),
                    ),
                    child: Icon(
                      _getVehicleIcon(order.requestedVehicleType),
                      color: Colors.purple,
                      size: 20.w,
                    ),
                  ),
                  SizedBox(width: 12.w),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'orders.requestedVehicleType'.tr,
                        style: TextStyle(
                          fontSize: 11.sp,
                          color: isDark
                              ? DarkColors.textSecondary
                              : LightColors.textSecondary,
                        ),
                      ),
                      Text(
                        _getVehicleLabel(order.requestedVehicleType),
                        style: TextStyle(
                          fontSize: 14.sp,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? DarkColors.textPrimary
                              : LightColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Coupon card showing applied coupon
class _CouponCard extends StatelessWidget {
  const _CouponCard({required this.coupon, required this.isDark});

  final OrderCouponModel coupon;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(10.w),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8.r),
            ),
            child: Icon(
              Icons.local_offer,
              color: AppColors.success,
              size: 20.w,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  coupon.title,
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
                Text(
                  coupon.code,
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
          Container(
            padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
            decoration: BoxDecoration(
              color: AppColors.success.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(6.r),
            ),
            child: Text(
              '-${coupon.percentage}%',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.bold,
                color: AppColors.success,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerInfoCard extends StatelessWidget {
  const _CustomerInfoCard({
    super.key,
    required this.order,
    required this.isDark,
  });

  final OrderModel order;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final phone = order.phoneNumber.trim();
    final fullPhone = '${order.countryCode}$phone'.replaceAll(' ', '');

    return AppCard(
      child: Row(
        children: [
          Container(
            width: 42.w,
            height: 42.w,
            decoration: BoxDecoration(
              color: primaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10.r),
            ),
            child: Icon(
              Icons.person_outline_rounded,
              color: primaryColor,
              size: 20.w,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  order.customerName.trim().isNotEmpty
                      ? order.customerName.trim()
                      : 'orders.customerLabel'.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5.sp,
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? DarkColors.textPrimary
                        : LightColors.textPrimary,
                  ),
                ),
                if (phone.isNotEmpty) ...[
                  SizedBox(height: 2.h),
                  Text(
                    order.formattedPhone,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      color: isDark
                          ? DarkColors.textSecondary
                          : LightColors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (phone.isNotEmpty)
            IconButton(
              onPressed: () {
                final uri = Uri(scheme: 'tel', path: fullPhone);
                launchUrl(uri);
              },
              icon: Icon(Icons.call_outlined, color: primaryColor, size: 20.w),
            ),
        ],
      ),
    );
  }
}

class _OrderNotesCard extends StatelessWidget {
  const _OrderNotesCard({
    super.key,
    required this.notes,
    required this.isPickup,
    required this.isDark,
  });

  final String notes;
  final bool isPickup;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final accent = isPickup
        ? AppColors.info
        : Theme.of(context).colorScheme.primary;
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: EdgeInsets.all(8.w),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8.r),
            ),
            child: Icon(
              isPickup ? Icons.sticky_note_2_outlined : Icons.notes_rounded,
              color: accent,
              size: 18.w,
            ),
          ),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(
              notes,
              style: TextStyle(
                fontSize: 13.sp,
                height: 1.4,
                color: isDark
                    ? DarkColors.textPrimary
                    : LightColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
