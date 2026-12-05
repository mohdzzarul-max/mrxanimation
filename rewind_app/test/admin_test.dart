import 'package:flutter_test/flutter_test.dart';
import 'package:rewind/admin/admin_api.dart';
import 'package:rewind/data/models.dart';

void main() {
  test('demo admin: stock adjust requires a reason and cannot go below reserved', () async {
    final a = DemoAdminApi();
    final s = (await a.stock()).firstWhere((r) => r.reserved > 0);
    await expectLater(a.adjustStock(s.variantId, 1, ''), throwsA(isA<Failure>()));
    await expectLater(a.adjustStock(s.variantId, -(s.onHand), 'cycle count'), throwsA(isA<Failure>()));
    await a.adjustStock(s.variantId, 3, 'cycle count');
    expect((await a.stock()).firstWhere((r) => r.variantId == s.variantId).onHand, s.onHand + 3);
  });
  test('demo admin: fulfilment + dashboard consistency', () async {
    final a = DemoAdminApi();
    final before = await a.dashboard(DateTime(2026, 12, 1), DateTime(2026, 12, 31));
    final o = (await a.orders()).firstWhere((o) => o.payment == PaymentStatus.paid && o.fulfillment == FulfillmentStatus.unfulfilled);
    await a.setFulfillment(o.id, FulfillmentStatus.shipped);
    final after = await a.dashboard(DateTime(2026, 12, 1), DateTime(2026, 12, 31));
    expect(after.toFulfil, before.toFulfil - 1);
    expect(after.paidSalesSen, before.paidSalesSen);
  });
  test('demo admin: points never go negative, reason required', () async {
    final a = DemoAdminApi();
    final m = (await a.members()).first;
    await expectLater(a.adjustPoints(m.userId, 5, ' '), throwsA(isA<Failure>()));
    await a.adjustPoints(m.userId, -50, 'correction');
    expect((await a.members()).first.points, 0);
  });
  test('demo CSV has no PII columns', () async {
    final csv = await DemoAdminApi().exportOrdersCsv(DateTime(2026, 12, 1), DateTime(2026, 12, 31));
    expect(csv.split('\n').first, isNot(contains('email')));
    expect(csv.split('\n').first, isNot(contains('phone')));
  });
}
