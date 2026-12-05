import 'package:flutter_test/flutter_test.dart';
import 'package:rewind/data/demo_repository.dart';
import 'package:rewind/data/models.dart';
import 'package:rewind/data/repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<DemoRepository> repo({DateTime Function()? clock}) async {
  SharedPreferences.setMockInitialValues({});
  return DemoRepository(await SharedPreferences.getInstance(), latency: Duration.zero, clock: clock);
}

Future<(DemoRepository, Address)> signedIn(DemoRepository r, {String email = 'a@example.com'}) async {
  await r.signUp(email, 'password1', 'Test', acceptedPolicy: true);
  await r.demoVerifyEmail(email);
  await r.signIn(email, 'password1');
  final a = await r.saveAddress(const Address(id: '', recipient: 'T', phone: '0123456789', line1: '1 Jalan', city: 'KL', postcode: '50000', state: 'Kuala Lumpur'));
  return (r, a);
}

void main() {
  group('money & validation', () {
    test('postcode vs state', () {
      expect(postcodeMatchesState('50000', 'Kuala Lumpur'), isTrue);
      expect(postcodeMatchesState('88000', 'Sabah'), isTrue);
      expect(postcodeMatchesState('50000', 'Sabah'), isFalse);
      expect(postcodeMatchesState('9300', 'Sarawak'), isFalse);
      expect(postcodeMatchesState('87000', 'Labuan'), isTrue);
    });
  });

  group('auth', () {
    test('register needs policy; unverified cannot sign in; wrong password rejected', () async {
      final r = await repo();
      await expectLater(() => r.signUp('x@e.com', 'password1', 'X', acceptedPolicy: false), throwsA(isA<Failure>()));
      await r.signUp('x@e.com', 'password1', 'X', acceptedPolicy: true);
      await expectLater(() => r.signIn('x@e.com', 'password1'), throwsA(predicate((e) => e is Failure && e.code == 'email_not_verified')));
      await r.demoVerifyEmail('x@e.com');
      await expectLater(() => r.signIn('x@e.com', 'bad'), throwsA(predicate((e) => e is Failure && e.code == 'invalid_credentials')));
      expect((await r.signIn('x@e.com', 'password1')).emailVerified, isTrue);
    });
    test('guest cannot read private data', () async {
      final r = await repo();
      await expectLater(() => r.orders(), throwsA(isA<Failure>()));
      await expectLater(() => r.addresses(), throwsA(isA<Failure>()));
      expect(await r.member(), isNull);
    });
    test('session persists across repository instances', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      final a = DemoRepository(p, latency: Duration.zero);
      await a.signUp('p@e.com', 'password1', 'P', acceptedPolicy: true);
      await a.demoVerifyEmail('p@e.com');
      await a.signIn('p@e.com', 'password1');
      final b = DemoRepository(p, latency: Duration.zero);
      expect((await b.restoreSession())?.email, 'p@e.com');
    });
  });

  group('quote', () {
    test('server prices, shipping rules, free shipping threshold, voucher', () async {
      final (r, a) = await signedIn(await repo());
      final one = await r.quote(QuoteRequest(lines: const [CartLine(variantId: 'dosa-hitam-50', qty: 1, seenPriceSen: 5900)], addressId: a.id));
      expect(one.subtotalSen, 5900);
      expect(one.shippingSen, 800);
      expect(one.totalSen, 6700);
      final big = await r.quote(QuoteRequest(lines: const [CartLine(variantId: 'dosa-hitam-50', qty: 3, seenPriceSen: 5900)], addressId: a.id));
      expect(big.freeShipping, isTrue);
      expect(big.shippingSen, 0);
      final v = await r.quote(QuoteRequest(lines: const [CartLine(variantId: 'dosa-hitam-50', qty: 2, seenPriceSen: 5900)], addressId: a.id, voucherCode: 'demo10'));
      expect(v.voucher, VoucherState.applied);
      expect(v.discountSen, 1000);
      final low = await r.quote(QuoteRequest(lines: const [CartLine(variantId: 'dosa-hitam-50', qty: 1, seenPriceSen: 5900)], addressId: a.id, voucherCode: 'DEMO10'));
      expect(low.voucher, VoucherState.minSpend);
      expect(low.discountSen, 0);
      final bad = await r.quote(QuoteRequest(lines: const [CartLine(variantId: 'dosa-hitam-50', qty: 1, seenPriceSen: 5900)], voucherCode: 'NOPE'));
      expect(bad.voucher, VoucherState.invalid);
    });
    test('client-supplied price is ignored; change is flagged', () async {
      final r = await repo();
      final q = await r.quote(const QuoteRequest(lines: [CartLine(variantId: 'dosa-hitam-50', qty: 1, seenPriceSen: 1)]));
      expect(q.subtotalSen, 5900);
      expect(q.priceChanged, isTrue);
    });
    test('out of stock, over-stock and unknown variants are flagged; no negative totals', () async {
      final r = await repo();
      r.demoSetStock('gadis-riuh-25', 0);
      final q = await r.quote(const QuoteRequest(lines: [
        CartLine(variantId: 'gadis-riuh-25', qty: 1, seenPriceSen: 3900),
        CartLine(variantId: 'takhta-50', qty: 99, seenPriceSen: 5900),
        CartLine(variantId: 'ghost-1', qty: 1, seenPriceSen: 100),
      ]));
      expect(q.lines.map((l) => l.issue), [LineIssue.outOfStock, LineIssue.insufficientStock, LineIssue.inactive]);
      expect(q.totalSen, 0);
      expect(q.hasBlockingIssue, isTrue);
    });
    test('unsupported destination blocked', () async {
      final r = await repo();
      final q = await r.quote(const QuoteRequest(lines: [CartLine(variantId: 'dosa-hitam-50', qty: 1, seenPriceSen: 5900)], state: 'Atlantis'));
      expect(q.blockedReason, 'unsupported_destination');
    });
  });

  group('checkout state machine', () {
    const line = CartLine(variantId: 'takhta-50', qty: 1, seenPriceSen: 5900);
    test('requires login + verified email', () async {
      final r = await repo();
      await expectLater(() => r.placeOrder(const QuoteRequest(lines: [line], addressId: 'x'), idempotencyKey: 'k', confirmedTotalSen: 6700), throwsA(predicate((e) => e is Failure && e.code == 'auth_required')));
    });
    test('amount must match server total (price change needs reconfirmation)', () async {
      final (r, a) = await signedIn(await repo());
      await expectLater(() => r.placeOrder(QuoteRequest(lines: const [line], addressId: a.id), idempotencyKey: 'k1', confirmedTotalSen: 100), throwsA(predicate((e) => e is Failure && e.code == 'price_changed')));
    });
    test('idempotency key returns the same order (one order per key)', () async {
      final (r, a) = await signedIn(await repo());
      final req = QuoteRequest(lines: const [line], addressId: a.id);
      final o1 = await r.placeOrder(req, idempotencyKey: 'same', confirmedTotalSen: 6700);
      final o2 = await r.placeOrder(req, idempotencyKey: 'same', confirmedTotalSen: 6700);
      expect(o1.orderId, o2.orderId);
      expect((await r.orders()).length, 1);
    });
    test('payment is pending until the (demo) server callback; client cannot mark paid', () async {
      final (r, a) = await signedIn(await repo());
      final res = await r.placeOrder(QuoteRequest(lines: const [line], addressId: a.id), idempotencyKey: 'k', confirmedTotalSen: 6700);
      expect((await r.order(res.orderId)).payment, PaymentStatus.pending);
    });
    test('concurrent last-stock: only one order gets the reservation', () async {
      final r = await repo();
      await r.signUp('a@e.com', 'password1', 'A', acceptedPolicy: true);
      await r.demoVerifyEmail('a@e.com');
      await r.signIn('a@e.com', 'password1');
      final a = await r.saveAddress(const Address(id: '', recipient: 'T', phone: '0123456789', line1: '1', city: 'KL', postcode: '50000', state: 'Kuala Lumpur'));
      // take stock of berteduh-60? it's 0. use takhta-50 (3 on hand) and race 2 orders of qty 2.
      const l2 = CartLine(variantId: 'takhta-50', qty: 2, seenPriceSen: 5900);
      final total = (await r.quote(QuoteRequest(lines: const [l2], addressId: a.id))).totalSen;
      final results = await Future.wait([
        r.placeOrder(QuoteRequest(lines: const [l2], addressId: a.id), idempotencyKey: 'k1', confirmedTotalSen: total).then((_) => 'ok', onError: (e) => (e as Failure).code),
        r.placeOrder(QuoteRequest(lines: const [l2], addressId: a.id), idempotencyKey: 'k2', confirmedTotalSen: total).then((_) => 'ok', onError: (e) => (e as Failure).code),
      ]);
      expect(results.where((x) => x == 'ok').length, 1);
      expect(results.where((x) => x == 'stock_changed').length, 1);
    });
    test('paid commits stock once; duplicate/late events are harmless; no downgrade', () async {
      final (r, a) = await signedIn(await repo());
      final res = await r.placeOrder(QuoteRequest(lines: const [line], addressId: a.id), idempotencyKey: 'k', confirmedTotalSen: 6700);
      final before = (await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available;
      await r.demoSettle(res.orderId, PaymentStatus.paid);
      await r.demoSettle(res.orderId, PaymentStatus.paid); // duplicate
      await r.demoSettle(res.orderId, PaymentStatus.failed); // out-of-order stale event
      final after = (await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available;
      expect((await r.order(res.orderId)).payment, PaymentStatus.paid);
      expect(after, before); // reserved(1) -> committed(1): available unchanged, never double-decremented
      expect(before - after, 0);
    });
    test('failed/cancelled releases the reservation', () async {
      final (r, a) = await signedIn(await repo());
      final base = (await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available;
      final res = await r.placeOrder(QuoteRequest(lines: const [line], addressId: a.id), idempotencyKey: 'k', confirmedTotalSen: 6700);
      expect((await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available, base - 1);
      await r.demoSettle(res.orderId, PaymentStatus.cancelled);
      expect((await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available, base);
    });
    test('unpaid reservation expires and stock is released', () async {
      var now = DateTime.utc(2026, 12, 1, 10);
      final (r, a) = await signedIn(await repo(clock: () => now));
      final base = (await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available;
      final res = await r.placeOrder(QuoteRequest(lines: const [line], addressId: a.id), idempotencyKey: 'k', confirmedTotalSen: 6700);
      now = now.add(const Duration(minutes: 16));
      expect((await r.order(res.orderId)).payment, PaymentStatus.expired);
      expect((await r.products()).firstWhere((p) => p.slug == 'takhta').variantById('takhta-50')!.available, base);
    });
    test('user B cannot read user A orders', () async {
      final (r, a) = await signedIn(await repo());
      final res = await r.placeOrder(QuoteRequest(lines: const [line], addressId: a.id), idempotencyKey: 'k', confirmedTotalSen: 6700);
      await r.signOut();
      await r.signUp('b@e.com', 'password1', 'B', acceptedPolicy: true);
      await r.demoVerifyEmail('b@e.com');
      await r.signIn('b@e.com', 'password1');
      await expectLater(() => r.order(res.orderId), throwsA(predicate((e) => e is Failure && e.code == 'not_found')));
      expect(await r.orders(), isEmpty);
    });
  });

  group('club', () {
    test('member id stable and unique; qr token opaque; rewards disabled -> no points', () async {
      final (r, a) = await signedIn(await repo(), email: 'c@e.com');
      final m1 = await r.member();
      final m2 = await r.member();
      expect(m1!.code, m2!.code);
      expect(m1.qrToken, m2.qrToken);
      expect(m1.qrToken.contains('c@e.com'), isFalse);
      expect(m1.qrToken.length, greaterThanOrEqualTo(20));
      final res = await r.placeOrder(QuoteRequest(lines: const [CartLine(variantId: 'takhta-50', qty: 1, seenPriceSen: 5900)], addressId: a.id), idempotencyKey: 'k', confirmedTotalSen: 6700);
      await r.demoSettle(res.orderId, PaymentStatus.paid);
      expect((await r.member())!.points, 0);
      expect(await r.ledger(), isEmpty);
      await r.signOut();
      await r.signUp('d@e.com', 'password1', 'D', acceptedPolicy: true);
      await r.demoVerifyEmail('d@e.com');
      await r.signIn('d@e.com', 'password1');
      expect((await r.member())!.code, isNot(m1.code));
    });
  });

  group('catalogue', () {
    test('seed names; every variant starts with 3 in stock (owner decision); inspired-by reference present', () async {
      final r = await repo();
      final p = await r.products();
      expect(p.every((e) => e.inspiredBy != null), isTrue);
      expect(p.expand((e) => e.variants).every((v) => v.available == 3), isTrue);
      expect(p.map((e) => e.name), containsAll(['DOSA HITAM', 'TAKHTA', 'BURUAN', 'MEKAR LIAR', 'ANGIN KOTA', 'BERTEDUH', 'SURAT RINDU', 'GADIS RIUH']));
      for (final prod in p) {
        for (final v in prod.variants) {
          expect([10, 25, 50, 55, 60, 100], contains(v.sizeMl));
          expect(v.priceSen, greaterThan(0));
        }
      }
    });
    test('offline simulation surfaces a failure', () async {
      final r = await repo();
      r.simulateOffline = true;
      await expectLater(() => r.products(), throwsA(predicate((e) => e is Failure && e.code == 'offline')));
    });
  });
}
