import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';
import 'checkout.dart' show showAddressSheet;
import 'common.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final user = ref.watch(authProvider).value;
    final cfg = ref.watch(configProvider).value;
    final lang = ref.watch(localeProvider);
    return ListView(padding: const EdgeInsets.only(bottom: 28), children: [
      const TopBar(),
      Padding(
        padding: const EdgeInsets.fromLTRB(RW.gutter, 6, RW.gutter, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(s('nav.account'), style: RW.displayXL(context))),
          const SizedBox(height: 16),
          if (user == null)
            Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s('account.guestTitle'), style: RW.section(context)),
              const SizedBox(height: 6),
              Text(s('account.guestBody'), style: RW.mutedStyle(context)),
              const SizedBox(height: 14),
              RwButton(s('auth.login'), onPressed: () => context.push('/auth')),
            ]))
          else
            Panel(child: Row(children: [
              Container(width: 48, height: 48, alignment: Alignment.center, decoration: const BoxDecoration(color: RW.raised, shape: BoxShape.circle), child: Text(((user.name ?? user.email).characters.firstOrNull ?? '?').toUpperCase(), style: RW.section(context))),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(user.name ?? '', style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(user.email, style: RW.mutedStyle(context).copyWith(fontSize: 13), overflow: TextOverflow.ellipsis)])),
            ])),
          if (user != null) ...[
            const SizedBox(height: 10),
            _Item(Icons.receipt_long_outlined, s('account.orders'), () => context.push('/orders')),
            _Item(Icons.notifications_none, s('account.inbox'), () => context.push('/inbox')),
            _Item(Icons.location_on_outlined, s('account.addresses'), () => context.push('/addresses')),
            _Item(Icons.person_outline, s('account.editProfile'), () => _editProfile(context, ref, user)),
            const SizedBox(height: 8),
            Text(s('account.notifications').toUpperCase(), style: RW.label(context)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(s('account.orderNotif'), style: RW.bodyStyle(context)), value: user.orderNotifications, onChanged: (v) => ref.read(authProvider.notifier).updateProfile(orderNotifications: v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(s('account.marketing'), style: RW.bodyStyle(context)), subtitle: Text(s('account.marketingSub'), style: RW.mutedStyle(context).copyWith(fontSize: 12)), value: user.marketingOptIn, onChanged: (v) => ref.read(authProvider.notifier).updateProfile(marketingOptIn: v)),
          ],
          const SizedBox(height: 14),
          Text(s('account.language').toUpperCase(), style: RW.label(context)),
          const SizedBox(height: 10),
          Row(children: [
            for (final l in const [('ms', 'Bahasa Melayu'), ('en', 'English')]) ...[
              Expanded(child: _LangChip(label: l.$2, selected: lang == l.$1, onTap: () => ref.read(localeProvider.notifier).set(l.$1))),
              if (l.$1 == 'ms') const SizedBox(width: 10),
            ]
          ]),
          const SizedBox(height: 20),
          if ((cfg?.whatsapp ?? cfg?.supportEmail) != null) _Item(Icons.chat_bubble_outline, s('account.support'), () => context.push('/support')),
          _Item(Icons.privacy_tip_outlined, s('account.privacy'), () => context.push('/policy/privacy')),
          _Item(Icons.description_outlined, s('account.terms'), () => context.push('/policy/terms')),
          if (user != null) ...[
            _Item(Icons.delete_outline, s('account.delete'), () => _delete(context, ref), danger: true),
            const SizedBox(height: 14),
            RwButton(s('account.logout'), kind: RwButtonKind.outline, icon: Icons.logout, onPressed: () async {
              await ref.read(authProvider.notifier).signOut();
              ref.invalidate(ordersProvider);
            }),
          ],
          const SizedBox(height: 22),
          Center(child: Text('REWIND® · v1.0.0 · ${isDemoBuild ? 'DEMO' : 'LIVE'}', style: RW.label(context).copyWith(fontSize: 11))),
        ]),
      ),
    ]);
  }

  Future<void> _editProfile(BuildContext context, WidgetRef ref, AuthUser u) async {
    final s = ref.read(stringsProvider);
    final name = TextEditingController(text: u.name), phone = TextEditingController(text: u.phone);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s('account.editProfile')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: s('auth.name'))),
          const SizedBox(height: 12),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: s('addr.phone'))),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(s('common.cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(s('common.save')))],
      ),
    );
    if (ok == true) await ref.read(authProvider.notifier).updateProfile(name: name.text.trim(), phone: phone.text.trim());
    name.dispose();
    phone.dispose();
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final s = ref.read(stringsProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s('account.deleteTitle')),
        content: Text(s('account.deleteBody'), style: RW.mutedStyle(c)),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(s('common.cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(s('account.deleteConfirm'), style: const TextStyle(color: RW.error)))],
      ),
    );
    if (ok == true) {
      try {
        await ref.read(repositoryProvider).requestAccountDeletion();
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('account.deleteSent'))));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e, s))));
      }
    }
  }
}

