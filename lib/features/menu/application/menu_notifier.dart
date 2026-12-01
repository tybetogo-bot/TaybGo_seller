import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/failures.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/session_lifecycle.dart';
import '../../restaurant/application/restaurant_state.dart';
import '../data/datasources/menu_remote_data_source.dart';
import '../data/models/menu_item_model.dart';
import '../data/repositories/menu_repository.dart';
import 'general_market_prefs.dart';

/// Stock-level filter for General Market catalogs.
enum MenuStockFilter { all, outOfStock, lowStock, inStock, untracked }

/// Batch stock operation for General Market catalogs.
enum BulkStockAction { addDelta, setExact, setOutOfStock, setUnlimited }

/// Outcome summary for a bulk stock update batch.
class BulkStockUpdateResult {
  const BulkStockUpdateResult({
    required this.succeeded,
    required this.failed,
    required this.failedItemIds,
  });

  final int succeeded;
  final int failed;
  final List<String> failedItemIds;
}

/// Menu state containing items, categories, and filters with cached filtering
class MenuState {
  static const int defaultLowStockThreshold =
      GeneralMarketPrefs.defaultLowStockThreshold;

  MenuState({
    this.items = const [],
    this.categories = const [],
    this.selectedCategoryId,
    this.searchQuery = '',
    this.isLoading = false,
    this.error,
    this.showOnlyAvailable = false,
    this.stockFilter = MenuStockFilter.all,
    this.lowStockThreshold = defaultLowStockThreshold,
    this.isBulkMode = false,
    this.selectedItemIds = const {},
    this.isBulkUpdating = false,
    this.bulkCompletedCount = 0,
    this.bulkTotalCount = 0,
    this.stockSyncError,
    this.stockSyncErrorVersion = 0,
  }) {
    // Pre-compute filtered items once during construction
    _computeFilteredItems();
  }

  final List<MenuItemModel> items;
  final List<CategoryModel> categories;
  final String? selectedCategoryId;
  final String searchQuery;
  final bool isLoading;
  final String? error;
  final bool showOnlyAvailable;
  final MenuStockFilter stockFilter;
  final int lowStockThreshold;
  final bool isBulkMode;
  final Set<String> selectedItemIds;
  final bool isBulkUpdating;
  final int bulkCompletedCount;
  final int bulkTotalCount;
  final String? stockSyncError;
  final int stockSyncErrorVersion;

  // Cached filtered items
  late final List<MenuItemModel> _filteredItems;

  void _computeFilteredItems() {
    final query = searchQuery.toLowerCase();
    final hasSearch = searchQuery.isNotEmpty;
    final hasCategoryFilter = selectedCategoryId != null;

    final result = <MenuItemModel>[];
    for (final item in items) {
      // Filter by category
      if (hasCategoryFilter && item.categoryId != selectedCategoryId) continue;
      // Filter by availability
      if (showOnlyAvailable && !item.isAvailable) continue;
      // Filter by stock status
      if (!_matchesStockFilter(item, stockFilter, lowStockThreshold)) continue;
      // Filter by search query
      if (hasSearch && !_matchesSearch(item, query)) continue;
      result.add(item);
    }
    _filteredItems = result;
  }

  static bool _matchesStockFilter(
    MenuItemModel item,
    MenuStockFilter filter,
    int threshold,
  ) {
    switch (filter) {
      case MenuStockFilter.all:
        return true;
      case MenuStockFilter.outOfStock:
        return item.isOutOfStock ||
            (item.stockQuantity != null && item.stockQuantity! <= 0);
      case MenuStockFilter.lowStock:
        return item.stockQuantity != null &&
            item.stockQuantity! > 0 &&
            item.stockQuantity! <= threshold;
      case MenuStockFilter.inStock:
        return item.stockQuantity != null && item.stockQuantity! > threshold;
      case MenuStockFilter.untracked:
        return item.stockQuantity == null;
    }
  }

  bool _matchesSearch(MenuItemModel item, String query) {
    if (item.name.toLowerCase().contains(query)) return true;
    if (item.description?.toLowerCase().contains(query) ?? false) return true;
    if (item.ingredients.any((i) => i.toLowerCase().contains(query))) {
      return true;
    }
    return false;
  }

