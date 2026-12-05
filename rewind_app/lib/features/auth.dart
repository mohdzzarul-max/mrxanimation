import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/i18n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../data/demo_repository.dart';
import '../data/models.dart';
import '../state.dart';
import 'common.dart';

class AuthScreen extends ConsumerStatefulWidget {
  final String? from;
  const AuthScreen({super.key, this.from});
  @override
  ConsumerState<AuthScreen> createState() => _AuthState();
}

enum _Mode { login, register, verify }

class _AuthState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController(), _pw = TextEditingController(), _name = TextEditingController();
  _Mode _mode = _Mode.login;
  bool _show = false, _accepted = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pw.dispose();
    _name.dispose();
    super.dispose();
  }

  void _done() {
    if (!mounted) return;
    final to = widget.from;
    if (to != null && to.startsWith('/')) {
      context.pushReplacement(to);
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/account');
    }
  }

  Future<void> _submit() async {
    final s = ref.read(stringsProvider);
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_mode == _Mode.register && !_accepted) {
      setState(() => _error = s('err.policy_required'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_mode == _Mode.login) {
        await ref.read(authProvider.notifier).signIn(_email.text, _pw.text);
        _done();
      } else {
        await ref.read(authProvider.notifier).signUp(_email.text, _pw.text, _name.text, _accepted);
        if (mounted) setState(() => _mode = _Mode.verify);
      }
    } on Failure catch (e) {
      if (e.code == 'email_not_verified' && mounted) {
        setState(() => _mode = _Mode.verify);
      } else {
        setState(() => _error = failureText(e, s));
      }
    } catch (e) {
      setState(() => _error = failureText(e, s));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgot() async {
    final s = ref.read(stringsProvider);
    final ctl = TextEditingController(text: _email.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s('auth.forgot')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s('auth.forgotBody'), style: RW.mutedStyle(c)),
          const SizedBox(height: 14),
          TextField(controller: ctl, keyboardType: TextInputType.emailAddress, decoration: InputDecoration(labelText: s('auth.email'))),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(s('common.cancel'))), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(s('auth.sendLink')))],
      ),
    );
    if (ok == true && ctl.text.contains('@')) {
      try {
        await ref.read(repositoryProvider).resetPassword(ctl.text.trim());
      } catch (_) {}
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('auth.resetSent'))));
    }
    ctl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(stringsProvider);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(RW.gutter, 8, RW.gutter, 0), child: Row(children: [RwIconButton(icon: Icons.close, label: s('common.close'), onTap: () => context.canPop() ? context.pop() : context.go('/home'))])),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(RW.gutter, 12, RW.gutter, 28), children: [
              const Wordmark(size: 30),
              const SizedBox(height: 28),
              if (_mode == _Mode.verify) ..._verify(s) else ..._form_(s),
            ]),
          ),
        ]),
      ),
    );
  }

  List<Widget> _form_(Strings s) {
    final reg = _mode == _Mode.register;
    return [
      Semantics(header: true, child: Text(reg ? s('auth.createTitle') : s('auth.loginTitle'), style: RW.displayXL(context))),
      const SizedBox(height: 10),
      Text(widget.from == '/checkout' ? s('auth.needForCheckout') : s('auth.sub'), style: RW.mutedStyle(context)),
      const SizedBox(height: 24),
      Form(
        key: _form,
        child: AutofillGroup(
          child: Column(children: [
            if (reg) ...[
              TextFormField(controller: _name, textCapitalization: TextCapitalization.words, autofillHints: const [AutofillHints.name], decoration: InputDecoration(labelText: s('auth.name')), validator: (v) => (v ?? '').trim().length < 2 ? s('err.required') : null),
              const SizedBox(height: 14),
            ],
            TextFormField(controller: _email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: InputDecoration(labelText: s('auth.email')), validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : s('err.email')),
            const SizedBox(height: 14),
            TextFormField(
              controller: _pw,
              obscureText: !_show,
              autofillHints: [reg ? AutofillHints.newPassword : AutofillHints.password],
              decoration: InputDecoration(labelText: s('auth.password'), suffixIcon: IconButton(tooltip: s('auth.showPw'), icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: RW.muted), onPressed: () => setState(() => _show = !_show))),
              validator: (v) => (v ?? '').length < 8 ? s('err.pw') : null,
              onFieldSubmitted: (_) => _submit(),
            ),
          ]),
        ),
      ),
      if (reg) ...[
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _accepted,
          onChanged: (v) => setState(() => _accepted = v ?? false),
          title: Text.rich(TextSpan(style: RW.mutedStyle(context).copyWith(fontSize: 13), children: [
            TextSpan(text: s('auth.accept1')),
            WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: GestureDetector(onTap: () => context.push('/policy/terms'), child: Text(s('account.terms'), style: const TextStyle(color: RW.paper, decoration: TextDecoration.underline, fontSize: 13)))),
            TextSpan(text: s('auth.accept2')),
            WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: GestureDetector(onTap: () => context.push('/policy/privacy'), child: Text(s('account.privacy'), style: const TextStyle(color: RW.paper, decoration: TextDecoration.underline, fontSize: 13)))),
          ])),
        ),
      ],
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Semantics(liveRegion: true, child: Text(_error!, style: RW.mutedStyle(context).copyWith(color: RW.error, fontWeight: FontWeight.w700)))),
      const SizedBox(height: 18),
      RwButton(reg ? s('auth.create') : s('auth.login'), busy: _busy, onPressed: _submit),
      if (!reg) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _forgot, child: Text(s('auth.forgot'), style: const TextStyle(color: RW.muted)))),
      const SizedBox(height: 8),
      RwButton(reg ? s('auth.haveAccount') : s('auth.noAccount'), kind: RwButtonKind.text, onPressed: () => setState(() {
        _mode = reg ? _Mode.login : _Mode.register;
        _error = null;
      })),
    ];
  }

  List<Widget> _verify(Strings s) {
    final repo = ref.read(repositoryProvider);
    return [
      Semantics(header: true, child: Text(s('auth.verifyTitle'), style: RW.displayXL(context))),
      const SizedBox(height: 12),
      Text(s('auth.verifyBody').replaceFirst('{email}', _email.text.trim()), style: RW.mutedStyle(context)),
      const SizedBox(height: 24),
      RwButton(s('auth.resend'), kind: RwButtonKind.outline, onPressed: () async {
        await repo.resendVerification(_email.text.trim());
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('auth.resent'))));
      }),
      const SizedBox(height: 12),
      RwButton(s('auth.verifiedContinue'), busy: _busy, onPressed: () async {
        setState(() {
          _busy = true;
          _error = null;
        });
        try {
          await ref.read(authProvider.notifier).signIn(_email.text, _pw.text);
          _done();
        } catch (e) {
          setState(() => _error = failureText(e, s));
        } finally {
          if (mounted) setState(() => _busy = false);
        }
      }),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: RW.mutedStyle(context).copyWith(color: RW.error, fontWeight: FontWeight.w700))),
      if (isDemoBuild && repo is DemoRepository) ...[
        const SizedBox(height: 28),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s('demo.label'), style: RW.label(context)),
            const SizedBox(height: 8),
            Text(s('demo.verifyBody'), style: RW.mutedStyle(context).copyWith(fontSize: 13)),
            const SizedBox(height: 12),
            RwButton(s('demo.verifyBtn'), kind: RwButtonKind.outline, onPressed: () async {
              await repo.demoVerifyEmail(_email.text);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('demo.verified'))));
            }),
          ]),
        ),
      ],
    ];
  }
}
