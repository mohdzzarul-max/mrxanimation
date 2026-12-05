import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/art.dart';
import '../core/money.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/models.dart';
import '../state.dart';
import 'common.dart';

class ClubScreen extends ConsumerWidget {
  const ClubScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    final user = ref.watch(authProvider).value;
    final member = ref.watch(memberProvider);
    final cfg = ref.watch(configProvider).value;
    return RefreshIndicator(
      color: RW.ink,
      backgroundColor: RW.paper,
      onRefresh: () async {
        ref.invalidate(memberProvider);
        ref.invalidate(ledgerProvider);
      },
      child: ListView(padding: const EdgeInsets.only(bottom: 28), children: [
        const TopBar(),
        Padding(
          padding: const EdgeInsets.fromLTRB(RW.gutter, 6, RW.gutter, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s('club.eyebrow'), style: RW.label(context)),
            const SizedBox(height: 8),
            Semantics(header: true, child: Text(user == null ? s('club.welcome') : s('club.hello').replaceFirst('{name}', (user.name ?? '').split(' ').first), style: RW.displayXL(context))),
            const SizedBox(height: 18),
            if (user == null) ...[
              const _PaperCard(locked: true),
              const SizedBox(height: 14),
              _Benefits(s: s),
              const SizedBox(height: 14),
              RwButton(s('club.join'), onPressed: () => context.push('/auth?from=/home')),
            ] else if (!user.emailVerified)
              Panel(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('club.verifyTitle'), style: RW.section(context)), const SizedBox(height: 8), Text(s('club.verifyBody'), style: RW.mutedStyle(context))]))
            else
              member.when(
                loading: () => const Skeleton(height: 330, radius: 18),
                error: (e, _) => StateMessage(icon: Icons.wifi_off, title: s('err.network'), actionLabel: s('common.retry'), onAction: () => ref.invalidate(memberProvider)),
                data: (m) => m == null ? Text(s('club.noMember'), style: RW.mutedStyle(context)) : _MemberView(m: m, name: user.name ?? '', s: s, rewards: cfg?.rewardsEnabled ?? false),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _PaperCard extends StatelessWidget {
  final bool locked;
  const _PaperCard({this.locked = false});
  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 190),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: RW.cardPaper, borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          const Positioned.fill(child: CustomPaint(painter: GrainPainter(opacity: .08))),
          Positioned(right: -20, bottom: -40, child: Icon(Icons.fast_rewind, size: 160, color: RW.onPaper.withValues(alpha: .08))),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Flexible(child: Text('REWIND® CLUB', style: RW.label(context).copyWith(color: RW.onPaperMuted))), const Spacer(), Text('MEMBER', style: RW.label(context).copyWith(color: RW.onPaperMuted))]),
            const SizedBox(height: 40),
            const Text('BE PART\nOF THE CLUB.', style: TextStyle(fontFamily: RW.display, fontSize: 31, height: 1, letterSpacing: -.9, fontWeight: FontWeight.w700, color: RW.onPaper)),
            const SizedBox(height: 14),
            Text(locked ? 'RW–••••••' : '', style: const TextStyle(fontFamily: 'monospace', letterSpacing: 2, color: RW.onPaper, fontSize: 13)),
          ]),
        ]),
      );
}

class _Benefits extends StatelessWidget {
  final Strings s;
  const _Benefits({required this.s});
  @override
  Widget build(BuildContext context) => Column(children: [
        Panel(child: Row(children: [const Icon(Icons.qr_code_2, color: RW.accent), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('club.b1'), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(s('club.b1b'), style: RW.mutedStyle(context).copyWith(fontSize: 13))]))])),
        const SizedBox(height: 10),
        Panel(child: Row(children: [const Icon(Icons.local_offer_outlined, color: RW.accent), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('club.b2'), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w800)), Text(s('club.b2b'), style: RW.mutedStyle(context).copyWith(fontSize: 13))]))])),
      ]);
}

class _MemberView extends ConsumerWidget {
  final Member m;
  final String name;
  final Strings s;
  final bool rewards;
  const _MemberView({required this.m, required this.name, required this.s, required this.rewards});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ledger = ref.watch(ledgerProvider).value ?? const <LedgerEntry>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _WalletCard(m: m, name: name, s: s),
      const SizedBox(height: 14),
      Panel(
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s('club.points').toUpperCase(), style: RW.label(context)),
            const SizedBox(height: 6),
            Text(rewards ? '${m.points}' : '—', style: RW.price(context, size: 34)),
            const SizedBox(height: 4),
            Text(rewards ? s('club.pointsBody') : s('club.pointsPending'), style: RW.mutedStyle(context).copyWith(fontSize: 13)),
          ])),
          const Icon(Icons.north_east, color: RW.muted),
        ]),
      ),
      if (rewards && ledger.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(s('club.ledger'), style: RW.section(context)),
        const SizedBox(height: 10),
        for (final l in ledger) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(l.reason, style: RW.bodyStyle(context)), Text(formatMyDate(l.at), style: RW.mutedStyle(context).copyWith(fontSize: 12))])), Text('${l.delta > 0 ? '+' : ''}${l.delta}', style: RW.price(context))])),
      ],
      const SizedBox(height: 18),
      Text(s('club.forMembers'), style: RW.section(context)),
      const SizedBox(height: 10),
      _Benefits(s: s),
    ]);
  }
}

/// Wallet-style digital ID. QR carries only an opaque token (no personal data).
class _WalletCard extends StatelessWidget {
  final Member m;
  final String name;
  final Strings s;
  const _WalletCard({required this.m, required this.name, required this.s});
  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: '${s('club.cardLabel')} ${m.code}',
        child: Container(
          decoration: BoxDecoration(color: const Color(0xFF0B0B0A), borderRadius: BorderRadius.circular(18), border: Border.all(color: RW.divider)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 14), child: Row(children: [const Wordmark(size: 15), const Spacer(), Text(s('club.verified').toUpperCase(), style: RW.label(context).copyWith(color: RW.success, fontSize: 10.5))])),
            Container(
              width: double.infinity,
              color: const Color(0xFF181817),
              padding: const EdgeInsets.symmetric(vertical: 26),
              child: Column(children: [
                Text(s('club.verifiedTitle'), textAlign: TextAlign.center, style: const TextStyle(fontFamily: RW.display, fontSize: 29, letterSpacing: -1.2, fontWeight: FontWeight.w600, color: RW.paper)),
                const SizedBox(height: 18),
                Semantics(
                  label: s('club.qrLabel'),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                    child: QrImageView(data: 'REWIND:M:${m.qrToken}', size: 112, padding: EdgeInsets.zero, eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black), dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black)),
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s('club.member').toUpperCase(), style: RW.label(context).copyWith(fontSize: 11)), const SizedBox(height: 4), Text(m.code, style: const TextStyle(fontFamily: 'monospace', letterSpacing: 1.5, fontSize: 15, color: RW.paper, fontWeight: FontWeight.w700))])),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text((m.tier == null ? s('club.since') : s('club.tier')).toUpperCase(), style: RW.label(context).copyWith(fontSize: 11)), const SizedBox(height: 4), Text(m.tier ?? formatMyDate(m.joinedAt), style: RW.bodyStyle(context).copyWith(fontWeight: FontWeight.w600))])),
              ]),
            ),
          ]),
        ),
      );
}