  MenuState copyWith({
    List<MenuItemModel>? items,
    List<CategoryModel>? categories,
    String? selectedCategoryId,
    bool clearSelectedCategory = false,
    String? searchQuery,
    bool? isLoading,
    String? error,
    bool clearError = false,
    bool? showOnlyAvailable,
    MenuStockFilter? stockFilter,
    int? lowStockThreshold,
    bool? isBulkMode,
    Set<String>? selectedItemIds,
    bool? isBulkUpdating,
    int? bulkCompletedCount,
    int? bulkTotalCount,
    String? stockSyncError,
    bool clearStockSyncError = false,
    int? stockSyncErrorVersion,
  }) {
    return MenuState(
      items: items ?? this.items,
      categories: categories ?? this.categories,
      selectedCategoryId: clearSelectedCategory
          ? null
          : (selectedCategoryId ?? this.selectedCategoryId),
      searchQuery: searchQuery ?? this.searchQuery,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      showOnlyAvailable: showOnlyAvailable ?? this.showOnlyAvailable,
      stockFilter: stockFilter ?? this.stockFilter,
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      isBulkMode: isBulkMode ?? this.isBulkMode,
      selectedItemIds: selectedItemIds ?? this.selectedItemIds,
      isBulkUpdating: isBulkUpdating ?? this.isBulkUpdating,
      bulkCompletedCount: bulkCompletedCount ?? this.bulkCompletedCount,
      bulkTotalCount: bulkTotalCount ?? this.bulkTotalCount,
      stockSyncError: clearStockSyncError
          ? null
          : (stockSyncError ?? this.stockSyncError),
      stockSyncErrorVersion:
          stockSyncErrorVersion ?? this.stockSyncErrorVersion,
    );
  }

  /// Cached getter - no computation on access
  List<MenuItemModel> get filteredItems => _filteredItems;

  bool get hasActiveFilters =>
      selectedCategoryId != null ||
      searchQuery.trim().isNotEmpty ||
      stockFilter != MenuStockFilter.all;

  int get outOfStockCount => items
      .where(
        (item) => _matchesStockFilter(
          item,
          MenuStockFilter.outOfStock,
          lowStockThreshold,
        ),
      )
      .length;

  int get availableOutOfStockCount => items
      .where(
        (item) =>
            item.isAvailable &&
            item.stockQuantity != null &&
            item.stockQuantity! <= 0,
      )
      .length;

  int get lowStockCount => items
      .where(
        (item) => _matchesStockFilter(
          item,
          MenuStockFilter.lowStock,
          lowStockThreshold,
        ),
      )
      .length;

  int get inStockCount => items
      .where(
        (item) => _matchesStockFilter(
          item,
          MenuStockFilter.inStock,
          lowStockThreshold,
        ),
      )
      .length;

  int get untrackedCount => items
      .where(
        (item) => _matchesStockFilter(
          item,
          MenuStockFilter.untracked,
          lowStockThreshold,
        ),
      )
      .length;

  int get trackedCount => items.where((item) => item.stockQuantity != null).length;

  int get selectedCount => selectedItemIds.length;

  /// Get item count for a category (still computed but only called occasionally)
  int getItemCountForCategory(String categoryId) {
    return items.where((item) => item.categoryId == categoryId).length;
  }
}

/// Menu state notifier for managing menu items and categories (Riverpod 3.x)
class MenuNotifier extends Notifier<MenuState> {
  static const Duration stockStepDebounce = Duration(milliseconds: 350);

  late MenuRepository _repository;
  final Map<String, Timer> _stockDebounceTimers = {};
  final Map<String, int> _stockRequestSeq = {};
  final Map<String, MenuItemModel> _stockRollbackSnapshots = {};

  void _cancelPendingStockAdjustments() {
    for (final timer in _stockDebounceTimers.values) {
      timer.cancel();
    }
    _stockDebounceTimers.clear();
    _stockRollbackSnapshots.clear();
    _stockRequestSeq.clear();
  }

