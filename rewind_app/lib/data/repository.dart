import 'models.dart';

class QuoteRequest {
  final List<CartLine> lines;
  final String? addressId;
  final String? state;
  final String? voucherCode;
  const QuoteRequest({required this.lines, this.addressId, this.state, this.voucherCode});
}

/// Contract implemented by the demo adapter and the live Supabase adapter.
/// The client never decides prices, stock, payment state or points: those are
/// computed/recorded server side (live) or by the isolated demo adapter.
abstract class Repository {
  bool get isDemo;

  // Catalogue (public)
  Future<List<Product>> products();
  Future<List<PromoBanner>> banners();
  Future<AppConfig> config();

  // Auth
  Future<AuthUser?> restoreSession();
  Future<AuthUser> signIn(String email, String password);
  Future<AuthUser> signUp(String email, String password, String name, {required bool acceptedPolicy});
  Future<void> resendVerification(String email);
  Future<void> resetPassword(String email);
  Future<void> signOut();
  Future<AuthUser> updateProfile({String? name, String? phone, String? locale, bool? marketingOptIn, bool? orderNotifications});
  Future<void> requestAccountDeletion();

  // Addresses
  Future<List<Address>> addresses();
  Future<Address> saveAddress(Address a);
  Future<void> deleteAddress(String id);

  // Checkout
  Future<Quote> quote(QuoteRequest req);
  Future<PlaceOrderResult> placeOrder(QuoteRequest req, {required String idempotencyKey, required int confirmedTotalSen});
  Future<Order> order(String id);
  Future<List<Order>> orders();

  // Club
  Future<Member?> member();
  Future<List<LedgerEntry>> ledger();

  // Notifications inbox
  Future<List<InboxItem>> inbox();
}
