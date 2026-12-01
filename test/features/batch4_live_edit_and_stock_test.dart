import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teybatseller/app/router/routes.dart';
import 'package:teybatseller/core/i18n/i18n.dart';
import 'package:teybatseller/core/navigation/notification_router.dart';
import 'package:teybatseller/features/menu/application/menu_notifier.dart';
import 'package:teybatseller/features/menu/data/models/menu_item_model.dart';
import 'package:teybatseller/features/menu/presentation/widgets/compact_menu_grid_tile.dart';
import 'package:teybatseller/features/orders/data/models/food_checkout_model.dart';
import 'package:teybatseller/features/orders/data/models/order_model.dart';
import 'package:teybatseller/features/orders/presentation/widgets/change_request_history_card.dart';

void main() {
  group('Batch 4 models & serialization', () {
    test(
      'OrderModel parses paymentType, post-accept edit actions, latest_change_request, and change_request_history',
      () {
        final order = OrderModel.fromJson({
          'id': 8801,
          'status': 'ACCEPTED',
          'payment_type': 'CASH',
          'is_paid': false,
          'is_manual': false,
          'fulfillment_type': 'DELIVERY',
          'total_amount': '21.00',
          'cash_amount_due': '21.00',
          'created_at': '2026-12-01T12:00:00Z',
          'allowed_actions': [
            {'value': 'CHANGE_REQUEST', 'label': 'Propose change'},
            {'value': 'APPLY_CHANGE_OVERRIDE', 'label': 'Apply without waiting'},
            {'value': 'DISCARD_CHANGE_REQUEST', 'label': 'Discard change'},
            {'value': 'CANCELLED', 'label': 'Cancel order'},
          ],
          'pending_change_request': {
            'id': 'cr-1',
            'status': 'PENDING',
            'previous_total': '20.00',
            'proposed_total': '21.00',
            'delta_amount': '1.00',
            'reason': 'Size swap',
            'original_items': [
              {'item_id': 1, 'name': 'Olive Oil 1L', 'quantity': 1},
            ],
            'proposed_items': [
              {'item_id': 2, 'name': 'Reserve Olive Oil', 'quantity': 1},
            ],
            'requested_by_name': 'Market Owner',
            'created_at': '2026-12-01T12:05:00Z',
          },
          'latest_change_request': {
            'id': 'cr-0',
            'status': 'APPLIED',
            'previous_total': '20.00',
            'proposed_total': '19.00',
            'delta_amount': '-1.00',
            'reason': 'Called customer',
            'customer_note': 'Leave at reception',
            'applied_by_seller_override': true,
            'decided_by_name': 'Market Owner',
            'applied_at': '2026-12-01T12:10:00Z',
          },
          'change_request_history': [
            {
              'id': 'cr-0',
              'status': 'APPLIED',
              'previous_total': '20.00',
              'proposed_total': '19.00',
              'delta_amount': '-1.00',
              'customer_note': 'Leave at reception',
              'applied_by_seller_override': true,
              'decided_by_name': 'Market Owner',
            },
          ],
          'items': const [],
        });

        expect(order.paymentType, 'CASH');
        expect(order.isCashPayment, isTrue);
        expect(order.isCardPayment, isFalse);
        expect(order.canEditLiveOrder, isTrue);
        expect(order.canApplyChangeOverride, isTrue);
        expect(order.canDiscardChangeRequest, isTrue);
        expect(order.hasActiveChangeRequest, isTrue);
        expect(order.pendingChangeRequest?.originalItems.single.name, 'Olive Oil 1L');
        expect(
          order.pendingChangeRequest?.proposedItems.single.name,
          'Reserve Olive Oil',
        );
        expect(order.latestChangeRequest?.customerNote, 'Leave at reception');
        expect(order.latestChangeRequest?.appliedBySellerOverride, isTrue);
        expect(order.changeRequestHistory, hasLength(1));
        expect(order.resolvedChangeRequests, hasLength(1));
      },
    );

    test(
      'FoodPricePreviewRequest and FoodCheckoutRequest serialize allow_out_of_stock flag',
      () {
        final previewDefault = FoodPricePreviewRequest(
          restaurantId: 5,
          fulfillmentType: 'PICKUP',
          items: [CartItem(itemId: 10, quantity: 2)],
        );
        expect(previewDefault.toJson().containsKey('allow_out_of_stock'), isFalse);

        final previewOverride = FoodPricePreviewRequest(
          restaurantId: 5,
          fulfillmentType: 'PICKUP',
          items: [CartItem(itemId: 10, quantity: 2)],
          allowOutOfStock: true,
        );
        expect(previewOverride.toJson()['allow_out_of_stock'], isTrue);

        final checkoutOverride = FoodCheckoutRequest(
          restaurantId: 5,
          fulfillmentType: 'PICKUP',
          subtotalAmount: '14.00',
          deliveryFee: '0.00',
          totalAmount: '14.00',
          items: [CartItem(itemId: 10, quantity: 1)],
          allowOutOfStock: true,
        );
        expect(
          checkoutOverride.toSellerCheckoutJson()['allow_out_of_stock'],
          isTrue,
        );
      },
    );
  });

  group('Batch 4 notification routing', () {
    test('routes order_change_* and order events to order details', () {
      for (final type in const [
        'order_change_approved',
        'order_change_applied',
        'order_change_declined',
        'order_change_expired',
        'order_change_payment_required',
        'order_change_cancelled',
        'new_order',
        'order_cancelled',
      ]) {
        final target = resolveSellerNotificationTarget({
          'type': type,
          'order_id': '456',
        });
        expect(target.isOrderEvent, isTrue, reason: 'Failed for $type');
        expect(target.route, Routes.orderDetailsPath('456'));
      }
    });

    test('routes item_out_of_stock to menu item and supports exports/support/fallback', () {
      final zeroStock = resolveSellerNotificationTarget({
        'type': 'item_out_of_stock',
        'item_id': 91,
        'restaurant_id': 7,
      });
      expect(zeroStock.isItemEvent, isTrue);
      expect(zeroStock.itemId, '91');
      expect(zeroStock.route, Routes.menuItemPath('91'));

      final exportTarget = resolveSellerNotificationTarget({
        'type': 'monthly_export_ready',
        'export_id': '12',
      });
      expect(exportTarget.route, Routes.monthlyExports);

      final supportTarget = resolveSellerNotificationTarget({
        'type': 'support_message_from_staff',
        'ticket_id': 33,
        'message_id': 88,
      }, preferNotificationSupportRoute: false);
      expect(supportTarget.isSupportEvent, isTrue);
      expect(
        supportTarget.route,
        Routes.supportTicketDetailPath('33', messageId: 88),
      );

      final unknown = resolveSellerNotificationTarget({'type': 'unknown_event'});
      expect(unknown.route, Routes.notifications);
    });
  });

  group('Batch 4 catalog zero-stock & change-history UI', () {
    test('MenuState.availableOutOfStockCount counts available 0-stock items only', () {
      final state = MenuState(
        items: const [
          MenuItemModel(
            id: '1',
            name: 'Olive Oil',
            price: 12.0,
            categoryId: 'c1',
            isAvailable: true,
            stockQuantity: 0,
          ),
          MenuItemModel(
            id: '2',
            name: 'Vinegar',
            price: 6.0,
            categoryId: 'c1',
            isAvailable: false,
            stockQuantity: 0,
          ),
          MenuItemModel(
            id: '3',
            name: 'Honey',
            price: 9.0,
            categoryId: 'c1',
            isAvailable: true,
            stockQuantity: 5,
          ),
        ],
      );
      expect(state.outOfStockCount, 2);
      expect(state.availableOutOfStockCount, 1);
    });

    testWidgets(
      'ChangeRequestHistoryCard displays Seller Override badge, customer note, and item diffs',
      (tester) async {
        tester.view.physicalSize = const Size(420, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final entries = [
          OrderChangeRequestSummary(
            id: 'cr-ov',
            status: 'APPLIED',
            previousTotal: 20.0,
            proposedTotal: 19.0,
            deltaAmount: -1.0,
            reason: 'Confirmed by phone',
            customerNote: 'Please include napkins',
            appliedBySellerOverride: true,
            decidedByName: 'Store Manager',
            originalItems: const [
              OrderChangeItemSnapshot(name: 'Olive Oil 1L', quantity: 1),
            ],
            proposedItems: const [
              OrderChangeItemSnapshot(name: 'Olive Oil 750ml', quantity: 1),
            ],
            appliedAt: DateTime.utc(2026, 12, 1, 14, 30),
          ),
        ];

        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ChangeRequestHistoryCard(
                    requests: entries,
                    isDark: false,
                  ),
                ),
              ),
            ),
          ),
        );

        expect(
          find.text('orders.changeRequest.statusSellerOverride'.tr),
          findsOneWidget,
        );
        expect(find.text('Please include napkins'), findsOneWidget);
        expect(find.textContaining('Olive Oil 1L'), findsOneWidget);
        expect(find.textContaining('Olive Oil 750ml'), findsOneWidget);
        expect(find.textContaining('€20.00 -> €19.00'), findsOneWidget);
      },
    );

    testWidgets(
      'CompactMenuGridTile flags available 0-stock items clearly',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        const zeroAvailableItem = MenuItemModel(
          id: '42',
          name: 'Saffron Box',
          price: 14.0,
          categoryId: 'c1',
          isAvailable: true,
          stockQuantity: 0,
        );

        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            builder: (_, _) => MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 185,
                  height: 240,
                  child: CompactMenuGridTile(
                    item: zeroAvailableItem,
                    isGeneralMarket: true,
                    lowStockThreshold: 5,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey('grid-zero-stock-available-42')),
          findsOneWidget,
        );
        expect(find.text('menu.zeroStockStillAvailable'.tr), findsOneWidget);
      },
    );
  });
}
