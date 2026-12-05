import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/art.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';
import 'product.dart' show Qty;

class CartScreen extends ConsumerStatefulWidget {
  const CartScreen({super.key});
  @override
  ConsumerState<CartScreen> createState() => _CartState();
}

class _CartState extends ConsumerState<CartScreen> {
  final _voucher = TextEditingController();
  @override
  void initState() {
    super.initState();
    _voucher.text = ref.read(voucherProvider);
  }

  @override
  void dispose() {
    _voucher.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final cart = ref.watch(cartProvider);
    final code = ref.watch(voucherProvider);
    final quote = ref.watch(quoteProvider((addressId: null, voucher: code.isEmpty ? null : code)));
    final cat = ref.watch(catalogueProvider).value ?? const <Product>[];
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter, 8),
            child: Row(children: [
              RwIconButton(icon: Icons.arrow_back, label: s('common.back'), onTap: () => context.canPop() ? context.pop() : context.go('/home')),
              const SizedBox(width: 14),
              Expanded(child: Semantics(header: true, child: Text('${s('cart.title')}${cart.isEmpty ? '' : ' (${cart.fold<int>(0, (a, l) => a + l.qty)})'}', style: RW.title(context)))),
            ]),
          ),
          Expanded(
            child: cart.isEmpty
                ? StateMessage(icon: Icons.shopping_bag_outlined, title: s('cart.empty'), body: s('cart.emptyBody'), actionLabel: s('cart.shop'), onAction: () => context.go('/shop'))
                : quote.when(
                    loading: () => ListView(padding: const EdgeInsets.all(RW.gutter), children: [for (var i = 0; i < cart.length.clamp(1, 3); i++) const Padding(padding: EdgeInsets.only(bottom: 16), child: Skeleton(height: 110))]),
                    error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('err.networkBody'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(quoteProvider)),
                    data: (q) => _content(context, s, q, cat),
                  ),
          ),
        ]),
      ),
    );
  }

  Widget _content(BuildContext context, Strings s, Quote q, List<Product> cat) {
    final blocked = q.hasBlockingIssue;
    final code = ref.watch(voucherProvider);
    String? vmsg;
    Color vcol = RW.muted;
    switch (q.voucher) {
      case VoucherState.applied:
        vmsg = s('cart.voucherApplied');
        vcol = RW.success;
      case VoucherState.invalid:
        vmsg = s('cart.voucherInvalid');
        vcol = RW.error;
      case VoucherState.expired:
        vmsg = s('cart.voucherExpired');
        vcol = RW.error;
      case VoucherState.minSpend:
        vmsg = s('cart.voucherMin').replaceFirst('{amt}', rm(q.voucherMinSpendSen ?? 0));
        vcol = RW.error;
      case VoucherState.exhausted:
        vmsg = s('cart.voucherExhausted');
        vcol = RW.error;
      case VoucherState.none:
        break;
    }
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter, 24), children: [
          if (q.priceChanged)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Panel(
                color: RW.raised,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [const Icon(Icons.info_outline, color: RW.accent, size: 20), const SizedBox(width: 10), Expanded(child: Text(s('cart.priceChanged'), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w700)))]),
                  const SizedBox(height: 12),
                  RwButton(s('cart.acceptPrices'), kind: RwButtonKind.outline, onPressed: () {
                    for (final l in q.lines.where((l) => l.issue == LineIssue.priceChanged)) {
                      ref.read(cartProvider.notifier).acceptPrice(l.variantId, l.unitPriceSen);
                    }
                  }),
                ]),
              ),
            ),
          for (final l in q.lines) _LineTile(l, cat),
          const SizedBox(height: 8),
          Text(s('cart.voucher').toUpperCase(), style: RW.label(context)),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: TextField(controller: _voucher, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(hintText: s('cart.voucherHint')), onSubmitted: (v) => ref.read(voucherProvider.notifier).set(v.trim()))),
            const SizedBox(width: 10),
            SizedBox(width: 108, child: RwButton(code.isEmpty ? s('cart.apply') : s('cart.remove'), kind: RwButtonKind.outline, onPressed: () {
              if (code.isNotEmpty) {
                _voucher.clear();
                ref.read(voucherProvider.notifier).set('');
              } else {
                ref.read(voucherProvider.notifier).set(_voucher.text.trim());
              }
            })),
          ]),
          if (vmsg != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(vmsg, style: RW.mutedStyle(context).copyWith(color: vcol, fontSize: 13))),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 14),
          _Row(s('cart.subtotal'), rm(q.subtotalSen)),
          if (q.discountSen > 0) _Row(s('cart.discount'), '-${rm(q.discountSen)}', color: RW.success),
          _Row(s('cart.shipping'), s('cart.shippingAtCheckout'), muted: true),
        ]),
      ),
      Container(
        decoration: const BoxDecoration(color: RW.ink, border: Border(top: BorderSide(color: RW.divider))),
        padding: EdgeInsets.fromLTRB(RW.gutter, 14, RW.gutter, 14 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Expanded(child: Text(s('cart.estTotal'), style: RW.mutedStyle(context))),
            Text(rm((q.subtotalSen - q.discountSen).clamp(0, 1 << 30)), style: RW.price(context, size: 24)),
          ]),
          const SizedBox(height: 12),
          RwButton(
            blocked ? s('cart.fixIssues') : s('cart.checkout'),
            icon: Icons.arrow_forward,
            onPressed: blocked
                ? null
                : () {
                    final u = ref.read(authProvider).value;
                    if (u == null) {
                      context.push('/auth?from=/checkout');
                    } else {
                      context.push('/checkout');
                    }
                  },
          ),
        ]),
      ),
    ]);
  }
}

