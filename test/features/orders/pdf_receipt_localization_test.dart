import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teybatseller/core/i18n/i18n.dart';
import 'package:teybatseller/features/orders/data/models/order_model.dart';
import 'package:teybatseller/features/orders/data/services/pdf_receipt_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final sampleOrder = OrderModel.fromJson({
    'id': 123,
    'status': 'ACCEPTED',
    'customer_name': 'Samir',
    'customer_phone': '+43660111222',
    'subtotal_amount': '18.00',
    'delivery_fee': '4.00',
    'total_amount': '22.00',
    'is_paid': true,
    'created_at': '2026-04-01T10:30:00Z',
    'items': [
      {
        'id': 1,
        'name': 'Margherita',
        'quantity': 2,
        'item_price': '9.00',
      },
    ],
  });

  test('generates PDF receipt cleanly in English and Arabic RTL', () async {
    await TranslationService.instance.load(const Locale('en'));
    final enBytes = await PdfReceiptService.generateReceipt(
      sampleOrder,
      restaurantName: 'TaybGo Grill',
      restaurantAddress: 'Main St 1',
      restaurantPhone: '+43123456',
    );
    expect(enBytes.length, greaterThan(500));

    await TranslationService.instance.load(const Locale('ar'));
    final arBytes = await PdfReceiptService.generateReceipt(
      sampleOrder,
      restaurantName: 'مطعم طيب جو',
      restaurantAddress: 'الشارع الرئيسي 1',
      restaurantPhone: '+43123456',
    );
    expect(arBytes.length, greaterThan(500));
    expect(arBytes, isNot(equals(enBytes)));

    await TranslationService.instance.load(const Locale('en'));
  });
}
