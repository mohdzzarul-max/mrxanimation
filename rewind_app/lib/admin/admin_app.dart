import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'admin_api.dart';

final adminApiProvider = Provider<AdminApi>((ref) => throw UnimplementedError('override in main'));
class _ValueNotifier<T> extends Notifier<T> {
  final T initial;
  _ValueNotifier(this.initial);
  @override
  T build() => initial;
  void set(T v) => state = v;
}

final adminLangProvider = NotifierProvider<_ValueNotifier<String>, String>(() => _ValueNotifier('ms'));
final adminAuthedProvider = NotifierProvider<_ValueNotifier<bool>, bool>(() => _ValueNotifier(false));

const _ms = {
  'title': 'REWIND Admin', 'demo': 'DEMO · DATA CONTOH · TIADA DATA SEBENAR', 'signin': 'Log masuk pentadbir', 'email': 'E-mel', 'password': 'Kata laluan',
  'demoEnter': 'Masuk (mod demo)', 'notAdmin': 'Akaun ini bukan pentadbir.', 'signout': 'Log keluar',
  'nav.dashboard': 'Papan pemuka', 'nav.orders': 'Pesanan', 'nav.stock': 'Stok', 'nav.club': 'Club', 'nav.marketing': 'Pemasaran', 'nav.settings': 'Tetapan',
  'paidSales': 'Jualan dibayar', 'paidOrders': 'Pesanan dibayar', 'toFulfil': 'Perlu dihantar', 'needsReview': 'Perlu semakan', 'members': 'Ahli', 'top': 'Paling laris',
  'noData': 'Tiada data lagi.', 'retry': 'Cuba lagi', 'error': 'Ralat. Cuba lagi.', 'save': 'Simpan', 'cancel': 'Batal', 'reason': 'Sebab (wajib)', 'delta': 'Perubahan (+/-)',
  'onHand': 'Ada', 'reserved': 'Ditempah', 'available': 'Boleh jual', 'adjust': 'Laras', 'points': 'Mata', 'export': 'Eksport CSV (PII minimum)', 'copied': 'CSV disalin ke papan klip.',
  'payment': 'Bayaran', 'fulfil': 'Penghantaran', 'courier': 'Kurier', 'tracking': 'No. penjejakan', 'bannerNote': 'Banner & baucar diurus melalui jadual pangkalan data; suntingan penuh akan datang.',
  'shipping': 'Kadar penghantaran', 'shippingOff': 'Kadar belum ditetapkan oleh pemilik — checkout disekat.', 'rewards': 'Ganjaran Club', 'on': 'Aktif', 'off': 'Tidak aktif',
  'reason_required': 'Sebab diperlukan.', 'below_reserved': 'Tidak boleh bawah stok yang ditempah.', 'forbidden': 'Tiada kebenaran.', 'lang': 'English',
};
const _en = {
  'title': 'REWIND Admin', 'demo': 'DEMO · SAMPLE DATA · NOT REAL DATA', 'signin': 'Admin sign in', 'email': 'Email', 'password': 'Password',
  'demoEnter': 'Enter (demo mode)', 'notAdmin': 'This account is not an admin.', 'signout': 'Sign out',
  'nav.dashboard': 'Dashboard', 'nav.orders': 'Orders', 'nav.stock': 'Stock', 'nav.club': 'Club', 'nav.marketing': 'Marketing', 'nav.settings': 'Settings',
  'paidSales': 'Paid sales', 'paidOrders': 'Paid orders', 'toFulfil': 'To fulfil', 'needsReview': 'Needs review', 'members': 'Members', 'top': 'Top sellers',
  'noData': 'No data yet.', 'retry': 'Retry', 'error': 'Something went wrong. Retry.', 'save': 'Save', 'cancel': 'Cancel', 'reason': 'Reason (required)', 'delta': 'Change (+/-)',
  'onHand': 'On hand', 'reserved': 'Reserved', 'available': 'Available', 'adjust': 'Adjust', 'points': 'Points', 'export': 'Export CSV (minimum PII)', 'copied': 'CSV copied to clipboard.',
  'payment': 'Payment', 'fulfil': 'Fulfilment', 'courier': 'Courier', 'tracking': 'Tracking no.', 'bannerNote': 'Banners and vouchers are managed via database tables; full editors are planned.',
  'shipping': 'Shipping rates', 'shippingOff': 'Rates not set by the owner yet — checkout is blocked.', 'rewards': 'Club rewards', 'on': 'On', 'off': 'Off',
  'reason_required': 'A reason is required.', 'below_reserved': 'Cannot go below reserved stock.', 'forbidden': 'Not permitted.', 'lang': 'Bahasa Melayu',
};

