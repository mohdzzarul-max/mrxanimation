/// Typed models. Currency is integer sen; timestamps are UTC.
enum ScentFamily { woody, amber, floral, fresh, gourmand, leather }

class Variant {
  final String id;
  final String productId;
  final int sizeMl;
  final int priceSen;
  final int available; // on_hand - reserved
  final bool active;
  const Variant({required this.id, required this.productId, required this.sizeMl, required this.priceSen, required this.available, this.active = true});
  bool get inStock => active && available > 0;
}

class Product {
  final String id;
  final String slug;
  final String name;
  final ScentFamily family;
  final List<String> accords;
  final List<String> top, heart, base;
  final String? descMs, descEn;
  final List<Variant> variants;
  final List<String> imageUrls; // real photos (live). Empty -> vector illustration
  final DateTime createdAt;
  final bool featured;
  final int paidQty; // from actual paid orders
  final int paletteIndex;
  final bool isDemo;
  final String? inspiredBy; // owner-supplied reference; shown only when showInspiredBy is true
  const Product({
    required this.id,
    required this.slug,
    required this.name,
    required this.family,
    this.accords = const [],
    this.top = const [],
    this.heart = const [],
    this.base = const [],
    this.descMs,
    this.descEn,
    this.variants = const [],
    this.imageUrls = const [],
    required this.createdAt,
    this.featured = false,
    this.paidQty = 0,
    this.paletteIndex = 0,
    this.isDemo = false,
    this.inspiredBy,
  });
  List<Variant> get activeVariants => variants.where((v) => v.active).toList()..sort((a, b) => a.sizeMl.compareTo(b.sizeMl));
  int? get minPriceSen => activeVariants.isEmpty ? null : activeVariants.map((v) => v.priceSen).reduce((a, b) => a < b ? a : b);
  bool get inStock => activeVariants.any((v) => v.inStock);
  bool get hasNotes => top.isNotEmpty || heart.isNotEmpty || base.isNotEmpty;
  String? desc(String lang) => lang == 'en' ? (descEn ?? descMs) : (descMs ?? descEn);
  Variant? variantById(String id) {
    for (final v in variants) {
      if (v.id == id) return v;
    }
    return null;
  }
}

class PromoBanner {
  final String id, title, body;
  final String? cta;
  final DateTime? start, end;
  const PromoBanner({required this.id, required this.title, required this.body, this.cta, this.start, this.end});
  bool activeAt(DateTime now) => (start == null || !now.isBefore(start!)) && (end == null || now.isBefore(end!));
}

class ShippingRule {
  final String region; // west | sabah | sarawak | labuan
  final int feeSen;
  final int? thresholdSen;
  final bool active;
  const ShippingRule({required this.region, required this.feeSen, this.thresholdSen, this.active = true});
}

class AppConfig {
  final bool isDemo;
  final bool shippingConfigured;
  final bool paymentsConfigured;
  final bool rewardsEnabled;
  final List<ShippingRule> shipping;
  final String? whatsapp; // E.164 digits only, owner-configured
  final String? supportEmail;
  final String? privacyUrl, termsUrl;
  final Map<String, String> courierTrackingTemplates; // courier -> URL with {no}
  const AppConfig({
    this.isDemo = false,
    this.shippingConfigured = false,
    this.paymentsConfigured = false,
    this.rewardsEnabled = false,
    this.shipping = const [],
    this.whatsapp,
    this.supportEmail,
    this.privacyUrl,
    this.termsUrl,
    this.courierTrackingTemplates = const {},
  });
  bool get checkoutEnabled => shippingConfigured && paymentsConfigured;
}

class AuthUser {
  final String id, email;
  final String? name, phone;
  final bool emailVerified;
  final String locale;
  final bool marketingOptIn, orderNotifications;
  const AuthUser({required this.id, required this.email, this.name, this.phone, this.emailVerified = false, this.locale = 'ms', this.marketingOptIn = false, this.orderNotifications = true});
  AuthUser copyWith({String? name, String? phone, bool? emailVerified, String? locale, bool? marketingOptIn, bool? orderNotifications}) => AuthUser(
        id: id,
        email: email,
        name: name ?? this.name,
        phone: phone ?? this.phone,
        emailVerified: emailVerified ?? this.emailVerified,
        locale: locale ?? this.locale,
        marketingOptIn: marketingOptIn ?? this.marketingOptIn,
        orderNotifications: orderNotifications ?? this.orderNotifications,
      );
}

class Address {
  final String id, recipient, phone, line1, line2, city, postcode, state;
  const Address({required this.id, required this.recipient, required this.phone, required this.line1, this.line2 = '', required this.city, required this.postcode, required this.state});
  Map<String, dynamic> toJson() => {'id': id, 'recipient': recipient, 'phone': phone, 'line1': line1, 'line2': line2, 'city': city, 'postcode': postcode, 'state': state};
  factory Address.fromJson(Map<String, dynamic> j) => Address(
        id: j['id'] as String,
        recipient: j['recipient'] as String,
        phone: j['phone'] as String,
        line1: j['line1'] as String,
        line2: (j['line2'] ?? '') as String,
        city: j['city'] as String,
        postcode: j['postcode'] as String,
        state: j['state'] as String,
      );
  String get oneLine => [line1, if (line2.isNotEmpty) line2, '$postcode $city', state].join(', ');
}

