import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'repository.dart';

/// DEMO ADAPTER. Illustrative catalogue, local-only accounts and a payment
/// simulator. Selected only when REWIND_MODE=demo (default). It is never used
/// in live mode and carries no real data, secrets or payments.
class DemoRepository implements Repository {
  DemoRepository(this._prefs, {this.latency = const Duration(milliseconds: 220), DateTime Function()? clock}) : _now = clock ?? (() => DateTime.now().toUtc()) {
    _load();
  }

  final SharedPreferences _prefs;
  final Duration latency;
  final DateTime Function() _now;
  static const reservationTtl = Duration(minutes: 15);

  @override
  bool get isDemo => true;

  // ---- persisted state ----
  final Map<String, Map<String, dynamic>> _users = {}; // email -> record
  String? _sessionEmail;
  final Map<String, List<Address>> _addresses = {};
  final List<_DemoOrder> _orders = [];
  final Map<String, String> _idempotency = {};
  final Map<String, int> _onHand = {};
  final Map<String, List<LedgerEntry>> _ledger = {};
  final Map<String, List<InboxItem>> _inbox = {};
  int _orderCounter = 0;
  bool simulateOffline = false;

  late final List<Product> _catalogue = _buildCatalogue();

  Future<void> _wait() async {
    if (simulateOffline) throw const Failure('offline');
    if (latency > Duration.zero) await Future<void>.delayed(latency);
  }

  static const _inspired = {
    'dosa-hitam': 'LV Ombre Nomade', 'takhta': 'Creed Aventus', 'buruan': 'Azzaro The Most Wanted EDP', 'mekar-liar': 'Marc-Antoine Barrois Tilia',
    'angin-kota': 'Imperial Bois', 'berteduh': 'Beach Hut Man', 'surat-rindu': 'Mon Paris', 'gadis-riuh': 'VS Bombshell',
  };

  /// Test hook (demo only).
  void demoSetStock(String variantId, int onHand) => _onHand[variantId] = onHand;

  // ---- catalogue ----
  List<Product> _buildCatalogue() {
    final base = DateTime.utc(2026, 11, 1);
    Variant v(String p, int ml, int price, int stock) => Variant(id: '$p-$ml', productId: p, sizeMl: ml, priceSen: price, available: stock);
    // Owner decision: every variant starts with 3 in stock.
    for (final p in const [
      ['dosa-hitam', 10, 1900, 3], ['dosa-hitam', 50, 5900, 3],
      ['takhta', 25, 3900, 3], ['takhta', 50, 5900, 3],
      ['buruan', 10, 1900, 3], ['buruan', 25, 3900, 3], ['buruan', 50, 5900, 3],
      ['mekar-liar', 50, 6500, 3], ['mekar-liar', 100, 10900, 3],
      ['angin-kota', 25, 3500, 3], ['angin-kota', 55, 6200, 3],
      ['berteduh', 50, 5900, 3], ['berteduh', 60, 6900, 3],
      ['surat-rindu', 10, 1900, 3], ['surat-rindu', 50, 6500, 3],
      ['gadis-riuh', 25, 3900, 3], ['gadis-riuh', 60, 6900, 3],
    ]) {
      _onHand.putIfAbsent('${p[0]}-${p[1]}', () => p[3] as int);
    }
    Product mk(String slug, String name, ScentFamily f, int pal, List<int> sizes, List<int> prices, List<String> accords, List<String> top, List<String> heart, List<String> bse, int paid, int day, {bool featured = false}) {
      return Product(
        id: slug,
        slug: slug,
        name: name,
        family: f,
        accords: accords,
        top: top,
        heart: heart,
        base: bse,
        descMs: 'Contoh penerangan. Penerangan sebenar akan ditulis dan disahkan oleh pemilik.',
        descEn: 'Sample description. The real copy will be written and approved by the owner.',
        variants: [for (var i = 0; i < sizes.length; i++) v(slug, sizes[i], prices[i], 0)],
        createdAt: base.add(Duration(days: day)),
        featured: featured,
        paidQty: paid,
        paletteIndex: pal,
        isDemo: true,
        inspiredBy: _inspired[slug],
      );
    }

    return [
      mk('dosa-hitam', 'DOSA HITAM', ScentFamily.woody, 0, [10, 50], [1900, 5900], ['Woody', 'Smoky'], ['Bergamot'], ['Cedar'], ['Vetiver'], 42, 8, featured: true),
      mk('takhta', 'TAKHTA', ScentFamily.amber, 1, [25, 50], [3900, 5900], ['Amber', 'Warm'], ['Pink pepper'], ['Labdanum'], ['Tonka'], 31, 7, featured: true),
      mk('buruan', 'BURUAN', ScentFamily.fresh, 2, [10, 25, 50], [1900, 3900, 5900], ['Fresh', 'Green'], ['Lemon'], ['Tea'], ['Musk'], 55, 6),
      mk('mekar-liar', 'MEKAR LIAR', ScentFamily.floral, 3, [50, 100], [6500, 10900], ['Floral', 'Powdery'], ['Mandarin'], ['Jasmine'], ['Sandalwood'], 12, 5),
      mk('angin-kota', 'ANGIN KOTA', ScentFamily.fresh, 4, [25, 55], [3500, 6200], ['Aquatic', 'Airy'], ['Grapefruit'], ['Sea salt'], ['Cedar'], 19, 4),
      mk('berteduh', 'BERTEDUH', ScentFamily.amber, 5, [50, 60], [5900, 6900], ['Resin', 'Soft'], ['Cardamom'], ['Benzoin'], ['Cashmeran'], 27, 3),
      mk('surat-rindu', 'SURAT RINDU', ScentFamily.floral, 6, [10, 50], [1900, 6500], ['Iris', 'Paper'], ['Pear'], ['Iris'], ['Musk'], 8, 2),
      mk('gadis-riuh', 'GADIS RIUH', ScentFamily.gourmand, 7, [25, 60], [3900, 6900], ['Sweet', 'Creamy'], ['Fig'], ['Vanilla'], ['Almond'], 3, 1),
    ];
  }

