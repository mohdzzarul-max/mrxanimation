import 'dart:math';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/models.dart';

class AdminOrder {
  final String id, orderNo, state;
  final DateTime createdAt;
  final int totalSen;
  final PaymentStatus payment;
  final FulfillmentStatus fulfillment;
  final String? reviewFlag;
  const AdminOrder({required this.id, required this.orderNo, required this.state, required this.createdAt, required this.totalSen, required this.payment, required this.fulfillment, this.reviewFlag});
  AdminOrder withFulfillment(FulfillmentStatus f) => AdminOrder(id: id, orderNo: orderNo, state: state, createdAt: createdAt, totalSen: totalSen, payment: payment, fulfillment: f, reviewFlag: reviewFlag);
}

class StockRow {
  final String variantId, productName;
  final int sizeMl, priceSen, onHand, reserved;
  const StockRow({required this.variantId, required this.productName, required this.sizeMl, required this.priceSen, required this.onHand, required this.reserved});
  int get available => onHand - reserved;
}

class AdminMember {
  final String userId, code;
  final int points;
  final DateTime joinedAt;
  const AdminMember({required this.userId, required this.code, required this.points, required this.joinedAt});
}

class Dashboard {
  final int paidSalesSen, paidOrders, toFulfil, needsReview, members;
  final List<(String, int)> topSellers;
  const Dashboard({required this.paidSalesSen, required this.paidOrders, required this.toFulfil, required this.needsReview, required this.members, required this.topSellers});
}

class AdminBanner {
  final String id, title;
  final bool active;
  const AdminBanner(this.id, this.title, this.active);
}

class AdminSettings {
  final bool shippingConfigured, rewardsEnabled;
  final List<ShippingRule> shipping;
  const AdminSettings({required this.shippingConfigured, required this.rewardsEnabled, required this.shipping});
}

/// Every mutation is server-audited in live mode (see admin_* RPCs). The UI never decides authority.
abstract class AdminApi {
  bool get isDemo;
  Future<bool> signInAdmin(String email, String password);
  Future<void> signOut();
  Future<Dashboard> dashboard(DateTime from, DateTime to);
  Future<List<AdminOrder>> orders();
  Future<void> setFulfillment(String orderId, FulfillmentStatus s, {String? courier, String? tracking});
  Future<List<StockRow>> stock();
  Future<void> adjustStock(String variantId, int delta, String reason);
  Future<List<AdminMember>> members();
  Future<void> adjustPoints(String userId, int delta, String reason);
  Future<List<AdminBanner>> banners();
  Future<AdminSettings> settings();
  Future<String> exportOrdersCsv(DateTime from, DateTime to);
}

