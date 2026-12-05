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

class ProductScreen extends ConsumerStatefulWidget {
  final String slug;
  final String? heroTag; // from the tapped card; null when opened by deep link (no shared-element transition)
  const ProductScreen({super.key, required this.slug, this.heroTag});
  @override
  ConsumerState<ProductScreen> createState() => _ProductState();
}

class _ProductState extends ConsumerState<ProductScreen> {
  String? _variantId;
  int _qty = 1;
  bool _justAdded = false;
  final _page = PageController();
  int _pageIdx = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final async = ref.watch(productBySlugProvider(widget.slug));
    return Scaffold(
      body: async.when(
        loading: () => const _Loading(),
        error: (e, _) => SafeArea(child: Column(children: [const TopBar(back: true, wordmark: false), Expanded(child: StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('err.networkBody'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(catalogueProvider)))])),
        data: (p) => p == null
            ? SafeArea(child: Column(children: [const TopBar(back: true, wordmark: false), Expanded(child: StateMessage(icon: Icons.search_off, title: s('product.notFound')))]))
            : _body(context, s, p),
      ),
    );
  }

  Widget _body(BuildContext context, Strings s, Product p) {
    final variants = p.activeVariants;
    final sel = variants.where((v) => v.id == _variantId).firstOrNull ?? variants.where((v) => v.inStock).firstOrNull ?? variants.firstOrNull;
    final pal = artPalettes[p.paletteIndex % artPalettes.length];
    final lang = ref.watch(localeProvider);
    final desc = p.desc(lang);
    final cap = sel == null ? 0 : sel.available.clamp(0, 10);
    final qty = _qty.clamp(1, cap == 0 ? 1 : cap);
    final canBuy = sel != null && sel.inStock;
    final top = MediaQuery.paddingOf(context).top;
    final views = [ArtView.bottle, ArtView.closeup, ArtView.box];

    return Column(children: [
      Expanded(
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: Stack(children: [
              Hero(
                tag: widget.heroTag ?? 'art-detail-${p.slug}',
                child: Container(
                  color: pal.backdrop,
                  height: 330 + top,
                  padding: EdgeInsets.only(top: top),
                  child: Column(children: [
                    Expanded(
                      child: Semantics(
                        label: '${p.name}, ${s('product.gallery')} ${_pageIdx + 1}/${views.length}',
                        child: PageView.builder(
                          controller: _page,
                          itemCount: views.length,
                          onPageChanged: (i) {
                            tick();
                            setState(() => _pageIdx = i);
                          },
                          itemBuilder: (_, i) => GestureDetector(
                            onTap: () => _zoom(context, p, views[i], sel?.sizeMl ?? 50),
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: views[i] == ArtView.bottle ? 90 : 40, vertical: 10),
                              child: p.imageUrls.isNotEmpty
                                  ? Image.network(p.imageUrls[i % p.imageUrls.length], fit: BoxFit.contain)
                                  : ClipRect(child: BottleArt(name: p.name, paletteIndex: p.paletteIndex, sizeMl: sel?.sizeMl ?? 50, view: views[i])),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        for (var i = 0; i < views.length; i++)
                          AnimatedContainer(duration: motion(context, 200), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _pageIdx ? 18 : 6, height: 6, decoration: BoxDecoration(color: i == _pageIdx ? RW.paper : RW.paper.withValues(alpha: .35), borderRadius: BorderRadius.circular(3))),
                      ]),
                    ),
                  ]),
                ),
              ),
              Positioned(top: top + 4, left: 0, right: 0, child: const TopBar(back: true, wordmark: false)),
            ]),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(RW.gutter, 22, RW.gutter, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('REWIND® / ${s('family.${p.family.name}').toUpperCase()}', style: RW.label(context)),
                const SizedBox(height: 8),
                Semantics(header: true, child: Text(p.name, style: RW.displayXL(context))),
                if (showInspiredBy && p.inspiredBy != null) ...[
                  const SizedBox(height: 6),
                  Text('${s('product.inspired')}: ${p.inspiredBy}', style: RW.mutedStyle(context)),
                ],
                if (p.accords.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Wrap(spacing: 8, runSpacing: 8, children: [for (final a in p.accords) Tag(a, color: RW.accent)]),
                ],
                if (desc != null) ...[const SizedBox(height: 16), Text(desc, style: RW.mutedStyle(context))],
                const SizedBox(height: 22),
                const Divider(),
                const SizedBox(height: 18),
                Text(s('product.size'), style: RW.section(context)),
                const SizedBox(height: 12),
                if (variants.isEmpty)
                  Text(s('product.noVariants'), style: RW.mutedStyle(context))
                else
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final v in variants)
                      _SizeChip(
                        label: '${v.sizeMl} mL',
                        selected: sel?.id == v.id,
                        unavailable: !v.inStock,
                        soldOut: s('product.soldOut'),
                        onTap: () {
                          tick();
                          setState(() {
                            _variantId = v.id;
                            _qty = 1;
                          });
                        },
                      ),
                  ]),
                const SizedBox(height: 10),
                if (sel != null) _Availability(v: sel),
                if (p.hasNotes) ...[
                  const SizedBox(height: 22),
                  Panel(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s('product.profile').toUpperCase(), style: RW.label(context)),
                      const SizedBox(height: 14),
                      _NoteRow(s('product.top'), p.top),
                      _NoteRow(s('product.heart'), p.heart),
                      _NoteRow(s('product.base'), p.base),
                    ]),
                  ),
                ],
                if (p.isDemo) ...[const SizedBox(height: 16), Text(s('demo.productNote'), style: RW.mutedStyle(context).copyWith(fontSize: 12))],
              ]),
            ),
          ),
        ]),
      ),
      _Footer(
        price: sel == null ? null : sel.priceSen * qty,
        qty: qty,
        canBuy: canBuy,
        maxQty: cap,
        justAdded: _justAdded,
        onQty: (q) {
          tick();
          setState(() => _qty = q);
        },
        onAdd: () {
          if (sel == null) return;
          final ok = ref.read(cartProvider.notifier).add(sel, qty);
          if (!ok) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('product.maxInCart'))));
            return;
          }
          bump();
          setState(() {
            _justAdded = true;
            _qty = 1;
          });
          Future.delayed(const Duration(milliseconds: 1400), () {
            if (mounted) setState(() => _justAdded = false);
          });
        },
        onCart: () => context.push('/cart'),
      ),
    ]);
  }

  void _zoom(BuildContext context, Product p, ArtView v, int ml) {
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: motion(context, 220),
      pageBuilder: (_, a, _) => FadeTransition(
        opacity: a,
        child: Scaffold(
          backgroundColor: artPalettes[p.paletteIndex % artPalettes.length].backdrop,
          body: SafeArea(
            child: Stack(children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: Center(child: Padding(padding: const EdgeInsets.all(24), child: p.imageUrls.isNotEmpty ? Image.network(p.imageUrls.first) : BottleArt(name: p.name, paletteIndex: p.paletteIndex, sizeMl: ml, view: v))),
                ),
              ),
              Positioned(top: 8, right: 8, child: RwIconButton(icon: Icons.close, label: ref.read(stringsProvider)('common.close'), onTap: () => Navigator.of(context).pop())),
            ]),
          ),
        ),
      ),
    ));
  }
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => const Column(children: [
        Skeleton(height: 380, radius: 0),
        Padding(padding: EdgeInsets.all(20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skeleton(height: 14, width: 120, radius: 4), SizedBox(height: 12), Skeleton(height: 36, width: 220, radius: 6), SizedBox(height: 18), Skeleton(height: 44, width: 260, radius: 8)])),
      ]);
}