  Variant _liveVariant(Variant v) => Variant(id: v.id, productId: v.productId, sizeMl: v.sizeMl, priceSen: v.priceSen, available: max(0, (_onHand[v.id] ?? 0) - _reserved(v.id)), active: v.active);

  int _reserved(String variantId) {
    _expireReservations();
    var n = 0;
    for (final o in _orders) {
      if (o.payment == PaymentStatus.pending) {
        for (final i in o.items) {
          if (i.variantId == variantId) n += i.quantity;
        }
      }
    }
    return n;
  }

  void _expireReservations() {
    var changed = false;
    for (final o in _orders) {
      if (o.payment == PaymentStatus.pending && _now().isAfter(o.expiresAt)) {
        o.payment = PaymentStatus.expired;
        o.fulfillment = FulfillmentStatus.cancelled;
        changed = true;
      }
    }
    if (changed) _save();
  }

  @override
  Future<List<Product>> products() async {
    await _wait();
    return [
      for (final p in _catalogue)
        Product(
          id: p.id, slug: p.slug, name: p.name, family: p.family, accords: p.accords, top: p.top, heart: p.heart, base: p.base,
          descMs: p.descMs, descEn: p.descEn, imageUrls: p.imageUrls, createdAt: p.createdAt, featured: p.featured,
          paidQty: p.paidQty, paletteIndex: p.paletteIndex, isDemo: true, inspiredBy: p.inspiredBy,
          variants: [for (final v in p.variants) _liveVariant(v)],
        )
    ];
  }

  @override
  Future<List<PromoBanner>> banners() async {
    await _wait();
    final n = _now();
    return [
      PromoBanner(id: 'b1', title: 'Contoh tawaran', body: 'Gunakan kod DEMO10 untuk RM10 off bagi pembelian RM80 ke atas (demo).', cta: 'DEMO10', start: n.subtract(const Duration(days: 1)), end: n.add(const Duration(days: 30))),
      PromoBanner(id: 'b2', title: 'Tawaran tamat', body: 'Banner tamat tempoh tidak dipaparkan.', start: n.subtract(const Duration(days: 30)), end: n.subtract(const Duration(days: 2))),
    ].where((b) => b.activeAt(n)).toList();
  }

  @override
  Future<AppConfig> config() async => const AppConfig(
        isDemo: true,
        shippingConfigured: true,
        paymentsConfigured: true,
        rewardsEnabled: false,
        shipping: [
          ShippingRule(region: 'west', feeSen: 800, thresholdSen: 15000),
          ShippingRule(region: 'sabah', feeSen: 1500, thresholdSen: 15000),
          ShippingRule(region: 'sarawak', feeSen: 1500, thresholdSen: 15000),
          ShippingRule(region: 'labuan', feeSen: 1500, thresholdSen: 15000),
        ],
        whatsapp: null,
        supportEmail: null,
        privacyUrl: null,
        termsUrl: null,
        courierTrackingTemplates: {},
      );