  @override
  MenuState build() {
    ref.onDispose(_cancelPendingStockAdjustments);
    ref.watch(sessionGenerationProvider);
    if (!SessionLifecycle.instance.authenticated) {
      return MenuState();
    }
    _repository = ref.watch(menuRepositoryProvider);
    final initialThreshold =
        ref.read(generalMarketPrefsProvider).lowStockThreshold;

    ref.listen<int>(
      generalMarketPrefsProvider.select((p) => p.lowStockThreshold),
      (previous, next) {
        if (state.lowStockThreshold != next) {
          state = state.copyWith(lowStockThreshold: next);
        }
      },
    );

    // Watch for restaurant state changes (loading -> loaded)
    ref.listen(restaurantProvider, (previous, next) {
      if (next is RestaurantLoaded && previous is! RestaurantLoaded) {
        Future.microtask(() => _loadInitialData());
      }
    });

    // Watch for restaurant selection changes
    ref.listen(selectedRestaurantIdProvider, (previous, next) {
      if (previous != next) {
        _cancelPendingStockAdjustments();
        final nextThreshold =
            ref.read(generalMarketPrefsProvider).lowStockThreshold;
        state = state.copyWith(
          clearSelectedCategory: true,
          searchQuery: '',
          stockFilter: MenuStockFilter.all,
          isBulkMode: false,
          selectedItemIds: const {},
          isBulkUpdating: false,
          bulkCompletedCount: 0,
          bulkTotalCount: 0,
          lowStockThreshold: nextThreshold,
          clearStockSyncError: true,
        );
        Future.microtask(() => _loadInitialData());
      }
    });

    // Load initial data
    Future.microtask(() => _loadInitialData());
    return MenuState(lowStockThreshold: initialThreshold);
  }

  /// Load initial data from API
  Future<void> _loadInitialData() async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    final restaurantState = ref.read(restaurantProvider);

    // If restaurant state is still loading, keep menu in loading state
    if (restaurantState is RestaurantInitial ||
        restaurantState is RestaurantLoading) {
      state = state.copyWith(isLoading: true, clearError: true);
      return;
    }

