import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/demo_repository.dart';
import '../data/models.dart';
import '../data/repository.dart';
import '../state.dart';
import 'account.dart' show AddressForm;
import 'common.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});
  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutState();
}

class _CheckoutState extends ConsumerState<CheckoutScreen> {
  int _step = 0; // 0 review, 1 delivery, 2 payment
  bool _busy = false, _confirmPrice = false;
  String? _error;
  final _nonce = Random.secure().nextInt(1 << 31);

  String _key(List<CartLine> lines, String addr, String voucher, int total) =>
      'ck-$_nonce-${lines.map((l) => '${l.variantId}x${l.qty}').join(',')}-$addr-$voucher-$total';

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final cart = ref.watch(cartProvider);
    final voucher = ref.watch(voucherProvider);
    final addrs = ref.watch(addressesProvider);
    final cfg = ref.watch(configProvider).value;
    var addrId = ref.watch(selectedAddressProvider);
    final list = addrs.value ?? const <Address>[];
    if (addrId.isEmpty || !list.any((a) => a.id == addrId)) addrId = list.firstOrNull?.id ?? '';
    final q = ref.watch(quoteProvider((addressId: addrId.isEmpty ? null : addrId, voucher: voucher.isEmpty ? null : voucher)));

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter, 4),
            child: Row(children: [
              RwIconButton(icon: Icons.arrow_back, label: s('common.back'), onTap: () => _step > 0 ? setState(() => _step--) : (context.canPop() ? context.pop() : context.go('/cart'))),
              const SizedBox(width: 14),
              Expanded(child: Text(s('checkout.secure').toUpperCase(), style: RW.label(context))),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Semantics(header: true, child: Text(s(['checkout.t0', 'checkout.t1', 'checkout.t2'][_step]), style: RW.title(context))),
              const SizedBox(height: 14),
              _Steps(step: _step, labels: [s('checkout.s0'), s('checkout.s1'), s('checkout.s2')]),
            ]),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: q.when(
              loading: () => ListView(padding: const EdgeInsets.all(RW.gutter), children: const [Skeleton(height: 90), SizedBox(height: 14), Skeleton(height: 140)]),
              error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('err.networkBody'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(quoteProvider)),
              data: (quote) => AnimatedSwitcher(
                duration: motion(context, 220),
                child: KeyedSubtree(
                  key: ValueKey(_step),
                  child: ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 24), children: [
                    if (cfg != null && !cfg.checkoutEnabled) _Notice(s('checkout.disabled')),
                    if (_step == 0) ..._review(s, quote),
                    if (_step == 1) ..._delivery(s, list, addrId, quote, cfg),
                    if (_step == 2) ..._payment(s, quote, list.where((a) => a.id == addrId).firstOrNull),
                    if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Semantics(liveRegion: true, child: Text(_error!, style: RW.mutedStyle(context).copyWith(color: RW.error, fontWeight: FontWeight.w700)))),
                  ]),
                ),
              ),
            ),
          ),
          _footer(context, s, q.value, list.where((a) => a.id == addrId).firstOrNull, cfg, cart, voucher),
        ]),
      ),
    );
  }

  Widget _footer(BuildContext context, Strings s, Quote? q, Address? addr, AppConfig? cfg, List<CartLine> cart, String voucher) {
    final enabled = cfg?.checkoutEnabled ?? false;
    VoidCallback? action;
    String label;
    if (q == null) {
      label = s('common.continue');
    } else if (_step == 0) {
      label = s('common.continue');
      if (!q.hasBlockingIssue && cart.isNotEmpty) action = () => setState(() => _step = 1);
    } else if (_step == 1) {
      label = s('common.continue');
      if (addr != null && q.blockedReason == null && q.shippingKnown) action = () => setState(() => _step = 2);
    } else {
      label = '${s('checkout.pay')} ${rm(q.totalSen)}';
      if (enabled && addr != null && q.blockedReason == null && !q.hasBlockingIssue && (!q.priceChanged || _confirmPrice)) {
        action = () => _pay(q, addr, cart, voucher);
      }
    }
    return Container(
      decoration: const BoxDecoration(color: RW.ink, border: Border(top: BorderSide(color: RW.divider))),
      padding: EdgeInsets.fromLTRB(RW.gutter, 12, RW.gutter, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (q != null && _step > 0 && q.shippingKnown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [Expanded(child: Text(s('checkout.total'), style: RW.mutedStyle(context))), Text(rm(q.totalSen), style: RW.price(context, size: 22))]),
          ),
        RwButton(label, busy: _busy, onPressed: action, icon: _step == 2 ? Icons.lock_outline : Icons.arrow_forward),
        if (_step == 2) Padding(padding: const EdgeInsets.only(top: 8), child: Text(isDemoBuild ? s('checkout.demoPayNote') : s('checkout.billplzNote'), textAlign: TextAlign.center, style: RW.mutedStyle(context).copyWith(fontSize: 12))),
      ]),
    );
  }

  List<Widget> _review(Strings s, Quote q) => [
        for (final l in q.lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Panel(
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.productName, style: const TextStyle(fontFamily: RW.display, fontWeight: FontWeight.w700, fontSize: 16, color: RW.paper)),
                  Text('${l.sizeMl} mL · ×${l.qty}', style: RW.mutedStyle(context)),
                  if (l.issue != LineIssue.none && l.issue != LineIssue.priceChanged) Text(s('cart.fixIssues'), style: RW.mutedStyle(context).copyWith(color: RW.error, fontWeight: FontWeight.w700)),
                ])),
                Text(rm(l.lineTotalSen), style: RW.price(context)),
              ]),
            ),
          ),
        if (q.hasBlockingIssue) Padding(padding: const EdgeInsets.only(top: 6), child: RwButton(s('checkout.backToCart'), kind: RwButtonKind.outline, onPressed: () => context.go('/cart'))),
        const SizedBox(height: 8),
        _Totals(q: q, s: s, showShipping: false),
      ];

  List<Widget> _delivery(Strings s, List<Address> list, String selected, Quote q, AppConfig? cfg) => [
        Text(s('checkout.addr').toUpperCase(), style: RW.label(context)),
        const SizedBox(height: 10),
        if (list.isEmpty) Panel(child: Text(s('checkout.noAddr'), style: RW.mutedStyle(context))),
        for (final a in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              button: true,
              selected: a.id == selected,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () {
                  tick();
                  ref.read(selectedAddressProvider.notifier).set(a.id);
                },
                child: AnimatedContainer(
                  duration: motion(context, 160),
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: RW.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: a.id == selected ? RW.paper : RW.divider, width: a.id == selected ? 1.5 : 1)),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(a.id == selected ? Icons.radio_button_checked : Icons.radio_button_off, color: a.id == selected ? RW.paper : RW.muted, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(a.recipient, style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)),
                      Text(a.oneLine, style: RW.mutedStyle(context)),
                      Text(a.phone, style: RW.mutedStyle(context)),
                    ])),
                  ]),
                ),
              ),
            ),
          ),
        RwButton(s('checkout.addAddr'), kind: RwButtonKind.outline, icon: Icons.add, onPressed: () async {
          final a = await showAddressSheet(context);
          if (a != null) {
            ref.invalidate(addressesProvider);
            ref.read(selectedAddressProvider.notifier).set(a.id);
          }
        }),
        const SizedBox(height: 22),
        Text(s('checkout.ship').toUpperCase(), style: RW.label(context)),
        const SizedBox(height: 10),
        if (q.blockedReason == 'unsupported_destination')
          _Notice(s('err.unsupported_destination'))
        else if (q.blockedReason == 'shipping_unconfigured')
          _Notice(s('err.shipping_unconfigured'))
        else if (!q.shippingKnown)
          Panel(child: Text(s('checkout.pickAddr'), style: RW.mutedStyle(context)))
        else
          Panel(child: Row(children: [
            Expanded(child: Text(q.freeShipping ? s('checkout.freeShip') : s('checkout.stdShip'), style: RW.bodyStyle(context))),
            Text(q.freeShipping ? rm(0) : rm(q.shippingSen), style: RW.price(context)),
          ])),
      ];

  List<Widget> _payment(Strings s, Quote q, Address? a) => [
        if (a != null) Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('checkout.addr').toUpperCase(), style: RW.label(context)), const SizedBox(height: 8), Text(a.recipient, style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(a.oneLine, style: RW.mutedStyle(context))])),
        const SizedBox(height: 12),
        _Totals(q: q, s: s, showShipping: true),
        if (q.priceChanged) ...[
          const SizedBox(height: 12),
          Panel(color: RW.raised, child: CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _confirmPrice, onChanged: (v) => setState(() => _confirmPrice = v ?? false), title: Text(s('checkout.confirmPrice').replaceFirst('{amt}', rm(q.totalSen)), style: RW.bodyStyle(context).copyWith(fontSize: 14)))),
        ],
        const SizedBox(height: 12),
        Panel(child: Row(children: [
          const Icon(Icons.lock_outline, color: RW.accent),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('checkout.online'), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(isDemoBuild ? s('checkout.demoGateway') : s('checkout.billplz'), style: RW.mutedStyle(context).copyWith(fontSize: 13))])),
        ])),
      ];

  Future<void> _pay(Quote q, Address addr, List<CartLine> cart, String voucher) async {
    final s = ref.read(stringsProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    final repo = ref.read(repositoryProvider);
    try {
      final key = _key(cart, addr.id, voucher, q.totalSen);
      final res = await repo.placeOrder(QuoteRequest(lines: cart, addressId: addr.id, voucherCode: voucher.isEmpty ? null : voucher), idempotencyKey: key, confirmedTotalSen: q.totalSen);
      if (!mounted) return;
      ref.invalidate(ordersProvider);
      if (res.paymentUrl.startsWith('demo://')) {
        context.pushReplacement('/pay/${res.orderId}');
      } else {
        final ok = await launchUrl(Uri.parse(res.paymentUrl), mode: LaunchMode.externalApplication);
        if (!mounted) return;
        if (!ok) throw const Failure('cannot_open_payment');
        context.pushReplacement('/payment/${res.orderId}');
      }
    } on Failure catch (e) {
      ref.invalidate(quoteProvider);
      ref.invalidate(catalogueProvider);
      setState(() {
        _error = failureText(e, s);
        _confirmPrice = false;
        if (e.code == 'stock_changed') _step = 0;
      });
    } catch (e) {
      setState(() => _error = failureText(e, s));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

Future<Address?> showAddressSheet(BuildContext context, {Address? existing}) => showModalBottomSheet<Address>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AddressForm(existing: existing),
    );

class _Steps extends StatelessWidget {
  final int step;
  final List<String> labels;
  const _Steps({required this.step, required this.labels});
  @override
  Widget build(BuildContext context) => Semantics(
        label: '${step + 1}/${labels.length}: ${labels[step]}',
        child: ExcludeSemantics(
          child: Row(children: [
            for (var i = 0; i < labels.length; i++) ...[
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AnimatedContainer(duration: motion(context, 240), height: 3, decoration: BoxDecoration(color: i <= step ? RW.paper : RW.divider, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 8),
                  Text('0${i + 1} ${labels[i]}', maxLines: 1, overflow: TextOverflow.ellipsis, style: RW.label(context).copyWith(fontSize: 11, color: i == step ? RW.paper : RW.muted)),
                ]),
              ),
              if (i < labels.length - 1) const SizedBox(width: 8),
            ]
          ]),
        ),
      );
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Panel(color: RW.raised, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Icon(Icons.info_outline, color: RW.accent, size: 20), const SizedBox(width: 10), Expanded(child: Text(text, style: RW.bodyStyle(context).copyWith(fontSize: 14)))])),
      );
}