  // ---- auth ----
  AuthUser _toUser(String email) {
    final u = _users[email]!;
    return AuthUser(
      id: u['id'] as String,
      email: email,
      name: u['name'] as String?,
      phone: u['phone'] as String?,
      emailVerified: u['verified'] as bool? ?? false,
      locale: u['locale'] as String? ?? 'ms',
      marketingOptIn: u['marketing'] as bool? ?? false,
      orderNotifications: u['orderNotif'] as bool? ?? true,
    );
  }

  AuthUser get _requireUser {
    final e = _sessionEmail;
    if (e == null || !_users.containsKey(e)) throw const Failure('auth_required');
    return _toUser(e);
  }

  @override
  Future<AuthUser?> restoreSession() async {
    final e = _sessionEmail;
    if (e == null || !_users.containsKey(e)) return null;
    return _toUser(e);
  }

  @override
  Future<AuthUser> signIn(String email, String password) async {
    await _wait();
    final e = email.trim().toLowerCase();
    final u = _users[e];
    if (u == null || u['pw'] != password) throw const Failure('invalid_credentials');
    if (u['verified'] != true) throw const Failure('email_not_verified');
    _sessionEmail = e;
    _ensureMember(e);
    await _save();
    return _toUser(e);
  }

  @override
  Future<AuthUser> signUp(String email, String password, String name, {required bool acceptedPolicy}) async {
    await _wait();
    if (!acceptedPolicy) throw const Failure('policy_required');
    final e = email.trim().toLowerCase();
    if (_users.containsKey(e)) throw const Failure('email_taken');
    _users[e] = {'id': 'u-${_users.length + 1}-${Random().nextInt(9999)}', 'pw': password, 'name': name.trim(), 'verified': false, 'seq': 127 + _users.length};
    await _save();
    return _toUser(e);
  }

  /// Demo only: stands in for tapping the verification link in the email.
  Future<void> demoVerifyEmail(String email) async {
    final u = _users[email.trim().toLowerCase()];
    if (u != null) {
      u['verified'] = true;
      await _save();
    }
  }

  @override
  Future<void> resendVerification(String email) async => _wait();

  @override
  Future<void> resetPassword(String email) async => _wait();

  @override
  Future<void> signOut() async {
    _sessionEmail = null;
    await _save();
  }

  @override
  Future<AuthUser> updateProfile({String? name, String? phone, String? locale, bool? marketingOptIn, bool? orderNotifications}) async {
    final user = _requireUser;
    final u = _users[user.email]!;
    if (name != null) u['name'] = name;
    if (phone != null) u['phone'] = phone;
    if (locale != null) u['locale'] = locale;
    if (marketingOptIn != null) u['marketing'] = marketingOptIn;
    if (orderNotifications != null) u['orderNotif'] = orderNotifications;
    await _save();
    return _toUser(user.email);
  }

  @override
  Future<void> requestAccountDeletion() async {
    final user = _requireUser;
    _users[user.email]!['deletionRequested'] = _now().toIso8601String();
    await _save();
    await _wait();
  }

  // ---- addresses ----
  @override
  Future<List<Address>> addresses() async {
    final u = _requireUser;
    return List.of(_addresses[u.id] ?? const []);
  }

  @override
  Future<Address> saveAddress(Address a) async {
    final u = _requireUser;
    if (!postcodeMatchesState(a.postcode, a.state)) throw const Failure('invalid_postcode');
    final list = _addresses.putIfAbsent(u.id, () => []);
    final saved = a.id.isEmpty ? Address(id: 'a-${DateTime.now().microsecondsSinceEpoch}', recipient: a.recipient, phone: a.phone, line1: a.line1, line2: a.line2, city: a.city, postcode: a.postcode, state: a.state) : a;
    final i = list.indexWhere((x) => x.id == saved.id);
    if (i >= 0) {
      list[i] = saved;
    } else {
      list.add(saved);
    }
    await _save();
    return saved;
  }

  @override
  Future<void> deleteAddress(String id) async {
    final u = _requireUser;
    _addresses[u.id]?.removeWhere((a) => a.id == id);
    await _save();
  }

