import 'package:flutter_test/flutter_test.dart';
import 'package:teybatseller/features/orders/data/models/food_checkout_model.dart';

void main() {
  group('Food order pricing payloads', () {
    const address = OrderAddressData(
      label: 'Test address',
      lat: '48.208174',
      lng: '16.373819',
      fullAddress: 'Stephansplatz 1, Vienna',
    );

    test('pricing preview contains pricing inputs only', () {
      const request = FoodPricePreviewRequest(
        restaurantId: 15,
        pickupAddressData: address,
        dropoffAddressData: address,
        tip: '1.50',
        items: [CartItem(itemId: 42, quantity: 2)],
        requestedVehicleType: VehicleType.bike,
        requestedDeliveryType: VehicleType.bike,
      );

      final json = request.toJson();

      expect(json, isNot(contains('customer_name')));
      expect(json, isNot(contains('customer_phone_number')));
      expect(json['restaurant_id'], 15);
      expect(json['tip'], '1.50');
      expect(json['items'], [
        {'item_id': 42, 'quantity': 2},
      ]);
    });

    test('checkout still includes customer identity', () {
      const request = FoodCheckoutRequest(
        restaurantId: 15,
        subtotalAmount: '18.00',
        deliveryFee: '3.00',
        totalAmount: '21.00',
        customerName: 'Test Customer',
        customerPhoneNumber: '+4390002',
        dropoffAddressData: address,
        items: [CartItem(itemId: 42, quantity: 2)],
      );

      final json = request.toJson();

      expect(json['customer_name'], 'Test Customer');
      expect(json['customer_phone_number'], '+4390002');
      expect(json['fulfillment_type'], 'DELIVERY');
    });

    test('pickup preview & seller checkout omit dropoff/vehicle and zero tip', () {
      const preview = FoodPricePreviewRequest(
        restaurantId: 15,
        fulfillmentType: 'PICKUP',
        dropoffAddressData: address,
        tip: '3.00',
        items: [CartItem(itemId: 42, quantity: 2)],
        requestedVehicleType: VehicleType.bike,
        requestedDeliveryType: VehicleType.bike,
      );

      final previewJson = preview.toJson();
      expect(previewJson['fulfillment_type'], 'PICKUP');
      expect(previewJson['tip'], '0.00');
      expect(previewJson, isNot(contains('dropoff_address')));
      expect(previewJson, isNot(contains('requested_vehicle_type')));
      expect(previewJson, isNot(contains('requested_delivery_type')));

      const pickupCheckout = FoodCheckoutRequest(
        restaurantId: 15,
        fulfillmentType: 'PICKUP',
        subtotalAmount: '18.00',
        deliveryFee: '0.00',
        tip: '2.00',
        totalAmount: '18.00',
        customerName: 'Walk-in Customer',
        customerPhoneNumber: '+4390002',
        dropoffAddressData: address,
        requestedVehicleType: VehicleType.car,
        couponCode: 'SAVE10',
        items: [CartItem(itemId: 42, quantity: 2)],
      );

      final checkoutJson = pickupCheckout.toSellerCheckoutJson();
      expect(checkoutJson['restaurant_id'], 15);
      expect(checkoutJson['fulfillment_type'], 'PICKUP');
      expect(checkoutJson['payment_type'], 'CASH');
      expect(checkoutJson['tip'], '0.00');
      expect(checkoutJson['coupon_code'], 'SAVE10');
      expect(checkoutJson['customer_phone_number'], '+4390002');
      expect(checkoutJson, isNot(contains('dropoff_address')));
      expect(checkoutJson, isNot(contains('requested_vehicle_type')));
    });
  });
}