class _SizeChip extends StatelessWidget {
  final String label, soldOut;
  final bool selected, unavailable;
  final VoidCallback onTap;
  const _SizeChip({required this.label, required this.selected, required this.unavailable, required this.soldOut, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        enabled: !unavailable,
        label: '$label${unavailable ? ', $soldOut' : ''}',
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: motion(context, 160),
          decoration: BoxDecoration(color: selected ? RW.paper : Colors.transparent, border: Border.all(color: selected ? RW.paper : RW.divider), borderRadius: BorderRadius.circular(8)),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Center(
                  child: Text(label, style: TextStyle(fontFamily: RW.body, fontWeight: FontWeight.w800, fontSize: 14, color: selected ? RW.ink : (unavailable ? RW.muted : RW.paper), decoration: unavailable ? TextDecoration.lineThrough : null, decorationColor: RW.muted)),
                ),
              ),
            ),
          ),
        ),
      );
}

class _Availability extends ConsumerWidget {
  final Variant v;
  const _Availability({required this.v});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final (txt, col) = !v.inStock ? (s('product.soldOut'), RW.error) : (v.available <= 3 ? (s('product.lowStock').replaceFirst('{n}', '${v.available}'), RW.accent) : (s('product.inStock'), RW.success));
    return Row(children: [Icon(Icons.circle, size: 8, color: col), const SizedBox(width: 8), Expanded(child: Text(txt, style: RW.mutedStyle(context).copyWith(color: col)))]);
  }
}