  // ---- checkout ----
  @override
  Future<Quote> quote(QuoteRequest req) async {
    await _wait();
    final cfg = await config();
    final lines = <QuoteLine>[];
    var subtotal = 0;
    var priceChanged = false;
    for (final cl in req.lines) {
      Variant? lv;
      Product? prod;
      for (final p in _catalogue) {
        final v = p.variantById(cl.variantId);
        if (v != null) {
          lv = _liveVariant(v);
          prod = p;
        }
      }
      if (lv == null || prod == null || !lv.active) {
        lines.add(QuoteLine(variantId: cl.variantId, productName: '—', sizeMl: 0, qty: cl.qty, unitPriceSen: 0, maxQty: 0, issue: LineIssue.inactive));
        continue;
      }
      var issue = LineIssue.none;
      if (lv.available <= 0) {
        issue = LineIssue.outOfStock;
      } else if (cl.qty > lv.available) {
        issue = LineIssue.insufficientStock;
      } else if (cl.seenPriceSen != lv.priceSen) {
        issue = LineIssue.priceChanged;
        priceChanged = true;
      }
      lines.add(QuoteLine(variantId: lv.id, productName: prod.name, sizeMl: lv.sizeMl, qty: cl.qty, unitPriceSen: lv.priceSen, maxQty: lv.available, issue: issue));
      if (issue == LineIssue.none || issue == LineIssue.priceChanged) subtotal += lv.priceSen * cl.qty;
    }

    // voucher
    var discount = 0;
    var vstate = VoucherState.none;
    int? minSpend;
    final code = req.voucherCode?.trim().toUpperCase();
    if (code != null && code.isNotEmpty) {
      if (code == 'DEMO10') {
        minSpend = 8000;
        if (subtotal < minSpend) {
          vstate = VoucherState.minSpend;
        } else {
          vstate = VoucherState.applied;
          discount = 1000;
        }
      } else if (code == 'EXPIRED') {
        vstate = VoucherState.expired;
      } else {
        vstate = VoucherState.invalid;
      }
    }

    // shipping
    String? state = req.state;
    if (state == null && req.addressId != null) {
      final u = _sessionEmail == null ? null : _toUser(_sessionEmail!);
      final list = u == null ? const <Address>[] : (_addresses[u.id] ?? const []);
      for (final a in list) {
        if (a.id == req.addressId) state = a.state;
      }
    }
    var shipping = 0;
    var known = false;
    var free = false;
    String? blocked;
    if (!cfg.shippingConfigured) {
      blocked = 'shipping_unconfigured';
    } else if (state != null) {
      final region = myStates[state];
      final rule = cfg.shipping.where((r) => r.region == region && r.active).firstOrNull;
      if (rule == null) {
        blocked = 'unsupported_destination';
      } else {
        known = true;
        final after = subtotal - discount;
        if (rule.thresholdSen != null && after >= rule.thresholdSen!) {
          free = true;
        } else {
          shipping = rule.feeSen;
        }
      }
    }
    final total = max(0, subtotal - discount) + shipping;
    return Quote(lines: lines, subtotalSen: subtotal, shippingSen: shipping, discountSen: discount, totalSen: total, shippingKnown: known, freeShipping: free, voucher: vstate, voucherMinSpendSen: minSpend, priceChanged: priceChanged, blockedReason: blocked);
  }

  @override
  Future<PlaceOrderResult> placeOrder(QuoteRequest req, {required String idempotencyKey, required int confirmedTotalSen}) async {
    final user = _requireUser;
    if (!user.emailVerified) throw const Failure('email_not_verified');
    final existing = _idempotency[idempotencyKey];
    if (existing != null) return PlaceOrderResult(existing, 'demo://pay/$existing');
    if (req.lines.isEmpty) throw const Failure('empty_cart');
    final addr = (_addresses[user.id] ?? const []).where((a) => a.id == req.addressId).firstOrNull;
    if (addr == null) throw const Failure('address_required');
    final q = await quote(QuoteRequest(lines: req.lines, addressId: req.addressId, voucherCode: req.voucherCode));
    if (q.blockedReason != null) throw Failure(q.blockedReason!);
    if (q.hasBlockingIssue) throw const Failure('stock_changed');
    if (q.voucher == VoucherState.invalid || q.voucher == VoucherState.expired || q.voucher == VoucherState.minSpend) throw const Failure('voucher_invalid');
    if (q.totalSen != confirmedTotalSen) throw const Failure('price_changed');
    // Reserve atomically (single isolate = serialised). Stable order.
    final sorted = [...q.lines]..sort((a, b) => a.variantId.compareTo(b.variantId));
    for (final l in sorted) {
      final avail = (_onHand[l.variantId] ?? 0) - _reserved(l.variantId);
      if (avail < l.qty) throw const Failure('stock_changed');
    }
    _orderCounter++;
    final id = 'o-${_now().microsecondsSinceEpoch}';
    final no = 'RW-DEMO-${_orderCounter.toString().padLeft(4, '0')}';
    _orders.add(_DemoOrder(
      id: id, orderNo: no, userId: user.id, createdAt: _now(), expiresAt: _now().add(reservationTtl),
      items: [for (final l in q.lines) OrderItem(name: l.productName, sizeMl: l.sizeMl, quantity: l.qty, unitPriceSen: l.unitPriceSen, variantId: l.variantId, productId: l.variantId.split('-').sublist(0, l.variantId.split('-').length - 1).join('-'))],
      subtotal: q.subtotalSen, shipping: q.shippingSen, discount: q.discountSen, total: q.totalSen, address: addr,
    ));
    _idempotency[idempotencyKey] = id;
    await _save();
    await _wait();
    return PlaceOrderResult(id, 'demo://pay/$id');
  }

