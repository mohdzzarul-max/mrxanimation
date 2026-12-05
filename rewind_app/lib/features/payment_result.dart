import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';
import 'checkout.dart' show orderProvider;

/// Shows the *server-verified* status only. A client redirect never marks an order paid.
class PaymentResultScreen extends ConsumerStatefulWidget {
  final String orderId;
  const PaymentResultScreen({super.key, required this.orderId});
  @override
  ConsumerState<PaymentResultScreen> createState() => _PRState();
}

class _PRState extends ConsumerState<PaymentResultScreen> with WidgetsBindingObserver {
  Timer? _poll;
  bool _cleared = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    final o = ref.read(orderProvider(widget.orderId)).value;
    if (o != null && o.payment != PaymentStatus.pending) return;
    ref.invalidate(orderProvider(widget.orderId));
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final async = ref.watch(orderProvider(widget.orderId));
    final o = async.value;
    if (o != null && o.payment == PaymentStatus.paid && !_cleared) {
      _cleared = true;
      Future.microtask(() {
        HapticFeedback.mediumImpact();
        ref.read(cartProvider.notifier).clear();
        ref.read(voucherProvider.notifier).set('');
        ref.invalidate(ordersProvider);
        ref.invalidate(catalogueProvider);
        ref.invalidate(inboxProvider);
      });
    }
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(RW.gutter),
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator(color: RW.paper)),
            error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('pay.cantCheck'), actionLabel: s('common.retry'), onAction: _refresh),
            data: (o) => _view(context, s, o),
          ),
        ),
      ),
    );
  }

  Widget _view(BuildContext context, Strings s, Order o) {
    final (icon, color, title, body) = switch (o.payment) {
      PaymentStatus.paid => (Icons.check_circle_outline, RW.success, s('pay.paid'), s('pay.paidBody')),
      PaymentStatus.pending => (Icons.hourglass_empty, RW.accent, s('pay.pending'), s('pay.pendingBody')),
      PaymentStatus.cancelled => (Icons.cancel_outlined, RW.muted, s('pay.cancelled'), s('pay.cancelledBody')),
      PaymentStatus.expired => (Icons.timer_off_outlined, RW.muted, s('pay.expired'), s('pay.expiredBody')),
      PaymentStatus.needsReview => (Icons.fact_check_outlined, RW.accent, s('pay.review'), s('pay.reviewBody')),
      _ => (Icons.error_outline, RW.error, s('pay.failed'), s('pay.failedBody')),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Spacer(),
      TweenAnimationBuilder<double>(
        tween: Tween(begin: .6, end: 1),
        duration: motion(context, 420),
        curve: Curves.easeOutBack,
        builder: (_, v, child) => Transform.scale(scale: v, alignment: Alignment.centerLeft, child: child),
        child: Icon(icon, size: 64, color: color),
      ),
      const SizedBox(height: 22),
      Semantics(liveRegion: true, header: true, child: Text(title, style: RW.displayXL(context))),
      const SizedBox(height: 12),
      Text(body, style: RW.mutedStyle(context)),
      const SizedBox(height: 22),
      Panel(child: Column(children: [
        Row(children: [Expanded(child: Text(s('orders.no'), style: RW.mutedStyle(context))), Text(o.orderNo, style: RW.price(context))]),
        const SizedBox(height: 8),
        Row(children: [Expanded(child: Text(s('checkout.total'), style: RW.mutedStyle(context))), Text(rm(o.totalSen), style: RW.price(context, size: 20))]),
      ])),
      const Spacer(),
      if (o.payment == PaymentStatus.pending) ...[
        RwButton(s('pay.refresh'), icon: Icons.refresh, kind: RwButtonKind.outline, onPressed: _refresh),
        const SizedBox(height: 10),
        RwButton(s('pay.viewOrders'), kind: RwButtonKind.text, onPressed: () => context.go('/orders')),
      ] else if (o.payment == PaymentStatus.paid) ...[
        RwButton(s('pay.viewOrder'), onPressed: () => context.pushReplacement('/orders/${o.id}')),
        const SizedBox(height: 10),
        RwButton(s('pay.keepShopping'), kind: RwButtonKind.text, onPressed: () => context.go('/shop')),
      ] else ...[
        RwButton(s('pay.retry'), icon: Icons.refresh, onPressed: () => context.pushReplacement('/checkout')),
        const SizedBox(height: 10),
        RwButton(s('pay.viewOrders'), kind: RwButtonKind.text, onPressed: () => context.go('/orders')),
      ],
    ]);
  }
}
