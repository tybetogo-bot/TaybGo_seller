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
import 'package:teybatseller/core/network/orders_api.dart';
import 'package:teybatseller/core/network/user_api.dart';
import 'package:teybatseller/core/providers/providers.dart';
import 'package:teybatseller/core/services/session_lifecycle.dart';
import 'package:teybatseller/features/auth/application/auth_state.dart';
import 'package:teybatseller/features/menu/application/menu_notifier.dart';
import 'package:teybatseller/features/menu/data/models/menu_item_model.dart';
import 'package:teybatseller/features/menu/presentation/screens/menu_screen.dart';
import 'package:teybatseller/features/monthly_exports/application/monthly_exports_notifier.dart';
import 'package:teybatseller/features/monthly_exports/presentation/monthly_exports_screen.dart';
import 'package:teybatseller/features/orders/application/orders_notifier.dart';
import 'package:teybatseller/features/orders/data/models/food_checkout_model.dart';
import 'package:teybatseller/features/orders/data/models/order_model.dart';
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
          find.text('${'coupons.minOrderPrice'.tr}: €15.00'),
          findsOneWidget,
        );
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
      'MenuScreen renders search field and General Market stock filter strip',
      (tester) async {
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
          find.text('${'menu.stockOutOfStockShort'.tr} (1)'),
          findsOneWidget,
        );
        expect(find.text('${'menu.stockLowStock'.tr} (1)'), findsOneWidget);
        expect(find.text('${'menu.stockUnlimited'.tr} (1)'), findsOneWidget);
      },
    );
  });
}
