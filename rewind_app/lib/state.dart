import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/i18n.dart';
import 'core/money.dart';
import 'data/models.dart';
import 'data/repository.dart';

/// Build-time mode: `--dart-define=REWIND_MODE=live` for production.
const rewindMode = String.fromEnvironment('REWIND_MODE', defaultValue: 'demo');
/// Owner decision: show the "inspired by" reference on product pages. Set false to hide everywhere (data stays).
/// Naming other brands carries trademark / comparative-advertising risk if you sell commercially.
const showInspiredBy = true;
const isDemoBuild = rewindMode != 'live';

final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));
final repositoryProvider = Provider<Repository>((ref) => throw UnimplementedError('override in main'));

// ---------- locale ----------
class LocaleNotifier extends Notifier<String> {
  @override
  String build() => ref.read(prefsProvider).getString('rewind.lang') ?? 'ms';
  Future<void> set(String lang) async {
    state = lang;
    await ref.read(prefsProvider).setString('rewind.lang', lang);
    if (ref.read(authProvider).value != null) {
      unawaited(ref.read(repositoryProvider).updateProfile(locale: lang).then((_) {}, onError: (_) {}));
    }
  }
}

final localeProvider = NotifierProvider<LocaleNotifier, String>(LocaleNotifier.new);
final stringsProvider = Provider<Strings>((ref) => Strings(ref.watch(localeProvider)));

// ---------- catalogue ----------
final catalogueProvider = FutureProvider<List<Product>>((ref) => ref.watch(repositoryProvider).products());
final bannersProvider = FutureProvider<List<PromoBanner>>((ref) => ref.watch(repositoryProvider).banners());
final configProvider = FutureProvider<AppConfig>((ref) => ref.watch(repositoryProvider).config());

final productBySlugProvider = Provider.family<AsyncValue<Product?>, String>((ref, slug) {
  return ref.watch(catalogueProvider).whenData((l) => l.where((p) => p.slug == slug).firstOrNull);
});

// ---------- auth ----------
class AuthNotifier extends AsyncNotifier<AuthUser?> {
  Repository get _r => ref.read(repositoryProvider);
  @override
  Future<AuthUser?> build() => _r.restoreSession();

  Future<AuthUser> signIn(String email, String pw) async {
    final u = await _r.signIn(email, pw);
    state = AsyncData(u);
    return u;
  }

  Future<AuthUser> signUp(String email, String pw, String name, bool accepted) => _r.signUp(email, pw, name, acceptedPolicy: accepted);

  Future<void> signOut() async {
    await _r.signOut();
    state = const AsyncData(null);
  }

  Future<void> updateProfile({String? name, String? phone, String? locale, bool? marketingOptIn, bool? orderNotifications}) async {
    final u = await _r.updateProfile(name: name, phone: phone, locale: locale, marketingOptIn: marketingOptIn, orderNotifications: orderNotifications);
    state = AsyncData(u);
  }
}

final authProvider = AsyncNotifierProvider<AuthNotifier, AuthUser?>(AuthNotifier.new);

// ---------- private data (refresh on auth change) ----------
final addressesProvider = FutureProvider<List<Address>>((ref) async {
  final u = ref.watch(authProvider).value;
  if (u == null) return [];
  return ref.watch(repositoryProvider).addresses();
});
final ordersProvider = FutureProvider<List<Order>>((ref) async {
  final u = ref.watch(authProvider).value;
  if (u == null) return [];
  return ref.watch(repositoryProvider).orders();
});
final memberProvider = FutureProvider<Member?>((ref) async {
  final u = ref.watch(authProvider).value;
  if (u == null) return null;
  return ref.watch(repositoryProvider).member();
});
final ledgerProvider = FutureProvider<List<LedgerEntry>>((ref) async {
  final u = ref.watch(authProvider).value;
  if (u == null) return [];
  return ref.watch(repositoryProvider).ledger();
});
final inboxProvider = FutureProvider<List<InboxItem>>((ref) async {
  final u = ref.watch(authProvider).value;
  if (u == null) return [];
  return ref.watch(repositoryProvider).inbox();
});

// ---------- cart (persisted locally, guest-friendly) ----------
class CartNotifier extends Notifier<List<CartLine>> {
  static const _k = 'rewind.cart.v1';
  CartLine? _lastRemoved;
  int? _lastIndex;

  @override
  List<CartLine> build() {
    final raw = ref.read(prefsProvider).getString(_k);
    if (raw == null) return [];
    try {
      return [for (final j in jsonDecode(raw) as List) CartLine.fromJson(Map<String, dynamic>.from(j as Map))].where((l) => l.qty > 0).toList();
    } catch (_) {
      return [];
    }
  }

  void _persist() => ref.read(prefsProvider).setString(_k, jsonEncode(state.map((e) => e.toJson()).toList()));