String Function(String) _tr(WidgetRef ref) {
  final m = ref.watch(adminLangProvider) == 'ms' ? _ms : _en;
  return (k) => m[k] ?? k;
}

class AdminApp extends ConsumerWidget {
  const AdminApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authed = ref.watch(adminAuthedProvider);
    return MaterialApp(
      title: 'REWIND Admin', debugShowCheckedModeBanner: false, theme: buildTheme(), themeMode: ThemeMode.dark, darkTheme: buildTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates, supportedLocales: const [Locale('ms'), Locale('en')], locale: Locale(ref.watch(adminLangProvider)),
      home: authed ? const _Shell() : const _Login(),
    );
  }
}

class _Login extends ConsumerStatefulWidget {
  const _Login();
  @override
  ConsumerState<_Login> createState() => _LoginState();
}

class _LoginState extends ConsumerState<_Login> {
  final _e = TextEditingController(), _p = TextEditingController();
  String? _err;
  bool _busy = false;
  @override
  void dispose() { _e.dispose(); _p.dispose(); super.dispose(); }

  Future<void> _go() async {
    final t = _tr(ref);
    setState(() { _busy = true; _err = null; });
    try {
      final ok = await ref.read(adminApiProvider).signInAdmin(_e.text.trim(), _p.text);
      if (!mounted) return;
      if (ok) { ref.read(adminAuthedProvider.notifier).set(true); } else { setState(() => _err = t('notAdmin')); }
    } catch (_) { if (mounted) setState(() => _err = t('error')); }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = _tr(ref);
    final api = ref.watch(adminApiProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          if (api.isDemo) _DemoBar(t('demo')),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: ListView(padding: const EdgeInsets.all(24), shrinkWrap: true, children: [
                  Text('REWIND®', style: RW.displayXL(context)),
                  const SizedBox(height: 4),
                  Text(t('title').toUpperCase(), style: RW.label(context)),
                  const SizedBox(height: 28),
                  if (api.isDemo)
                    FilledButton(onPressed: _go, child: Text(t('demoEnter')))
                  else ...[
                    Text(t('signin'), style: RW.title(context)),
                    const SizedBox(height: 14),
                    TextField(controller: _e, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.username], decoration: InputDecoration(labelText: t('email'))),
                    const SizedBox(height: 12),
                    TextField(controller: _p, obscureText: true, autofillHints: const [AutofillHints.password], onSubmitted: (_) => _go(), decoration: InputDecoration(labelText: t('password'))),
                    if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: const TextStyle(color: RW.error))),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _busy ? null : _go, child: Text(t('signin'))),
                  ],
                  const SizedBox(height: 12),
                  TextButton(onPressed: () => ref.read(adminLangProvider.notifier).set(ref.read(adminLangProvider) == 'ms' ? 'en' : 'ms'), child: Text(t('lang'))),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _DemoBar extends StatelessWidget {
  final String text;
  const _DemoBar(this.text);
  @override
  Widget build(BuildContext context) => Container(width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 6), color: RW.accent, child: Center(child: Text(text, style: const TextStyle(color: RW.onPaper, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .8))));
}

const _tabs = [('nav.dashboard', Icons.space_dashboard_outlined), ('nav.orders', Icons.receipt_long_outlined), ('nav.stock', Icons.inventory_2_outlined), ('nav.club', Icons.card_membership_outlined), ('nav.marketing', Icons.campaign_outlined), ('nav.settings', Icons.settings_outlined)];

class _Shell extends ConsumerStatefulWidget {
  const _Shell();
  @override
  ConsumerState<_Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<_Shell> {
  int _i = 0;
  @override
  Widget build(BuildContext context) {
    final t = _tr(ref);
    final api = ref.watch(adminApiProvider);
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pages = <Widget>[const _DashboardPage(), const _OrdersPage(), const _StockPage(), const _ClubPage(), const _MarketingPage(), const _SettingsPage()];
    final body = Padding(padding: const EdgeInsets.all(20), child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: pages[_i])));
    return Scaffold(
      appBar: AppBar(
        title: Text('REWIND® · ${t('title')}'),
        actions: [
          TextButton(onPressed: () => ref.read(adminLangProvider.notifier).set(ref.read(adminLangProvider) == 'ms' ? 'en' : 'ms'), child: Text(t('lang'))),
          TextButton(onPressed: () async { await api.signOut(); ref.read(adminAuthedProvider.notifier).set(false); }, child: Text(t('signout'))),
        ],
        bottom: api.isDemo ? PreferredSize(preferredSize: const Size.fromHeight(24), child: _DemoBar(t('demo'))) : null,
      ),
      body: wide
          ? Row(children: [
              NavigationRail(
                backgroundColor: RW.panel, selectedIndex: _i, onDestinationSelected: (v) => setState(() => _i = v), labelType: NavigationRailLabelType.all,
                destinations: [for (final (k, ic) in _tabs) NavigationRailDestination(icon: Icon(ic), label: Text(t(k)))],
              ),
              Expanded(child: body),
            ])
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(selectedIndex: _i, onDestinationSelected: (v) => setState(() => _i = v), destinations: [for (final (k, ic) in _tabs) NavigationDestination(icon: Icon(ic), label: t(k))]),
    );
  }
}

