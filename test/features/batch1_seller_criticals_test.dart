import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teybatseller/app/shell/main_shell.dart';
import 'package:teybatseller/core/i18n/i18n.dart';
import 'package:teybatseller/core/network/customer_orders_api.dart';
import 'package:teybatseller/core/network/interceptors/error_interceptor.dart';
import 'package:teybatseller/core/network/orders_api.dart';
import 'package:teybatseller/core/network/user_api.dart';
import 'package:teybatseller/core/providers/providers.dart';
import 'package:teybatseller/core/services/session_lifecycle.dart';
import 'package:teybatseller/features/auth/application/auth_state.dart';
import 'package:teybatseller/features/menu/application/menu_notifier.dart';
import 'package:teybatseller/features/menu/data/models/menu_item_model.dart';
import 'package:teybatseller/features/orders/application/orders_notifier.dart';
import 'package:teybatseller/features/orders/data/datasources/customer_orders_remote_data_source.dart';
import 'package:teybatseller/features/orders/data/datasources/orders_remote_data_source.dart';
import 'package:teybatseller/features/orders/data/models/food_checkout_model.dart';
import 'package:teybatseller/features/orders/data/models/order_model.dart';
import 'package:teybatseller/features/orders/data/repositories/customer_orders_repository.dart';
import 'package:teybatseller/features/orders/data/repositories/orders_repository.dart';
import 'package:teybatseller/features/orders/presentation/widgets/animated_order_card.dart';
import 'package:teybatseller/features/orders/presentation/widgets/incoming_order_item_editor.dart';
import 'package:teybatseller/features/orders/presentation/widgets/incoming_order_timer.dart';
import 'package:teybatseller/features/profile/application/user_profile_notifier.dart';
import 'package:teybatseller/features/profile/presentation/screens/edit_profile_screen.dart';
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
  @override
  AuthState build() => const AuthAuthenticated(phone: '+436601234567');
}

class _SeededUserProfileNotifier extends UserProfileNotifier {
  _SeededUserProfileNotifier(this._profile);

  final UserProfile _profile;
  int updateProfileCalls = 0;

  @override
  UserProfileState build() => UserProfileState(profile: _profile);

  @override
  Future<bool> updateProfile({String? name, String? email, int? age}) async {
    updateProfileCalls++;
    return true;
  }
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

class _SpyOrdersNotifier extends OrdersNotifier {
  _SpyOrdersNotifier(this._initialOrders);

  final List<OrderModel> _initialOrders;
  int acceptOrderCalls = 0;

  @override
  OrdersState build() => OrdersState(orders: _initialOrders);

  @override
  Future<bool> acceptOrder(
    String orderId, {
    int? driverDispatchDelayMinutes,
    int? preparationTimeMinutes,
  }) async {
    acceptOrderCalls++;
    return true;
  }
}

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

