import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';
import 'common.dart';

class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({super.key});
  @override
  ConsumerState<ShopScreen> createState() => _ShopState();
}

class _ShopState extends ConsumerState<ShopScreen> {
  final _ctl = TextEditingController();

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final f = ref.watch(shopFilterProvider);
    final cat = ref.watch(catalogueProvider);
    if (_ctl.text != f.query) _ctl.text = f.query;
    final filtersActive = f.families.length + (f.inStockOnly ? 1 : 0);
    return RefreshIndicator(
      color: RW.ink,
      backgroundColor: RW.paper,
      onRefresh: () async {
        ref.invalidate(catalogueProvider);
        await ref.read(catalogueProvider.future).catchError((_) => <Product>[]);
      },
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(child: TopBar(wordmark: false, title: s('nav.shop').toUpperCase())),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Semantics(header: true, child: Text(s('shop.title'), style: RW.displayXL(context))),
                const SizedBox(height: 16),
                TextField(
                  controller: _ctl,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => ref.read(shopFilterProvider.notifier).update(f.copyWith(query: v)),
                  decoration: InputDecoration(
                    hintText: s('shop.search'),
                    prefixIcon: const Icon(Icons.search, color: RW.muted),
                    suffixIcon: f.query.isEmpty
                        ? null
                        : IconButton(tooltip: s('common.clear'), icon: const Icon(Icons.close, color: RW.muted), onPressed: () => ref.read(shopFilterProvider.notifier).update(f.copyWith(query: ''))),
                  ),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        for (final o in ShopSort.values) ...[
                          _Chip(label: s('shop.sort.${o.name}'), selected: f.sort == o, onTap: () => ref.read(shopFilterProvider.notifier).update(f.copyWith(sort: o))),
                          const SizedBox(width: 8),
                        ]
                      ]),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _Chip(label: filtersActive == 0 ? s('shop.filter') : '${s('shop.filter')} · $filtersActive', icon: Icons.tune, selected: filtersActive > 0, onTap: () => _openFilters(context)),
                ]),
              ]),
            ),
          ),
          ...cat.when(
            loading: () => [const SliverToBoxAdapter(child: SizedBox(height: 18)), const GridSkeleton(rows: 3)],
            error: (e, _) => [SliverFillRemaining(hasScrollBody: false, child: StateMessage(icon: Icons.wifi_off, title: s('err.network'), body: s('err.networkBody'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(catalogueProvider)))],
            data: (all) {
              final items = applyFilter(all, f);
              if (items.isEmpty) {
                return [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: StateMessage(
                      icon: Icons.search_off,
                      title: all.isEmpty ? s('home.emptyTitle') : s('shop.noResults'),
                      body: all.isEmpty ? s('home.emptyBody') : s('shop.noResultsBody'),
                      actionLabel: f.active && all.isNotEmpty ? s('shop.clear') : null,
                      onAction: () => ref.read(shopFilterProvider.notifier).clear(),
                    ),
                  )
                ];
              }
              return [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(RW.gutter, 18, RW.gutter, 14),
                    child: Row(children: [
                      Expanded(child: Text(s('shop.count').replaceFirst('{n}', '${items.length}'), style: RW.label(context))),
                      if (f.active) InkWell(onTap: () => ref.read(shopFilterProvider.notifier).clear(), child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Center(child: Text(s('shop.clear'), style: RW.mutedStyle(context).copyWith(decoration: TextDecoration.underline))))),
                    ]),
                  ),
                ),
                ProductGrid(items),
                const SliverToBoxAdapter(child: SizedBox(height: 16)),
              ];
            },
          ),
        ],
      ),
    );
  }

  void _openFilters(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _FilterSheet(),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  const _Chip({required this.label, required this.selected, required this.onTap, this.icon});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: motion(context, 160),
          decoration: BoxDecoration(color: selected ? RW.paper : Colors.transparent, border: Border.all(color: selected ? RW.paper : RW.divider), borderRadius: BorderRadius.circular(9)),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () {
              tick();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (icon != null) ...[Icon(icon, size: 17, color: selected ? RW.ink : RW.paper), const SizedBox(width: 6)],
                  Text(label, style: TextStyle(fontFamily: RW.body, fontSize: 13, fontWeight: FontWeight.w800, color: selected ? RW.ink : RW.paper)),
                ]),
              ),
            ),
          ),
        ),
      );
}

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final f = ref.watch(shopFilterProvider);
    void set(ShopFilter n) => ref.read(shopFilterProvider.notifier).update(n);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(RW.gutter, 0, RW.gutter, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(s('shop.filter'), style: RW.title(context)),
          const SizedBox(height: 20),
          Text(s('shop.family').toUpperCase(), style: RW.label(context)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final fam in ScentFamily.values)
              _Chip(
                label: s('family.${fam.name}'),
                selected: f.families.contains(fam),
                onTap: () {
                  final n = {...f.families};
                  n.contains(fam) ? n.remove(fam) : n.add(fam);
                  set(f.copyWith(families: n));
                },
              ),
          ]),
          const SizedBox(height: 18),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s('shop.inStock'), style: RW.bodyStyle(context)),
            value: f.inStockOnly,
            onChanged: (v) => set(f.copyWith(inStockOnly: v)),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: RwButton(s('shop.clear'), kind: RwButtonKind.outline, onPressed: () => set(f.copyWith(families: {}, inStockOnly: false)))),
            const SizedBox(width: 12),
            Expanded(child: RwButton(s('common.done'), onPressed: () => Navigator.of(context).pop())),
          ]),
        ]),
      ),
    );
  }
}
