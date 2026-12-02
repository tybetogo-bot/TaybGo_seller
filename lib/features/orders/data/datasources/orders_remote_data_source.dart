/// Remote data source for orders
library;

import '../../../../core/network/orders_api.dart';
import '../models/food_checkout_model.dart';
import '../models/order_model.dart';

/// Abstract interface for orders data source
abstract class OrdersDataSource {
  /// Get orders list with optional filters
  /// Note: API auto-scopes to seller's restaurants
  Future<List<OrderModel>> getOrders({int page = 1, String? status});

  /// Get single order by ID
  Future<OrderModel> getOrderById(String id);

  /// Update order status (e.g., CANCELLED)
  Future<OrderModel> updateOrderStatus(String id, String status);

  /// Reject a pending order through the dedicated seller action.
  Future<OrderModel> rejectOrder(String id);

  /// Apply an item-only edit to a pending or accepted pre-driver order.
  Future<OrderModel> editOrderItems(
    String id, {
    required List<CartItem> items,
    required String idempotencyKey,
    bool allowOutOfStock = false,
  });

  /// Propose a customer-approved change request for an active order.
  Future<OrderModel> proposeOrderChangeRequest(
    String id, {
    required List<CartItem> items,
    String? deliveryInstructions,
    String? reasonCode,
    String? reason,
    required String idempotencyKey,
  });

  /// Apply a pending change request on an unpaid cash order without waiting.
  Future<OrderModel> overrideChangeRequest(
    String id,
    String changeRequestId, {
    String? reason,
  });

  /// Discard a pending change request and keep the original order items.
  Future<OrderModel> cancelChangeRequest(
    String id,
    String changeRequestId, {
    String? reason,
  });

  /// Accept a seller order, optionally delaying driver dispatch.
  Future<OrderModel> acceptOrder(
    String id, {
    int? driverDispatchDelayMinutes,
    int? preparationTimeMinutes,
  });

  /// Request, schedule, or reschedule driver dispatch.
  Future<OrderModel> driverDispatch(
    String id, {
    required DriverDispatchAction action,
    int? driverDispatchDelayMinutes,
    int? preparationTimeMinutes,
  });

  /// Process refund for an order
  Future<RefundResponse> refundOrder({
    required String orderId,
    required double amount,
    required String reason,
    String? idempotencyKey,
  });

  /// Log manual order from scanned form
  Future<void> logManualOrder({required Map<String, dynamic> data});
}

/// Remote data source implementation using OrdersApi
class OrdersRemoteDataSource implements OrdersDataSource {
  OrdersRemoteDataSource(this._api);

  final OrdersApi _api;

  @override
  Future<List<OrderModel>> getOrders({int page = 1, String? status}) async {
    final response = await _api.getOrders(page: page, status: status);
    return response.results;
  }

  @override
  Future<OrderModel> getOrderById(String id) async {
    return await _api.getOrderById(id);
  }

  @override
  Future<OrderModel> updateOrderStatus(String id, String status) async {
    return await _api.updateOrderStatus(id, status);
  }

  @override
  Future<OrderModel> rejectOrder(String id) async {
    return await _api.rejectOrder(id);
  }

  @override
  Future<OrderModel> editOrderItems(
    String id, {
    required List<CartItem> items,
    required String idempotencyKey,
    bool allowOutOfStock = false,
  }) async {
    return await _api.editOrderItems(
      id,
      items: items,
      idempotencyKey: idempotencyKey,
      allowOutOfStock: allowOutOfStock,
    );
  }

  @override
  Future<OrderModel> proposeOrderChangeRequest(
    String id, {
    required List<CartItem> items,
    String? deliveryInstructions,
    String? reasonCode,
    String? reason,
    required String idempotencyKey,
  }) async {
    return await _api.proposeOrderChangeRequest(
      id,
      items: items,
      deliveryInstructions: deliveryInstructions,
      reasonCode: reasonCode,
      reason: reason,
      idempotencyKey: idempotencyKey,
    );
  }

  @override
  Future<OrderModel> overrideChangeRequest(
    String id,
    String changeRequestId, {
    String? reason,
  }) async {
    return await _api.overrideChangeRequest(
      id,
      changeRequestId,
      reason: reason,
    );
  }

  @override
  Future<OrderModel> cancelChangeRequest(
    String id,
    String changeRequestId, {
    String? reason,
  }) async {
    return await _api.cancelChangeRequest(
      id,
      changeRequestId,
      reason: reason,
    );
  }

  @override
  Future<OrderModel> acceptOrder(
    String id, {
    int? driverDispatchDelayMinutes,
    int? preparationTimeMinutes,
  }) async {
    return await _api.acceptOrder(
      id,
      driverDispatchDelayMinutes: driverDispatchDelayMinutes,
      preparationTimeMinutes: preparationTimeMinutes,
    );
  }

  @override
  Future<OrderModel> driverDispatch(
    String id, {
    required DriverDispatchAction action,
    int? driverDispatchDelayMinutes,
    int? preparationTimeMinutes,
  }) async {
    return await _api.driverDispatch(
      id,
      action: action,
      driverDispatchDelayMinutes: driverDispatchDelayMinutes,
      preparationTimeMinutes: preparationTimeMinutes,
    );
  }

  @override
  Future<RefundResponse> refundOrder({
    required String orderId,
    required double amount,
    required String reason,
    String? idempotencyKey,
  }) async {
    return await _api.refundOrder(
      orderId: orderId,
      amount: amount,
      reason: reason,
      idempotencyKey: idempotencyKey,
    );
  }

  @override
  Future<void> logManualOrder({required Map<String, dynamic> data}) async {
    return await _api.logManualOrder(data: data);
  }
}
