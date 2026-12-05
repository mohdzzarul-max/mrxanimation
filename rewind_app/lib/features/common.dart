import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/art.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';

class TopBar extends ConsumerWidget {
  final bool wordmark;
  final String? title;
  final bool back;
  final Widget? trailing;
  const TopBar({super.key, this.wordmark = true, this.title, this.back = false, this.trailing});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final count = ref.watch(cartCountProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter - 2, 8),
      child: Row(children: [
        if (back) ...[RwIconButton(icon: Icons.arrow_back, label: s('common.back'), onTap: () => context.canPop() ? context.pop() : context.go('/home')), const SizedBox(width: 12)],
        Expanded(
          child: wordmark
              ? Align(alignment: Alignment.centerLeft, child: GestureDetector(onTap: () => context.go('/home'), child: const Wordmark()))
              : Semantics(header: true, child: Text(title ?? '', style: RW.label(context), overflow: TextOverflow.ellipsis)),
        ),
        ?trailing,
        RwIconButton(icon: Icons.shopping_bag_outlined, label: s('common.cart'), badge: count, onTap: () => context.push('/cart')),
      ]),
    );
  }
}

class ProductCard extends ConsumerWidget {
  final Product p;
  final double? width;
  const ProductCard(this.p, {super.key, this.width});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final pal = artPalettes[p.paletteIndex % artPalettes.length];
    final price = p.minPriceSen;
    final sizes = p.activeVariants.map((v) => '${v.sizeMl} mL').join(' · ');
    // Unique per card instance: the same product may appear on several tabs/rails at once.
    final heroTag = 'art-${p.slug}-${identityHashCode(context)}';
    return SizedBox(
      width: width,
      child: Pressable(
        semanticLabel: '${p.name}${price == null ? '' : ', ${s('product.from')} ${rm(price)}'}${p.inStock ? '' : ', ${s('product.soldOut')}'}',
        onTap: () => context.push('/product/${p.slug}', extra: heroTag),
        child: ExcludeSemantics(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AspectRatio(
              aspectRatio: 1 / 1.12,
              child: Hero(
                tag: heroTag,
                child: Container(
                  decoration: BoxDecoration(color: pal.backdrop, borderRadius: BorderRadius.circular(10)),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(fit: StackFit.expand, children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 18, 22, 14),
                      child: p.imageUrls.isNotEmpty
                          ? Image.network(p.imageUrls.first, fit: BoxFit.contain, cacheWidth: 400, errorBuilder: (_, _, _) => BottleArt(name: p.name, paletteIndex: p.paletteIndex))
                          : BottleArt(name: p.name, paletteIndex: p.paletteIndex, sizeMl: p.activeVariants.isEmpty ? 50 : p.activeVariants.last.sizeMl),
                    ),
                    if (!p.inStock) Positioned(top: 8, left: 8, child: Tag(s('product.soldOut'), color: RW.paper)),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(p.name, style: const TextStyle(fontFamily: RW.display, fontSize: 15, fontWeight: FontWeight.w700, letterSpacing: -.2, color: RW.paper), maxLines: 2, overflow: TextOverflow.ellipsis),
            if (sizes.isNotEmpty) Text(sizes, style: RW.mutedStyle(context).copyWith(fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(price == null ? s('product.noPrice') : '${s('product.from')} ${rm(price)}', style: RW.price(context)),
          ]),
        ),
      ),
    );
  }
}

/// Two-column grid built from rows so heights follow content (safe at 2.0 text scale) and lazily built.
class ProductGrid extends StatelessWidget {
  final List<Product> items;
  const ProductGrid(this.items, {super.key});
  @override
  Widget build(BuildContext context) {
    final rows = (items.length / 2).ceil();
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: RW.gutter),
      sliver: SliverList.builder(
        itemCount: rows,
        itemBuilder: (_, r) {
          final a = items[r * 2];
          final b = r * 2 + 1 < items.length ? items[r * 2 + 1] : null;
          return Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Reveal(delayMs: (r * 40).clamp(0, 200), child: ProductCard(a))),
              const SizedBox(width: RW.gap),
              Expanded(child: b == null ? const SizedBox() : Reveal(delayMs: (r * 40 + 30).clamp(0, 240), child: ProductCard(b))),
            ]),
          );
        },
      ),
    );
  }
}

class GridSkeleton extends StatelessWidget {
  final int rows;
  const GridSkeleton({super.key, this.rows = 2});
  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: RW.gutter),
        sliver: SliverList.builder(
          itemCount: rows,
          itemBuilder: (_, _) => Padding(
            padding: const EdgeInsets.only(bottom: 22),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < 2; i++) ...[
                if (i == 1) const SizedBox(width: RW.gap),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  AspectRatio(aspectRatio: 1 / 1.12, child: const Skeleton()),
                  const SizedBox(height: 10),
                  const Skeleton(height: 14, width: 90, radius: 4),
                  const SizedBox(height: 6),
                  const Skeleton(height: 12, width: 60, radius: 4),
                ])),
              ]
            ]),
          ),
        ),
      );
}

/// Maps a [Failure] to translated copy.
String failureText(Object e, Strings s) {
  if (e is Failure) {
    final k = 'err.${e.code}';
    final t = s(k);
    return t == k ? s('err.generic') : t;
  }
  return s('err.generic');
}
