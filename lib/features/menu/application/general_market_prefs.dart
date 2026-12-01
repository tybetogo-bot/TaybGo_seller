import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/config/constants.dart';
import '../../../core/providers/providers.dart';
import '../../../core/services/session_lifecycle.dart';
import '../../restaurant/application/restaurant_state.dart';

/// Display mode for the seller catalog / menu screen.
enum CatalogViewMode { list, grid }

/// Per-store preferences for General Market inventory alerts and catalog view.
class GeneralMarketPrefs {
  static const int defaultLowStockThreshold = 5;
  static const int minLowStockThreshold = 1;
  static const int maxLowStockThreshold = 99;

  const GeneralMarketPrefs({
    this.lowStockThreshold = defaultLowStockThreshold,
    this.catalogViewMode = CatalogViewMode.list,
    this.digestDismissedDate,
  });

  final int lowStockThreshold;
  final CatalogViewMode catalogViewMode;
  final String? digestDismissedDate;

  static String formatDateKey([DateTime? dateTime]) {
    final local = (dateTime ?? DateTime.now()).toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  bool isDigestDismissedToday([DateTime? now]) {
    return digestDismissedDate == formatDateKey(now);
  }

  GeneralMarketPrefs copyWith({
    int? lowStockThreshold,
    CatalogViewMode? catalogViewMode,
    String? digestDismissedDate,
    bool clearDigestDismissedDate = false,
  }) {
    return GeneralMarketPrefs(
      lowStockThreshold: lowStockThreshold ?? this.lowStockThreshold,
      catalogViewMode: catalogViewMode ?? this.catalogViewMode,
      digestDismissedDate: clearDigestDismissedDate
          ? null
          : (digestDismissedDate ?? this.digestDismissedDate),
    );
  }
}

/// Manages local General Market preferences scoped to the signed-in account and store.
class GeneralMarketPrefsNotifier extends Notifier<GeneralMarketPrefs> {
  @override
  GeneralMarketPrefs build() {
    ref.watch(sessionGenerationProvider);
    final restaurantId = ref.watch(selectedRestaurantIdProvider);
    final prefs = _watchPrefs();

    final savedThreshold = prefs?.getInt(
      _scopedKey(
        StorageKeys.lowStockThresholdPrefix,
        prefs: prefs,
        restaurantId: restaurantId,
      ),
    );
    final threshold = savedThreshold == null
        ? GeneralMarketPrefs.defaultLowStockThreshold
        : savedThreshold.clamp(
            GeneralMarketPrefs.minLowStockThreshold,
            GeneralMarketPrefs.maxLowStockThreshold,
          );

    final savedMode = prefs?.getString(
      _scopedKey(
        StorageKeys.catalogViewModePrefix,
        prefs: prefs,
        restaurantId: restaurantId,
      ),
    );
    final viewMode = savedMode == CatalogViewMode.grid.name
        ? CatalogViewMode.grid
        : CatalogViewMode.list;

    final dismissedDate = prefs?.getString(
      _scopedKey(
        StorageKeys.lowStockDigestDismissedPrefix,
        prefs: prefs,
        restaurantId: restaurantId,
      ),
    );

    return GeneralMarketPrefs(
      lowStockThreshold: threshold,
      catalogViewMode: viewMode,
      digestDismissedDate: dismissedDate,
    );
  }

  SharedPreferences? _watchPrefs() {
    try {
      return ref.watch(sharedPreferencesProvider);
    } catch (_) {
      return null;
    }
  }

  SharedPreferences? _readPrefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } catch (_) {
      return null;
    }
  }

  String _scopedKey(
    String prefix, {
    SharedPreferences? prefs,
    String? restaurantId,
  }) {
    final rawUser = prefs?.getString(StorageKeys.userId)?.trim();
    final userId = (rawUser == null || rawUser.isEmpty) ? 'anon' : rawUser;
    final rawRestaurant = restaurantId?.trim();
    final effectiveRestaurant =
        (rawRestaurant == null || rawRestaurant.isEmpty)
        ? 'default'
        : rawRestaurant;
    return '$prefix${userId}_$effectiveRestaurant';
  }

  String _currentKey(String prefix, {SharedPreferences? prefs}) {
    final restaurantId = ref.read(selectedRestaurantIdProvider);
    return _scopedKey(prefix, prefs: prefs, restaurantId: restaurantId);
  }

  Future<void> setLowStockThreshold(int value) async {
    final clamped = value.clamp(
      GeneralMarketPrefs.minLowStockThreshold,
      GeneralMarketPrefs.maxLowStockThreshold,
    );
    state = state.copyWith(lowStockThreshold: clamped);
    final prefs = _readPrefs();
    await prefs?.setInt(
      _currentKey(StorageKeys.lowStockThresholdPrefix, prefs: prefs),
      clamped,
    );
  }

  Future<void> setCatalogViewMode(CatalogViewMode mode) async {
    state = state.copyWith(catalogViewMode: mode);
    final prefs = _readPrefs();
    await prefs?.setString(
      _currentKey(StorageKeys.catalogViewModePrefix, prefs: prefs),
      mode.name,
    );
  }

  Future<void> toggleCatalogViewMode() async {
    final next = state.catalogViewMode == CatalogViewMode.grid
        ? CatalogViewMode.list
        : CatalogViewMode.grid;
    await setCatalogViewMode(next);
  }

  Future<void> dismissDigestForToday([DateTime? now]) async {
    final dateKey = GeneralMarketPrefs.formatDateKey(now);
    state = state.copyWith(digestDismissedDate: dateKey);
    final prefs = _readPrefs();
    await prefs?.setString(
      _currentKey(StorageKeys.lowStockDigestDismissedPrefix, prefs: prefs),
      dateKey,
    );
  }

  Future<void> resetDigestDismissal() async {
    state = state.copyWith(clearDigestDismissedDate: true);
    final prefs = _readPrefs();
    await prefs?.remove(
      _currentKey(StorageKeys.lowStockDigestDismissedPrefix, prefs: prefs),
    );
  }
}

/// Provider for store-scoped General Market preferences.
final generalMarketPrefsProvider =
    NotifierProvider<GeneralMarketPrefsNotifier, GeneralMarketPrefs>(
      GeneralMarketPrefsNotifier.new,
    );