class _LangChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _LangChip({required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: true,
        child: AnimatedContainer(
          duration: motion(context, 160),
          decoration: BoxDecoration(color: selected ? RW.paper : Colors.transparent, border: Border.all(color: selected ? RW.paper : RW.divider), borderRadius: BorderRadius.circular(10)),
          child: InkWell(borderRadius: BorderRadius.circular(10), onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Center(child: Padding(padding: const EdgeInsets.all(8), child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: selected ? RW.ink : RW.paper)))))),
        ),
      );
}

class _Item extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;
  const _Item(this.icon, this.label, this.onTap, {this.danger = false});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Container(
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: RW.divider))),
              child: Row(children: [
                Icon(icon, size: 22, color: danger ? RW.error : RW.paper),
                const SizedBox(width: 16),
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(label, style: RW.bodyStyle(context).copyWith(color: danger ? RW.error : RW.paper, fontWeight: FontWeight.w600)))),
                const Icon(Icons.chevron_right, color: RW.muted),
              ]),
            ),
          ),
        ),
      );
}

// ---------------- addresses ----------------
class AddressesScreen extends ConsumerWidget {
  const AddressesScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final async = ref.watch(addressesProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const TopBar(back: true, wordmark: false),
          Padding(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 14), child: Align(alignment: Alignment.centerLeft, child: Text(s('account.addresses'), style: RW.displayXL(context)))),
          Expanded(
            child: async.when(
              loading: () => ListView(padding: const EdgeInsets.all(RW.gutter), children: const [Skeleton(height: 100)]),
              error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(addressesProvider)),
              data: (list) => ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 0, RW.gutter, 24), children: [
                if (list.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 16), child: Text(s('addr.none'), style: RW.mutedStyle(context))),
                for (final a in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Panel(child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a.recipient, style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(a.oneLine, style: RW.mutedStyle(context)), Text(a.phone, style: RW.mutedStyle(context))])),
                      IconButton(tooltip: s('common.edit'), icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () async {
                        await showAddressSheet(context, existing: a);
                        ref.invalidate(addressesProvider);
                      }),
                      IconButton(tooltip: s('cart.remove'), icon: const Icon(Icons.delete_outline, size: 20, color: RW.error), onPressed: () async {
                        await ref.read(repositoryProvider).deleteAddress(a.id);
                        ref.invalidate(addressesProvider);
                      }),
                    ])),
                  ),
                RwButton(s('checkout.addAddr'), icon: Icons.add, kind: RwButtonKind.outline, onPressed: () async {
                  await showAddressSheet(context);
                  ref.invalidate(addressesProvider);
                }),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class AddressForm extends ConsumerStatefulWidget {
  final Address? existing;
  const AddressForm({super.key, this.existing});
  @override
  ConsumerState<AddressForm> createState() => _AddressFormState();
}

class _AddressFormState extends ConsumerState<AddressForm> {
  final _f = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.recipient);
  late final _phone = TextEditingController(text: widget.existing?.phone);
  late final _l1 = TextEditingController(text: widget.existing?.line1);
  late final _l2 = TextEditingController(text: widget.existing?.line2);
  late final _city = TextEditingController(text: widget.existing?.city);
  late final _post = TextEditingController(text: widget.existing?.postcode);
  late String? _state = widget.existing?.state;
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    for (final c in [_name, _phone, _l1, _l2, _city, _post]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final s = ref.read(stringsProvider);
    if (!(_f.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final a = await ref.read(repositoryProvider).saveAddress(Address(id: widget.existing?.id ?? '', recipient: _name.text.trim(), phone: _phone.text.trim(), line1: _l1.text.trim(), line2: _l2.text.trim(), city: _city.text.trim(), postcode: _post.text.trim(), state: _state!));
      if (mounted) Navigator.of(context).pop(a);
    } catch (e) {
      setState(() => _err = failureText(e, s));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    String? req(String? v) => (v ?? '').trim().isEmpty ? s('err.required') : null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(RW.gutter, 0, RW.gutter, 20),
          child: Form(
            key: _f,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.existing == null ? s('checkout.addAddr') : s('common.edit'), style: RW.title(context)),
              const SizedBox(height: 16),
              TextFormField(controller: _name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: s('addr.recipient')), validator: req),
              const SizedBox(height: 12),
              TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: s('addr.phone'), hintText: '01X-XXXXXXX'), validator: (v) => RegExp(r'^(\+?60|0)1\d{8,9}$').hasMatch((v ?? '').replaceAll(RegExp(r'[\s-]'), '')) ? null : s('err.phone')),
              const SizedBox(height: 12),
              TextFormField(controller: _l1, decoration: InputDecoration(labelText: s('addr.line1')), validator: req),
              const SizedBox(height: 12),
              TextFormField(controller: _l2, decoration: InputDecoration(labelText: s('addr.line2'))),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 2, child: TextFormField(controller: _post, keyboardType: TextInputType.number, maxLength: 5, decoration: InputDecoration(labelText: s('addr.postcode'), counterText: ''), validator: (v) => RegExp(r'^\d{5}$').hasMatch((v ?? '').trim()) ? null : s('err.postcode'))),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: TextFormField(controller: _city, decoration: InputDecoration(labelText: s('addr.city')), validator: req)),
              ]),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _state,
                isExpanded: true,
                dropdownColor: RW.raised,
                decoration: InputDecoration(labelText: s('addr.state')),
                items: [for (final st in myStates.keys) DropdownMenuItem(value: st, child: Text(st))],
                onChanged: (v) => setState(() => _state = v),
                validator: (v) => v == null ? s('err.required') : (postcodeMatchesState(_post.text.trim(), v) ? null : s('err.postcodeState')),
              ),
              if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: RW.mutedStyle(context).copyWith(color: RW.error, fontWeight: FontWeight.w700))),
              const SizedBox(height: 18),
              RwButton(s('common.save'), busy: _busy, onPressed: _save),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------- inbox / policy / support ----------------
