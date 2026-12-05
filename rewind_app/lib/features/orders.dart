import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/money.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/demo_repository.dart';
import '../data/models.dart';
import '../state.dart';
import 'checkout.dart' show orderProvider;
import 'common.dart';

String paymentLabel(Strings s, PaymentStatus p) => s('status.pay.${p.name}');
String fulfilLabel(Strings s, FulfillmentStatus p) => s('status.ful.${p.name}');

class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final async = ref.watch(ordersProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const TopBar(back: true, wordmark: false),
          Padding(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 14), child: Align(alignment: Alignment.centerLeft, child: Semantics(header: true, child: Text(s('orders.title'), style: RW.displayXL(context))))),
          Expanded(
            child: async.when(
              loading: () => ListView(padding: const EdgeInsets.all(RW.gutter), children: const [Skeleton(height: 110), SizedBox(height: 12), Skeleton(height: 110)]),
              error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('err.networkBody'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(ordersProvider)),
              data: (list) => list.isEmpty
                  ? StateMessage(icon: Icons.receipt_long_outlined, title: s('orders.empty'), body: s('orders.emptyBody'), actionLabel: s('cart.shop'), onAction: () => context.go('/shop'))
                  : RefreshIndicator(
                      color: RW.ink,
                      backgroundColor: RW.paper,
                      onRefresh: () async {
                        ref.invalidate(ordersProvider);
                        await ref.read(ordersProvider.future);
                      },
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(RW.gutter, 0, RW.gutter, 24),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (_, i) => _OrderCard(list[i]),
                      ),
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _OrderCard extends ConsumerWidget {
  final Order o;
  const _OrderCard(this.o);
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Pressable(
      semanticLabel: '${o.orderNo}, ${rm(o.totalSen)}, ${paymentLabel(s, o.payment)}',
      onTap: () => context.push('/orders/${o.id}'),
      child: ExcludeSemantics(
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(o.orderNo, style: RW.price(context, size: 16))), Text(rm(o.totalSen), style: RW.price(context))]),
            const SizedBox(height: 4),
            Text(formatMyDate(o.createdAt, time: true), style: RW.mutedStyle(context).copyWith(fontSize: 12)),
            const SizedBox(height: 10),
            Text(o.items.map((i) => '${i.name} ${i.sizeMl} mL ×${i.quantity}').join('  ·  '), style: RW.mutedStyle(context), maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [StatusTag(paymentLabel(s, o.payment), payColor(o.payment)), if (o.payment == PaymentStatus.paid) StatusTag(fulfilLabel(s, o.fulfillment), RW.muted)]),
          ]),
        ),
      ),
    );
  }
}

Color payColor(PaymentStatus p) => switch (p) {
      PaymentStatus.paid => RW.success,
      PaymentStatus.pending || PaymentStatus.needsReview => RW.accent,
      PaymentStatus.refunded => RW.muted,
      _ => RW.error,
    };

class StatusTag extends StatelessWidget {
  final String t;
  final Color c;
  const StatusTag(this.t, this.c, {super.key});
  @override
  Widget build(BuildContext context) => Tag(t, color: c);
}