class _Row extends StatelessWidget {
  final String l, r;
  final bool muted;
  final Color? color;
  const _Row(this.l, this.r, {this.muted = false, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(l, style: RW.mutedStyle(context))),
          const SizedBox(width: 12),
          Flexible(child: Text(r, textAlign: TextAlign.right, style: muted ? RW.mutedStyle(context) : RW.price(context, size: 15).copyWith(color: color ?? RW.paper))),
        ]),
      );
}

class _LineTile extends ConsumerWidget {
  final QuoteLine l;
  final List<Product> cat;
  const _LineTile(this.l, this.cat);
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final p = cat.where((p) => p.variantById(l.variantId) != null).firstOrNull;
    final pal = p?.paletteIndex ?? 0;
    String? issue;
    switch (l.issue) {
      case LineIssue.outOfStock:
        issue = s('cart.oos');
      case LineIssue.insufficientStock:
        issue = s('cart.onlyLeft').replaceFirst('{n}', '${l.maxQty}');
      case LineIssue.inactive:
        issue = s('cart.unavailable');
      case LineIssue.priceChanged:
        issue = s('cart.lineNewPrice');
      case LineIssue.none:
        break;
    }
    final bad = l.issue != LineIssue.none && l.issue != LineIssue.priceChanged;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: RW.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: bad ? RW.error.withValues(alpha: .6) : RW.divider)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(
            onTap: p == null ? null : () => context.push('/product/${p.slug}'),
            child: Container(width: 72, height: 92, padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: artPalettes[pal % artPalettes.length].backdrop, borderRadius: BorderRadius.circular(8)), child: ExcludeSemantics(child: BottleArt(name: l.productName, paletteIndex: pal, sizeMl: l.sizeMl, showShadow: false))),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.productName, style: const TextStyle(fontFamily: RW.display, fontSize: 16, fontWeight: FontWeight.w700, color: RW.paper)),
              Text('${l.sizeMl} mL', style: RW.mutedStyle(context).copyWith(fontSize: 13)),
              const SizedBox(height: 4),
              Text(rm(l.unitPriceSen), style: RW.price(context)),
              if (issue != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(issue, style: RW.mutedStyle(context).copyWith(color: bad ? RW.error : RW.accent, fontSize: 13, fontWeight: FontWeight.w700))),
              const SizedBox(height: 8),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                Qty(qty: l.qty, max: l.maxQty.clamp(0, 10), enabled: l.maxQty > 0, onChanged: (q) => ref.read(cartProvider.notifier).setQty(l.variantId, q)),
                InkWell(
                  onTap: () {
                    ref.read(cartProvider.notifier).remove(l.variantId);
                    ScaffoldMessenger.of(context)
                      ..clearSnackBars()
                      ..showSnackBar(SnackBar(content: Text(s('cart.removed')), action: SnackBarAction(label: s('cart.undo'), onPressed: () => ref.read(cartProvider.notifier).undoRemove())));
                  },
                  child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48, minWidth: 48), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text(s('cart.remove'), style: RW.mutedStyle(context).copyWith(decoration: TextDecoration.underline))))),
                ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}