class _NoteRow extends StatelessWidget {
  final String label;
  final List<String> notes;
  const _NoteRow(this.label, this.notes);
  @override
  Widget build(BuildContext context) => notes.isEmpty
      ? const SizedBox()
      : Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 74, child: Text(label, style: RW.mutedStyle(context).copyWith(fontSize: 13))),
            Expanded(child: Text(notes.join(', '), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w700))),
          ]),
        );
}

class _Footer extends ConsumerWidget {
  final int? price;
  final int qty, maxQty;
  final bool canBuy, justAdded;
  final ValueChanged<int> onQty;
  final VoidCallback onAdd, onCart;
  const _Footer({required this.price, required this.qty, required this.maxQty, required this.canBuy, required this.justAdded, required this.onQty, required this.onAdd, required this.onCart});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Container(
      decoration: const BoxDecoration(color: RW.ink, border: Border(top: BorderSide(color: RW.divider))),
      padding: EdgeInsets.fromLTRB(RW.gutter, 12, RW.gutter, 12 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s('product.price').toUpperCase(), style: RW.label(context).copyWith(fontSize: 11)),
            AnimatedSwitcher(duration: motion(context, 160), child: Text(price == null ? '—' : rm(price!), key: ValueKey(price), style: RW.price(context, size: 24))),
          ])),
          Qty(qty: qty, max: maxQty, enabled: canBuy, onChanged: onQty),
        ]),
        const SizedBox(height: 12),
        AnimatedSwitcher(
          duration: motion(context, 240),
          child: justAdded
              ? Row(key: const ValueKey('added'), children: [
                  Expanded(child: RwButton(s('product.added'), icon: Icons.check, onPressed: onCart)),
                  const SizedBox(width: 10),
                  RwButton(s('common.cart'), kind: RwButtonKind.outline, expand: false, onPressed: onCart),
                ])
              : RwButton(canBuy ? s('product.add') : s('product.soldOut'), key: const ValueKey('add'), onPressed: canBuy ? onAdd : null),
        ),
      ]),
    );
  }
}

class Qty extends ConsumerWidget {
  final int qty, max;
  final bool enabled;
  final ValueChanged<int> onChanged;
  const Qty({super.key, required this.qty, required this.max, required this.onChanged, this.enabled = true});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    Widget b(IconData i, String l, VoidCallback? f) => Semantics(
          button: true,
          enabled: f != null,
          label: l,
          excludeSemantics: true,
          child: InkResponse(onTap: f, radius: 26, child: SizedBox(width: 48, height: 48, child: Icon(i, size: 20, color: f == null ? RW.divider : RW.paper))),
        );
    return Container(
      decoration: BoxDecoration(border: Border.all(color: RW.divider), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        b(Icons.remove, s('common.less'), enabled && qty > 1 ? () => onChanged(qty - 1) : null),
        SizedBox(width: 28, child: Semantics(label: '${s('common.qty')} $qty', excludeSemantics: true, child: Text('$qty', textAlign: TextAlign.center, style: RW.price(context, size: 17)))),
        b(Icons.add, s('common.more'), enabled && qty < max ? () => onChanged(qty + 1) : null),
      ]),
    );
  }
}
