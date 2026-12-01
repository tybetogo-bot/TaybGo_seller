import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/customer_orders_api.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/session_lifecycle.dart';
import '../data/datasources/customer_orders_remote_data_source.dart';
import '../data/models/food_checkout_model.dart';
import '../data/models/order_model.dart';
import '../data/repositories/customer_orders_repository.dart';

/// Customer orders state
class CustomerOrdersState {
  const CustomerOrdersState({
    this.orders = const [],
    this.isLoading = false,
    this.isCreating = false,
    this.isUpdating = false,
    this.isDeleting = false,
    this.error,
    this.currentPage = 1,
    this.hasMorePages = true,
    this.previewQuote,
    this.isPreviewLoading = false,
    this.previewError,
    this.previewFingerprint,
  });

  final List<OrderModel> orders;
  final bool isLoading;
  final bool isCreating;
  final bool isUpdating;
  final bool isDeleting;
  final String? error;
  final int currentPage;
  final bool hasMorePages;
  final FoodPriceQuote? previewQuote;
  final bool isPreviewLoading;
  final String? previewError;
  final String? previewFingerprint;

  CustomerOrdersState copyWith({
    List<OrderModel>? orders,
    bool? isLoading,
    bool? isCreating,
    bool? isUpdating,
    bool? isDeleting,
    String? error,
    bool clearError = false,
    int? currentPage,
    bool? hasMorePages,
    FoodPriceQuote? previewQuote,
    bool clearPreviewQuote = false,
    bool? isPreviewLoading,
    String? previewError,
    bool clearPreviewError = false,
    String? previewFingerprint,
    bool clearPreviewFingerprint = false,
  }) {
    return CustomerOrdersState(
      orders: orders ?? this.orders,
      isLoading: isLoading ?? this.isLoading,
      isCreating: isCreating ?? this.isCreating,
      isUpdating: isUpdating ?? this.isUpdating,
      isDeleting: isDeleting ?? this.isDeleting,
      error: clearError ? null : (error ?? this.error),
      currentPage: currentPage ?? this.currentPage,
      hasMorePages: hasMorePages ?? this.hasMorePages,
      previewQuote: clearPreviewQuote
          ? null
          : (previewQuote ?? this.previewQuote),
      isPreviewLoading: isPreviewLoading ?? this.isPreviewLoading,
      previewError: clearPreviewError
          ? null
          : (previewError ?? this.previewError),
      previewFingerprint: clearPreviewFingerprint
          ? null
          : (previewFingerprint ?? this.previewFingerprint),
    );
  }

  /// Get orders by status
  List<OrderModel> get pendingOrders => orders
      .where(
        (o) =>
            o.status == OrderStatusEnum.pending ||
            o.status == OrderStatusEnum.searchingForDriver,
      )
      .toList();

  List<OrderModel> get activeOrders => orders
      .where(
        (o) =>
            o.status == OrderStatusEnum.accepted ||
            o.status == OrderStatusEnum.driverNotificationSent ||
            o.status == OrderStatusEnum.onTheWay,
      )
      .toList();

  List<OrderModel> get completedOrders => orders
      .where(
        (o) =>
            o.status == OrderStatusEnum.delivered ||
            o.status == OrderStatusEnum.restaurantDelivered ||
            o.status == OrderStatusEnum.expired ||
            o.status == OrderStatusEnum.rejected ||
            o.status == OrderStatusEnum.cancelled,
      )
      .toList();
}

/// Customer orders notifier for managing order state (Riverpod 3.x)
class CustomerOrdersNotifier extends Notifier<CustomerOrdersState> {
  late CustomerOrdersRepository _repository;
  int _latestPreviewRequestId = 0;

  void _log(String message, {Object? error, StackTrace? stackTrace}) {
    if (kDebugMode) {
      developer.log(
        message,
        name: 'CustomerOrdersNotifier',
        error: error,
        stackTrace: stackTrace,
      );
      // ignore: avoid_print
      print('[CustomerOrdersNotifier] $message');
      if (error != null) {
        // ignore: avoid_print
        print('[CustomerOrdersNotifier] Error: $error');
      }
    }
  }