    final restaurantId = ref.read(selectedRestaurantIdProvider);
    if (restaurantId == null) {
      state = state.copyWith(isLoading: false, error: 'No restaurant selected');
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      // Load categories and items in parallel
      final categoriesResult = await _repository.getCategories(restaurantId);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }
      final itemsResult = await _repository.getMenuItems(restaurantId);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }

      if (ref.read(selectedRestaurantIdProvider) != restaurantId) {
        return;
      }

      if (categoriesResult.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: categoriesResult.failure!.message,
        );
        return;
      }

      if (itemsResult.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: itemsResult.failure!.message,
        );
        return;
      }

      state = state.copyWith(
        items: itemsResult.data ?? [],
        categories: categoriesResult.data ?? [],
        isLoading: false,
      );
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to load menu: $e',
      );
    }
  }

  /// Refresh menu data
  Future<void> refresh() async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    await _loadInitialData();
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
  }

  /// Select a category
  void selectCategory(String? categoryId) {
    if (categoryId == null) {
      state = state.copyWith(clearSelectedCategory: true);
    } else {
      state = state.copyWith(selectedCategoryId: categoryId);
    }
  }

  /// Set search query
  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query);
  }

  /// Toggle availability filter
  void toggleAvailabilityFilter() {
    state = state.copyWith(showOnlyAvailable: !state.showOnlyAvailable);
  }

  /// Set General Market stock status filter
  void setStockFilter(MenuStockFilter filter) {
    state = state.copyWith(stockFilter: filter);
  }

  /// Clear category, search, and stock filters
  void clearFilters() {
    state = state.copyWith(
      clearSelectedCategory: true,
      searchQuery: '',
      stockFilter: MenuStockFilter.all,
    );
  }

  /// Add a new menu item
  Future<void> addItem(MenuItemModel item) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    final restaurantId = ref.read(selectedRestaurantIdProvider);
    if (restaurantId == null) {
      state = state.copyWith(error: 'No restaurant selected');
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      // Prepare data for API
      // Note: API expects 'ingredients' as comma-separated string, not array
      final data = {
        'name': item.name,
        'price': item.price,
        'category': item.categoryId,
        if (item.description != null) 'description': item.description,
        if (item.imageUrl != null) 'image': item.imageUrl,
        'ingredients': item.ingredients.join(', '),
        'is_available': item.isAvailable,
        // Always send stock_quantity (including null) so disabling stock
        // tracking clears the server value.
        'stock_quantity': item.stockQuantity,
        'preparation_time': item.preparationTime,
        if (item.customizations.isNotEmpty)
          'customizations': item.customizations
              .map(
                (c) => {
                  'name': c.name,
                  'type': c.type == CustomizationType.addition
                      ? 'addition'
                      : 'removal',
                  'price_modifier': c.priceModifier,
                  'is_available': c.isAvailable,
                },
              )
              .toList(),
      };

      final result = await _repository.createMenuItem(
        restaurantId: restaurantId,
        data: data,
      );
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return;
      }

      state = state.copyWith(
        items: [...state.items, result.data!],
        isLoading: false,
      );
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }
      state = state.copyWith(isLoading: false, error: 'Failed to add item: $e');
    }
  }

  /// Update an existing menu item
  Future<void> updateItem(MenuItemModel item) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      // Prepare data for API
      // Note: API expects 'ingredients' as comma-separated string, not array
      final data = {
        'name': item.name,
        'price': item.price,
        'category': item.categoryId,
        if (item.description != null) 'description': item.description,
        // Send null explicitly so removing a photo clears the saved image.
        'image': item.imageUrl,
        'ingredients': item.ingredients.join(', '),
        'is_available': item.isAvailable,
        // Always send stock_quantity (including null) so disabling stock
        // tracking clears the server value.
        'stock_quantity': item.stockQuantity,
        'preparation_time': item.preparationTime,
        if (item.customizations.isNotEmpty)
          'customizations': item.customizations
              .map(
                (c) => {
                  'id': c.id,
                  'name': c.name,
                  'type': c.type == CustomizationType.addition
                      ? 'addition'
                      : 'removal',
                  'price_modifier': c.priceModifier,
                  'is_available': c.isAvailable,
                },
              )
              .toList(),
      };

      final result = await _repository.updateMenuItem(item.id, data);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return;
      }

      final updatedItems = state.items
          .map((i) => i.id == item.id ? result.data! : i)
          .toList();

      state = state.copyWith(items: updatedItems, isLoading: false);
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to update item: $e',
      );
    }
  }

  /// Delete a menu item and return the failure when the server rejects it.
  Future<Failure?> deleteItem(String itemId) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return null;
    }
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result = await _repository.deleteMenuItem(itemId);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return result.failure;
      }

      final updatedItems = state.items.where((i) => i.id != itemId).toList();

      state = state.copyWith(items: updatedItems, isLoading: false);
      return null;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return null;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to delete item: $e',
      );
      return ServerFailure(message: 'Failed to delete item: $e');
    }
  }

  /// Toggle item availability
  Future<void> toggleItemAvailability(String itemId) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    final item = state.items.firstWhere((i) => i.id == itemId);
    final updatedItem = item.copyWith(isAvailable: !item.isAvailable);
    await updateItem(updatedItem);
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
  }

  MenuItemModel _applyOptimisticStock(MenuItemModel item, int? quantity) {
    final int? clamped = quantity == null
        ? null
        : (quantity < 0 ? 0 : quantity);
    final bool outOfStock = clamped != null && clamped <= 0;
    return item.copyWith(
      stockQuantity: clamped,
      isOutOfStock: outOfStock,
      effectiveIsAvailable: item.isAvailable && !outOfStock,
    );
  }

  /// Clear pending debounced stock-sync error banner/snackbar signal.
  void clearStockSyncError() {
    if (state.stockSyncError != null) {
      state = state.copyWith(clearStockSyncError: true);
    }
  }

  /// Immediately updates local stock for smooth +/- stepper taps and coalesces
  /// rapid consecutive taps into one PATCH request after [stockStepDebounce].
  void stepItemStock(String itemId, int delta) {
    final generation = SessionLifecycle.instance.generation;
    final restaurantId = ref.read(selectedRestaurantIdProvider);
    if (!ref.mounted ||
        restaurantId == null ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }

    final current = state.items.where((i) => i.id == itemId).firstOrNull;
    if (current == null) return;
    if (delta < 0 && current.stockQuantity == null) return;

    final int targetQty =
        ((current.stockQuantity ?? 0) + delta).clamp(0, 999999);
    if (targetQty == current.stockQuantity) return;

    _stockRollbackSnapshots.putIfAbsent(itemId, () => current);
    final seq = (_stockRequestSeq[itemId] ?? 0) + 1;
    _stockRequestSeq[itemId] = seq;

    final optimistic = _applyOptimisticStock(current, targetQty);
    state = state.copyWith(
      items: state.items.map((i) => i.id == itemId ? optimistic : i).toList(),
      clearError: true,
      clearStockSyncError: true,
    );

    _stockDebounceTimers.remove(itemId)?.cancel();
    _stockDebounceTimers[itemId] = Timer(
      stockStepDebounce,
      () => _flushDebouncedStock(
        itemId: itemId,
        targetQty: targetQty,
        seq: seq,
        restaurantId: restaurantId,
        generation: generation,
      ),
    );
  }

  Future<void> _flushDebouncedStock({
    required String itemId,
    required int targetQty,
    required int seq,
    required String restaurantId,
    required int generation,
  }) async {
    _stockDebounceTimers.remove(itemId);
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation) ||
        ref.read(selectedRestaurantIdProvider) != restaurantId ||
        _stockRequestSeq[itemId] != seq) {
      return;
    }

    final result = await _repository.patchMenuItem(itemId, {
      'stock_quantity': targetQty,
    });
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation) ||
        ref.read(selectedRestaurantIdProvider) != restaurantId ||
        _stockRequestSeq[itemId] != seq) {
      return;
    }

    final rollback = _stockRollbackSnapshots.remove(itemId);
    if (result.failure != null || result.data == null) {
      final restoredItems = rollback == null
          ? state.items
          : state.items.map((i) => i.id == itemId ? rollback : i).toList();
      state = state.copyWith(
        items: restoredItems,
        stockSyncError: result.failure?.message ?? 'menu.stockSyncFailed'.tr,
        stockSyncErrorVersion: state.stockSyncErrorVersion + 1,
      );
      return;
    }

    final updatedItems = state.items
        .map((i) => i.id == itemId ? result.data! : i)
        .toList();
    state = state.copyWith(
      items: updatedItems,
      clearError: true,
      clearStockSyncError: true,
    );
  }

  /// Adjust General Market item `stock_quantity` via PATCH without modifying manual `is_available`.
  /// Applies optimistically and rolls back cleanly if the server request fails.
  /// Pass `null` to clear tracking (unlimited stock).
  Future<bool> adjustItemStock(String itemId, int? nextQuantity) async {
    final generation = SessionLifecycle.instance.generation;
    final restaurantId = ref.read(selectedRestaurantIdProvider);
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return false;
    }
    _stockDebounceTimers.remove(itemId)?.cancel();

    final payloadValue = nextQuantity == null
        ? null
        : (nextQuantity < 0 ? 0 : nextQuantity);

    final current = state.items.where((i) => i.id == itemId).firstOrNull;
    if (current != null) {
      _stockRollbackSnapshots.putIfAbsent(itemId, () => current);
      final optimistic = _applyOptimisticStock(current, payloadValue);
      state = state.copyWith(
        items: state.items
            .map((i) => i.id == itemId ? optimistic : i)
            .toList(),
        clearError: true,
        clearStockSyncError: true,
      );
    }

    final seq = (_stockRequestSeq[itemId] ?? 0) + 1;
    _stockRequestSeq[itemId] = seq;

    final result = await _repository.patchMenuItem(itemId, {
      'stock_quantity': payloadValue,
    });
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation) ||
        ref.read(selectedRestaurantIdProvider) != restaurantId) {
      return false;
    }
    if (_stockRequestSeq[itemId] != seq) {
      return true;
    }

    final rollback = _stockRollbackSnapshots.remove(itemId);
    if (result.failure != null || result.data == null) {
      final restoredItems = rollback == null
          ? state.items
          : state.items.map((i) => i.id == itemId ? rollback : i).toList();
      state = state.copyWith(
        items: restoredItems,
        error: result.failure?.message ?? 'errors.server'.tr,
      );
      return false;
    }
    final updatedItems = state.items
        .map((i) => i.id == itemId ? result.data! : i)
        .toList();
    state = state.copyWith(items: updatedItems, clearError: true);
    return true;
  }

  /// Enter General Market bulk restock mode.
  void enterBulkMode({String? initialItemId}) {
    if (state.isBulkUpdating) return;
    state = state.copyWith(
      isBulkMode: true,
      selectedItemIds: initialItemId == null ? const {} : {initialItemId},
      bulkCompletedCount: 0,
      bulkTotalCount: 0,
    );
  }

  /// Exit bulk restock mode and clear selection.
  void exitBulkMode() {
    if (state.isBulkUpdating) return;
    state = state.copyWith(
      isBulkMode: false,
      selectedItemIds: const {},
      bulkCompletedCount: 0,
      bulkTotalCount: 0,
    );
  }

  /// Toggle an item inside bulk selection.
  void toggleItemSelection(String itemId) {
    if (state.isBulkUpdating) return;
    final next = Set<String>.from(state.selectedItemIds);
    if (!next.add(itemId)) {
      next.remove(itemId);
    }
    state = state.copyWith(isBulkMode: true, selectedItemIds: next);
  }

  /// Select every item in the current filtered catalog list.
  void selectAllFiltered() {
    if (state.isBulkUpdating) return;
    state = state.copyWith(
      isBulkMode: true,
      selectedItemIds: state.filteredItems.map((i) => i.id).toSet(),
    );
  }

  /// Clear selected item ids without leaving bulk mode.
  void clearSelection() {
    if (state.isBulkUpdating) return;
    state = state.copyWith(selectedItemIds: const {});
  }

  /// Batch-update `stock_quantity` via `PATCH /api/seller/items/{id}/`.
  Future<BulkStockUpdateResult> bulkAdjustStock({
    required BulkStockAction action,
    int? value,
  }) async {
    final generation = SessionLifecycle.instance.generation;
    final restaurantId = ref.read(selectedRestaurantIdProvider);
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation) ||
        state.isBulkUpdating) {
      return const BulkStockUpdateResult(
        succeeded: 0,
        failed: 0,
        failedItemIds: [],
      );
    }

    final targets = state.items
        .where((item) => state.selectedItemIds.contains(item.id))
        .toList();
    if (targets.isEmpty) {
      return const BulkStockUpdateResult(
        succeeded: 0,
        failed: 0,
        failedItemIds: [],
      );
    }

    _cancelPendingStockAdjustments();

    state = state.copyWith(
      isBulkUpdating: true,
      bulkCompletedCount: 0,
      bulkTotalCount: targets.length,
      clearError: true,
    );

    final updatedById = <String, MenuItemModel>{};
    final failedIds = <String>[];
    String? lastError;
    var completed = 0;

    const chunkSize = 4;
    for (var offset = 0; offset < targets.length; offset += chunkSize) {
      final chunk = targets.sublist(
        offset,
        offset + chunkSize > targets.length
            ? targets.length
            : offset + chunkSize,
      );
      final results = await Future.wait(
        chunk.map((item) async {
          final int? nextQty = switch (action) {
            BulkStockAction.addDelta =>
              ((item.stockQuantity ?? 0) + (value ?? 10)).clamp(0, 999999),
            BulkStockAction.setExact => (value ?? 0) < 0 ? 0 : (value ?? 0),
            BulkStockAction.setOutOfStock => 0,
            BulkStockAction.setUnlimited => null,
          };
          final result = await _repository.patchMenuItem(item.id, {
            'stock_quantity': nextQty,
          });
          return (itemId: item.id, result: result);
        }),
      );

      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation) ||
          ref.read(selectedRestaurantIdProvider) != restaurantId) {
        return BulkStockUpdateResult(
          succeeded: updatedById.length,
          failed: targets.length - updatedById.length,
          failedItemIds: failedIds,
        );
      }

      for (final entry in results) {
        if (entry.result.failure == null && entry.result.data != null) {
          updatedById[entry.itemId] = entry.result.data!;
        } else {
          failedIds.add(entry.itemId);
          lastError = entry.result.failure?.message ?? lastError;
        }
      }

      completed += chunk.length;
      final mergedItems = state.items
          .map((item) => updatedById[item.id] ?? item)
          .toList();
      state = state.copyWith(
        items: mergedItems,
        bulkCompletedCount: completed,
      );
    }

    if (failedIds.isEmpty) {
      state = state.copyWith(
        isBulkMode: false,
        selectedItemIds: const {},
        isBulkUpdating: false,
        bulkCompletedCount: completed,
        bulkTotalCount: targets.length,
        clearError: true,
      );
    } else {
      state = state.copyWith(
        isBulkMode: true,
        selectedItemIds: failedIds.toSet(),
        isBulkUpdating: false,
        bulkCompletedCount: completed,
        bulkTotalCount: targets.length,
        error: lastError ?? 'errors.server'.tr,
      );
    }

    return BulkStockUpdateResult(
      succeeded: updatedById.length,
      failed: failedIds.length,
      failedItemIds: failedIds,
    );
  }

  /// Get item by ID
  MenuItemModel? getItemById(String id) {
    try {
      return state.items.firstWhere((item) => item.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Get category by ID
  CategoryModel? getCategoryById(String id) {
    try {
      return state.categories.firstWhere((cat) => cat.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Clear error
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  // ========== CATEGORY MANAGEMENT ==========

  /// Add a new category
  Future<bool> addCategory(String name) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return false;
    }
    final restaurantId = ref.read(selectedRestaurantIdProvider);
    if (restaurantId == null) {
      state = state.copyWith(error: 'No restaurant selected');
      return false;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final data = {'name': name, 'view_order': state.categories.length + 1};

      final result = await _repository.createCategory(
        restaurantId: restaurantId,
        data: data,
      );
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return false;
      }

      state = state.copyWith(
        categories: [...state.categories, result.data!],
        isLoading: false,
      );
      return true;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to add category: $e',
      );
      return false;
    }
  }

  /// Update an existing category
  Future<bool> updateCategory(String categoryId, String name) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return false;
    }
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final data = {'name': name};

      final result = await _repository.updateCategory(categoryId, data);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return false;
      }

      final updatedCategories = state.categories
          .map((c) => c.id == categoryId ? result.data! : c)
          .toList();

      state = state.copyWith(categories: updatedCategories, isLoading: false);
      return true;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to update category: $e',
      );
      return false;
    }
  }

  /// Delete a category
  Future<bool> deleteCategory(String categoryId) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return false;
    }
    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result = await _repository.deleteCategory(categoryId);
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }

      if (result.failure != null) {
        state = state.copyWith(
          isLoading: false,
          error: result.failure!.message,
        );
        return false;
      }

      final updatedCategories = state.categories
          .where((c) => c.id != categoryId)
          .toList();

      // Also remove items from the deleted category from local state
      final updatedItems = state.items
          .where((i) => i.categoryId != categoryId)
          .toList();

      state = state.copyWith(
        categories: updatedCategories,
        items: updatedItems,
        isLoading: false,
      );
      return true;
    } catch (e) {
      if (!ref.mounted ||
          !SessionLifecycle.instance.isAuthenticated(generation)) {
        return false;
      }
      state = state.copyWith(
        isLoading: false,
        error: 'Failed to delete category: $e',
      );
      return false;
    }
  }

  /// Reorder categories
  Future<void> reorderCategories(int oldIndex, int newIndex) async {
    final generation = SessionLifecycle.instance.generation;
    if (!ref.mounted ||
        !SessionLifecycle.instance.isAuthenticated(generation)) {
      return;
    }
    // Update local state immediately for smooth UX
    final categories = List<CategoryModel>.from(state.categories);
    if (newIndex > oldIndex) newIndex--;
    final item = categories.removeAt(oldIndex);
    categories.insert(newIndex, item);
    state = state.copyWith(categories: categories);

    // TODO: Optionally sync order to backend if API supports it
  }
}

/// Provider for menu data source
final menuDataSourceProvider = Provider<MenuDataSource>((ref) {
  final api = ref.watch(menuApiProvider);
  return MenuRemoteDataSource(api);
});

/// Provider for menu repository
final menuRepositoryProvider = Provider<MenuRepository>((ref) {
  final dataSource = ref.watch(menuDataSourceProvider);
  return MenuRepositoryImpl(remoteDataSource: dataSource);
});

/// Provider for menu state (Riverpod 3.x)
final menuProvider = NotifierProvider<MenuNotifier, MenuState>(
  MenuNotifier.new,
);

/// Provider for filtered menu items
final filteredMenuItemsProvider = Provider<List<MenuItemModel>>((ref) {
  final menuState = ref.watch(menuProvider);
  return menuState.filteredItems;
});

/// Provider for menu categories
final menuCategoriesProvider = Provider<List<CategoryModel>>((ref) {
  final menuState = ref.watch(menuProvider);
  return menuState.categories;
});

/// Provider for a single menu item by ID
final menuItemProvider = Provider.family<MenuItemModel?, String>((ref, id) {
  final menuState = ref.watch(menuProvider);
  try {
    return menuState.items.firstWhere((item) => item.id == id);
  } catch (_) {
    return null;
  }
});
