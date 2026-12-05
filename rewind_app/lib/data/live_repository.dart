import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'models.dart';
import 'repository.dart';

/// LIVE ADAPTER (Supabase). Requires its own NEW Supabase project:
///   --dart-define=REWIND_MODE=live
///   --dart-define=SUPABASE_URL=https://REF.supabase.co
///   --dart-define=SUPABASE_ANON_KEY=ANON_KEY   (public by design; RLS protects data)
/// No service-role key, Billplz secret or admin credential is ever compiled in.
class LiveRepository implements Repository {
  LiveRepository._(this._db);
  final sb.SupabaseClient _db;

  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _anon = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get configured => _url.isNotEmpty && _anon.isNotEmpty;

  static Future<LiveRepository> create() async {
    if (!configured) throw const Failure('not_configured');
    await sb.Supabase.initialize(url: _url, publishableKey: _anon);
    return LiveRepository._(sb.Supabase.instance.client);
  }

  @override
  bool get isDemo => false;

  Failure _fail(Object e) {
    if (e is Failure) return e;
    if (e is sb.AuthException) {
      final m = e.message.toLowerCase();
      if (m.contains('not confirmed')) return const Failure('email_not_verified');
      if (m.contains('invalid login')) return const Failure('invalid_credentials');
      if (m.contains('already')) return const Failure('email_taken');
      return Failure('auth', e.message);
    }
    if (e is sb.PostgrestException) {
      // RPCs raise exceptions whose message is a stable machine code, e.g. 'stock_changed'.
      final code = e.message.trim();
      if (RegExp(r'^[a-z_]{3,40}$').hasMatch(code)) return Failure(code);
      return const Failure('server');
    }
    if (e is sb.FunctionException) {
      final d = e.details;
      if (d is Map && d['error'] is String) return Failure(d['error'] as String);
      return const Failure('server');
    }
    return const Failure('offline');
  }

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } catch (e) {
      throw _fail(e);
    }
  }

  // ---- catalogue ----
  @override
  Future<List<Product>> products() => _guard(() async {
        final rows = await _db.from('products').select('id, slug, name, scent_family, accords, notes_top, notes_heart, notes_base, description_ms, description_en, inspired_by, featured, created_at, product_images(storage_path, sort_order), variants(id, size_ml, price_sen, active)').eq('active', true);
        final avail = {for (final r in await _db.from('variant_availability').select()) r['variant_id'] as String: (r['available'] as num).toInt()};
        final sales = {for (final r in await _db.from('product_sales').select()) r['product_id'] as String: (r['paid_qty'] as num).toInt()};
        return [
          for (final r in rows)
            Product(
              id: r['id'] as String,
              slug: r['slug'] as String,
              name: r['name'] as String,
              family: ScentFamily.values.firstWhere((f) => f.name == r['scent_family'], orElse: () => ScentFamily.woody),
              accords: List<String>.from(r['accords'] ?? const []),
              inspiredBy: r['inspired_by'] as String?,
              top: List<String>.from(r['notes_top'] ?? const []),
              heart: List<String>.from(r['notes_heart'] ?? const []),
              base: List<String>.from(r['notes_base'] ?? const []),
              descMs: r['description_ms'] as String?,
              descEn: r['description_en'] as String?,
              featured: r['featured'] == true,
              createdAt: DateTime.parse(r['created_at'] as String),
              paidQty: sales[r['id']] ?? 0,
              paletteIndex: (r['slug'] as String).hashCode.abs() % 8,
              imageUrls: [
                for (final i in ([...(r['product_images'] as List)]..sort((a, b) => (a['sort_order'] as int).compareTo(b['sort_order'] as int)))) _db.storage.from('product-images').getPublicUrl(i['storage_path'] as String)
              ],
              variants: [for (final v in r['variants'] as List) Variant(id: v['id'] as String, productId: r['id'] as String, sizeMl: v['size_ml'] as int, priceSen: v['price_sen'] as int, available: avail[v['id']] ?? 0, active: v['active'] == true)],
            )
        ];
      });

  @override
  Future<List<PromoBanner>> banners() => _guard(() async {
        final now = DateTime.now().toUtc().toIso8601String();
        final rows = await _db.from('banners').select().eq('active', true).or('starts_at.is.null,starts_at.lte.$now').or('ends_at.is.null,ends_at.gt.$now');
        return [for (final r in rows) PromoBanner(id: r['id'] as String, title: r['title'] as String, body: (r['body'] ?? '') as String, cta: r['cta'] as String?, start: r['starts_at'] == null ? null : DateTime.parse(r['starts_at']), end: r['ends_at'] == null ? null : DateTime.parse(r['ends_at']))];
      });

  @override
  Future<AppConfig> config() => _guard(() async {
        final j = Map<String, dynamic>.from(await _db.rpc('public_config') as Map);
        final shipping = [for (final r in (j['shipping'] as List? ?? const [])) ShippingRule(region: r['region'], feeSen: r['fee_sen'], thresholdSen: r['threshold_sen'], active: r['active'] == true)];
        return AppConfig(
          isDemo: false,
          shippingConfigured: shipping.any((r) => r.active),
          paymentsConfigured: j['payments_enabled'] == true,
          rewardsEnabled: j['rewards_enabled'] == true,
          shipping: shipping,
          whatsapp: j['whatsapp'] as String?,
          supportEmail: j['support_email'] as String?,
          privacyUrl: j['privacy_url'] as String?,
          termsUrl: j['terms_url'] as String?,
          courierTrackingTemplates: Map<String, String>.from(j['couriers'] ?? const {}),
        );
      });

  // ---- auth ----
  AuthUser? _map(sb.User? u, [Map<String, dynamic>? p]) {
    if (u == null) return null;
    return AuthUser(
      id: u.id,
      email: u.email ?? '',
      name: (p?['display_name'] ?? u.userMetadata?['name']) as String?,
      phone: p?['phone'] as String?,
      emailVerified: u.emailConfirmedAt != null,
      locale: (p?['locale'] ?? 'ms') as String,
      marketingOptIn: p?['marketing_opt_in'] == true,
      orderNotifications: p?['order_notifications'] != false,
    );
  }

  Future<AuthUser?> _withProfile() async {
    final u = _db.auth.currentUser;
    if (u == null) return null;
    final p = await _db.from('profiles').select().eq('user_id', u.id).maybeSingle();
    return _map(u, p);
  }

  @override
  Future<AuthUser?> restoreSession() => _guard(() async => _db.auth.currentSession == null ? null : await _withProfile());

  @override
  Future<AuthUser> signIn(String email, String password) => _guard(() async {
        await _db.auth.signInWithPassword(email: email.trim(), password: password);
        return (await _withProfile())!;
      });

  @override
  Future<AuthUser> signUp(String email, String password, String name, {required bool acceptedPolicy}) => _guard(() async {
        if (!acceptedPolicy) throw const Failure('policy_required');
        final r = await _db.auth.signUp(email: email.trim(), password: password, data: {'name': name.trim(), 'policy_accepted': true});
        return _map(r.user)!;
      });

  @override
  Future<void> resendVerification(String email) => _guard(() async => _db.auth.resend(type: sb.OtpType.signup, email: email.trim()));

  @override
  Future<void> resetPassword(String email) => _guard(() async => _db.auth.resetPasswordForEmail(email.trim()));

  @override
  Future<void> signOut() => _guard(() async => _db.auth.signOut());

  @override
  Future<AuthUser> updateProfile({String? name, String? phone, String? locale, bool? marketingOptIn, bool? orderNotifications}) => _guard(() async {
        final u = _db.auth.currentUser;
        if (u == null) throw const Failure('auth_required');
        final patch = <String, dynamic>{
          'display_name': ?name,
          'phone': ?phone,
          'locale': ?locale,
          'marketing_opt_in': ?marketingOptIn,
          'order_notifications': ?orderNotifications,
        };
        if (patch.isNotEmpty) await _db.from('profiles').update(patch).eq('user_id', u.id);
        return (await _withProfile())!;
      });

  @override
  Future<void> requestAccountDeletion() => _guard(() async => _db.rpc('request_account_deletion'));

  // ---- addresses ----
  Address _addr(Map<String, dynamic> r) => Address(id: r['id'] as String, recipient: r['recipient'] as String, phone: r['phone'] as String, line1: r['line1'] as String, line2: (r['line2'] ?? '') as String, city: r['city'] as String, postcode: r['postcode'] as String, state: r['state'] as String);

  @override
  Future<List<Address>> addresses() => _guard(() async => [for (final r in await _db.from('addresses').select().order('created_at')) _addr(r)]);

  @override
  Future<Address> saveAddress(Address a) => _guard(() async {
        if (!postcodeMatchesState(a.postcode, a.state)) throw const Failure('invalid_postcode');
        final row = {'recipient': a.recipient, 'phone': a.phone, 'line1': a.line1, 'line2': a.line2, 'city': a.city, 'postcode': a.postcode, 'state': a.state};
        final r = a.id.isEmpty ? await _db.from('addresses').insert(row).select().single() : await _db.from('addresses').update(row).eq('id', a.id).select().single();
        return _addr(r);
      });

  @override
  Future<void> deleteAddress(String id) => _guard(() async => _db.from('addresses').delete().eq('id', id));

  // ---- checkout ----
  Map<String, dynamic> _req(QuoteRequest r) => {
        'lines': [for (final l in r.lines) {'variant_id': l.variantId, 'qty': l.qty, 'seen_price_sen': l.seenPriceSen}],
        'address_id': r.addressId,
        'state': r.state,
        'voucher': r.voucherCode,
      };

  @override
  Future<Quote> quote(QuoteRequest req) => _guard(() async {
        final j = Map<String, dynamic>.from(await _db.rpc('quote_order', params: {'p': _req(req)}) as Map);
        return Quote(
          lines: [
            for (final l in j['lines'] as List)
              QuoteLine(variantId: l['variant_id'], productName: l['name'], sizeMl: l['size_ml'], qty: l['qty'], unitPriceSen: l['unit_price_sen'], maxQty: l['max_qty'], issue: LineIssue.values.firstWhere((i) => i.name == _camel(l['issue'] as String), orElse: () => LineIssue.none))
          ],
          subtotalSen: j['subtotal_sen'],
          shippingSen: j['shipping_sen'],
          discountSen: j['discount_sen'],
          totalSen: j['total_sen'],
          shippingKnown: j['shipping_known'] == true,
          freeShipping: j['free_shipping'] == true,
          voucher: VoucherState.values.firstWhere((v) => v.name == _camel(j['voucher'] as String), orElse: () => VoucherState.none),
          voucherMinSpendSen: j['voucher_min_spend_sen'],
          priceChanged: j['price_changed'] == true,
          blockedReason: j['blocked_reason'] as String?,
        );
      });

  String _camel(String s) => s.replaceAllMapped(RegExp(r'_([a-z])'), (m) => m[1]!.toUpperCase());

  @override
  Future<PlaceOrderResult> placeOrder(QuoteRequest req, {required String idempotencyKey, required int confirmedTotalSen}) => _guard(() async {
        final r = await _db.functions.invoke('create-order', body: {..._req(req), 'idempotency_key': idempotencyKey, 'confirmed_total_sen': confirmedTotalSen});
        final d = Map<String, dynamic>.from(r.data as Map);
        return PlaceOrderResult(d['order_id'] as String, d['payment_url'] as String);
      });

  Order _order(Map<String, dynamic> r) {
    final ship = (r['shipments'] as List?)?.cast<Map<String, dynamic>>().firstOrNull;
    return Order(
      id: r['id'] as String,
      orderNo: r['public_order_no'] as String,
      createdAt: DateTime.parse(r['created_at'] as String),
      items: [for (final i in r['order_items'] as List) OrderItem(name: i['name_snapshot'], sizeMl: i['size_ml'], quantity: i['quantity'], unitPriceSen: i['unit_price_sen'], variantId: i['variant_id'] ?? '', productId: '')],
      subtotalSen: r['subtotal_sen'],
      shippingSen: r['shipping_sen'],
      discountSen: r['discount_sen'],
      totalSen: r['total_sen'],
      payment: PaymentStatus.values.firstWhere((p) => p.name == _camel(r['payment_status'] as String), orElse: () => PaymentStatus.pending),
      fulfillment: FulfillmentStatus.values.firstWhere((p) => p.name == r['fulfillment_status'], orElse: () => FulfillmentStatus.unfulfilled),
      address: Address.fromJson({'id': '', ...Map<String, dynamic>.from(r['address_snapshot'] as Map)}),
      courier: ship?['courier'] as String?,
      trackingNo: ship?['tracking_no'] as String?,
    );
  }

  static const _orderSel = '*, order_items(*), shipments(courier, tracking_no)';

  @override
  Future<Order> order(String id) => _guard(() async => _order(await _db.from('orders').select(_orderSel).eq('id', id).single()));

  @override
  Future<List<Order>> orders() => _guard(() async => [for (final r in await _db.from('orders').select(_orderSel).order('created_at', ascending: false)) _order(r)]);

  // ---- club ----
  @override
  Future<Member?> member() => _guard(() async {
        final r = await _db.rpc('ensure_member');
        if (r == null) return null;
        final m = Map<String, dynamic>.from(r as Map);
        return Member(code: m['member_code'], qrToken: m['qr_token'], joinedAt: DateTime.parse(m['joined_at']), points: (m['points'] ?? 0) as int, tier: m['tier'] as String?);
      });

  @override
  Future<List<LedgerEntry>> ledger() => _guard(() async => [for (final r in await _db.from('points_ledger').select().order('created_at', ascending: false)) LedgerEntry(DateTime.parse(r['created_at']), r['delta'] as int, (r['reason'] ?? '') as String)]);

  @override
  Future<List<InboxItem>> inbox() => _guard(() async => [for (final r in await _db.from('notification_inbox').select().order('created_at', ascending: false)) InboxItem(id: r['id'] as String, title: (r['payload']?['title'] ?? '') as String, body: (r['payload']?['body'] ?? '') as String, at: DateTime.parse(r['created_at']), read: r['read_at'] != null)]);
}