class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final async = ref.watch(inboxProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const TopBar(back: true, wordmark: false),
          Padding(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 14), child: Align(alignment: Alignment.centerLeft, child: Text(s('account.inbox'), style: RW.displayXL(context)))),
          Expanded(
            child: async.when(
              loading: () => ListView(padding: const EdgeInsets.all(RW.gutter), children: const [Skeleton(height: 70)]),
              error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(inboxProvider)),
              data: (l) => l.isEmpty
                  ? StateMessage(icon: Icons.notifications_none, title: s('inbox.empty'), body: s('inbox.emptyBody'))
                  : ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 0, RW.gutter, 24), children: [for (final i in l) Padding(padding: const EdgeInsets.only(bottom: 10), child: Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(i.title, style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(i.body, style: RW.mutedStyle(context)), const SizedBox(height: 4), Text(formatMyDate(i.at, time: true), style: RW.mutedStyle(context).copyWith(fontSize: 12))])))]),
            ),
          ),
        ]),
      ),
    );
  }
}

class PolicyScreen extends ConsumerWidget {
  final String kind; // privacy | terms
  const PolicyScreen({super.key, required this.kind});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final cfg = ref.watch(configProvider).value;
    final url = kind == 'privacy' ? cfg?.privacyUrl : cfg?.termsUrl;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const TopBar(back: true, wordmark: false),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 24), children: [
              Text(kind == 'privacy' ? s('account.privacy') : s('account.terms'), style: RW.displayXL(context)),
              const SizedBox(height: 16),
              Panel(color: RW.raised, child: Text(s('policy.draft'), style: RW.bodyStyle(context))),
              const SizedBox(height: 16),
              Text(kind == 'privacy' ? s('policy.privacyOutline') : s('policy.termsOutline'), style: RW.mutedStyle(context)),
              if (url != null) ...[const SizedBox(height: 16), RwButton(s('policy.open'), kind: RwButtonKind.outline, onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication))],
            ]),
          ),
        ]),
      ),
    );
  }
}

class SupportScreen extends ConsumerStatefulWidget {
  final String? orderNo;
  const SupportScreen({super.key, this.orderNo});
  @override
  ConsumerState<SupportScreen> createState() => _SupportState();
}

class _SupportState extends ConsumerState<SupportScreen> {
  bool _include = false;
  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    final cfg = ref.watch(configProvider).value;
    final wa = cfg?.whatsapp, mail = cfg?.supportEmail;
    final msg = _include && widget.orderNo != null ? '${s('support.prefill')} ${widget.orderNo}' : s('support.prefillPlain');
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const TopBar(back: true, wordmark: false),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 4, RW.gutter, 24), children: [
              Text(s('account.support'), style: RW.displayXL(context)),
              const SizedBox(height: 14),
              Text(s('support.body'), style: RW.mutedStyle(context)),
              if (widget.orderNo != null) ...[
                const SizedBox(height: 14),
                CheckboxListTile(contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading, value: _include, onChanged: (v) => setState(() => _include = v ?? false), title: Text(s('support.include').replaceFirst('{no}', widget.orderNo!), style: RW.bodyStyle(context))),
              ],
              const SizedBox(height: 18),
              if (wa == null && mail == null) Panel(child: Text(s('support.none'), style: RW.mutedStyle(context))),
              if (wa != null) RwButton(s('support.whatsapp'), icon: Icons.chat_bubble_outline, onPressed: () => launchUrl(Uri.parse('https://wa.me/$wa?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication)),
              if (mail != null) ...[const SizedBox(height: 10), RwButton(s('support.email'), kind: RwButtonKind.outline, icon: Icons.mail_outline, onPressed: () => launchUrl(Uri(scheme: 'mailto', path: mail, queryParameters: {'body': msg}))),],
            ]),
          ),
        ]),
      ),
    );
  }
}