  /// DEMO ONLY: stands in for the verified Billplz callback.
  Future<void> demoSettle(String orderId, PaymentStatus outcome) async {
    final o = _orders.where((o) => o.id == orderId).firstOrNull;
    if (o == null) throw const Failure('not_found');
    _expireReservations();
    if (o.payment != PaymentStatus.pending) return; // idempotent: later events cannot downgrade/duplicate
    o.payment = outcome;
    if (outcome == PaymentStatus.paid) {
      for (final i in o.items) {
        _onHand[i.variantId] = max(0, (_onHand[i.variantId] ?? 0) - i.quantity);
      }
      o.fulfillment = FulfillmentStatus.unfulfilled;
      _inbox.putIfAbsent(o.userId, () => []).insert(0, InboxItem(id: 'i-${o.id}', title: 'Bayaran diterima', body: '${o.orderNo} (demo)', at: _now()));
    } else {
      o.fulfillment = FulfillmentStatus.cancelled;
    }
    await _save();
  }

  /// DEMO ONLY: advance fulfilment as the admin panel would.
  Future<void> demoAdvanceFulfillment(String orderId) async {
    final o = _orders.firstWhere((o) => o.id == orderId);
    if (o.payment != PaymentStatus.paid) return;
    switch (o.fulfillment) {
      case FulfillmentStatus.unfulfilled:
        o.fulfillment = FulfillmentStatus.packing;
      case FulfillmentStatus.packing:
        o.fulfillment = FulfillmentStatus.shipped;
        o.courier = 'Demo courier';
        o.trackingNo = 'DEMO${o.orderNo.replaceAll(RegExp(r'\D'), '')}';
      case FulfillmentStatus.shipped:
        o.fulfillment = FulfillmentStatus.delivered;
      default:
    }
    await _save();
  }

  Order _toOrder(_DemoOrder o) => Order(
        id: o.id, orderNo: o.orderNo, createdAt: o.createdAt, items: o.items, subtotalSen: o.subtotal, shippingSen: o.shipping,
        discountSen: o.discount, totalSen: o.total, payment: o.payment, fulfillment: o.fulfillment, address: o.address,
        courier: o.courier, trackingNo: o.trackingNo, isDemo: true,
      );

  @override
  Future<Order> order(String id) async {
    final u = _requireUser;
    await _wait();
    _expireReservations();
    final o = _orders.where((o) => o.id == id && o.userId == u.id).firstOrNull; // own orders only
    if (o == null) throw const Failure('not_found');
    return _toOrder(o);
  }

  @override
  Future<List<Order>> orders() async {
    final u = _requireUser;
    await _wait();
    _expireReservations();
    return [for (final o in _orders.reversed) if (o.userId == u.id) _toOrder(o)];
  }

  // ---- club ----
  void _ensureMember(String email) {
    final u = _users[email]!;
    if (u['verified'] != true) return;
    u['qr'] ??= _opaque();
    u['joined'] ??= _now().toIso8601String();
  }

  String _opaque() {
    const a = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    return List.generate(24, (_) => a[r.nextInt(a.length)]).join();
  }

  @override
  Future<Member?> member() async {
    final e = _sessionEmail;
    if (e == null) return null;
    await _wait();
    final u = _users[e]!;
    if (u['verified'] != true) return null;
    _ensureMember(e);
    await _save();
    final seq = (u['seq'] as int?) ?? 128;
    final pts = (_ledger[u['id']] ?? const []).fold<int>(0, (s, l) => s + l.delta);
    return Member(code: 'RW-${seq.toString().padLeft(6, '0')}', qrToken: u['qr'] as String, joinedAt: DateTime.parse(u['joined'] as String), points: pts);
  }

