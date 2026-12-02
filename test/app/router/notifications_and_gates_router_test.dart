import 'package:flutter_test/flutter_test.dart';
import 'package:teybatseller/app/router/app_router.dart';
import 'package:teybatseller/app/router/routes.dart';

void main() {
  group('AppRouter notification & standalone routes', () {
    test('matches Routes.notificationsCenter directly', () {
      final match = AppRouter.router.configuration.findMatch(
        Uri.parse(Routes.notificationsCenter),
      );
      expect(match.isNotEmpty, isTrue);
      expect(match.fullPath, Routes.notificationsCenter);
    });

    test('matches standalone protected routes directly', () {
      for (final path in <String>[
        Routes.addPromotion,
        Routes.editPromotionPath('12'),
        Routes.addCoupon,
        Routes.addRescueDeal,
        Routes.rescueDealPath('9'),
        Routes.editRescueDealPath('9'),
      ]) {
        final match = AppRouter.router.configuration.findMatch(Uri.parse(path));
        expect(match.isNotEmpty, isTrue, reason: 'Expected match for $path');
      }
    });
  });
}
