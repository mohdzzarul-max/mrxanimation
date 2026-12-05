import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'theme.dart';

Duration motion(BuildContext c, [int ms = 220]) => MediaQuery.disableAnimationsOf(c) ? Duration.zero : Duration(milliseconds: ms);

void tick() => HapticFeedback.selectionClick();
void bump() => HapticFeedback.lightImpact();

class Wordmark extends StatelessWidget {
  final double size;
  final Color color;
  const Wordmark({super.key, this.size = 24, this.color = RW.paper});
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'REWIND',
        excludeSemantics: true,
        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('REWIND', textScaler: TextScaler.noScaling, style: TextStyle(fontFamily: RW.display, fontSize: size, fontWeight: FontWeight.w900, letterSpacing: -size * .035, color: color, height: 1)),
          Padding(padding: EdgeInsets.only(top: size * .08, left: 1), child: Text('®', textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size * .36, color: color, height: 1))),
        ]),
      );
}

/// Round outlined icon button, 48dp target.
class RwIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final int badge;
  const RwIconButton({super.key, required this.icon, required this.label, this.onTap, this.badge = 0});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: badge > 0 ? '$label, $badge' : label,
        excludeSemantics: true,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Stack(alignment: Alignment.center, clipBehavior: Clip.none, children: [
            Material(
              color: Colors.transparent,
              shape: const CircleBorder(side: BorderSide(color: RW.divider)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onTap, child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 21, color: RW.paper))),
            ),
            if (badge > 0)
              Positioned(
                top: 0,
                right: -2,
                child: AnimatedSwitcher(
                  duration: motion(context, 200),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Container(
                    key: ValueKey(badge),
                    constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    decoration: BoxDecoration(color: RW.accent, borderRadius: BorderRadius.circular(10), border: Border.all(color: RW.ink, width: 2)),
                    alignment: Alignment.center,
                    child: Text('$badge', style: const TextStyle(color: RW.ink, fontSize: 11, fontWeight: FontWeight.w900, height: 1)),
                  ),
                ),
              ),
          ]),
        ),
      );
}

enum RwButtonKind { primary, outline, text }

class RwButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final RwButtonKind kind;
  final IconData? icon;
  final bool busy;
  final bool expand;
  const RwButton(this.label, {super.key, this.onPressed, this.kind = RwButtonKind.primary, this.icon, this.busy = false, this.expand = true});

  @override
  Widget build(BuildContext context) {
    final disabled = onPressed == null || busy;
    final fg = kind == RwButtonKind.primary ? RW.ink : RW.paper;
    final child = Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
      if (busy)
        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
      else ...[
        Flexible(child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontFamily: RW.body, fontWeight: FontWeight.w800, fontSize: 15, color: fg, letterSpacing: .2))),
        if (icon != null) ...[const SizedBox(width: 8), Icon(icon, size: 18, color: fg)],
      ]
    ]);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: kind == RwButtonKind.outline ? const BorderSide(color: RW.muted) : BorderSide.none);
    final bg = kind == RwButtonKind.primary ? (disabled ? RW.paper.withValues(alpha: .38) : RW.paper) : Colors.transparent;
    return Semantics(
      button: true,
      enabled: !disabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: disabled && kind != RwButtonKind.primary ? .45 : 1,
        child: Material(
          color: bg,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: disabled ? null : onPressed,
            child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 52), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12), child: Center(child: child))),
          ),
        ),
      ),
    );
  }
}

class DemoBanner extends StatelessWidget {
  final String text;
  const DemoBanner(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
        decoration: const BoxDecoration(border: Border.symmetric(horizontal: BorderSide(color: RW.raised))),
        child: Text(text, textAlign: TextAlign.center, style: RW.label(context).copyWith(fontSize: 10.5, letterSpacing: 1.1)),
      );
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionHeader(this.title, {super.key, this.action, this.onAction});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(RW.gutter, 28, RW.gutter, 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(child: Semantics(header: true, child: Text(title, style: RW.section(context)))),
          if (action != null)
            Flexible(
              child: InkWell(
                onTap: onAction,
                child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48, minWidth: 48), child: Align(alignment: Alignment.centerRight, widthFactor: 1, child: Text('$action →', maxLines: 1, overflow: TextOverflow.ellipsis, style: RW.mutedStyle(context).copyWith(fontSize: 13)))),
              ),
            ),
        ]),
      );
}

/// Pulsing placeholder with the final geometry (respects reduced motion).
class Skeleton extends StatefulWidget {
  final double? width, height;
  final double radius;
  const Skeleton({super.key, this.width, this.height, this.radius = 10});
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(color: Color.lerp(RW.panel, RW.raised, _c.value), borderRadius: BorderRadius.circular(widget.radius)),
        ),
      );
}

class StateMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final String? actionLabel;
  final VoidCallback? onAction;
  const StateMessage({super.key, required this.icon, required this.title, this.body, this.actionLabel, this.onAction});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 36, color: RW.muted),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: RW.section(context)),
            if (body != null) ...[const SizedBox(height: 8), Text(body!, textAlign: TextAlign.center, style: RW.mutedStyle(context))],
            if (actionLabel != null) ...[const SizedBox(height: 20), RwButton(actionLabel!, onPressed: onAction, kind: RwButtonKind.outline, expand: false)],
          ]),
        ),
      );
}

/// Fade + rise on first build (stagger with [delay]).
class Reveal extends StatefulWidget {
  final Widget child;
  final int delayMs;
  const Reveal({super.key, required this.child, this.delayMs = 0});
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  bool _started = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      Future.delayed(Duration(milliseconds: widget.delayMs), () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: a,
      builder: (_, child) => Opacity(opacity: a.value, child: Transform.translate(offset: Offset(0, 14 * (1 - a.value)), child: child)),
      child: widget.child,
    );
  }
}

/// Subtle press-scale feedback for cards.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  const Pressable({super.key, required this.child, this.onTap, this.semanticLabel});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: widget.semanticLabel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: widget.onTap,
          child: AnimatedScale(scale: _down ? .975 : 1, duration: motion(context, 120), curve: Curves.easeOut, child: widget.child),
        ),
      );
}

class Tag extends StatelessWidget {
  final String text;
  final Color color;
  const Tag(this.text, {super.key, this.color = RW.muted});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(border: Border.all(color: color.withValues(alpha: .6)), borderRadius: BorderRadius.circular(6)),
        child: Text(text.toUpperCase(), style: TextStyle(fontFamily: RW.body, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1, color: color)),
      );
}

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.color});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: color ?? RW.panel, borderRadius: BorderRadius.circular(14), border: Border.all(color: RW.divider)),
        child: child,
      );
}