class _Totals extends StatelessWidget {
  final Quote q;
  final Strings s;
  final bool showShipping;
  const _Totals({required this.q, required this.s, required this.showShipping});
  @override
  Widget build(BuildContext context) {
    Widget row(String l, String r, {Color? c}) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [Expanded(child: Text(l, style: RW.mutedStyle(context))), Text(r, style: RW.price(context).copyWith(color: c ?? RW.paper))]));
    return Panel(
      child: Column(children: [
        row(s('cart.subtotal'), rm(q.subtotalSen)),
        if (q.discountSen > 0) row(s('cart.discount'), '-${rm(q.discountSen)}', c: RW.success),
        if (showShipping) row(s('cart.shipping'), q.freeShipping ? rm(0) : rm(q.shippingSen)),
        const Divider(height: 22),
        Row(children: [Expanded(child: Text(s('checkout.total'), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800))), Text(rm(showShipping ? q.totalSen : q.subtotalSen - q.discountSen), style: RW.price(context, size: 22))]),
      ]),
    );
  }
}

/// DEMO ONLY: stands in for the hosted Billplz page. Never reachable in live builds.
class DemoGatewayScreen extends ConsumerWidget {
  final String orderId;
  const DemoGatewayScreen({super.key, required this.orderId});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final repo = ref.watch(repositoryProvider);
    final order = ref.watch(_orderProvider(orderId));
    Future<void> settle(PaymentStatus st) async {
      if (repo is DemoRepository) await repo.demoSettle(orderId, st);
      if (context.mounted) context.pushReplacement('/payment/$orderId');
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF3F1EA),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          Container(padding: const EdgeInsets.all(10), color: const Color(0xFF141413), child: Text(s('demo.gatewayBanner'), textAlign: TextAlign.center, style: const TextStyle(color: RW.paper, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: 1))),
          const SizedBox(height: 28),
          const Text('Demo gateway', style: TextStyle(fontFamily: RW.display, fontSize: 30, fontWeight: FontWeight.w700, color: RW.onPaper)),
          const SizedBox(height: 8),
          Text(s('demo.gatewayBody'), style: const TextStyle(color: RW.onPaperMuted, fontSize: 14, height: 1.4)),
          const SizedBox(height: 24),
          order.when(
            data: (o) => Container(
              padding: const EdgeInsets.all(18),
              color: Colors.white,
              child: Row(children: [Expanded(child: Text(o.orderNo, style: const TextStyle(color: RW.onPaper, fontWeight: FontWeight.w800))), Text(rm(o.totalSen), style: const TextStyle(fontFamily: RW.display, fontSize: 24, fontWeight: FontWeight.w700, color: RW.onPaper, fontFeatures: RW.tabular))]),
            ),
            loading: () => const Skeleton(height: 64),
            error: (e, _) => Text(failureText(e, s), style: const TextStyle(color: Colors.red)),
          ),
          const SizedBox(height: 24),
          _GatewayBtn(s('demo.paySuccess'), const Color(0xFF141413), RW.paper, () => settle(PaymentStatus.paid)),
          const SizedBox(height: 10),
          _GatewayBtn(s('demo.payFail'), Colors.white, RW.onPaper, () => settle(PaymentStatus.failed), border: true),
          const SizedBox(height: 10),
          _GatewayBtn(s('demo.payCancel'), Colors.white, RW.onPaper, () => settle(PaymentStatus.cancelled), border: true),
          const SizedBox(height: 10),
          _GatewayBtn(s('demo.payLeave'), Colors.transparent, RW.onPaperMuted, () => context.pushReplacement('/payment/$orderId')),
        ]),
      ),
    );
  }
}

class _GatewayBtn extends StatelessWidget {
  final String label;
  final Color bg, fg;
  final VoidCallback onTap;
  final bool border;
  const _GatewayBtn(this.label, this.bg, this.fg, this.onTap, {this.border = false});
  @override
  Widget build(BuildContext context) => Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: border ? const BorderSide(color: Color(0xFFBDB6A4)) : BorderSide.none),
        child: InkWell(onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 52), child: Center(child: Padding(padding: const EdgeInsets.all(12), child: Text(label, textAlign: TextAlign.center, style: TextStyle(color: fg, fontWeight: FontWeight.w800)))))),
      );
}

final _orderProvider = FutureProvider.family<Order, String>((ref, id) => ref.watch(repositoryProvider).order(id));
final orderProvider = _orderProvider;