class CartLine {
  final String variantId;
  final int qty;
  final int seenPriceSen; // price shown when added; used to detect changes
  const CartLine({required this.variantId, required this.qty, required this.seenPriceSen});
  CartLine copyWith({int? qty, int? seenPriceSen}) => CartLine(variantId: variantId, qty: qty ?? this.qty, seenPriceSen: seenPriceSen ?? this.seenPriceSen);
  Map<String, dynamic> toJson() => {'v': variantId, 'q': qty, 'p': seenPriceSen};
  factory CartLine.fromJson(Map<String, dynamic> j) => CartLine(variantId: j['v'] as String, qty: j['q'] as int, seenPriceSen: j['p'] as int);
}

enum LineIssue { none, outOfStock, insufficientStock, inactive, priceChanged }

class QuoteLine {
  final String variantId, productName;
  final int sizeMl, qty, unitPriceSen, maxQty;
  final LineIssue issue;
  const QuoteLine({required this.variantId, required this.productName, required this.sizeMl, required this.qty, required this.unitPriceSen, required this.maxQty, this.issue = LineIssue.none});
  int get lineTotalSen => unitPriceSen * qty;
}

enum VoucherState { none, applied, invalid, expired, minSpend, exhausted }

class Quote {
  final List<QuoteLine> lines;
  final int subtotalSen, shippingSen, discountSen, totalSen;
  final bool shippingKnown, freeShipping;
  final VoucherState voucher;
  final int? voucherMinSpendSen;
  final bool priceChanged;
  final String? blockedReason; // e.g. unsupported_destination, shipping_unconfigured
  const Quote({required this.lines, required this.subtotalSen, required this.shippingSen, required this.discountSen, required this.totalSen, this.shippingKnown = false, this.freeShipping = false, this.voucher = VoucherState.none, this.voucherMinSpendSen, this.priceChanged = false, this.blockedReason});
  bool get hasBlockingIssue => lines.any((l) => l.issue != LineIssue.none && l.issue != LineIssue.priceChanged);
}

enum PaymentStatus { pending, paid, failed, cancelled, expired, refunded, needsReview }

enum FulfillmentStatus { unfulfilled, packing, shipped, delivered, cancelled }

class OrderItem {
  final String name;
  final int sizeMl, quantity, unitPriceSen;
  final String variantId, productId;
  const OrderItem({required this.name, required this.sizeMl, required this.quantity, required this.unitPriceSen, required this.variantId, required this.productId});
}

class Order {
  final String id, orderNo;
  final DateTime createdAt;
  final List<OrderItem> items;
  final int subtotalSen, shippingSen, discountSen, totalSen;
  final PaymentStatus payment;
  final FulfillmentStatus fulfillment;
  final Address address;
  final String? courier, trackingNo;
  final bool isDemo;
  const Order({required this.id, required this.orderNo, required this.createdAt, required this.items, required this.subtotalSen, required this.shippingSen, required this.discountSen, required this.totalSen, required this.payment, required this.fulfillment, required this.address, this.courier, this.trackingNo, this.isDemo = false});
}

class PlaceOrderResult {
  final String orderId;
  final String paymentUrl; // hosted Billplz page (live) or demo://pay/<id>
  const PlaceOrderResult(this.orderId, this.paymentUrl);
}

class Member {
  final String code; // e.g. RW-000128
  final String qrToken; // opaque; never contains personal data
  final DateTime joinedAt;
  final int points;
  final String? tier; // only when owner configures tiers
  const Member({required this.code, required this.qrToken, required this.joinedAt, this.points = 0, this.tier});
}

class LedgerEntry {
  final DateTime at;
  final int delta;
  final String reason;
  const LedgerEntry(this.at, this.delta, this.reason);
}

class InboxItem {
  final String id, title, body;
  final DateTime at;
  final bool read;
  const InboxItem({required this.id, required this.title, required this.body, required this.at, this.read = false});
}

class Failure implements Exception {
  final String code; // machine readable, mapped to translated strings
  final String? detail;
  const Failure(this.code, [this.detail]);
  @override
  String toString() => 'Failure($code${detail == null ? '' : ': $detail'})';
}

/// Malaysian states and which shipping region each belongs to.
const myStates = <String, String>{
  'Johor': 'west', 'Kedah': 'west', 'Kelantan': 'west', 'Melaka': 'west', 'Negeri Sembilan': 'west',
  'Pahang': 'west', 'Perak': 'west', 'Perlis': 'west', 'Pulau Pinang': 'west', 'Selangor': 'west',
  'Terengganu': 'west', 'Kuala Lumpur': 'west', 'Putrajaya': 'west',
  'Sabah': 'sabah', 'Sarawak': 'sarawak', 'Labuan': 'labuan',
};

/// Basic postcode sanity: 5 digits and plausible for the selected region.
bool postcodeMatchesState(String postcode, String state) {
  if (!RegExp(r'^\d{5}$').hasMatch(postcode)) return false;
  final n = int.parse(postcode);
  final region = myStates[state];
  switch (region) {
    case 'labuan':
      return n >= 87000 && n <= 87999;
    case 'sabah':
      return n >= 88000 && n <= 91999;
    case 'sarawak':
      return n >= 93000 && n <= 98999;
    case 'west':
      return n >= 1000 && n <= 86999;
  }
  return false;
}