  @override
  CustomerOrdersState build() {
    ref.watch(sessionGenerationProvider);
    if (!SessionLifecycle.instance.authenticated) {
      return CustomerOrdersState();
    }
    _repository = ref.watch(customerOrdersRepositoryProvider);

    // Load initial orders
    Future.microtask(() => _loadOrders());
    return const CustomerOrdersState(isLoading: true);
  }

  /// Load orders from API
  Future<void> _loadOrders({int page = 1}) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    _log('Loading orders, page: $page');
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result = await _repository.getCustomerOrders(page: page);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }

      if (result.failure != null) {
        _log('Failed to load orders: ${result.failure!.message}');
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return;
      }

      _log('Loaded ${result.data?.length ?? 0} orders');
      state = state.copyWith(
        orders: result.data ?? [],
        isLoading: false,
        currentPage: page,
      );
    } catch (e, stackTrace) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }
      _log('Exception loading orders', error: e, stackTrace: stackTrace);
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load orders: $e',
      );
    }
  }

  /// Refresh orders
  Future<void> refreshOrders() async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    await _loadOrders(page: 1);
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
  }

  /// Preview live pricing for a food order.
  Future<FoodPriceQuote?> previewFoodOrder(
    FoodPricePreviewRequest request, {
    required String fingerprint,
  }) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return null;
    }
    final requestId = ++_latestPreviewRequestId;
    state = state.copyWith(isPreviewLoading: true, clearPreviewError: true);

    try {
      final result = await _repository.previewFoodOrder(request);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }

      if (requestId != _latestPreviewRequestId) {
        return result.data;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isPreviewLoading: false,
          previewError: result.failure!.message,
        );
        return null;
      }

      state = state.copyWith(
        previewQuote: result.data,
        previewFingerprint: fingerprint,
        isPreviewLoading: false,
        clearPreviewError: true,
      );

      return result.data;
    } catch (e, stackTrace) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }
      _log(
        'Exception previewing order pricing',
        error: e,
        stackTrace: stackTrace,
      );

      if (requestId != _latestPreviewRequestId) {
        return null;
      }

      state = state.copyWith(
        isPreviewLoading: false,
        previewError: 'Failed to preview order: $e',
      );
      return null;
    }
  }

  /// Create a new food order
  Future<OrderModel?> createFoodOrder(FoodCheckoutRequest request) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return null;
    }
    _log('=== CREATE FOOD ORDER START ===');
    _log('Request: ${request.toJson()}');
    state = state.copyWith(isCreating: true, clearError: true);

    try {
      _log('Calling repository.createFoodOrder...');
      final result = await _repository.createFoodOrder(request);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }

      if (result.failure != null) {
        _log('=== CREATE FOOD ORDER FAILED ===');
        _log('Failure message: ${result.failure!.message}');
        state = state.copyWith(
          isCreating: false,
          error: result.failure!.message,
        );
        return null;
      }

      _log('=== CREATE FOOD ORDER SUCCESS ===');
      _log('Created order ID: ${result.data?.id}');

      // Add to local state at the beginning
      final updatedOrders = [result.data!, ...state.orders];
      state = state.copyWith(orders: updatedOrders, isCreating: false);

      return result.data;
    } catch (e, stackTrace) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }
      _log(
        '=== CREATE FOOD ORDER EXCEPTION ===',
        error: e,
        stackTrace: stackTrace,
      );
      state = state.copyWith(
        isCreating: false,
        error: 'Failed to create order: $e',
      );
      return null;
    }
  }

  /// Update an existing order
  Future<OrderModel?> updateOrder(String id, OrderUpdateRequest request) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return null;
    }
    state = state.copyWith(isUpdating: true, clearError: true);

    try {
      final result = await _repository.updateOrder(id, request);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isUpdating: false,
          error: result.failure!.message,
        );
        return null;
      }

      // Update local state
      final index = state.orders.indexWhere((o) => o.id == id);
      if (index != -1) {
        final updatedOrders = List<OrderModel>.from(state.orders);
        updatedOrders[index] = result.data!;
        state = state.copyWith(orders: updatedOrders, isUpdating: false);
      } else {
        state = state.copyWith(isUpdating: false);
      }

      return result.data;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }
      state = state.copyWith(
        isUpdating: false,
        error: 'Failed to update order: $e',
      );
      return null;
    }
  }

  /// Partial update an order
  Future<OrderModel?> patchOrder(String id, Map<String, dynamic> data) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return null;
    }
    state = state.copyWith(isUpdating: true, clearError: true);

    try {
      final result = await _repository.patchOrder(id, data);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isUpdating: false,
          error: result.failure!.message,
        );
        return null;
      }

      // Update local state
      final index = state.orders.indexWhere((o) => o.id == id);
      if (index != -1) {
        final updatedOrders = List<OrderModel>.from(state.orders);
        updatedOrders[index] = result.data!;
        state = state.copyWith(orders: updatedOrders, isUpdating: false);
      } else {
        state = state.copyWith(isUpdating: false);
      }

      return result.data;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }
      state = state.copyWith(
        isUpdating: false,
        error: 'Failed to update order: $e',
      );
      return null;
    }
  }

  /// Delete an order
  Future<bool> deleteOrder(String id) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return false;
    }
    state = state.copyWith(isDeleting: true, clearError: true);

    try {
      final result = await _repository.deleteOrder(id);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isDeleting: false,
          error: result.failure!.message,
        );
        return false;
      }

      // Remove from local state
      final updatedOrders = state.orders.where((o) => o.id != id).toList();
      state = state.copyWith(orders: updatedOrders, isDeleting: false);

      return true;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }
      state = state.copyWith(
        isDeleting: false,
        error: 'Failed to delete order: $e',
      );
      return false;
    }
  }

  /// Get order by ID from local state
  OrderModel? getOrder(String id) {
    try {
      return state.orders.firstWhere((o) => o.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Fetch order by ID from API
  Future<OrderModel?> fetchOrderById(String id) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return null;
    }
    state = state.copyWith(clearError: true);

    try {
      final result = await _repository.getOrderById(id);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }

      if (result.failure != null) {
        state = state.copyWith(error: result.failure!.message);
        return null;
      }

      // Update local state if order exists in list
      final index = state.orders.indexWhere((o) => o.id == id);
      if (index != -1) {
        final updatedOrders = List<OrderModel>.from(state.orders);
        updatedOrders[index] = result.data!;
        state = state.copyWith(orders: updatedOrders);
      }

      return result.data;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }
      state = state.copyWith(error: 'Failed to fetch order: $e');
      return null;
    }
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  void clearPreview() {
    _latestPreviewRequestId++;
    if (!ref.mounted) return;
    state = state.copyWith(
      isPreviewLoading: false,
      clearPreviewQuote: true,
      clearPreviewError: true,
      clearPreviewFingerprint: true,
    );
  }
}

