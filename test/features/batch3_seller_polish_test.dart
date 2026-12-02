import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:teybatseller/app/shell/main_shell.dart';
import 'package:teybatseller/core/config/constants.dart';
import 'package:teybatseller/core/i18n/i18n.dart';
import 'package:teybatseller/core/network/user_api.dart';
import 'package:teybatseller/core/providers/providers.dart';
import 'package:teybatseller/core/services/location_permission_service.dart';
import 'package:teybatseller/core/services/polling_service.dart';
import 'package:teybatseller/core/services/push_notification_service.dart';
import 'package:teybatseller/core/services/session_lifecycle.dart';
import 'package:teybatseller/features/auth/application/auth_state.dart';
import 'package:teybatseller/features/coupons/application/coupons_notifier.dart';
import 'package:teybatseller/features/menu/application/menu_notifier.dart';
import 'package:teybatseller/features/menu/data/models/menu_item_model.dart';
import 'package:teybatseller/features/monthly_exports/application/monthly_exports_notifier.dart';
import 'package:teybatseller/features/notifications/application/notifications_notifier.dart';
import 'package:teybatseller/features/onboarding/application/onboarding_notifier.dart';
import 'package:teybatseller/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:teybatseller/features/orders/application/orders_notifier.dart';
import 'package:teybatseller/features/orders/data/models/food_checkout_model.dart';
import 'package:teybatseller/features/orders/data/models/order_model.dart';
import 'package:teybatseller/features/orders/data/services/pdf_receipt_service.dart';
import 'package:teybatseller/features/orders/presentation/screens/create_order_screen.dart';
import 'package:teybatseller/features/orders/presentation/screens/order_details_screen.dart';
import 'package:teybatseller/features/orders/presentation/widgets/incoming_order_alert.dart';
import 'package:teybatseller/features/orders/presentation/widgets/incoming_order_item_editor.dart';
import 'package:teybatseller/features/orders/presentation/widgets/incoming_order_timer.dart';
import 'package:teybatseller/features/profile/application/user_profile_notifier.dart';
import 'package:teybatseller/features/profile/presentation/widgets/store_type_selector.dart';
import 'package:teybatseller/features/restaurant/application/restaurant_state.dart';
import 'package:teybatseller/features/restaurant/data/models/restaurant_model.dart';
import 'package:teybatseller/features/restaurant/presentation/screens/restaurant_selection_screen.dart';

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

  @override
  UserProfileState build() => UserProfileState(profile: _profile);
}

class _SeededRestaurantNotifier extends RestaurantNotifier {
  _SeededRestaurantNotifier(this._restaurants, [this._selected]);

  final List<RestaurantModel> _restaurants;
  final RestaurantModel? _selected;

  @override
  RestaurantState build() => RestaurantLoaded(
    restaurants: _restaurants,
    selectedRestaurant: _selected ?? _restaurants.firstOrNull,
  );

  @override
  Future<void> fetchRestaurants() async {}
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

class _SpyOrdersNotifier extends OrdersNotifier {
  _SpyOrdersNotifier([this._initialOrders = const []]);

  final List<OrderModel> _initialOrders;
  int refreshCalls = 0;

  @override
  OrdersState build() => OrdersState(orders: _initialOrders);

  @override
  Future<void> refreshOrders() async {
    refreshCalls++;
  }
}

class _NoopOrdersPollingNotifier extends OrdersPollingNotifier {
  @override
  PollingState build() => const PollingState(interval: Duration(seconds: 5));

  @override
  void start() {}

  @override
  void stop() {}
}

class _NoopNotificationsNotifier extends NotificationsNotifier {
  @override
  NotificationsState build() => const NotificationsState();

  @override
  Future<void> refresh() async {}
}

class _NoopNotificationsPollingNotifier extends NotificationsPollingNotifier {
  @override
  PollingState build() => const PollingState(interval: Duration(seconds: 5));

  @override
  void start() {}

  @override
  void stop() {}
}

class _GrantedLocationPermissionNotifier extends LocationPermissionNotifier {
  @override
  LocationPermissionState build() => LocationPermissionState.granted;

