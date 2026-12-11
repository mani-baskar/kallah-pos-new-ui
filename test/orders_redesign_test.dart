import 'package:app_kallah_pos/features/orders/orders_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OrdersService.shortOrderCode', () {
    test('formats sale_id into memorable 5-char O0001 code', () {
      expect(
        OrdersService.shortOrderCode({
          'sale_id': 1,
          'sale_no': 'ORD-1796138391229428-dca4e0',
        }),
        'O0001',
      );
      expect(
        OrdersService.shortOrderCode({
          'sale_id': 42,
          'sale_no': 'ORD-1796138408863990-17405c',
        }),
        'O0042',
      );
    });

    test('caps large sale_id to at most 5 characters', () {
      final code = OrdersService.shortOrderCode({'sale_id': 123456});
      expect(code.length, lessThanOrEqualTo(5));
      expect(code, '23456');
    });

    test('falls back to displayDocCode when sale_id is missing', () {
      final code = OrdersService.shortOrderCode({
        'sale_no': 'ORD-1796138391229428-dca4e0',
      });
      expect(code.length, lessThanOrEqualTo(5));
      expect(code.startsWith('O'), isTrue);
    });
  });
}