/// Provider for customer orders API
final customerOrdersApiProvider = Provider<CustomerOrdersApi>((ref) {
  final dio = ref.watch(dioProvider);
  return CustomerOrdersApi(dio);
});

/// Provider for customer orders data source
final customerOrdersDataSourceProvider = Provider<CustomerOrdersDataSource>((
  ref,
) {
  final api = ref.watch(customerOrdersApiProvider);
  return CustomerOrdersRemoteDataSource(api);
});

/// Provider for customer orders repository
final customerOrdersRepositoryProvider = Provider<CustomerOrdersRepository>((
  ref,
) {
  final dataSource = ref.watch(customerOrdersDataSourceProvider);
  return CustomerOrdersRepositoryImpl(remoteDataSource: dataSource);
});

/// Provider for customer orders state (Riverpod 3.x)
final customerOrdersProvider =
    NotifierProvider<CustomerOrdersNotifier, CustomerOrdersState>(
      CustomerOrdersNotifier.new,
    );

/// Provider for a specific customer order by ID
final customerOrderByIdProvider = Provider.family<OrderModel?, String>((
  ref,
  id,
) {
  final ordersState = ref.watch(customerOrdersProvider);
  try {
    return ordersState.orders.firstWhere((o) => o.id == id);
  } catch (_) {
    return null;
  }
});