  /// Adds [qty]; clamped to [maxQty] (stock) and 10 per line. Returns false if already at max.
  bool add(Variant v, int qty) {
    final i = state.indexWhere((l) => l.variantId == v.id);
    final cap = v.available.clamp(0, 10);
    if (i < 0) {
      if (cap <= 0) return false;
      state = [...state, CartLine(variantId: v.id, qty: qty.clamp(1, cap), seenPriceSen: v.priceSen)];
    } else {
      final nq = (state[i].qty + qty).clamp(1, cap);
      if (nq == state[i].qty) return false;
      state = [...state]..[i] = state[i].copyWith(qty: nq, seenPriceSen: v.priceSen);
    }
    _persist();
    return true;
  }

  void setQty(String variantId, int qty) {
    if (qty < 1) return;
    state = [for (final l in state) l.variantId == variantId ? l.copyWith(qty: qty.clamp(1, 10)) : l];
    _persist();
  }

  void acceptPrice(String variantId, int priceSen) {
    state = [for (final l in state) l.variantId == variantId ? l.copyWith(seenPriceSen: priceSen) : l];
    _persist();
  }

  void remove(String variantId) {
    final i = state.indexWhere((l) => l.variantId == variantId);
    if (i < 0) return;
    _lastRemoved = state[i];
    _lastIndex = i;
    state = [...state]..removeAt(i);
    _persist();
  }

  void undoRemove() {
    final l = _lastRemoved;
    if (l == null) return;
    final i = (_lastIndex ?? state.length).clamp(0, state.length);
    state = [...state]..insert(i, l);
    _lastRemoved = null;
    _persist();
  }

  void clear() {
    state = [];
    _persist();
  }
}

final cartProvider = NotifierProvider<CartNotifier, List<CartLine>>(CartNotifier.new);
final cartCountProvider = Provider<int>((ref) => ref.watch(cartProvider).fold(0, (s, l) => s + l.qty));

final voucherProvider = NotifierProvider<StringNotifier, String>(StringNotifier.new);
final selectedAddressProvider = NotifierProvider<StringNotifier, String>(StringNotifier.new);

class StringNotifier extends Notifier<String> {
  @override
  String build() => '';
  void set(String v) => state = v;
}

/// Live quote for the current cart (+ optional address/voucher). Server authoritative.
final quoteProvider = FutureProvider.family<Quote, ({String? addressId, String? voucher})>((ref, args) async {
  final lines = ref.watch(cartProvider);
  ref.watch(catalogueProvider); // re-quote when catalogue refreshes
  return ref.watch(repositoryProvider).quote(QuoteRequest(lines: lines, addressId: args.addressId, voucherCode: args.voucher));
});

// ---------- shop filters ----------
enum ShopSort { newest, priceAsc, priceDesc }

class ShopFilter {
  final String query;
  final ShopSort sort;
  final Set<ScentFamily> families;
  final bool inStockOnly;
  const ShopFilter({this.query = '', this.sort = ShopSort.newest, this.families = const {}, this.inStockOnly = false});
  bool get active => families.isNotEmpty || inStockOnly || query.isNotEmpty || sort != ShopSort.newest;
  ShopFilter copyWith({String? query, ShopSort? sort, Set<ScentFamily>? families, bool? inStockOnly}) =>
      ShopFilter(query: query ?? this.query, sort: sort ?? this.sort, families: families ?? this.families, inStockOnly: inStockOnly ?? this.inStockOnly);
}

class ShopFilterNotifier extends Notifier<ShopFilter> {
  @override
  ShopFilter build() => const ShopFilter();
  void update(ShopFilter f) => state = f;
  void clear() => state = const ShopFilter();
}

final shopFilterProvider = NotifierProvider<ShopFilterNotifier, ShopFilter>(ShopFilterNotifier.new);

List<Product> applyFilter(List<Product> all, ShopFilter f) {
  final q = f.query.trim().toLowerCase();
  var l = all.where((p) {
    if (f.inStockOnly && !p.inStock) return false;
    if (f.families.isNotEmpty && !f.families.contains(p.family)) return false;
    if (q.isNotEmpty) {
      final hay = [p.name, ...p.accords, ...p.top, ...p.heart, ...p.base].join(' ').toLowerCase();
      if (!hay.contains(q)) return false;
    }
    return true;
  }).toList();
  switch (f.sort) {
    case ShopSort.newest:
      l.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    case ShopSort.priceAsc:
      l.sort((a, b) => (a.minPriceSen ?? 1 << 30).compareTo(b.minPriceSen ?? 1 << 30));
    case ShopSort.priceDesc:
      l.sort((a, b) => (b.minPriceSen ?? 0).compareTo(a.minPriceSen ?? 0));
  }
  return l;
}

/// Price display helper; demo builds mark every amount with an asterisk.
String rm(int sen) => formatSen(sen, demoMark: isDemoBuild);
