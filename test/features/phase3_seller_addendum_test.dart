import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teybatseller/app/shell/main_shell.dart';
import 'package:teybatseller/core/config/constants.dart';
import 'package:teybatseller/core/i18n/i18n.dart';
import 'package:teybatseller/core/network/customer_orders_api.dart';
import 'package:teybatseller/core/network/menu_api.dart';
import 'package:teybatseller/core/network/orders_api.dart';
import 'package:teybatseller/core/network/user_api.dart';
import 'package:teybatseller/core/providers/providers.dart';
import 'package:teybatseller/core/services/polling_service.dart';
import 'package:teybatseller/core/services/session_lifecycle.dart';
import 'package:teybatseller/features/auth/application/auth_state.dart';
import 'package:teybatseller/features/coupons/application/coupons_notifier.dart';
import 'package:teybatseller/features/home/presentation/screens/home_screen.dart';
import 'package:teybatseller/features/menu/application/general_market_prefs.dart';
import 'package:teybatseller/features/menu/application/menu_notifier.dart';
import 'package:teybatseller/features/menu/data/datasources/menu_remote_data_source.dart';
import 'package:teybatseller/features/menu/data/models/menu_item_model.dart';
import 'package:teybatseller/features/menu/presentation/screens/menu_screen.dart';
import 'package:teybatseller/features/menu/presentation/widgets/compact_menu_grid_tile.dart';
import 'package:teybatseller/features/monthly_exports/application/monthly_exports_notifier.dart';
import 'package:teybatseller/features/monthly_exports/presentation/monthly_exports_screen.dart';
import 'package:teybatseller/features/notifications/application/notifications_notifier.dart';
import 'package:teybatseller/features/orders/application/orders_notifier.dart';
import 'package:teybatseller/features/orders/data/models/food_checkout_model.dart';
import 'package:teybatseller/features/orders/data/models/order_model.dart';
import 'package:teybatseller/features/orders/presentation/screens/create_order_screen.dart';
import 'package:teybatseller/features/orders/presentation/screens/order_details_screen.dart';
import 'package:teybatseller/features/orders/presentation/widgets/animated_order_card.dart';
import 'package:teybatseller/features/profile/application/user_profile_notifier.dart';
import 'package:teybatseller/features/profile/presentation/screens/profile_screen.dart';
import 'package:teybatseller/features/profile/presentation/widgets/store_type_selector.dart';
import 'package:teybatseller/features/restaurant/application/restaurant_state.dart';
import 'package:teybatseller/features/restaurant/data/models/restaurant_model.dart';

typedef _MockResponder =
    ResponseBody Function(
      RequestOptions options,
      Stream<Uint8List>? requestStream,
    );

class _MockDioAdapter implements HttpClientAdapter {
  _MockDioAdapter(this.handler);

  final _MockResponder handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options, requestStream);
  }
}

class _SpyAuthNotifier extends AuthNotifier {
  int logoutCalls = 0;

  @override
  AuthState build() => const AuthAuthenticated(phone: '+436601234567');

  @override
  Future<void> logout() async {
    logoutCalls++;
  }
}

class _SeededOrdersNotifier extends OrdersNotifier {
  _SeededOrdersNotifier(this._initialOrders);

  final List<OrderModel> _initialOrders;

  @override
  OrdersState build() => OrdersState(orders: _initialOrders);
}

class _SeededUserProfileNotifier extends UserProfileNotifier {
  _SeededUserProfileNotifier(this._profile);

  final UserProfile _profile;

  @override
  UserProfileState build() => UserProfileState(profile: _profile);
}

class _SeededRestaurantNotifier extends RestaurantNotifier {
  _SeededRestaurantNotifier(this._restaurant);

  final RestaurantModel _restaurant;

  @override
  RestaurantState build() => RestaurantLoaded(
    restaurants: [_restaurant],
    selectedRestaurant: _restaurant,
  );

  @override
  Future<void> fetchRestaurants() async {}

  @override
  Future<void> fetchRestaurantById(String id) async {}
}

class _SeededMenuNotifier extends MenuNotifier {
  _SeededMenuNotifier(this._initial);

  final MenuState _initial;

  @override
  MenuState build() => _initial;

  @override
  Future<void> refresh() async {}
}

class _SeededCouponsNotifier extends CouponsNotifier {
  @override
  CouponsState build() => const CouponsState();
}

class _NoopOrdersPollingNotifier extends OrdersPollingNotifier {
  @override
  PollingState build() => const PollingState(interval: Duration(seconds: 5));

  @override
  void start() {}

  @override
  void stop() {}
}

class _MutableRestaurantIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setId(String? next) => state = next;
}