  @override
  Future<LocationPermissionState> checkPermission() async =>
      LocationPermissionState.granted;
}

class _StubOnboardingNotifier extends OnboardingNotifier {
  @override
  OnboardingState build() => const OnboardingInitial();
}

Future<void> _authenticateSession() async {
  await SessionLifecycle.instance.end(() async {});
  SessionLifecycle.instance.accept(await SessionLifecycle.instance.beginLogin());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await TranslationService.instance.load(const Locale('en'));
  });

  group('Batch 3 Seller Polish', () {
    testWidgets(
      'S-M1: IncomingOrderItemEditor supports change reason + delta preview and Request Approval vs Save items CTAs',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final customerOrder = OrderModel(
          id: '701',
          customerName: 'Sam',
          phoneNumber: '+43660111222',
          countryCode: 'AT',
          address: AddressModel(street: 'Main', building: '1'),
          fulfillmentType: 'DELIVERY',
          isManual: false,
          allowedActions: const [
            OrderAllowedAction(value: 'CHANGE_REQUEST', label: 'Edit Items'),
          ],
          items: [
            OrderItemModel(
              id: 'line-1',
              menuItemId: '5',
              name: 'Olive Oil',
              quantity: 1,
              unitPrice: 10.0,
            ),
          ],
          status: OrderStatusEnum.pending,
          createdAt: DateTime(2026, 12, 1, 9),
        );

        final manualOrder = OrderModel(
          id: '702',
          customerName: 'Max',
          phoneNumber: '+43660111333',
          countryCode: 'AT',
          address: AddressModel(street: 'Main', building: '1'),
          fulfillmentType: 'PICKUP',
          isManual: true,
          allowedActions: const [
            OrderAllowedAction(value: 'EDIT', label: 'Edit'),
          ],
          items: [
            OrderItemModel(
              id: 'line-1',
              menuItemId: '5',
              name: 'Olive Oil',
              quantity: 1,
              unitPrice: 10.0,
            ),
          ],
          status: OrderStatusEnum.pending,
          createdAt: DateTime(2026, 12, 1, 9),
        );

        const menuItems = [
          MenuItemModel(
            id: '5',
            name: 'Olive Oil',
            price: 10.0,
            categoryId: 'c1',
            stockQuantity: 10,
          ),
          MenuItemModel(
            id: '6',
            name: 'Fresh Dates',
            price: 5.5,
            categoryId: 'c1',
            stockQuantity: 10,
          ),
        ];

        IncomingOrderEditResult? result;
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Scaffold(
                body: Builder(
                  builder: (context) => Column(
                    children: [
                      ElevatedButton(
                        onPressed: () async {
                          result = await showIncomingOrderItemEditorWithReason(
                            context,
                            order: customerOrder,
                            menuItems: menuItems,
                          );
                        },
                        child: const Text('Edit Customer Order'),
                      ),
                      ElevatedButton(
                        onPressed: () async {
                          result = await showIncomingOrderItemEditorWithReason(
                            context,
                            order: manualOrder,
                            menuItems: menuItems,
                          );
                        },
                        child: const Text('Edit Manual Order'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Edit Customer Order'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('change-request-reason-input')),
          findsOneWidget,
        );
        expect(find.text('orders.requestCustomerApproval'.tr), findsOneWidget);

        // Increase Olive Oil quantity by 1 -> +€10.00 delta preview.
        await tester.tap(find.byIcon(Icons.add_rounded).first);
        await tester.pump();

        expect(
          find.byKey(const ValueKey('change-request-delta-preview')),
          findsOneWidget,
        );
        expect(find.textContaining('+€10.00'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('change-request-reason-input')),
          'Stock adjusted',
        );
        await tester.tap(find.text('orders.requestCustomerApproval'.tr));
        await tester.pumpAndSettle();

        expect(result, isNotNull);
        expect(result!.reason, 'Stock adjusted');
        expect(result!.items.first.quantity, 2);

        // Verify manual orders still show Save items without change-request reason field.
        await tester.tap(find.text('Edit Manual Order'));
        await tester.pumpAndSettle();
        expect(find.text('orders.incoming.saveItems'.tr), findsOneWidget);
        expect(
          find.byKey(const ValueKey('change-request-reason-input')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'S-M1 & S-M3: OrderDetailsScreen shows PAYMENT_REQUIRED totals/delta/reason and print receipt action',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final order = OrderModel.fromJson({
          'id': 91,
          'created_at': '2026-12-01T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'PENDING',
          'is_paid': true,
          'subtotal_amount': '20.00',
          'total_amount': '20.00',
          'seller_total_amount': '20.00',
          'has_pending_change_request': true,
          'pending_change_request': {
            'id': 'cr-91',
            'status': 'PAYMENT_REQUIRED',
            'previous_total': '20.00',
            'proposed_total': '25.50',
            'delta_amount': '5.50',
            'reason': 'Substituted 1kg pack',
          },
          'items': [
            {
              'id': 1,
              'item': 10,
              'item_name': 'Olive Oil',
              'quantity': 1,
              'unit_price_snapshot': '20.00',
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

        expect(find.text('orders.awaitingCustomerPayment'.tr), findsWidgets);
        expect(find.textContaining('€20.00 -> €25.50'), findsOneWidget);
        expect(find.textContaining('+€5.50'), findsOneWidget);
        expect(find.textContaining('Substituted 1kg pack'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('order-print-receipt-button')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'S-M1: MainShell refreshes orders when foreground push delivers change-request event',
      (tester) async {
        await _authenticateSession();
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(1200, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final ordersNotifier = _SpyOrdersNotifier();
        final profileNotifier = _SeededUserProfileNotifier(
          UserProfile(
            id: '1',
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

        final router = GoRouter(
          initialLocation: '/',
          routes: [
            ShellRoute(
              builder: (_, _, child) => MainShell(child: child),
              routes: [
                GoRoute(path: '/', builder: (_, _) => const SizedBox()),
              ],
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              authProvider.overrideWith(_SpyAuthNotifier.new),
              userProfileProvider.overrideWith(() => profileNotifier),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier([market], market),
              ),
              ordersProvider.overrideWith(() => ordersNotifier),
              ordersPollingProvider.overrideWith(
                _NoopOrdersPollingNotifier.new,
              ),
              notificationsProvider.overrideWith(
                _NoopNotificationsNotifier.new,
              ),
              notificationsPollingProvider.overrideWith(
                _NoopNotificationsPollingNotifier.new,
              ),
              locationPermissionProvider.overrideWith(
                _GrantedLocationPermissionNotifier.new,
              ),
              fcmTokenProvider.overrideWith((_) async => null),
              translationsLoadedProvider.overrideWithValue(
                const AsyncData(true),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => MaterialApp.router(routerConfig: router),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        PushNotificationService.instance.onForegroundMessage?.call(
          const RemoteMessage(
            data: {'type': 'order_change_payment_required', 'order_id': '91'},
          ),
        );
        await tester.pump();

        expect(ordersNotifier.refreshCalls, greaterThanOrEqualTo(1));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );

    testWidgets(
      'S-M2: IncomingOrderAlert hides timer on PICKUP and shows attachments pill plus card/cash due split',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final pickupOrder = OrderModel.fromJson({
          'id': 305,
          'created_at': DateTime.now().toIso8601String(),
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'PENDING',
          'customer_name': 'Lukas',
          'subtotal_amount': '24.50',
          'total_amount': '24.50',
          'seller_total_amount': '24.50',
          'gift_card_amount_applied': '10.00',
          'card_amount_due': '8.50',
          'cash_amount_due': '6.00',
          'attachments': [
            {
              'id': 'att-1',
              'original_filename': 'receipt.jpg',
              'mime_type': 'image/jpeg',
              'size_bytes': 2048,
              'download_url': 'https://cdn.example.test/receipt.jpg',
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
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Scaffold(
                body: IncomingOrderAlert(
                  orders: [pickupOrder],
                  onAccept: (_, _) async => true,
                  onReject: (_) async => true,
                  onDismiss: (_) {},
                  previewOnly: true,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(IncomingOrderTimer), findsNothing);
        expect(find.byIcon(Icons.attach_file_rounded), findsOneWidget);
        expect(find.text('orders.attachmentSingle'.tr), findsOneWidget);
        expect(find.text('€8.50'), findsOneWidget);
        expect(find.text('€6.00'), findsOneWidget);
      },
    );

    testWidgets(
      'S-M2b: IncomingOrderAlert shows the customer note from an accepted change request',
      (tester) async {
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final orderWithNote = OrderModel.fromJson({
          'id': 306,
          'created_at': DateTime.now().toIso8601String(),
          'order_type': 'FOOD',
          'status': 'PENDING',
          'customer_name': 'Lukas',
          'subtotal_amount': '24.50',
          'total_amount': '24.50',
          'seller_total_amount': '24.50',
          'items': [
            {
              'id': 1,
              'item': 10,
              'item_name': 'Olive Oil',
              'quantity': 1,
              'unit_price_snapshot': '24.50',
            },
          ],
          'latest_change_request': {
            'id': 'cr-1',
            'status': 'APPROVED',
            'customer_note': 'Please add extra bread',
            'previous_total': '24.50',
            'proposed_total': '26.50',
            'delta_amount': '2.00',
          },
        });

        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Scaffold(
                body: IncomingOrderAlert(
                  orders: [orderWithNote],
                  onAccept: (_, _) async => true,
                  onReject: (_) async => true,
                  onDismiss: (_) {},
                  previewOnly: true,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 500));

        expect(
          find.text('orders.changeRequest.customerNoteLabel'.tr),
          findsOneWidget,
        );
        expect(find.text('Please add extra bread'), findsOneWidget);
      },
    );

    test(
      'S-M3: PdfReceiptService generates receipt PDF for PICKUP and full/partial gift card splits',
      () async {
        final pickupPartialGift = OrderModel.fromJson({
          'id': 401,
          'created_at': '2026-12-01T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'ACCEPTED',
          'customer_name': 'Nina',
          'subtotal_amount': '15.00',
          'delivery_fee': '0.00',
          'total_amount': '15.00',
          'gift_card_amount_applied': '10.00',
          'card_amount_due': '5.00',
          'is_paid': true,
          'items': [
            {
              'id': 1,
              'item': 10,
              'item_name': 'Tea',
              'quantity': 1,
              'unit_price_snapshot': '15.00',
            },
          ],
        });

        final fullGift = OrderModel.fromJson({
          'id': 402,
          'created_at': '2026-12-01T10:00:00Z',
          'order_type': 'FOOD',
          'fulfillment_type': 'PICKUP',
          'status': 'ACCEPTED',
          'customer_name': 'Omar',
          'subtotal_amount': '12.00',
          'total_amount': '12.00',
          'gift_card_amount_applied': '12.00',
          'card_amount_due': '0.00',
          'cash_amount_due': '0.00',
          'is_paid': true,
          'items': [
            {
              'id': 1,
              'item': 11,
              'item_name': 'Coffee',
              'quantity': 1,
              'unit_price_snapshot': '12.00',
            },
          ],
        });

        final partialBytes = await PdfReceiptService.generateReceipt(
          pickupPartialGift,
          restaurantName: 'Vienna Biomarkt',
          restaurantAddress: 'Main St 1',
        );
        final fullBytes = await PdfReceiptService.generateReceipt(
          fullGift,
          restaurantName: 'Vienna Biomarkt',
        );

        expect(partialBytes.length, greaterThan(500));
        expect(partialBytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]); // %PDF
        expect(fullBytes.length, greaterThan(500));
        expect(fullBytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
      },
    );

    test(
      'S-M4 & B-1: MonthlyExportsNotifier walks DRF next pages and FoodCheckoutRequest sends is_paid and notes',
      () async {
        await _authenticateSession();
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final requestedPages = <int>[];
        final dio = Dio()
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            if (options.path == ApiEndpoints.sellerMonthlyExports) {
              final page = int.tryParse(
                (options.queryParameters['page'] ?? '1').toString(),
              );
              requestedPages.add(page ?? 1);
              if ((page ?? 1) == 1) {
                return ResponseBody.fromString(
                  jsonEncode({
                    'count': 2,
                    'next': 'https://dev.taybgo.com/api/seller/exports/monthly/?page=2',
                    'results': [
                      {
                        'id': 1,
                        'restaurant': 12,
                        'restaurant_name': 'Biomarkt',
                        'year': 2026,
                        'month': 11,
                      },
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
                  'count': 2,
                  'next': null,
                  'results': [
                    {
                      'id': 2,
                      'restaurant': 12,
                      'restaurant_name': 'Biomarkt',
                      'year': 2026,
                      'month': 10,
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
            selectedRestaurantIdProvider.overrideWithValue('12'),
          ],
        );
        addTearDown(container.dispose);

        container.read(monthlyExportsProvider);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final exportsState = container.read(monthlyExportsProvider);

        expect(requestedPages, [1, 2]);
        expect(exportsState.exports.map((e) => e.id).toList(), [1, 2]);

        const req = FoodCheckoutRequest(
          restaurantId: 12,
          fulfillmentType: 'DELIVERY',
          requestedVehicleType: VehicleType.bike,
          subtotalAmount: '15.00',
          deliveryFee: '3.00',
          totalAmount: '18.00',
          isManual: true,
          isPaid: true,
          customerName: 'Max',
          customerPhoneNumber: '+43660123456',
          notes: 'Leave at desk',
          dropoffAddressData: OrderAddressData(
            label: 'Office',
            lat: '48.208200',
            lng: '16.373800',
            fullAddress: 'Main St 1',
          ),
          items: [CartItem(itemId: 5, quantity: 1)],
        );

        final payload = req.toSellerCheckoutJson();
        expect(payload['is_paid'], isTrue);
        expect(payload['delivery_instructions'], 'Leave at desk');
      },
    );

    testWidgets(
      'S-M4: CreateOrderScreen renders optional notes field with dynamic delivery/pickup label',
      (tester) async {
        SharedPreferences.setMockInitialValues({StorageKeys.userId: 'u-notes'});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final dio = Dio()
          ..httpClientAdapter = _MockDioAdapter((options, _) {
            return ResponseBody.fromString(
              jsonEncode({'count': 0, 'results': const []}),
              200,
              headers: {
                Headers.contentTypeHeader: [Headers.jsonContentType],
              },
            );
          });

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
          minimumOrder: 20.0,
          lat: 48.2082,
          lng: 16.3738,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              dioProvider.overrideWithValue(dio),
              sharedPreferencesProvider.overrideWithValue(prefs),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier([market], market),
              ),
              menuProvider.overrideWith(() => _SeededMenuNotifier(MenuState())),
              couponsProvider.overrideWith(_SeededCouponsNotifier.new),
              ordersProvider.overrideWith(_SpyOrdersNotifier.new),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: CreateOrderScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.byKey(const ValueKey('manual-order-notes-input')),
          findsOneWidget,
        );
        expect(find.text('orders.orderNotes'.tr), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('fulfillment-option-PICKUP')));
        await tester.pumpAndSettle();

        expect(find.text('orders.pickupNotes'.tr), findsOneWidget);
      },
    );

    testWidgets(
      'S-P1: RestaurantSelectionScreen shows General Market badge + icon + fullAddress',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
          status: RestaurantStatus.active,
          addressData: RestaurantAddressModel(
            fullAddress: 'Mariahilfer Str. 10, Wien',
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier([market], market),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) =>
                  const MaterialApp(home: RestaurantSelectionScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byIcon(Icons.local_grocery_store_rounded), findsOneWidget);
        expect(
          find.byKey(const ValueKey('restaurant-store-type-12')),
          findsOneWidget,
        );
        expect(find.text('Mariahilfer Str. 10, Wien'), findsOneWidget);
      },
    );

    testWidgets(
      'S-P1: OnboardingScreen localizes birthdate label and renders StoreTypeSelector',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        tester.view.physicalSize = const Size(390, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const market = RestaurantModel(
          id: '12',
          name: 'Vienna Biomarkt',
          storeType: 'GENERAL_MARKET',
          status: RestaurantStatus.active,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sharedPreferencesProvider.overrideWithValue(prefs),
              authProvider.overrideWith(_SpyAuthNotifier.new),
              onboardingProvider.overrideWith(_StubOnboardingNotifier.new),
              restaurantProvider.overrideWith(
                () => _SeededRestaurantNotifier([market], market),
              ),
            ],
            child: ScreenUtilInit(
              designSize: const Size(390, 844),
              builder: (_, _) => const MaterialApp(home: OnboardingScreen()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(
          find.text('${'onboarding.birthdate'.tr} (${'common.optional'.tr})'),
          findsOneWidget,
        );

        final pageView = tester.widget<PageView>(find.byType(PageView));
        pageView.controller?.jumpToPage(1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.byType(StoreTypeSelector), findsOneWidget);
      },
    );
  });
}