/// Loads async data with loading / error+retry / empty states.
class _Load<T> extends ConsumerStatefulWidget {
  final Future<T> Function(AdminApi) load;
  final Widget Function(BuildContext, T, VoidCallback reload) build;
  const _Load({required this.load, required this.build});
  @override
  ConsumerState<_Load<T>> createState() => _LoadState<T>();
}

class _LoadState<T> extends ConsumerState<_Load<T>> {
  late Future<T> _f = widget.load(ref.read(adminApiProvider));
  void _reload() => setState(() => _f = widget.load(ref.read(adminApiProvider)));
  @override
  Widget build(BuildContext context) {
    final t = _tr(ref);
    return FutureBuilder<T>(
      future: _f,
      builder: (c, s) {
        if (s.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator(color: RW.accent));
        if (s.hasError) return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(t('error')), const SizedBox(height: 8), OutlinedButton(onPressed: _reload, child: Text(t('retry')))]));
        return widget.build(c, s.data as T, _reload);
      },
    );
  }
}

void _toast(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

class _Stat extends StatelessWidget {
  final String label, value;
  final bool warn;
  const _Stat(this.label, this.value, {this.warn = false});
  @override
  Widget build(BuildContext context) => Container(
        width: 200, padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: RW.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: warn ? RW.accent : RW.divider)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label.toUpperCase(), style: RW.label(context)), const SizedBox(height: 8), Text(value, style: RW.title(context).copyWith(fontFeatures: RW.tabular))]),
      );
}

class _DashboardPage extends ConsumerWidget {
  const _DashboardPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = _tr(ref);
    final now = DateTime.now();
    return _Load<Dashboard>(
      load: (a) => a.dashboard(DateTime(now.year, now.month, 1), now),
      build: (c, d, _) => ListView(children: [
        Wrap(spacing: 12, runSpacing: 12, children: [
          _Stat(t('paidSales'), formatSen(d.paidSalesSen)), _Stat(t('paidOrders'), '${d.paidOrders}'), _Stat(t('toFulfil'), '${d.toFulfil}', warn: d.toFulfil > 0),
          _Stat(t('needsReview'), '${d.needsReview}', warn: d.needsReview > 0), _Stat(t('members'), '${d.members}'),
        ]),
        const SizedBox(height: 24),
        Text(t('top'), style: RW.section(context)),
        const SizedBox(height: 8),
        if (d.topSellers.isEmpty) Text(t('noData'), style: RW.mutedStyle(context)) else for (final (n, q) in d.topSellers) ListTile(dense: true, title: Text(n), trailing: Text('$q')),
      ]),
    );
  }
}

