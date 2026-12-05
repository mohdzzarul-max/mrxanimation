import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/art.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';
import 'common.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final cat = ref.watch(catalogueProvider);
    final banners = ref.watch(bannersProvider);
    return RefreshIndicator(
      color: RW.ink,
      backgroundColor: RW.paper,
      onRefresh: () async {
        ref.invalidate(catalogueProvider);
        ref.invalidate(bannersProvider);
        await ref.read(catalogueProvider.future).catchError((_) => <Product>[]);
      },
      child: CustomScrollView(
        slivers: [
          const SliverToBoxAdapter(child: TopBar()),
          SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter, 0), child: _Hero(featured: cat.value))),
          ...cat.when(
            loading: () => [
              SliverToBoxAdapter(child: SectionHeader(s('home.collection'))),
              const GridSkeleton(),
            ],
            error: (e, _) => [
              SliverFillRemaining(hasScrollBody: false, child: StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('err.networkBody'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(catalogueProvider))),
            ],
            data: (all) => _sections(context, ref, s, all, banners.value ?? const []),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref, Strings s, List<Product> all, List<PromoBanner> banners) {
    final newest = ([...all]..sort((a, b) => b.createdAt.compareTo(a.createdAt))).take(5).toList();
    final best = ([...all.where((p) => p.paidQty > 0)]..sort((a, b) => b.paidQty.compareTo(a.paidQty))).take(5).toList();
    return [
      if (all.isEmpty)
        SliverFillRemaining(hasScrollBody: false, child: StateMessage(icon: Icons.inventory_2_outlined, title: s('home.emptyTitle'), body: s('home.emptyBody')))
      else ...[
        SliverToBoxAdapter(child: SectionHeader(s('home.new'), action: s('home.seeAll'), onAction: () => context.go('/shop'))),
        SliverToBoxAdapter(child: _Rail(newest)),
        if (best.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionHeader(s('home.best'))),
          SliverToBoxAdapter(child: _Rail(best, ranked: true)),
        ],
        if (banners.isNotEmpty) ...[
          SliverToBoxAdapter(child: SectionHeader(s('home.offers'))),
          SliverToBoxAdapter(child: Column(children: [for (final b in banners) Padding(padding: const EdgeInsets.fromLTRB(RW.gutter, 0, RW.gutter, 12), child: _OfferCard(b))])),
        ],
        SliverToBoxAdapter(child: SectionHeader(s('home.all'), action: s('home.seeAll'), onAction: () => context.go('/shop'))),
        ProductGrid(all.take(4).toList()),
        SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.symmetric(horizontal: RW.gutter), child: RwButton(s('home.browseAll'), kind: RwButtonKind.outline, onPressed: () => context.go('/shop'), icon: Icons.arrow_forward))),
        const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(RW.gutter, 28, RW.gutter, 0), child: _ClubTeaser())),
      ],
    ];
  }
}

class _Hero extends ConsumerWidget {
  final List<Product>? featured;
  const _Hero({this.featured});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final p = featured?.where((p) => p.featured).firstOrNull ?? featured?.firstOrNull;
    return Semantics(
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 240),
        decoration: BoxDecoration(color: const Color(0xFFD6C8A9), borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          const Positioned.fill(child: CustomPaint(painter: GrainPainter(opacity: .09))),
          Positioned.fill(child: CustomPaint(painter: _StripePainter())),
          Positioned(
            right: -4,
            bottom: 8,
            child: ExcludeSemantics(
              child: Transform.rotate(
                angle: .16,
                child: SizedBox(width: 120, child: BottleArt(name: p?.name ?? 'REWIND', paletteIndex: p?.paletteIndex ?? 0)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s('home.heroEyebrow'), style: RW.label(context).copyWith(color: RW.onPaperMuted, fontSize: 11)),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text('${s('home.heroA')}\n${s('home.heroB')}\n${s('home.heroC')}', style: const TextStyle(fontFamily: RW.display, fontSize: 36, height: .96, letterSpacing: -1, fontWeight: FontWeight.w700, color: RW.onPaper)),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(constraints: const BoxConstraints(maxWidth: 150), child: Text(s('home.heroBody'), style: const TextStyle(fontFamily: RW.body, fontSize: 12.5, height: 1.35, color: RW.onPaper))),
              const SizedBox(height: 14),
              Material(
                color: RW.ink,
                borderRadius: BorderRadius.circular(9),
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () => context.go('/shop'),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Flexible(child: Text(s('home.heroCta'), style: const TextStyle(fontFamily: RW.body, color: RW.paper, fontWeight: FontWeight.w800, fontSize: 13))),
                      const SizedBox(width: 8),
                      const Icon(Icons.arrow_forward, size: 16, color: RW.paper),
                    ])),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _StripePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x14FFFFFF)..strokeWidth = 1;
    for (double x = -size.height; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height * .6, 0), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

class _Rail extends StatelessWidget {
  final List<Product> items;
  final bool ranked;
  const _Rail(this.items, {this.ranked = false});
  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.sizeOf(context).width * .42).clamp(140.0, 190.0);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: RW.gutter),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: RW.gap),
          Stack(children: [
            ProductCard(items[i], width: w),
            if (ranked)
              Positioned(
                top: 8,
                right: 8,
                child: ExcludeSemantics(child: Text('0${i + 1}', style: const TextStyle(fontFamily: RW.display, fontSize: 13, fontWeight: FontWeight.w700, color: RW.paper, fontFeatures: RW.tabular))),
              ),
          ]),
        ]
      ]),
    );
  }
}

class _OfferCard extends ConsumerWidget {
  final PromoBanner b;
  const _OfferCard(this.b);
  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
        child: Row(children: [
          const Icon(Icons.local_offer_outlined, color: RW.accent),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.title, style: const TextStyle(fontFamily: RW.display, fontWeight: FontWeight.w700, fontSize: 16, color: RW.paper)),
            const SizedBox(height: 4),
            Text(b.body, style: RW.mutedStyle(context).copyWith(fontSize: 13)),
          ])),
        ]),
      );
}

class _ClubTeaser extends ConsumerWidget {
  const _ClubTeaser();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Pressable(
      semanticLabel: s('home.clubTitle'),
      onTap: () => context.go('/club'),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: RW.cardPaper, borderRadius: BorderRadius.circular(14)),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          Positioned(right: -14, bottom: -34, child: ExcludeSemantics(child: Icon(Icons.fast_rewind, size: 150, color: RW.onPaper.withValues(alpha: .08)))),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('REWIND® CLUB', style: RW.label(context).copyWith(color: RW.onPaperMuted)),
            const SizedBox(height: 22),
            Text(s('home.clubTitle'), style: const TextStyle(fontFamily: RW.display, fontSize: 28, height: 1.02, letterSpacing: -.7, fontWeight: FontWeight.w700, color: RW.onPaper)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Text(s('home.clubBody'), style: const TextStyle(fontFamily: RW.body, fontSize: 13, color: RW.onPaper))),
              const Icon(Icons.arrow_forward, color: RW.onPaper),
            ]),
          ]),
        ]),
      ),
    );
  }
}