class OrderDetailScreen extends ConsumerWidget {
  final String id;
  const OrderDetailScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final async = ref.watch(orderProvider(id));
    final cfg = ref.watch(configProvider).value;
    final repo = ref.watch(repositoryProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const TopBar(back: true, wordmark: false),
          Expanded(
            child: async.when(
              loading: () => ListView(padding: const EdgeInsets.all(RW.gutter), children: const [Skeleton(height: 60), SizedBox(height: 12), Skeleton(height: 200)]),
              error: (e, _) => StateMessage(icon: Icons.search_off, title: failureText(e, s), actionLabel: s('common.retry'), onAction: () => ref.invalidate(orderProvider(id))),
              data: (o) => ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 28), children: [
                Text(s('orders.no').toUpperCase(), style: RW.label(context)),
                Semantics(header: true, child: Text(o.orderNo, style: RW.title(context))),
                const SizedBox(height: 4),
                Text(formatMyDate(o.createdAt, time: true), style: RW.mutedStyle(context)),
                const SizedBox(height: 16),
                Wrap(spacing: 8, runSpacing: 8, children: [StatusTag('${s('orders.payment')}: ${paymentLabel(s, o.payment)}', payColor(o.payment)), StatusTag('${s('orders.fulfil')}: ${fulfilLabel(s, o.fulfillment)}', RW.muted)]),
                if (o.payment == PaymentStatus.pending) ...[
                  const SizedBox(height: 14),
                  RwButton(s('pay.checkStatus'), kind: RwButtonKind.outline, onPressed: () => context.push('/payment/${o.id}')),
                ],
                const SizedBox(height: 22),
                if (o.payment == PaymentStatus.paid) _Timeline(o: o, s: s),
                if (o.trackingNo != null) ...[
                  const SizedBox(height: 18),
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s('orders.tracking').toUpperCase(), style: RW.label(context)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: Text('${o.courier ?? ''}  ${o.trackingNo}', style: RW.price(context))),
                      IconButton(tooltip: s('common.copy'), icon: const Icon(Icons.copy, size: 18, color: RW.muted), onPressed: () {
                        Clipboard.setData(ClipboardData(text: o.trackingNo!));
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('common.copied'))));
                      }),
                    ]),
                    if (cfg?.courierTrackingTemplates[o.courier] != null) ...[
                      const SizedBox(height: 8),
                      RwButton(s('orders.track'), kind: RwButtonKind.outline, onPressed: () => launchUrl(Uri.parse(cfg!.courierTrackingTemplates[o.courier]!.replaceAll('{no}', Uri.encodeComponent(o.trackingNo!))), mode: LaunchMode.externalApplication)),
                    ],
                  ])),
                ],
                const SizedBox(height: 18),
                Panel(child: Column(children: [
                  for (final i in o.items) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Text('${i.name} · ${i.sizeMl} mL × ${i.quantity}', style: RW.bodyStyle(context))), const SizedBox(width: 8), Text(rm(i.unitPriceSen * i.quantity), style: RW.price(context))])),
                  const Divider(height: 24),
                  _kv(context, s('cart.subtotal'), rm(o.subtotalSen)),
                  if (o.discountSen > 0) _kv(context, s('cart.discount'), '-${rm(o.discountSen)}'),
                  _kv(context, s('cart.shipping'), rm(o.shippingSen)),
                  const SizedBox(height: 6),
                  Row(children: [Expanded(child: Text(s('checkout.total'), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800))), Text(rm(o.totalSen), style: RW.price(context, size: 20))]),
                ])),
                const SizedBox(height: 14),
                Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('checkout.addr').toUpperCase(), style: RW.label(context)), const SizedBox(height: 8), Text(o.address.recipient, style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(o.address.oneLine, style: RW.mutedStyle(context))])),
                const SizedBox(height: 14),
                RwButton(s('orders.support'), kind: RwButtonKind.outline, icon: Icons.chat_bubble_outline, onPressed: () => context.push('/support?order=${Uri.encodeComponent(o.orderNo)}')),
                if (isDemoBuild && repo is DemoRepository && o.payment == PaymentStatus.paid && o.fulfillment != FulfillmentStatus.delivered) ...[
                  const SizedBox(height: 14),
                  Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s('demo.label'), style: RW.label(context)),
                    const SizedBox(height: 6),
                    Text(s('demo.advanceBody'), style: RW.mutedStyle(context).copyWith(fontSize: 13)),
                    const SizedBox(height: 10),
                    RwButton(s('demo.advance'), kind: RwButtonKind.outline, onPressed: () async {
                      await repo.demoAdvanceFulfillment(o.id);
                      ref.invalidate(orderProvider(id));
                      ref.invalidate(ordersProvider);
                    }),
                  ])),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _kv(BuildContext c, String k, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Expanded(child: Text(k, style: RW.mutedStyle(c))), Text(v, style: RW.price(c))]));
}

class _Timeline extends StatelessWidget {
  final Order o;
  final Strings s;
  const _Timeline({required this.o, required this.s});
  @override
  Widget build(BuildContext context) {
    const steps = [FulfillmentStatus.unfulfilled, FulfillmentStatus.packing, FulfillmentStatus.shipped, FulfillmentStatus.delivered];
    final cur = steps.indexOf(o.fulfillment);
    if (o.fulfillment == FulfillmentStatus.cancelled) return Text(s('status.ful.cancelled'), style: RW.mutedStyle(context).copyWith(color: RW.error));
    return Semantics(
      label: fulfilLabel(s, o.fulfillment),
      child: Row(children: [
        for (var i = 0; i < steps.length; i++) ...[
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(height: 4, decoration: BoxDecoration(color: i <= cur ? RW.accent : RW.divider, borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 8),
              Text(fulfilLabel(s, steps[i]), maxLines: 2, style: RW.mutedStyle(context).copyWith(fontSize: 11.5, color: i <= cur ? RW.paper : RW.muted, fontWeight: i == cur ? FontWeight.w800 : FontWeight.w500)),
            ]),
          ),
          if (i < steps.length - 1) const SizedBox(width: 6),
        ]
      ]),
    );
  }
}