final _mutableRestaurantIdProvider =
    NotifierProvider<_MutableRestaurantIdNotifier, String?>(
      _MutableRestaurantIdNotifier.new,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await TranslationService.instance.load(const Locale('en'));
  });

  setUp(() async {
    await SessionLifecycle.instance.end(() async {});
    SessionLifecycle.instance.accept(
      await SessionLifecycle.instance.beginLogin(),
    );
  });

  group('Phase 3 Seller Models & Validation', () {
    test('email validation normalizes case and supports long TLDs', () {
      expect(
        ValidationPatterns.normalizeEmail('  Seller.Owner+AT@Market.Shop '),
        'seller.owner+at@market.shop',
      );
      expect(
        ValidationPatterns.email.hasMatch('owner@taybgo.technology'),
        isTrue,
      );
      expect(ValidationPatterns.email.hasMatch('invalid@localhost'), isFalse);

      final missingEmailUser = UserProfile.fromJson({
        'id': 1,
        'phone': '+43660123456',
        'email': '   ',
      });
      expect(missingEmailUser.needsEmail, isTrue);

      final completeUser = UserProfile.fromJson({
        'id': 2,
        'phone': '+43660123457',
        'email': 'Owner@TaybGo.At',
        'needs_email': false,
      });
      expect(completeUser.email, 'owner@taybgo.at');
      expect(completeUser.needsEmail, isFalse);
    });

    test('RestaurantModel parses store_type and min_order_amount', () {
      final market = RestaurantModel.fromJson({
        'id': 12,
        'name': 'Vienna Biomarkt',
        'store_type': 'GENERAL_MARKET',
        'min_order_amount': '18.50',
        'status': 'ACTIVE',
      });
      expect(market.storeType, 'GENERAL_MARKET');
      expect(market.isGeneralMarket, isTrue);
      expect(market.minimumOrder, 18.50);
    });

    test('MenuItemModel tracks stock separately from manual availability', () {
      final outOfStockButEnabled = MenuItemModel.fromJson({
        'id': 55,
        'name': 'Organic Milk 1L',
        'price': '2.40',
        'category': 3,
        'is_available': true,
        'stock_quantity': 0,
        'is_out_of_stock': true,
        'effective_is_available': false,
      });
      expect(outOfStockButEnabled.isAvailable, isTrue);
      expect(outOfStockButEnabled.stockQuantity, 0);
      expect(outOfStockButEnabled.isOutOfStock, isTrue);
      expect(outOfStockButEnabled.effectiveAvailability, isFalse);
    });

    test('OrderModel parses PICKUP, attachments, change requests, and splits', () {
      final order = OrderModel.fromJson({
        'id': 91,
        'created_at': '2026-11-24T10:00:00Z',
        'order_type': 'FOOD',
        'fulfillment_type': 'PICKUP',
        'status': 'PENDING',
        'is_paid': false,
        'total_amount': '24.50',
        'seller_total_amount': '24.50',
        'gift_card_amount_applied': '10.00',
        'cash_amount_due': '14.50',
        'card_amount_due': '0.00',
        'has_pending_change_request': true,
        'pending_change_request': {
          'id': 'cr-123',
          'status': 'PENDING',
          'proposed_total': '22.00',
          'expires_at': '2099-01-01T12:00:00Z',
        },
        'attachments': [
          {
            'id': 'att-1',
            'original_filename': 'list.pdf',
            'mime_type': 'application/pdf',
            'size_bytes': 12400,
            'download_url': 'https://cdn.example.test/list.pdf?sig=1',
          },
          {
            'id': 'att-2',
            'original_filename': 'photo.jpg',
            'mime_type': 'image/jpeg',
            'size_bytes': 40200,
            'download_url': 'https://cdn.example.test/photo.jpg?sig=2',
          },
        ],
        'items': const <Map<String, dynamic>>[],
      });

      expect(order.isPickup, isTrue);
      expect(order.hasActiveChangeRequest, isTrue);
      expect(order.pendingChangeRequest?.id, 'cr-123');
      expect(order.attachments, hasLength(2));
      expect(order.attachments[0].isPdf, isTrue);
      expect(order.attachments[1].isImage, isTrue);
      expect(order.giftCardAmountApplied, 10.0);
      expect(order.cashAmountDue, 14.5);
    });
  });

  group('Phase 3 Seller API Contracts & Screens', () {
    test('OrdersApi.proposeOrderChangeRequest preserves rescue deal lines', () async {
      RequestOptions? captured;
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options, _) {
        if (options.method == 'POST' &&
            options.path == '/api/seller/orders/42/change-requests/') {
          captured = options;
          return ResponseBody.fromString(
            jsonEncode({
              'order': {
                'id': 42,
                'created_at': '2026-11-24T10:00:00Z',
                'status': 'PENDING',
                'has_pending_change_request': true,
                'items': const <Map<String, dynamic>>[],
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        if (options.method == 'GET' && options.path == '/api/seller/orders/42/') {
          return ResponseBody.fromString(
            jsonEncode({
              'id': 42,
              'created_at': '2026-11-24T10:00:00Z',
              'status': 'PENDING',
              'has_pending_change_request': true,
              'items': const <Map<String, dynamic>>[],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

      final api = OrdersApi(dio);
      final updated = await api.proposeOrderChangeRequest(
        '42',
        idempotencyKey: 'uuid-v4-key',
        reason: 'Item out of stock',
        items: const [
          CartItem(itemId: 7, quantity: 1),
          CartItem(
            itemId: 7,
            quantity: 2,
            rescueDealId: 99,
            expectedDealPrice: '4.50',
          ),
        ],
      );

      expect(updated.hasActiveChangeRequest, isTrue);
      expect(captured?.data['idempotency_key'], 'uuid-v4-key');
      expect(captured?.data['reason'], 'Item out of stock');
      expect(captured?.data['items'], [
        {'item_id': 7, 'quantity': 1},
        {
          'item_id': 7,
          'quantity': 2,
          'rescue_deal_id': 99,
          'expected_deal_price': '4.50',
        },
      ]);
    });

    test('MonthlyExportsNotifier fetches list and fresh signed download URL', () async {
      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options, _) {
        if (options.path == '/api/seller/exports/monthly/') {
          return ResponseBody.fromString(
            jsonEncode({
              'results': [
                {
                  'id': 9,
                  'restaurant': 12,
                  'restaurant_name': 'Vienna Biomarkt',
                  'restaurant_store_type': 'GENERAL_MARKET',
                  'year': 2026,
                  'month': 10,
                  'period_label': '10.2026',
                  'status': 'COMPLETED',
                  'row_count': 44,
                  'summary_json': {
                    'wert_total': '1890.50',
                    'delivery_order_count': 30,
                    'pickup_order_count': 14,
                  },
                  'download_url': 'https://cdn.example.test/old.pdf',
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        if (options.path == '/api/seller/exports/monthly/9/') {
          return ResponseBody.fromString(
            jsonEncode({
              'id': 9,
              'restaurant': 12,
              'restaurant_name': 'Vienna Biomarkt',
              'restaurant_store_type': 'GENERAL_MARKET',
              'year': 2026,
              'month': 10,
              'period_label': '10.2026',
              'status': 'COMPLETED',
              'row_count': 44,
              'download_url': 'https://cdn.example.test/fresh-signed.pdf?sig=abc',
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

      final container = ProviderContainer(
        overrides: [
          dioProvider.overrideWithValue(dio),
          selectedRestaurantIdProvider.overrideWithValue('12'),
        ],
      );
      addTearDown(container.dispose);

      await container.read(monthlyExportsProvider.notifier).loadExports();
      final state = container.read(monthlyExportsProvider);
      expect(state.exports, hasLength(1));
      expect(state.exports.first.periodLabel, '10.2026');
      expect(state.exports.first.isReady, isTrue);
      expect(state.exports.first.isGeneralMarket, isTrue);
      expect(state.exports.first.grossTotalEur, 1890.50);
      expect(state.exports.first.deliveryCount, 30);
      expect(state.exports.first.pickupCount, 14);

      final freshUrl = await container
          .read(monthlyExportsProvider.notifier)
          .fetchFreshDownloadUrl(state.exports.first);
      expect(freshUrl, 'https://cdn.example.test/fresh-signed.pdf?sig=abc');
    });

    testWidgets('MonthlyExportsScreen renders statements and hides download for FAILED', (tester) async {
      tester.view.physicalSize = const Size(390, 2000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dio = Dio();
      dio.httpClientAdapter = _MockDioAdapter((options, _) {
        if (options.path == '/api/seller/exports/monthly/') {
          return ResponseBody.fromString(
            jsonEncode({
              'results': [
                {
                  'id': 9,
                  'restaurant': 12,
                  'restaurant_name': 'Vienna Biomarkt',
                  'restaurant_store_type': 'GENERAL_MARKET',
                  'year': 2026,
                  'month': 10,
                  'period_label': '10.2026',
                  'status': 'COMPLETED',
                  'row_count': 44,
                  'summary_json': {
                    'wert_total': '1890.50',
                    'delivery_order_count': 30,
                    'pickup_order_count': 14,
                  },
                },
                {
                  'id': 10,
                  'restaurant': 12,
                  'restaurant_name': 'Vienna Biomarkt',
                  'restaurant_store_type': 'GENERAL_MARKET',
                  'year': 2026,
                  'month': 9,
                  'period_label': '09.2026',
                  'status': 'FAILED',
                  'row_count': 0,
                  'error_message': 'PDF render failed',
                  'summary_json': {},
                },
              ],
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            dioProvider.overrideWithValue(dio),
            selectedRestaurantIdProvider.overrideWithValue('12'),
          ],
          child: ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => const MaterialApp(home: MonthlyExportsScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('10.2026'), findsOneWidget);
      expect(find.text('09.2026'), findsOneWidget);
      expect(find.text('Vienna Biomarkt'), findsNWidgets(2));
      expect(find.text('€1890.50'), findsOneWidget);
      expect(find.text('PDF render failed'), findsOneWidget);
      expect(find.byKey(const ValueKey('download-monthly-pdf-9')), findsOneWidget);
      expect(find.byKey(const ValueKey('download-monthly-pdf-10')), findsNothing);
    });

    testWidgets(
      'OrderDetailsScreen shows IN-STORE PICKUP, pending change lock, attachments, and split payment',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final order = OrderModel.fromJson({
          'id': 91,
          'created_at': '2026-11-24T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'PENDING',
          'is_paid': false,
          'subtotal_amount': '24.50',
          'total_amount': '24.50',
          'seller_total_amount': '24.50',
          'gift_card_amount_applied': '10.00',
          'cash_amount_due': '14.50',
          'has_pending_change_request': true,
          'pending_change_request': {
            'id': 'cr-123',
            'status': 'PENDING',
            'proposed_total': '22.00',
          },
          'allowed_actions': [
            {'value': 'ACCEPTED', 'label': 'Accept'},
          ],
          'attachments': [
            {
              'id': 'att-1',
              'original_filename': 'prescription.pdf',
              'mime_type': 'application/pdf',
              'size_bytes': 12400,
              'download_url': 'https://cdn.example.test/list.pdf?sig=1',
            },
          ],
          'items': [
            {
              'id': 1,
              'item': 10,
              'item_name': 'Olive Oil',
              'quantity': 1,
              'unit_price_snapshot': '24.50',
            },
          ],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              orderByIdProvider('91').overrideWithValue(order),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) =>
                  const MaterialApp(home: OrderDetailsScreen(orderId: '91')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('orders.inStorePickup'.tr), findsOneWidget);
        expect(
          find.text('orders.awaitingCustomerApproval'.tr),
          findsNWidgets(2),
        );
        expect(find.text('prescription.pdf'), findsOneWidget);
        expect(find.text('-€10.00'), findsOneWidget);
        expect(find.text('€14.50'), findsOneWidget);
        expect(find.text('orders.deliverTo'.tr), findsNothing);
      },
    );

    test(
      'OrdersState keeps PICKUP RESTAURANT_DELIVERED active and moveToNextStatus sends COMPLETED',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final pickupReadyJson = {
          'id': 92,
          'created_at': '2026-11-29T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'RESTAURANT_DELIVERED',
          'is_paid': false,
          'subtotal_amount': '18.00',
          'total_amount': '18.00',
          'seller_total_amount': '18.00',
          'restaurant': {'id': 12, 'name': 'Vienna Biomarkt'},
          'allowed_actions': [
            {'value': 'COMPLETED', 'label': 'Complete pickup'},
          ],
          'items': const <Map<String, dynamic>>[],
        };
        final pickupReady = OrderModel.fromJson(pickupReadyJson);
        final deliveryReady = OrderModel.fromJson({
          ...pickupReadyJson,
          'id': 93,
          'fulfillment_type': 'DELIVERY',
          'allowed_actions': const <Map<String, dynamic>>[],
        });

        final ordersState = OrdersState(orders: [pickupReady, deliveryReady]);
        expect(ordersState.activeOrders.map((o) => o.id), contains('92'));
        expect(ordersState.currentOrders.map((o) => o.id), contains('92'));
        expect(
          ordersState.completedOrders.map((o) => o.id),
          isNot(contains('92')),
        );
        expect(ordersState.completedOrders.map((o) => o.id), contains('93'));

        String? capturedStatus;
        var currentStatus = 'RESTAURANT_DELIVERED';
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.method == 'GET' &&
              options.path == ApiEndpoints.sellerOrders) {
            return ResponseBody.fromString(
              jsonEncode({
                'count': 1,
                'next': null,
                'previous': null,
                'results': [
                  {...pickupReadyJson, 'status': currentStatus},
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'POST' &&
              options.path == ApiEndpoints.sellerOrderStatus('92')) {
            capturedStatus = (options.data as Map)['status'] as String?;
            currentStatus = capturedStatus ?? currentStatus;
            return ResponseBody.fromString(
              jsonEncode({
                ...pickupReadyJson,
                'status': currentStatus,
                'allowed_actions': const <Map<String, dynamic>>[],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'GET' &&
              options.path == ApiEndpoints.sellerOrder('92')) {
            return ResponseBody.fromString(
              jsonEncode({
                ...pickupReadyJson,
                'status': currentStatus,
                'allowed_actions': const <Map<String, dynamic>>[],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(dio),
            sharedPreferencesProvider.overrideWithValue(prefs),
            selectedRestaurantIdProvider.overrideWithValue('12'),
          ],
        );
        addTearDown(container.dispose);

        container.read(ordersProvider);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final loaded = container.read(ordersProvider).orders;
        expect(loaded.map((o) => o.id), ['92']);

        final primaryAction = container
            .read(ordersProvider.notifier)
            .getPrimaryAllowedAction(loaded.single);
        expect(primaryAction?.normalizedValue, 'COMPLETED');

        final ok = await container
            .read(ordersProvider.notifier)
            .moveToNextStatus('92');
        expect(ok, isTrue);
        expect(capturedStatus, 'COMPLETED');
        expect(
          container.read(ordersProvider).orders.single.status,
          OrderStatusEnum.delivered,
        );
      },
    );

    testWidgets(
      'OrderDetailsScreen shows Complete Pickup for PICKUP RESTAURANT_DELIVERED and dispatches COMPLETED',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pickupReadyJson = {
          'id': 94,
          'created_at': '2026-11-29T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'RESTAURANT_DELIVERED',
          'is_paid': false,
          'subtotal_amount': '18.00',
          'total_amount': '18.00',
          'seller_total_amount': '18.00',
          'restaurant': {'id': 12, 'name': 'Vienna Biomarkt'},
          'allowed_actions': [
            {'value': 'COMPLETED', 'label': 'Complete pickup'},
          ],
          'items': const <Map<String, dynamic>>[],
        };

        String? capturedStatus;
        var currentStatus = 'RESTAURANT_DELIVERED';
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.method == 'GET' &&
              options.path == ApiEndpoints.sellerOrders) {
            return ResponseBody.fromString(
              jsonEncode({
                'count': 1,
                'next': null,
                'previous': null,
                'results': [
                  {...pickupReadyJson, 'status': currentStatus},
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'POST' &&
              options.path == ApiEndpoints.sellerOrderStatus('94')) {
            capturedStatus = (options.data as Map)['status'] as String?;
            currentStatus = capturedStatus ?? currentStatus;
            return ResponseBody.fromString(
              jsonEncode({
                ...pickupReadyJson,
                'status': currentStatus,
                'allowed_actions': const <Map<String, dynamic>>[],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.method == 'GET' &&
              options.path == ApiEndpoints.sellerOrder('94')) {
            return ResponseBody.fromString(
              jsonEncode({
                ...pickupReadyJson,
                'status': currentStatus,
                'allowed_actions': const <Map<String, dynamic>>[],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dioProvider.overrideWithValue(dio),
              sharedPreferencesProvider.overrideWithValue(prefs),
              selectedRestaurantIdProvider.overrideWithValue('12'),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) =>
                  const MaterialApp(home: OrderDetailsScreen(orderId: '94')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('orders.completePickup'.tr), findsOneWidget);
        await tester.ensureVisible(find.text('orders.completePickup'.tr));
        await tester.tap(find.text('orders.completePickup'.tr));
        await tester.pumpAndSettle();

        // Confirmation dialog should show pickup completion label rather than Delivered.
        expect(find.text('orders.updateStatus'.tr), findsOneWidget);
        expect(find.text('orders.completePickup'.tr), findsWidgets);

        await tester.tap(find.text('orders.update'.tr));
        await tester.pumpAndSettle();

        expect(capturedStatus, 'COMPLETED');
      },
    );

    testWidgets(
      'AnimatedOrderCard shows Complete Pickup button for PICKUP RESTAURANT_DELIVERED',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pickupReady = OrderModel.fromJson({
          'id': 95,
          'created_at': '2026-11-29T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'RESTAURANT_DELIVERED',
          'is_paid': false,
          'subtotal_amount': '18.00',
          'total_amount': '18.00',
          'seller_total_amount': '18.00',
          'allowed_actions': [
            {'value': 'COMPLETED', 'label': 'Complete pickup'},
          ],
          'items': const <Map<String, dynamic>>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              ordersProvider.overrideWith(
                () => _SeededOrdersNotifier([pickupReady]),
              ),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: AnimatedOrderCard(order: pickupReady, onTap: () {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('orders.completePickup'.tr), findsOneWidget);
      },
    );

    testWidgets(
      'MandatoryEmailGateOverlay stays scrollable with keyboard open and allows Log Out',
      (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final spyAuth = _SpyAuthNotifier();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authProvider.overrideWith(() => spyAuth)],
            child: ScreenUtilInit(
              designSize: const Size(320, 480),
              builder: (_, _) => MaterialApp(
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(320, 480),
                    viewInsets: EdgeInsets.only(bottom: 220),
                  ),
                  child: const MandatoryEmailGateOverlay(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final logoutButton = find.byKey(const Key('seller-email-gate-logout'));
        expect(logoutButton, findsOneWidget);
        await tester.ensureVisible(logoutButton);
        await tester.tap(logoutButton);
        await tester.pumpAndSettle();

        expect(spyAuth.logoutCalls, 1);
      },
    );

    test(
      'MonthlyExportsNotifier rebuilds across selectedRestaurantId transitions without LateInitializationError',
      () async {
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/seller/exports/monthly/') {
            return ResponseBody.fromString(
              jsonEncode({
                'results': [
                  {
                    'id': 11,
                    'restaurant': 12,
                    'restaurant_name': 'Vienna Biomarkt',
                    'restaurant_store_type': 'GENERAL_MARKET',
                    'year': 2026,
                    'month': 10,
                    'period_label': '10.2026',
                    'status': 'COMPLETED',
                    'row_count': 4,
                    'summary_json': {'wert_total': '120.00'},
                  },
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(dio),
            selectedRestaurantIdProvider.overrideWith(
              (ref) => ref.watch(_mutableRestaurantIdProvider),
            ),
          ],
        );
        addTearDown(container.dispose);

        container.read(monthlyExportsProvider);
        container.read(_mutableRestaurantIdProvider.notifier).setId('12');
        container.read(monthlyExportsProvider);
        container.read(_mutableRestaurantIdProvider.notifier).setId(null);
        container.read(monthlyExportsProvider);
        container.read(_mutableRestaurantIdProvider.notifier).setId('12');

        await container.read(monthlyExportsProvider.notifier).loadExports();
        expect(container.read(monthlyExportsProvider).exports, hasLength(1));
      },
    );

    testWidgets(
      'ProfileScreen renders store type and minimum order badges for selected store',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final userProfile = UserProfile.fromJson({
          'id': 2,
          'phone': '+43660123457',
          'email': 'owner@taybgo.at',
          'needs_email': false,
        });
        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
          minimumOrder: 15.0,
          deliveryEnabled: true,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              userProfileProvider.overrideWith(
                () => _SeededUserProfileNotifier(userProfile),
              ),
              sellerProfileProvider.overrideWith((ref) async => null),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              menuProvider.overrideWith(() => _SeededMenuNotifier(MenuState())),
              ordersProvider.overrideWith(() => _SeededOrdersNotifier(const [])),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: ProfileScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('store.typeGeneralMarket'.tr), findsOneWidget);
        expect(
          'store.typeGeneralMarket'.tr.toLowerCase(),
          isNot(contains('supermarket')),
        );
        expect(
          find.text('${'coupons.minOrderPrice'.tr}: €15.00'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('profile-store-settings-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('profile-monthly-reports-card')),
          findsOneWidget,
        );
        expect(find.text('navigation.catalog'.tr), findsNothing);
        expect(find.text('profile.registrationDocumentMissing'.tr), findsNothing);
        expect(find.text('onboarding.documentTitle'.tr), findsNothing);
      },
    );

    test('MenuState stock filtering and counts separate stock buckets', () {
      const items = [
        MenuItemModel(
          id: '1',
          name: 'Empty Item',
          price: 4.5,
          categoryId: 'cat1',
          stockQuantity: 0,
          isOutOfStock: true,
        ),
        MenuItemModel(
          id: '2',
          name: 'Low Stock Item',
          price: 8.0,
          categoryId: 'cat1',
          stockQuantity: 3,
        ),
        MenuItemModel(
          id: '3',
          name: 'Well Stocked Item',
          price: 12.0,
          categoryId: 'cat1',
          stockQuantity: 20,
        ),
        MenuItemModel(
          id: '4',
          name: 'Unlimited Bag',
          price: 0.5,
          categoryId: 'cat1',
          stockQuantity: null,
        ),
      ];

      final base = MenuState(items: items);
      expect(base.outOfStockCount, 1);
      expect(base.lowStockCount, 1);
      expect(base.inStockCount, 1);
      expect(base.untrackedCount, 1);
      expect(base.trackedCount, 3);
      expect(base.filteredItems, hasLength(4));

      expect(
        base.copyWith(stockFilter: MenuStockFilter.outOfStock).filteredItems.map((i) => i.id),
        ['1'],
      );
      expect(
        base.copyWith(stockFilter: MenuStockFilter.lowStock).filteredItems.map((i) => i.id),
        ['2'],
      );
      expect(
        base.copyWith(stockFilter: MenuStockFilter.inStock).filteredItems.map((i) => i.id),
        ['3'],
      );
      expect(
        base.copyWith(stockFilter: MenuStockFilter.untracked).filteredItems.map((i) => i.id),
        ['4'],
      );
    });

    testWidgets(
      'StoreTypeSelector switches between RESTAURANT and GENERAL_MARKET',
      (tester) async {
        String selected = 'RESTAURANT';
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) => StoreTypeSelector(
                    value: selected,
                    isDark: false,
                    onChanged: (next) => setState(() => selected = next),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(selected, 'RESTAURANT');
        await tester.tap(find.byKey(const ValueKey('store-type-card-GENERAL_MARKET')));
        await tester.pumpAndSettle();
        expect(selected, 'GENERAL_MARKET');

        await tester.tap(find.byKey(const ValueKey('store-type-card-RESTAURANT')));
        await tester.pumpAndSettle();
        expect(selected, 'RESTAURANT');
      },
    );

    testWidgets(
      'AnimatedOrderCard shows pickup, attachments count, and pending approval pills',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final order = OrderModel.fromJson({
          'id': 99,
          'created_at': '2026-11-30T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'PENDING',
          'is_paid': false,
          'subtotal_amount': '22.00',
          'total_amount': '22.00',
          'seller_total_amount': '22.00',
          'has_pending_change_request': true,
          'attachments': [
            {'id': 'a1', 'original_filename': 'list.jpg', 'mime_type': 'image/jpeg'},
            {'id': 'a2', 'original_filename': 'rx.pdf', 'mime_type': 'application/pdf'},
          ],
          'items': const <Map<String, dynamic>>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              ordersProvider.overrideWith(() => _SeededOrdersNotifier([order])),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: AnimatedOrderCard(order: order, onTap: () {}),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(find.text('orders.inStorePickup'.tr), findsOneWidget);
        expect(
          find.text('orders.attachmentsCount'.trParams({'count': '2'})),
          findsOneWidget,
        );
        expect(find.text('orders.changeRequestPendingShort'.tr), findsOneWidget);
      },
    );

    testWidgets(
      'MenuScreen renders decluttered category picker, inventory health KPI filter, and daily stock digest',
      (tester) async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-menu'});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
        );
        final menu = MenuState(
          items: [
            MenuItemModel(
              id: '1',
              name: 'Organic Milk',
              price: 2.5,
              categoryId: 'c1',
              stockQuantity: 0,
              isOutOfStock: true,
            ),
            MenuItemModel(
              id: '2',
              name: 'Olive Oil',
              price: 9.0,
              categoryId: 'c1',
              stockQuantity: 3,
            ),
            MenuItemModel(
              id: '3',
              name: 'Tote Bag',
              price: 1.0,
              categoryId: 'c1',
              stockQuantity: null,
            ),
          ],
          categories: [CategoryModel(id: 'c1', name: 'Groceries')],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              menuProvider.overrideWith(() => _SeededMenuNotifier(menu)),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: MenuScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('menu-search-input')), findsOneWidget);
        expect(find.text('menu.catalogTitle'.tr), findsOneWidget);
        expect(
          find.byKey(const ValueKey('catalog-category-picker')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('catalog-inventory-health-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('catalog-threshold-button')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('catalog-kpi-all')), findsOneWidget);
        expect(find.byKey(const ValueKey('catalog-kpi-out')), findsOneWidget);
        expect(find.byKey(const ValueKey('catalog-kpi-low')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('catalog-kpi-unlimited')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('low-stock-digest-banner')),
          findsOneWidget,
        );

        // Tap Out-of-Stock KPI tile to filter
        await tester.tap(find.byKey(const ValueKey('catalog-kpi-out')));
        await tester.pumpAndSettle();
        expect(find.text('Organic Milk'), findsOneWidget);
        expect(find.text('Olive Oil'), findsNothing);
        expect(find.text('Tote Bag'), findsNothing);

        // Dismiss daily stock digest
        await tester.tap(find.byKey(const ValueKey('low-stock-digest-dismiss')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('low-stock-digest-banner')),
          findsNothing,
        );
      },
    );

    test(
      'MenuRemoteDataSource auto-paginates items across pages and deduplicates by id',
      () async {
        final pagesRequested = <int>[];
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/seller/items/') {
            final page = (options.queryParameters['page'] as num?)?.toInt() ?? 1;
            pagesRequested.add(page);
            if (page == 1) {
              return ResponseBody.fromString(
                jsonEncode({
                  'count': 3,
                  'next': 'https://api.example.test/api/seller/items/?page=2',
                  'previous': null,
                  'results': [
                    {'id': 1, 'name': 'Item 1', 'price': '2.00', 'category': 5},
                    {'id': 2, 'name': 'Item 2', 'price': '3.00', 'category': 5},
                  ],
                }),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString(
              jsonEncode({
                'count': 3,
                'next': null,
                'previous': 'https://api.example.test/api/seller/items/?page=1',
                'results': [
                  {'id': 2, 'name': 'Item 2', 'price': '3.00', 'category': 5},
                  {'id': 3, 'name': 'Item 3', 'price': '4.00', 'category': 5},
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        final dataSource = MenuRemoteDataSource(MenuApi(dio));
        final items = await dataSource.getMenuItems('12');

        expect(pagesRequested, [1, 2]);
        expect(items.map((i) => i.id), ['1', '2', '3']);
      },
    );

    test(
      'MenuNotifier.bulkAdjustStock updates selected items and preserves failed selections',
      () async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-1'});
        final prefs = await SharedPreferences.getInstance();
        final patchPayloads = <String, dynamic>{};
        var failItem2 = false;

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/seller/categories/') {
            return ResponseBody.fromString(
              jsonEncode({
                'count': 1,
                'results': [
                  {'id': 5, 'name': 'Pantry'},
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/items/' && options.method == 'GET') {
            return ResponseBody.fromString(
              jsonEncode({
                'count': 2,
                'results': [
                  {
                    'id': 1,
                    'name': 'Olive Oil',
                    'price': '9.50',
                    'category': 5,
                    'is_available': true,
                    'stock_quantity': 4,
                  },
                  {
                    'id': 2,
                    'name': 'Tahini',
                    'price': '6.00',
                    'category': 5,
                    'is_available': true,
                    'stock_quantity': 0,
                    'is_out_of_stock': true,
                  },
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/items/1/' &&
              options.method == 'PATCH') {
            patchPayloads['1'] = options.data['stock_quantity'];
            return ResponseBody.fromString(
              jsonEncode({
                'id': 1,
                'name': 'Olive Oil',
                'price': '9.50',
                'category': 5,
                'is_available': true,
                'stock_quantity': options.data['stock_quantity'],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/items/2/' &&
              options.method == 'PATCH') {
            if (failItem2) {
              return ResponseBody.fromString(
                jsonEncode({'detail': 'Temporary failure'}),
                500,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            patchPayloads['2'] = options.data['stock_quantity'];
            return ResponseBody.fromString(
              jsonEncode({
                'id': 2,
                'name': 'Tahini',
                'price': '6.00',
                'category': 5,
                'is_available': true,
                'stock_quantity': options.data['stock_quantity'],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
        );
        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(dio),
            sharedPreferencesProvider.overrideWithValue(prefs),
            restaurantProvider.overrideWith(
              () => _SeededRestaurantNotifier(market),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(menuProvider.notifier).refresh();
        expect(container.read(menuProvider).items, hasLength(2));

        container.read(menuProvider.notifier).enterBulkMode();
        container.read(menuProvider.notifier).selectAllFiltered();
        expect(container.read(menuProvider).selectedCount, 2);

        final addRes = await container
            .read(menuProvider.notifier)
            .bulkAdjustStock(action: BulkStockAction.addDelta, value: 10);
        expect(addRes.succeeded, 2);
        expect(addRes.failed, 0);
        expect(patchPayloads, {'1': 14, '2': 10});
        expect(container.read(menuProvider).isBulkMode, isFalse);

        // Partial failure leaves only failed id selected for retry
        failItem2 = true;
        container.read(menuProvider.notifier).enterBulkMode();
        container.read(menuProvider.notifier).selectAllFiltered();
        final partialRes = await container
            .read(menuProvider.notifier)
            .bulkAdjustStock(action: BulkStockAction.setUnlimited);
        expect(partialRes.succeeded, 1);
        expect(partialRes.failed, 1);
        expect(partialRes.failedItemIds, ['2']);
        expect(patchPayloads['1'], isNull);
        expect(container.read(menuProvider).isBulkMode, isTrue);
        expect(container.read(menuProvider).selectedItemIds, {'2'});
      },
    );

    test(
      'GeneralMarketPrefsNotifier persists threshold/viewMode/digest per store & updates MenuState',
      () async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'seller-9'});
        final prefs = await SharedPreferences.getInstance();
        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
        );
        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/seller/categories/') {
            return ResponseBody.fromString(
              jsonEncode({'count': 0, 'results': const <Map<String, dynamic>>[]}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/items/') {
            return ResponseBody.fromString(
              jsonEncode({
                'count': 1,
                'results': [
                  {
                    'id': 8,
                    'name': 'Sparkling Water',
                    'price': '1.80',
                    'category': 1,
                    'is_available': true,
                    'stock_quantity': 8,
                  },
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(dio),
            sharedPreferencesProvider.overrideWithValue(prefs),
            restaurantProvider.overrideWith(
              () => _SeededRestaurantNotifier(market),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(menuProvider.notifier).refresh();
        expect(container.read(menuProvider).lowStockThreshold, 5);
        expect(container.read(menuProvider).lowStockCount, 0);

        await container
            .read(generalMarketPrefsProvider.notifier)
            .setLowStockThreshold(10);
        await container
            .read(generalMarketPrefsProvider.notifier)
            .setCatalogViewMode(CatalogViewMode.grid);
        await container
            .read(generalMarketPrefsProvider.notifier)
            .dismissDigestForToday(DateTime(2026, 11, 30));

        expect(container.read(menuProvider).lowStockThreshold, 10);
        expect(container.read(menuProvider).lowStockCount, 1);
        expect(
          container.read(generalMarketPrefsProvider).catalogViewMode,
          CatalogViewMode.grid,
        );
        expect(
          container
              .read(generalMarketPrefsProvider)
              .isDigestDismissedToday(DateTime(2026, 11, 30)),
          isTrue,
        );
      },
    );

    testWidgets(
      'MenuScreen toggles compact 2-column grid and enters Bulk Restock mode cleanly',
      (tester) async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-grid'});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
        );
        final menu = MenuState(
          items: [
            MenuItemModel(
              id: '1',
              name: 'Organic Milk',
              price: 2.5,
              categoryId: 'c1',
              stockQuantity: 0,
              isOutOfStock: true,
            ),
            MenuItemModel(
              id: '2',
              name: 'Olive Oil',
              price: 9.0,
              categoryId: 'c1',
              stockQuantity: 3,
            ),
          ],
          categories: [CategoryModel(id: 'c1', name: 'Groceries')],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              menuProvider.overrideWith(() => _SeededMenuNotifier(menu)),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: MenuScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('menu-items-grid')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('catalog-view-mode-toggle')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('menu-items-grid')), findsOneWidget);
        expect(find.byType(CompactMenuGridTile), findsNWidgets(2));

        // Enter Bulk Restock mode and verify sticky bar + Select All
        await tester.tap(find.byKey(const ValueKey('menu-bulk-mode-toggle')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('bulk-restock-bar')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('menu-bulk-select-all')));
        await tester.pumpAndSettle();
        expect(
          find.text('menu.bulkSelectedCount'.trParams({'count': '2'})),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'HomeScreen keeps focus on orders without Inventory Health or Digest Banner',
      (tester) async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-home'});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
          minimumOrder: 12.0,
        );
        final menu = MenuState(
          items: [
            MenuItemModel(
              id: '1',
              name: 'Out Item',
              price: 3.0,
              categoryId: 'c1',
              stockQuantity: 0,
              isOutOfStock: true,
            ),
          ],
        );
        final sampleOrder = OrderModel.fromJson({
          'id': 501,
          'created_at': '2026-11-30T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'PENDING',
          'subtotal_amount': '10.00',
          'total_amount': '10.00',
          'items': const <Map<String, dynamic>>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              menuProvider.overrideWith(() => _SeededMenuNotifier(menu)),
              ordersProvider.overrideWith(
                () => _SeededOrdersNotifier([sampleOrder]),
              ),
              ordersPollingProvider.overrideWith(_NoopOrdersPollingNotifier.new),
              unreadNotificationsCountProvider.overrideWithValue(0),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: HomeScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text('store.typeGeneralMarket'.tr), findsOneWidget);
        expect(find.text('${'orders.filterPickup'.tr} (1)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('low-stock-digest-banner')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('catalog-inventory-health-card')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('home-threshold-button')),
          findsNothing,
        );

        // Dispose HomeScreen cleanly so its 1s countdown timer is cancelled before teardown
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'OrderDetailsScreen renders Counter Pickup Handoff strip and dispatches COMPLETED via Handed Over CTA',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        String? capturedStatus;
        final readyPickup = {
          'id': 96,
          'created_at': '2026-11-30T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'RESTAURANT_DELIVERED',
          'is_paid': true,
          'subtotal_amount': '19.00',
          'total_amount': '19.00',
          'seller_total_amount': '19.00',
          'cash_amount_due': '0.00',
          'allowed_actions': [
            {'value': 'COMPLETED', 'label': 'Complete pickup'},
          ],
          'items': [
            {
              'id': 1,
              'item': 10,
              'item_name': 'Olive Oil',
              'quantity': 1,
              'unit_price_snapshot': '19.00',
            },
          ],
        };

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/seller/orders/96/') {
            return ResponseBody.fromString(
              jsonEncode(readyPickup),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/orders/96/status/') {
            capturedStatus = options.data['status']?.toString();
            return ResponseBody.fromString(
              jsonEncode({
                ...readyPickup,
                'status': 'COMPLETED',
                'allowed_actions': const [],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dioProvider.overrideWithValue(dio),
              sharedPreferencesProvider.overrideWithValue(prefs),
              selectedRestaurantIdProvider.overrideWithValue('12'),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) =>
                  const MaterialApp(home: OrderDetailsScreen(orderId: '96')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('pickup-handoff-strip')),
          findsOneWidget,
        );
        expect(find.text('orders.pickupReadyTitle'.tr), findsOneWidget);
        expect(find.text('orders.pickupHandedOverCta'.tr), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('pickup-handoff-cta')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('orders.update'.tr));
        await tester.pumpAndSettle();

        expect(capturedStatus, 'COMPLETED');
      },
    );

    test(
      'MenuNotifier.stepItemStock updates optimistically, coalesces rapid taps into one PATCH, and rolls back on failure',
      () async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-step'});
        final prefs = await SharedPreferences.getInstance();
        var patchCount = 0;
        dynamic lastPatchedQty;
        var shouldFailPatch = false;

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/seller/categories/') {
            return ResponseBody.fromString(
              jsonEncode({'count': 0, 'results': const <Map<String, dynamic>>[]}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/items/' && options.method == 'GET') {
            return ResponseBody.fromString(
              jsonEncode({
                'count': 1,
                'results': [
                  {
                    'id': 1,
                    'name': 'Olive Oil',
                    'price': '9.50',
                    'category': 5,
                    'is_available': true,
                    'stock_quantity': 4,
                  },
                ],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/items/1/' &&
              options.method == 'PATCH') {
            patchCount++;
            lastPatchedQty = options.data['stock_quantity'];
            if (shouldFailPatch) {
              return ResponseBody.fromString(
                jsonEncode({'detail': 'Sync failed'}),
                500,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString(
              jsonEncode({
                'id': 1,
                'name': 'Olive Oil',
                'price': '9.50',
                'category': 5,
                'is_available': true,
                'stock_quantity': options.data['stock_quantity'],
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
        );
        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(dio),
            sharedPreferencesProvider.overrideWithValue(prefs),
            restaurantProvider.overrideWith(
              () => _SeededRestaurantNotifier(market),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(menuProvider.notifier).refresh();
        expect(container.read(menuProvider).items.single.stockQuantity, 4);

        final notifier = container.read(menuProvider.notifier);
        notifier.stepItemStock('1', 1);
        notifier.stepItemStock('1', 1);
        notifier.stepItemStock('1', 1);
        notifier.stepItemStock('1', 1);

        expect(container.read(menuProvider).items.single.stockQuantity, 8);
        expect(patchCount, 0);

        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(patchCount, 1);
        expect(lastPatchedQty, 8);
        expect(container.read(menuProvider).items.single.stockQuantity, 8);

        shouldFailPatch = true;
        notifier.stepItemStock('1', 1);
        expect(container.read(menuProvider).items.single.stockQuantity, 9);

        await Future<void>.delayed(const Duration(milliseconds: 450));
        expect(container.read(menuProvider).items.single.stockQuantity, 8);
        expect(container.read(menuProvider).stockSyncError, isNotNull);
      },
    );

    test(
      'CustomerOrdersApi.createFoodOrder routes PICKUP to /api/seller/checkout/food/ without /api/addresses/',
      () async {
        final pathsCalled = <String>[];
        Map<String, dynamic>? capturedPayload;

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          pathsCalled.add(options.path);
          if (options.path == '/api/seller/checkout/food/') {
            capturedPayload = Map<String, dynamic>.from(options.data as Map);
            return ResponseBody.fromString(
              jsonEncode({
                'id': 777,
                'created_at': '2026-11-30T12:00:00Z',
                'order_type': 'FOOD',
                'fulfillment_type': 'PICKUP',
                'status': 'PENDING',
                'is_manual': true,
                'is_paid': false,
                'subtotal_amount': '10.00',
                'delivery_fee': '0.00',
                'total_amount': '10.00',
                'seller_total_amount': '10.00',
                'items': const <Map<String, dynamic>>[],
              }),
              201,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        final order = await CustomerOrdersApi(dio).createFoodOrder(
          const FoodCheckoutRequest(
            restaurantId: 12,
            fulfillmentType: 'PICKUP',
            subtotalAmount: '10.00',
            deliveryFee: '0.00',
            totalAmount: '10.00',
            customerName: 'Walk-in',
            customerPhoneNumber: '+43660111222',
            items: [CartItem(itemId: 5, quantity: 1)],
          ),
        );

        expect(pathsCalled, ['/api/seller/checkout/food/']);
        expect(capturedPayload?['fulfillment_type'], 'PICKUP');
        expect(capturedPayload?['tip'], '0.00');
        expect(order.id, '777');
        expect(order.isPickup, isTrue);
      },
    );

    testWidgets(
      'CreateOrderScreen supports PICKUP mode and allows below-minimum orders with warning confirmation',
      (tester) async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-co'});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        Map<String, dynamic>? capturedPreview;
        Map<String, dynamic>? capturedCheckout;

        final dio = Dio();
        dio.httpClientAdapter = _MockDioAdapter((options, _) {
          if (options.path == '/api/customer/orders/') {
            return ResponseBody.fromString(
              jsonEncode({'count': 0, 'results': const <Map<String, dynamic>>[]}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/preview/food/') {
            capturedPreview = Map<String, dynamic>.from(options.data as Map);
            return ResponseBody.fromString(
              jsonEncode({
                'calculated_distance': '0.000',
                'calculated_time': 0,
                'subtotal_amount': '10.00',
                'discount_amount': '0.00',
                'delivery_fee': '0.00',
                'total_amount': '10.00',
              }),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == '/api/seller/checkout/food/') {
            capturedCheckout = Map<String, dynamic>.from(options.data as Map);
            return ResponseBody.fromString(
              jsonEncode({
                'id': 888,
                'created_at': '2026-11-30T12:00:00Z',
                'order_type': 'FOOD',
                'fulfillment_type': 'PICKUP',
                'status': 'PENDING',
                'is_manual': true,
                'is_paid': false,
                'subtotal_amount': '10.00',
                'delivery_fee': '0.00',
                'total_amount': '10.00',
                'seller_total_amount': '10.00',
                'items': const <Map<String, dynamic>>[],
              }),
              201,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          if (options.path == ApiEndpoints.sellerOrders) {
            return ResponseBody.fromString(
              jsonEncode({'count': 0, 'results': const <Map<String, dynamic>>[]}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          }
          return ResponseBody.fromString('{}', 404);
        });

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
          minimumOrder: 20.0,
          lat: 48.2082,
          lng: 16.3738,
        );
        final menu = MenuState(
          items: const [
            MenuItemModel(
              id: '5',
              name: 'Organic Milk',
              price: 10.0,
              categoryId: 'c1',
              stockQuantity: 12,
            ),
          ],
          categories: const [CategoryModel(id: 'c1', name: 'Dairy')],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dioProvider.overrideWithValue(dio),
              sharedPreferencesProvider.overrideWithValue(prefs),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              menuProvider.overrideWith(() => _SeededMenuNotifier(menu)),
              couponsProvider.overrideWith(_SeededCouponsNotifier.new),
              ordersProvider.overrideWith(() => _SeededOrdersNotifier(const [])),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: CreateOrderScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Switch to In-Store Pickup
        await tester.tap(find.byKey(const ValueKey('fulfillment-option-PICKUP')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('pickup-store-info-card')),
          findsOneWidget,
        );
        expect(find.text('address.enterManually'.tr), findsNothing);

        // Fill customer details
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Max Mustermann');
        await tester.enterText(fields.at(1), '6601234567');
        await tester.pump();

        // Add €10.00 item (below €20.00 store minimum)
        await tester.tap(find.text('orders.addItem'.tr).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Organic Milk'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.text(
            'createOrder.addToOrderWithPrice'.tr.replaceAll(
              '{price}',
              '€10.00',
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(capturedPreview?['fulfillment_type'], 'PICKUP');
        expect(
          find.byKey(const ValueKey('below-minimum-order-warning')),
          findsOneWidget,
        );

        // Tap Create Order -> confirm below-minimum warning dialog -> creates PICKUP order
        final submitButton = find.widgetWithText(
          ElevatedButton,
          'orders.createOrder'.tr,
        );
        await tester.ensureVisible(submitButton);
        await tester.tap(submitButton);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('below-minimum-confirm-dialog')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('below-minimum-continue-button')),
        );
        await tester.pumpAndSettle();

        expect(capturedCheckout?['fulfillment_type'], 'PICKUP');
        expect(capturedCheckout?['customer_name'], 'Max Mustermann');
      },
    );

    testWidgets(
      'OrderDetailsScreen reflects order type and declares full vs partial gift card usage',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fullGiftPickup = OrderModel.fromJson({
          'id': 201,
          'created_at': '2026-11-30T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'ACCEPTED',
          'is_paid': true,
          'subtotal_amount': '25.00',
          'total_amount': '25.00',
          'seller_total_amount': '25.00',
          'gift_card_amount_applied': '25.00',
          'cash_amount_due': '0.00',
          'delivery_instructions': 'Call at counter',
          'driver': {'id': 9, 'email': 'd@taybgo.at', 'name': 'Should Hide'},
          'requested_vehicle_type': 'CAR',
          'items': const <Map<String, dynamic>>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('order-details-201'),
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              menuProvider.overrideWith(() => _SeededMenuNotifier(MenuState())),
              ordersProvider.overrideWith(
                () => _SeededOrdersNotifier([fullGiftPickup]),
              ),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(
                  const RestaurantModel(
                    id: '12',
                    name: 'Vienna Biomarkt',
                    storeType: 'GENERAL_MARKET',
                  ),
                ),
              ),
              orderByIdProvider('201').overrideWithValue(fullGiftPickup),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) =>
                  const MaterialApp(home: OrderDetailsScreen(orderId: '201')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('orders.marketPickupOrder'.tr), findsOneWidget);
        expect(find.text('orders.pickupPreparingDesc'.tr), findsOneWidget);
        expect(find.text('orders.pickupNotes'.tr), findsOneWidget);
        expect(find.text('Call at counter'), findsOneWidget);
        expect(find.text('Should Hide'), findsNothing);
        expect(find.text('orders.deliveryOptions'.tr), findsNothing);
        expect(
          find.byKey(const ValueKey('order-info-gift-card-badge')),
          findsOneWidget,
        );
        expect(find.text('orders.giftCardFullBadge'.tr), findsOneWidget);
        expect(find.text('orders.giftCardFullTitle'.tr), findsOneWidget);
        expect(find.text('orders.paidFullGiftCard'.tr), findsOneWidget);

        final partialGiftDelivery = OrderModel.fromJson({
          'id': 202,
          'created_at': '2026-11-30T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'DELIVERY',
          'customer_name': 'Anna Weber',
          'customer_phone_number': '+43660999888',
          'status': 'ACCEPTED',
          'is_paid': false,
          'subtotal_amount': '30.00',
          'total_amount': '30.00',
          'seller_total_amount': '30.00',
          'gift_card_amount_applied': '10.00',
          'cash_amount_due': '20.00',
          'delivery_instructions': 'Ring bell twice',
          'requested_vehicle_type': 'MOTOR',
          'items': const <Map<String, dynamic>>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('order-details-202'),
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              menuProvider.overrideWith(() => _SeededMenuNotifier(MenuState())),
              ordersProvider.overrideWith(
                () => _SeededOrdersNotifier([partialGiftDelivery]),
              ),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(
                  const RestaurantModel(
                    id: '12',
                    name: 'Vienna Biomarkt',
                    storeType: 'GENERAL_MARKET',
                  ),
                ),
              ),
              orderByIdProvider('202').overrideWithValue(partialGiftDelivery),
              selectedRestaurantProvider.overrideWithValue(
                const RestaurantModel(
                  id: '12',
                  name: 'Vienna Biomarkt',
                  storeType: 'GENERAL_MARKET',
                ),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) =>
                  const MaterialApp(home: OrderDetailsScreen(orderId: '202')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('orders.marketDeliveryOrder'.tr), findsOneWidget);
        expect(
          find.text('orders.fulfillmentDelivery'.tr),
          findsAtLeastNWidgets(1),
        );
        expect(find.text('orders.marketPreparingDesc'.tr), findsOneWidget);
        expect(find.byKey(const ValueKey('order-customer-card')), findsOneWidget);
        expect(find.text('orders.deliveryInstructions'.tr), findsOneWidget);
        expect(find.text('Ring bell twice'), findsOneWidget);
        expect(find.text('orders.vehicleType.motorcycle'.tr), findsOneWidget);
        expect(find.text('orders.giftCardPartialBadge'.tr), findsOneWidget);
        expect(find.text('orders.giftCardPartialTitle'.tr), findsOneWidget);
      },
    );

    testWidgets(
      'AnimatedOrderCard distinguishes full and partial gift card usage pills',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final fullGift = OrderModel.fromJson({
          'id': 301,
          'created_at': '2026-11-30T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'PENDING',
          'is_paid': true,
          'subtotal_amount': '15.00',
          'total_amount': '15.00',
          'seller_total_amount': '15.00',
          'gift_card_amount_applied': '15.00',
          'cash_amount_due': '0.00',
          'items': const <Map<String, dynamic>>[],
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              ordersProvider.overrideWith(
                () => _SeededOrdersNotifier([fullGift]),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => MaterialApp(
                home: Scaffold(
                  body: AnimatedOrderCard(order: fullGift, onTap: () {}),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));

        expect(
          find.text('orders.giftCardFullPill'.trParams({'amount': '€15.00'})),
          findsOneWidget,
        );
      },
    );
  });
}