  group('Batch 1 Seller Criticals', () {
    testWidgets(
      'S-C1 & S-C10: EditProfileScreen omits registration document section and blocks clearing email even when needsEmail is false',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(420, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final profileNotifier = _SeededUserProfileNotifier(
          UserProfile(
            id: '10',
            name: 'Market Owner',
            email: 'owner@market.at',
            needsEmail: false,
            phone: '+43660111222',
          ),
        );
        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              authProvider.overrideWith(_SpyAuthNotifier.new),
              userProfileProvider.overrideWith(() => profileNotifier),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              sellerProfileProvider.overrideWith(
                (ref) async => BasicProfile(
                  name: 'Market Owner',
                  phone: '+43660111222',
                  restaurantRegistrationLicenseDocument:
                      'https://cdn.example.com/license.pdf',
                ),
              ),
              translationsLoadedProvider.overrideWithValue(
                const AsyncData(true),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: EditProfileScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('onboarding.documentTitle'.tr), findsNothing);
        expect(
          find.text('profile.registrationDocumentAddedLocked'.tr),
          findsNothing,
        );

        // Clear existing email and tap Save -> must fail validation locally.
        final emailField = find.widgetWithText(TextField, 'owner@market.at');
        expect(emailField, findsOneWidget);
        await tester.enterText(emailField, '   ');
        await tester.pump();

        await tester.tap(find.text('common.save'.tr));
        await tester.pump();

        expect(profileNotifier.updateProfileCalls, 0);
        expect(find.text('validation.required'.tr), findsOneWidget);
      },
    );

    testWidgets(
      'S-C10: MandatoryEmailGateWrapper renders blocking overlay only when needsEmail is true',
      (tester) async {
        final needsEmailNotifier = _SeededUserProfileNotifier(
          UserProfile(
            id: '1',
            name: 'Seller One',
            needsEmail: true,
            phone: '+43660111222',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('needs-email-true'),
            overrides: [
              authProvider.overrideWith(_SpyAuthNotifier.new),
              userProfileProvider.overrideWith(() => needsEmailNotifier),
              translationsLoadedProvider.overrideWithValue(
                const AsyncData(true),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(
                home: MandatoryEmailGateWrapper(
                  child: Scaffold(body: Text('Inner Screen')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(MandatoryEmailGateOverlay), findsOneWidget);

        final hasEmailNotifier = _SeededUserProfileNotifier(
          UserProfile(
            id: '2',
            name: 'Seller Two',
            email: 'ok@seller.at',
            needsEmail: false,
            phone: '+43660111333',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('needs-email-false'),
            overrides: [
              authProvider.overrideWith(_SpyAuthNotifier.new),
              userProfileProvider.overrideWith(() => hasEmailNotifier),
              translationsLoadedProvider.overrideWithValue(
                const AsyncData(true),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(
                home: MandatoryEmailGateWrapper(
                  child: Scaffold(body: Text('Inner Screen')),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(MandatoryEmailGateOverlay), findsNothing);
      },
    );

    test(
      'S-C2: CustomerOrdersApi routes unpaid manual DELIVERY through /api/seller/checkout/food/ and keeps paid DELIVERY on /api/orders/',
      () async {
        final unpaidPaths = <String>[];
        Map<String, dynamic>? unpaidPayload;

        final dioUnpaid = Dio()
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            unpaidPaths.add(options.path);
            unpaidPayload = Map<String, dynamic>.from(options.data as Map);
            return ResponseBody.fromString(
              jsonEncode({
                'id': 801,
                'created_at': '2026-12-01T08:00:00Z',
                'order_type': 'FOOD',
                'fulfillment_type': 'DELIVERY',
                'status': 'PENDING',
                'is_manual': true,
                'is_paid': false,
                'items': const [],
              }),
              201,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          });

        final unpaidOrder = await CustomerOrdersApi(dioUnpaid).createFoodOrder(
          const FoodCheckoutRequest(
            restaurantId: 12,
            fulfillmentType: 'DELIVERY',
            requestedVehicleType: VehicleType.bike,
            requestedDeliveryType: VehicleType.bike,
            subtotalAmount: '15.00',
            deliveryFee: '3.00',
            totalAmount: '18.00',
            isManual: true,
            isPaid: false,
            customerName: 'Max',
            customerPhoneNumber: '+43660123456',
            dropoffAddressData: OrderAddressData(
              label: 'Home',
              lat: '48.208200',
              lng: '16.373800',
              fullAddress: 'Stephansplatz 1, Wien',
            ),
            items: [CartItem(itemId: 5, quantity: 2)],
          ),
        );

        expect(unpaidPaths, ['/api/seller/checkout/food/']);
        expect(unpaidPayload?['fulfillment_type'], 'DELIVERY');
        expect(unpaidPayload?['requested_vehicle_type'], 'BIKE');
        expect(unpaidPayload?['dropoff_address'], isA<Map>());
        expect(unpaidOrder.id, '801');

        final paidPaths = <String>[];
        Map<String, dynamic>? paidPayload;
        final dioPaid = Dio()
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            paidPaths.add(options.path);
            if (options.path == '/api/seller/checkout/food/') {
              paidPayload = Map<String, dynamic>.from(options.data as Map);
              return ResponseBody.fromString(
                jsonEncode({
                  'id': 802,
                  'created_at': '2026-12-01T08:00:00Z',
                  'order_type': 'FOOD',
                  'fulfillment_type': 'DELIVERY',
                  'status': 'PENDING',
                  'is_manual': true,
                  'is_paid': true,
                  'items': const [],
                }),
                201,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString('{}', 404);
          });

        final paidOrder = await CustomerOrdersApi(dioPaid).createFoodOrder(
          const FoodCheckoutRequest(
            restaurantId: 12,
            fulfillmentType: 'DELIVERY',
            requestedVehicleType: VehicleType.car,
            subtotalAmount: '25.00',
            deliveryFee: '3.00',
            totalAmount: '28.00',
            isManual: true,
            isPaid: true,
            customerName: 'Max',
            customerPhoneNumber: '+43660123456',
            dropoffAddressData: OrderAddressData(
              label: 'Home',
              lat: '48.208200',
              lng: '16.373800',
              fullAddress: 'Stephansplatz 1, Wien',
            ),
            items: [CartItem(itemId: 5, quantity: 2)],
          ),
        );

        expect(paidPaths, ['/api/seller/checkout/food/']);
        expect(paidPayload?['is_paid'], isTrue);
        expect(paidOrder.id, '802');

        final noPhonePaths = <String>[];
        final dioNoPhonePaid = Dio()
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            noPhonePaths.add(options.path);
            if (options.path == '/api/addresses/') {
              return ResponseBody.fromString(
                jsonEncode({
                  'id': 99,
                  'label': 'Home',
                  'lat': '48.208200',
                  'lng': '16.373800',
                  'full_address': 'Stephansplatz 1, Wien',
                }),
                201,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            if (options.path == '/api/orders/') {
              return ResponseBody.fromString(
                jsonEncode({
                  'id': 803,
                  'created_at': '2026-12-01T08:00:00Z',
                  'order_type': 'FOOD',
                  'fulfillment_type': 'DELIVERY',
                  'status': 'PENDING',
                  'is_manual': true,
                  'is_paid': true,
                  'items': const [],
                }),
                201,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString('{}', 404);
          });

        final noPhoneOrder = await CustomerOrdersApi(dioNoPhonePaid)
            .createFoodOrder(
              const FoodCheckoutRequest(
                restaurantId: 12,
                fulfillmentType: 'DELIVERY',
                requestedVehicleType: VehicleType.car,
                subtotalAmount: '25.00',
                deliveryFee: '3.00',
                totalAmount: '28.00',
                isManual: true,
                isPaid: true,
                customerName: 'Max',
                dropoffAddressData: OrderAddressData(
                  label: 'Home',
                  lat: '48.208200',
                  lng: '16.373800',
                  fullAddress: 'Stephansplatz 1, Wien',
                ),
                items: [CartItem(itemId: 5, quantity: 2)],
              ),
            );

        expect(noPhonePaths, ['/api/addresses/', '/api/orders/']);
        expect(noPhoneOrder.id, '803');
      },
    );

    test(
      'S-C3: HTTP 409 maps role/phone conflict to phoneAlreadyRegistered and preserves stock/business conflicts',
      () async {
        String responseDetail = 'Item out of stock: Milk';

        final dioWithInterceptor = Dio()
          ..interceptors.add(ErrorInterceptor())
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            return ResponseBody.fromString(
              jsonEncode({'detail': responseDetail}),
              409,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          });

        final customerRepo = CustomerOrdersRepositoryImpl(
          remoteDataSource: CustomerOrdersRemoteDataSource(
            CustomerOrdersApi(dioWithInterceptor),
          ),
        );
        final ordersRepo = OrdersRepositoryImpl(
          remoteDataSource: OrdersRemoteDataSource(
            OrdersApi(dioWithInterceptor),
          ),
        );

        const req = FoodCheckoutRequest(
          restaurantId: 12,
          fulfillmentType: 'PICKUP',
          subtotalAmount: '5.00',
          deliveryFee: '0.00',
          totalAmount: '5.00',
          customerPhoneNumber: '+43660111222',
          items: [CartItem(itemId: 5, quantity: 1)],
        );

        final stockConflict = await customerRepo.createFoodOrder(req);
        expect(stockConflict.failure?.message, 'Item out of stock: Milk');

        final logStockConflict = await ordersRepo.logManualOrder(
          data: {'order_type': 'FOOD'},
        );
        expect(logStockConflict.failure?.message, 'Item out of stock: Milk');

        responseDetail =
            "User already has role 'seller' and cannot also be 'customer'.";
        final roleConflict = await customerRepo.createFoodOrder(req);
        expect(
          roleConflict.failure?.message,
          'errors.auth.phoneAlreadyRegistered'.tr,
        );
        final logRoleConflict = await ordersRepo.logManualOrder(
          data: {'order_type': 'FOOD'},
        );
        expect(
          logRoleConflict.failure?.message,
          'errors.auth.phoneAlreadyRegistered'.tr,
        );
      },
    );

    testWidgets(
      'S-C4: AnimatedOrderCard disables Accept when hasActiveChangeRequest is true',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        const market = RestaurantModel(
          id: '12',
          name: 'City Market',
          storeType: 'GENERAL_MARKET',
        );
        final spyOrders = _SpyOrdersNotifier(const []);
        final order = OrderModel(
          id: '401',
          customerName: 'Elena',
          phoneNumber: '+43660111222',
          countryCode: 'AT',
          address: AddressModel(street: 'Main', building: '1'),
          items: const [],
          status: OrderStatusEnum.pending,
          createdAt: DateTime(2026, 12, 1, 9),
          hasPendingChangeRequest: true,
          allowedActions: const [
            OrderAllowedAction(value: 'ACCEPTED', label: 'Accept order'),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              ordersProvider.overrideWith(() => spyOrders),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              translationsLoadedProvider.overrideWithValue(
                const AsyncData(true),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => MaterialApp(
                home: Scaffold(
                  body: AnimatedOrderCard(order: order, onTap: () {}),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final awaitingFinder = find.text('orders.awaitingCustomerApproval'.tr);
        expect(awaitingFinder, findsOneWidget);
        await tester.tap(awaitingFinder);
        await tester.pump();

        expect(spyOrders.acceptOrderCalls, 0);
      },
    );

    testWidgets(
      'S-C5: RESTAURANT_DELIVERED pickup stays active/non-completed and hides IncomingOrderTimer on AnimatedOrderCard',
      (tester) async {
        final pickupReady = OrderModel(
          id: '501',
          customerName: 'Lukas',
          phoneNumber: '+43660111222',
          countryCode: 'AT',
          address: AddressModel(street: 'Main', building: '1'),
          fulfillmentType: 'PICKUP',
          items: const [],
          status: OrderStatusEnum.restaurantDelivered,
          driverDispatchStatus: 'DELAYED',
          driverDispatchRemainingSeconds: 120,
          createdAt: DateTime(2026, 12, 1, 9),
        );
        final deliveryManualDone = OrderModel(
          id: '502',
          customerName: 'Nora',
          phoneNumber: '+43660111333',
          countryCode: 'AT',
          address: AddressModel(street: 'Main', building: '2'),
          fulfillmentType: 'DELIVERY',
          items: const [],
          status: OrderStatusEnum.restaurantDelivered,
          createdAt: DateTime(2026, 12, 1, 9),
        );

        expect(pickupReady.isReadyForPickupActive, isTrue);
        expect(pickupReady.isActive, isTrue);
        expect(pickupReady.isCompleted, isFalse);

        expect(deliveryManualDone.isReadyForPickupActive, isFalse);
        expect(deliveryManualDone.isActive, isFalse);
        expect(deliveryManualDone.isCompleted, isTrue);

        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        const market = RestaurantModel(
          id: '12',
          name: 'City Market',
          storeType: 'GENERAL_MARKET',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              ordersProvider.overrideWith(() => _SpyOrdersNotifier([pickupReady])),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier(market),
              ),
              translationsLoadedProvider.overrideWithValue(
                const AsyncData(true),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => MaterialApp(
                home: Scaffold(
                  body: AnimatedOrderCard(order: pickupReady, onTap: () {}),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.byType(IncomingOrderTimer), findsNothing);
      },
    );

    test(
      'S-C6: OrderRestaurantModel parses store_type and exposes isGeneralMarket',
      () {
        final market = OrderRestaurantModel.fromJson({
          'id': 12,
          'name': 'City Market',
          'store_type': 'general_market',
        });
        final restaurant = OrderRestaurantModel.fromJson({
          'id': 13,
          'name': 'Bistro',
          'store_type': 'RESTAURANT',
        });
        final legacy = OrderRestaurantModel.fromJson({
          'id': 14,
          'name': 'Legacy',
        });

        expect(market.isGeneralMarket, isTrue);
        expect(restaurant.isGeneralMarket, isFalse);
        expect(legacy.storeType, isNull);
        expect(legacy.isGeneralMarket, isFalse);
      },
    );

    testWidgets(
      'S-C7: IncomingOrderItemEditor keeps duplicate customized lines separate, honors order-reserved stock, and caps quantity increments',
      (tester) async {
        tester.view.physicalSize = const Size(420, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final order = OrderModel(
          id: '701',
          customerName: 'Sam',
          phoneNumber: '+43660111222',
          countryCode: 'AT',
          address: AddressModel(street: 'Main', building: '1'),
          fulfillmentType: 'DELIVERY',
          items: [
            OrderItemModel(
              id: 'line-1',
              menuItemId: '5',
              name: 'Milk',
              quantity: 2,
              unitPrice: 2.50,
              customizationsText: 'Cold',
            ),
            OrderItemModel(
              id: 'line-2',
              menuItemId: '5',
              name: 'Milk',
              quantity: 1,
              unitPrice: 2.50,
              customizationsText: 'Warm',
            ),
          ],
          status: OrderStatusEnum.pending,
          createdAt: DateTime(2026, 12, 1, 9),
        );

        const menuItems = [
          MenuItemModel(
            id: '5',
            name: 'Milk',
            price: 2.50,
            categoryId: 'c1',
            isAvailable: true,
            // Shelf has 1 left; order already reserved 3 -> maxAllowed = 4.
            stockQuantity: 1,
          ),
          MenuItemModel(
            id: '6',
            name: 'Butter',
            price: 3.00,
            categoryId: 'c1',
            isAvailable: true,
            stockQuantity: 0,
            isOutOfStock: true,
            effectiveIsAvailable: false,
          ),
        ];

        List<CartItem>? submitted;
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () async {
                        submitted = await showIncomingOrderItemEditor(
                          context,
                          order: order,
                          menuItems: menuItems,
                        );
                      },
                      child: const Text('Open Editor'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Editor'));
        await tester.pumpAndSettle();

        // Both customized Milk lines appear distinctly with qty 2 and qty 1,
        // and Milk is NOT flagged unavailable despite limited stock.
        expect(find.text('Cold'), findsOneWidget);
        expect(find.text('Warm'), findsOneWidget);
        expect(find.text('orders.incoming.itemUnavailable'.tr), findsNothing);
        // Zero-stock unreserved Butter must NOT appear in Add from menu.
        expect(find.text('Butter'), findsNothing);

        // Increase first line once (total Milk becomes 4 == maxAllowed 4).
        await tester.tap(find.byIcon(Icons.add_rounded).first);
        await tester.pump();
        // A second tap at the cap must NOT increment past maxAllowed 4.
        await tester.tap(find.byIcon(Icons.add_rounded).first);
        await tester.pump();

        // Now Milk is at max (4): Save works and preserves both customized lines.
        await tester.tap(find.text('orders.requestCustomerApproval'.tr));
        await tester.pumpAndSettle();

        expect(submitted, isNotNull);
        expect(submitted!.length, 2);
        expect(submitted![0].quantity, 3);
        expect(submitted![0].customizations, 'Cold');
        expect(submitted![1].quantity, 1);
        expect(submitted![1].customizations, 'Warm');
      },
    );

    test(
      'S-C8: MenuNotifier.updateItem sends explicit stock_quantity: null when tracking is turned off on standard RESTAURANT',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        Map<String, dynamic>? capturedPutPayload;
        final dio = Dio()
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            if (options.path == '/api/seller/categories/') {
              return ResponseBody.fromString(
                jsonEncode({'count': 0, 'results': const []}),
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
                      'id': 1,
                      'name': 'Pasta',
                      'price': '12.00',
                      'category': 5,
                      'is_available': true,
                      'stock_quantity': 7,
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
                options.method == 'PUT') {
              capturedPutPayload = Map<String, dynamic>.from(
                options.data as Map,
              );
              return ResponseBody.fromString(
                jsonEncode({
                  'id': 1,
                  'name': 'Pasta',
                  'price': '12.00',
                  'category': 5,
                  'is_available': true,
                  'stock_quantity': null,
                }),
                200,
                headers: {
                  Headers.contentTypeHeader: [Headers.jsonContentType],
                },
              );
            }
            return ResponseBody.fromString('{}', 404);
          });

        const bistro = RestaurantModel(
          id: '15',
          name: 'Trattoria',
          storeType: 'RESTAURANT',
        );
        final container = ProviderContainer(
          overrides: [
            dioProvider.overrideWithValue(dio),
            sharedPreferencesProvider.overrideWithValue(prefs),
            restaurantProvider.overrideWith(
              () => _SeededRestaurantNotifier(bistro),
            ),
          ],
        );
        addTearDown(container.dispose);

        await container.read(menuProvider.notifier).refresh();
        await container.read(menuProvider.notifier).updateItem(
          const MenuItemModel(
            id: '1',
            name: 'Pasta',
            price: 12.0,
            categoryId: '5',
            isAvailable: true,
            stockQuantity: null,
          ),
        );

        expect(capturedPutPayload, isNotNull);
        expect(capturedPutPayload!.containsKey('stock_quantity'), isTrue);
        expect(capturedPutPayload!['stock_quantity'], isNull);
      },
    );

    test(
      'S-C11: lb.json parses cleanly and has no Arabic script in orders.incoming',
      () {
        final raw = File('assets/translations/lb.json').readAsStringSync();
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        final orders = decoded['orders'] as Map<String, dynamic>;
        final incoming = orders['incoming'] as Map<String, dynamic>;

        for (final entry in incoming.entries) {
          final text = entry.value.toString();
          final hasArabic = text.runes.any(
            (rune) => rune >= 0x0600 && rune <= 0x06FF,
          );
          expect(
            hasArabic,
            isFalse,
            reason: 'lb.json orders.incoming.${entry.key} contains Arabic',
          );
        }
      },
    );
  });
}