class _OrdersPage extends ConsumerWidget {
  const _OrdersPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = _tr(ref);
    return _Load<List<AdminOrder>>(
      load: (a) => a.orders(),
      build: (c, rows, reload) => Column(children: [
        Align(alignment: Alignment.centerRight, child: OutlinedButton.icon(icon: const Icon(Icons.download), label: Text(t('export')), onPressed: () async {
          final now = DateTime.now();
          try {
            final csv = await ref.read(adminApiProvider).exportOrdersCsv(DateTime(now.year, now.month, 1), now);
            await Clipboard.setData(ClipboardData(text: csv));
            if (c.mounted) _toast(c, t('copied'));
          } catch (_) { if (c.mounted) _toast(c, t('error')); }
        })),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text(t('noData')))
              : ListView.separated(
                  itemCount: rows.length, separatorBuilder: (_, _) => const Divider(),
                  itemBuilder: (c, i) {
                    final o = rows[i];
                    return ListTile(
                      title: Text('${o.orderNo} · ${formatSen(o.totalSen)}'),
                      subtitle: Text('${formatMyDate(o.createdAt)} · ${o.state} · ${t('payment')}: ${o.payment.name}${o.reviewFlag == null ? '' : ' ⚑ ${o.reviewFlag}'}'),
                      trailing: DropdownButton<FulfillmentStatus>(
                        value: o.fulfillment, underline: const SizedBox(),
                        items: [for (final f in FulfillmentStatus.values) DropdownMenuItem(value: f, child: Text(f.name))],
                        onChanged: o.payment != PaymentStatus.paid ? null : (v) async {
                          if (v == null) return;
                          try { await ref.read(adminApiProvider).setFulfillment(o.id, v); reload(); } catch (e) { if (c.mounted) _toast(c, t(e is Failure ? e.code : 'error')); }
                        },
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

Future<void> _promptAdjust(BuildContext context, WidgetRef ref, String title, Future<void> Function(int, String) apply, VoidCallback reload) async {
  final t = _tr(ref);
  final d = TextEditingController(), r = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: d, keyboardType: const TextInputType.numberWithOptions(signed: true), decoration: InputDecoration(labelText: t('delta'))),
        const SizedBox(height: 12),
        TextField(controller: r, decoration: InputDecoration(labelText: t('reason'))),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('cancel'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('save')))],
    ),
  );
  final delta = int.tryParse(d.text.trim());
  final reason = r.text;
  d.dispose(); r.dispose();
  if (ok != true || !context.mounted) return;
  if (delta == null || delta == 0) { _toast(context, t('error')); return; }
  try { await apply(delta, reason); reload(); } catch (e) { if (context.mounted) _toast(context, t(e is Failure ? e.code : 'error')); }
}

class _StockPage extends ConsumerWidget {
  const _StockPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = _tr(ref);
    return _Load<List<StockRow>>(
      load: (a) => a.stock(),
      build: (c, rows, reload) => rows.isEmpty
          ? Center(child: Text(t('noData')))
          : ListView.separated(
              itemCount: rows.length, separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (c, i) {
                final r = rows[i];
                return ListTile(
                  title: Text('${r.productName} · ${r.sizeMl} mL · ${formatSen(r.priceSen)}'),
                  subtitle: Text('${t('onHand')} ${r.onHand} · ${t('reserved')} ${r.reserved} · ${t('available')} ${r.available}'),
                  trailing: OutlinedButton(onPressed: () => _promptAdjust(c, ref, '${r.productName} ${r.sizeMl} mL', (d, why) => ref.read(adminApiProvider).adjustStock(r.variantId, d, why), reload), child: Text(t('adjust'))),
                );
              },
            ),
    );
  }
}

class _ClubPage extends ConsumerWidget {
  const _ClubPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = _tr(ref);
    return _Load<List<AdminMember>>(
      load: (a) => a.members(),
      build: (c, rows, reload) => rows.isEmpty
          ? Center(child: Text(t('noData')))
          : ListView.separated(
              itemCount: rows.length, separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (c, i) {
                final m = rows[i];
                return ListTile(
                  title: Text(m.code), subtitle: Text('${formatMyDate(m.joinedAt)} · ${t('points')} ${m.points}'),
                  trailing: OutlinedButton(onPressed: () => _promptAdjust(c, ref, m.code, (d, why) => ref.read(adminApiProvider).adjustPoints(m.userId, d, why), reload), child: Text(t('adjust'))),
                );
              },
            ),
    );
  }
}

class _MarketingPage extends ConsumerWidget {
  const _MarketingPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = _tr(ref);
    return _Load<List<AdminBanner>>(
      load: (a) => a.banners(),
      build: (c, rows, _) => ListView(children: [
        Text(t('bannerNote'), style: RW.mutedStyle(context)),
        const SizedBox(height: 12),
        for (final b in rows) ListTile(title: Text(b.title), trailing: Text(b.active ? t('on') : t('off'))),
      ]),
    );
  }
}

class _SettingsPage extends ConsumerWidget {
  const _SettingsPage();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = _tr(ref);
    return _Load<AdminSettings>(
      load: (a) => a.settings(),
      build: (c, s, _) => ListView(children: [
        Text(t('shipping'), style: RW.section(context)),
        if (!s.shippingConfigured) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(t('shippingOff'), style: const TextStyle(color: RW.accent))),
        for (final r in s.shipping) ListTile(dense: true, title: Text(r.region), subtitle: Text(r.thresholdSen == null ? '' : '≥ ${formatSen(r.thresholdSen!)}'), trailing: Text('${formatSen(r.feeSen)} · ${r.active ? t('on') : t('off')}')),
        const Divider(),
        ListTile(title: Text(t('rewards')), trailing: Text(s.rewardsEnabled ? t('on') : t('off'))),
      ]),
    );
  }
}