String _d(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Demo data is labelled in the UI; nothing here reaches a database.
class DemoAdminApi implements AdminApi {
  @override
  bool get isDemo => true;
  final _rnd = Random(7);
  late List<AdminOrder> _orders = List.generate(14, (i) {
    final paid = i % 5 != 4;
    return AdminOrder(
      id: 'o$i', orderNo: 'RW-DEMO-${1001 + i}', state: const ['Selangor', 'Johor', 'Sabah', 'Penang'][i % 4],
      createdAt: DateTime(2026, 12, 1).add(Duration(hours: i * 7)), totalSen: 2900 + _rnd.nextInt(14000),
      payment: paid ? PaymentStatus.paid : (i == 4 ? PaymentStatus.needsReview : PaymentStatus.pending),
      fulfillment: i < 3 ? FulfillmentStatus.shipped : FulfillmentStatus.unfulfilled, reviewFlag: i == 4 ? 'late_payment' : null);
  });
  final _stock = [
    for (final (i, n) in ['Dosa Hitam', 'Takhta', 'Buruan', 'Mekar Liar'].indexed)
      for (final ml in [10, 50]) StockRow(variantId: 'v$i-$ml', productName: n, sizeMl: ml, priceSen: ml == 10 ? 1900 : 8900 + i * 500, onHand: 12 + i * 3, reserved: i == 1 ? 2 : 0)
  ];
  final _members = [for (var i = 0; i < 6; i++) AdminMember(userId: 'u$i', code: 'RW-${(128 + i).toString().padLeft(6, '0')}', points: 0, joinedAt: DateTime(2026, 11, 20 + i))];

  @override
  Future<bool> signInAdmin(String email, String password) async => true;
  @override
  Future<void> signOut() async {}
  @override
  Future<Dashboard> dashboard(DateTime from, DateTime to) async {
    final paid = _orders.where((o) => o.payment == PaymentStatus.paid);
    return Dashboard(paidSalesSen: paid.fold(0, (a, o) => a + o.totalSen), paidOrders: paid.length, toFulfil: paid.where((o) => o.fulfillment == FulfillmentStatus.unfulfilled || o.fulfillment == FulfillmentStatus.packing).length,
        needsReview: _orders.where((o) => o.payment == PaymentStatus.needsReview).length, members: _members.length, topSellers: const [('Dosa Hitam', 9), ('Takhta', 6), ('Buruan', 4)]);
  }

  @override
  Future<List<AdminOrder>> orders() async => List.of(_orders);
  @override
  Future<void> setFulfillment(String orderId, FulfillmentStatus s, {String? courier, String? tracking}) async {
    _orders = [for (final o in _orders) o.id == orderId ? o.withFulfillment(s) : o];
  }

  @override
  Future<List<StockRow>> stock() async => List.of(_stock);
  @override
  Future<void> adjustStock(String variantId, int delta, String reason) async {
    if (reason.trim().length < 3) throw Failure('reason_required');
    final i = _stock.indexWhere((r) => r.variantId == variantId);
    final r = _stock[i];
    if (r.onHand + delta < r.reserved) throw Failure('below_reserved');
    _stock[i] = StockRow(variantId: r.variantId, productName: r.productName, sizeMl: r.sizeMl, priceSen: r.priceSen, onHand: r.onHand + delta, reserved: r.reserved);
  }

  @override
  Future<List<AdminMember>> members() async => List.of(_members);
  @override
  Future<void> adjustPoints(String userId, int delta, String reason) async {
    if (reason.trim().length < 3) throw Failure('reason_required');
    final i = _members.indexWhere((m) => m.userId == userId);
    final m = _members[i];
    _members[i] = AdminMember(userId: m.userId, code: m.code, points: max(0, m.points + delta), joinedAt: m.joinedAt);
  }

  @override
  Future<List<AdminBanner>> banners() async => const [AdminBanner('b1', 'Edition 01 (demo)', true)];
  @override
  Future<AdminSettings> settings() async => const AdminSettings(shippingConfigured: true, rewardsEnabled: false, shipping: [ShippingRule(region: 'west', feeSen: 800, thresholdSen: 15000), ShippingRule(region: 'sabah', feeSen: 1500)]);
  @override
  Future<String> exportOrdersCsv(DateTime from, DateTime to) async => 'order_no,payment_status,total_rm\n${_orders.map((o) => '${o.orderNo},${o.payment.name},${(o.totalSen / 100).toStringAsFixed(2)}').join('\n')}\n';
}

class LiveAdminApi implements AdminApi {
  SupabaseClient get _c => Supabase.instance.client;
  @override
  bool get isDemo => false;

  static Failure _f(Object e) => Failure(e is PostgrestException ? e.message.trim() : 'network');

  @override
  Future<bool> signInAdmin(String email, String password) async {
    await _c.auth.signInWithPassword(email: email, password: password);
    // Authority comes from the admin_roles table only (RLS lets a user read their own row).
    final r = await _c.from('admin_roles').select('user_id').eq('user_id', _c.auth.currentUser!.id).maybeSingle();
    if (r == null) { await _c.auth.signOut(); return false; }
    return true;
  }

  @override
  Future<void> signOut() => _c.auth.signOut();

  @override
  Future<Dashboard> dashboard(DateTime from, DateTime to) async {
    try {
      final j = await _c.rpc('admin_dashboard', params: {'p_from': _d(from), 'p_to': _d(to)}) as Map<String, dynamic>;
      return Dashboard(paidSalesSen: (j['paid_sales_sen'] as num).toInt(), paidOrders: (j['paid_orders'] as num).toInt(), toFulfil: (j['to_fulfil'] as num).toInt(), needsReview: (j['needs_review'] as num).toInt(), members: (j['members'] as num).toInt(),
          topSellers: [for (final t in (j['top_sellers'] as List)) (t['name'] as String, (t['qty'] as num).toInt())]);
    } catch (e) { throw _f(e); }
  }

  PaymentStatus _pay(String s) => switch (s) { 'needs_review' => PaymentStatus.needsReview, _ => PaymentStatus.values.firstWhere((p) => p.name == s, orElse: () => PaymentStatus.pending) };

  @override
  Future<List<AdminOrder>> orders() async {
    try {
      final rows = await _c.from('orders').select('id,public_order_no,created_at,total_sen,payment_status,fulfillment_status,review_flag,address_snapshot').order('created_at', ascending: false).limit(200);
      return [for (final r in rows) AdminOrder(id: r['id'], orderNo: r['public_order_no'], state: (r['address_snapshot']?['state'] ?? '') as String, createdAt: DateTime.parse(r['created_at']), totalSen: r['total_sen'], payment: _pay(r['payment_status']), fulfillment: FulfillmentStatus.values.firstWhere((f) => f.name == r['fulfillment_status']), reviewFlag: r['review_flag'])];
    } catch (e) { throw _f(e); }
  }

  @override
  Future<void> setFulfillment(String orderId, FulfillmentStatus s, {String? courier, String? tracking}) async {
    try { await _c.rpc('admin_set_fulfillment', params: {'p_order': orderId, 'p_status': s.name, 'p_courier': courier, 'p_tracking': tracking}); } catch (e) { throw _f(e); }
  }

  @override
  Future<List<StockRow>> stock() async {
    try {
      final rows = await _c.from('variants').select('id,size_ml,price_sen,products(name),inventory(on_hand,reserved)').order('product_id');
      return [for (final r in rows) StockRow(variantId: r['id'], productName: r['products']['name'], sizeMl: r['size_ml'], priceSen: r['price_sen'], onHand: (r['inventory'] is Map ? r['inventory']['on_hand'] : (r['inventory'] as List?)?.firstOrNull?['on_hand']) ?? 0, reserved: (r['inventory'] is Map ? r['inventory']['reserved'] : (r['inventory'] as List?)?.firstOrNull?['reserved']) ?? 0)];
    } catch (e) { throw _f(e); }
  }

  @override
  Future<void> adjustStock(String variantId, int delta, String reason) async {
    try { await _c.rpc('admin_adjust_stock', params: {'p_variant': variantId, 'p_delta': delta, 'p_reason': reason}); } catch (e) { throw _f(e); }
  }

  @override
  Future<List<AdminMember>> members() async {
    try {
      final m = await _c.from('members').select('user_id,member_code,joined_at').order('joined_at', ascending: false).limit(200);
      final l = await _c.from('points_ledger').select('member_user_id,delta');
      final pts = <String, int>{};
      for (final r in l) { pts.update(r['member_user_id'], (v) => v + (r['delta'] as int), ifAbsent: () => r['delta'] as int); }
      return [for (final r in m) AdminMember(userId: r['user_id'], code: r['member_code'], points: pts[r['user_id']] ?? 0, joinedAt: DateTime.parse(r['joined_at']))];
    } catch (e) { throw _f(e); }
  }

  @override
  Future<void> adjustPoints(String userId, int delta, String reason) async {
    try { await _c.rpc('admin_adjust_points', params: {'p_user': userId, 'p_delta': delta, 'p_reason': reason}); } catch (e) { throw _f(e); }
  }

  @override
  Future<List<AdminBanner>> banners() async {
    try { final r = await _c.from('banners').select('id,title,active').order('sort_order'); return [for (final b in r) AdminBanner(b['id'], b['title'], b['active'])]; } catch (e) { throw _f(e); }
  }

  @override
  Future<AdminSettings> settings() async {
    try {
      final s = await _c.from('shipping_rules').select();
      final rules = [for (final r in s) ShippingRule(region: r['region'], feeSen: r['fee_sen'], thresholdSen: r['threshold_sen'], active: r['active'])];
      final rr = await _c.from('reward_rules').select('enabled').eq('id', 1).maybeSingle();
      return AdminSettings(shippingConfigured: rules.any((r) => r.active), rewardsEnabled: rr?['enabled'] == true, shipping: rules);
    } catch (e) { throw _f(e); }
  }

  @override
  Future<String> exportOrdersCsv(DateTime from, DateTime to) async {
    try { return await _c.rpc('admin_export_orders_csv', params: {'p_from': _d(from), 'p_to': _d(to)}) as String; } catch (e) { throw _f(e); }
  }
}