  @override
  Future<List<LedgerEntry>> ledger() async {
    final u = _requireUser;
    return List.of(_ledger[u.id] ?? const []);
  }

  @override
  Future<List<InboxItem>> inbox() async {
    final u = _requireUser;
    return List.of(_inbox[u.id] ?? const []);
  }

  // ---- persistence ----
  static const _key = 'rewind.demo.v1';

  Future<void> _save() async {
    await _prefs.setString(
      _key,
      jsonEncode({
        'users': _users,
        'session': _sessionEmail,
        'addresses': {for (final e in _addresses.entries) e.key: e.value.map((a) => a.toJson()).toList()},
        'orders': _orders.map((o) => o.toJson()).toList(),
        'idem': _idempotency,
        'onHand': _onHand,
        'counter': _orderCounter,
        'inbox': {for (final e in _inbox.entries) e.key: e.value.map((i) => {'id': i.id, 't': i.title, 'b': i.body, 'a': i.at.toIso8601String()}).toList()},
      }),
    );
  }

  void _load() {
    final raw = _prefs.getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      (j['users'] as Map<String, dynamic>).forEach((k, v) => _users[k] = Map<String, dynamic>.from(v as Map));
      _sessionEmail = j['session'] as String?;
      (j['addresses'] as Map<String, dynamic>).forEach((k, v) => _addresses[k] = [for (final a in v as List) Address.fromJson(Map<String, dynamic>.from(a as Map))]);
      _orders.addAll([for (final o in j['orders'] as List) _DemoOrder.fromJson(Map<String, dynamic>.from(o as Map))]);
      (j['idem'] as Map<String, dynamic>).forEach((k, v) => _idempotency[k] = v as String);
      (j['onHand'] as Map<String, dynamic>).forEach((k, v) => _onHand[k] = v as int);
      _orderCounter = j['counter'] as int? ?? 0;
      (j['inbox'] as Map<String, dynamic>? ?? {}).forEach((k, v) => _inbox[k] = [for (final i in v as List) InboxItem(id: i['id'], title: i['t'], body: i['b'], at: DateTime.parse(i['a']))]);
    } catch (_) {
      // corrupted demo state: start clean
    }
  }
}

class _DemoOrder {
  final String id, orderNo, userId;
  final DateTime createdAt, expiresAt;
  final List<OrderItem> items;
  final int subtotal, shipping, discount, total;
  final Address address;
  PaymentStatus payment;
  FulfillmentStatus fulfillment;
  String? courier, trackingNo;
  _DemoOrder({required this.id, required this.orderNo, required this.userId, required this.createdAt, required this.expiresAt, required this.items, required this.subtotal, required this.shipping, required this.discount, required this.total, required this.address, this.payment = PaymentStatus.pending, this.fulfillment = FulfillmentStatus.unfulfilled, this.courier, this.trackingNo});

  Map<String, dynamic> toJson() => {
        'id': id, 'no': orderNo, 'u': userId, 'c': createdAt.toIso8601String(), 'x': expiresAt.toIso8601String(),
        'items': [for (final i in items) {'n': i.name, 's': i.sizeMl, 'q': i.quantity, 'p': i.unitPriceSen, 'v': i.variantId, 'pid': i.productId}],
        'sub': subtotal, 'ship': shipping, 'disc': discount, 'tot': total, 'addr': address.toJson(),
        'pay': payment.name, 'ful': fulfillment.name, 'cour': courier, 'trk': trackingNo,
      };

  factory _DemoOrder.fromJson(Map<String, dynamic> j) => _DemoOrder(
        id: j['id'], orderNo: j['no'], userId: j['u'], createdAt: DateTime.parse(j['c']), expiresAt: DateTime.parse(j['x']),
        items: [for (final i in j['items'] as List) OrderItem(name: i['n'], sizeMl: i['s'], quantity: i['q'], unitPriceSen: i['p'], variantId: i['v'], productId: i['pid'])],
        subtotal: j['sub'], shipping: j['ship'], discount: j['disc'], total: j['tot'], address: Address.fromJson(Map<String, dynamic>.from(j['addr'])),
        payment: PaymentStatus.values.byName(j['pay']), fulfillment: FulfillmentStatus.values.byName(j['ful']), courier: j['cour'], trackingNo: j['trk'],
      );
}
