import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Gradient header with soft decorative circles and a rounded bottom edge.
class GradientHero extends StatelessWidget {
  const GradientHero({super.key, required this.child, this.gradient = AppColors.brandGradient, this.bottomRadius = 32,
      this.padding = const EdgeInsets.fromLTRB(20, 12, 20, 28)});
  final Widget child;
  final Gradient gradient;
  final double bottomRadius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(bottomRadius)),
        child: Container(
          decoration: BoxDecoration(gradient: gradient),
          child: Stack(children: [
            Positioned(right: -60, top: -50, child: _Bubble(180, Colors.white.withValues(alpha: 0.10))),
            Positioned(left: -40, bottom: -70, child: _Bubble(160, Colors.white.withValues(alpha: 0.07))),
            Positioned(right: 70, bottom: -30, child: _Bubble(70, Colors.white.withValues(alpha: 0.08))),
            SafeArea(bottom: false, child: Padding(padding: padding, child: child)),
          ]),
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.size, this.color);
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: color));
}

/// White rounded card with a soft shadow (no hard border). Tappable when [onTap] is set.
class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(18), this.color,
      this.gradient, this.radius = 22, this.border});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;
  final Gradient? gradient;
  final double radius;
  final Color? border;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: gradient == null ? (color ?? Colors.white) : null,
          gradient: gradient,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: border ?? AppColors.line, width: 1),
          boxShadow: AppColors.softShadow(),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          // Only interactive cards get an InkWell: an inert one would merge the semantics of fields inside.
          child: onTap == null
              ? Padding(padding: padding, child: child)
              : InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
        ),
      );
}

/// Rounded square with a tinted background holding an icon.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.color = AppColors.primary, this.size = 44, this.filled = false});
  final IconData icon;
  final Color color;
  final double size;
  final bool filled;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(size * 0.32),
        ),
        child: Icon(icon, color: filled ? Colors.white : color, size: size * 0.52),
      );
}

/// Fades + slides its child in once, after [delay]. Use a growing delay for staggered lists.
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero, this.offset = 18});
  final Widget child;
  final Duration delay;
  final double offset;

  /// Stagger helper: item i of a list.
  static Duration stagger(int i, [int stepMs = 60]) => Duration(milliseconds: math.min(i, 8) * stepMs);

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context) ? widget.child : AnimatedBuilder(
        animation: _a,
        child: widget.child,
        builder: (_, child) => Opacity(
          opacity: _a.value,
          child: Transform.translate(offset: Offset(0, (1 - _a.value) * widget.offset), child: child),
        ),
      );
}

/// Expanding rings behind an icon — "we're searching".
class PulseIcon extends StatefulWidget {
  const PulseIcon({super.key, this.icon = Icons.radar, this.color = AppColors.primary, this.size = 56});
  final IconData icon;
  final Color color;
  final double size;
  @override
  State<PulseIcon> createState() => _PulseIconState();
}

class _PulseIconState extends State<PulseIcon> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 1.6,
      height: s * 1.6,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Stack(alignment: Alignment.center, children: [
          for (final phase in [0.0, 0.5])
            Builder(builder: (_) {
              final t = (_c.value + phase) % 1.0;
              return Container(
                width: s * (0.9 + t * 0.7),
                height: s * (0.9 + t * 0.7),
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.22 * (1 - t))),
              );
            }),
          Container(
            width: s * 0.8,
            height: s * 0.8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color, boxShadow: AppColors.glow(widget.color)),
            child: Icon(widget.icon, color: Colors.white, size: s * 0.42),
          ),
        ]),
      ),
    );
  }
}

/// Shimmering placeholder blocks while data loads.
class SkeletonList extends StatefulWidget {
  const SkeletonList({super.key, this.count = 4});
  final int count;
  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _bar(double w, double h, double t) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: LinearGradient(
            begin: Alignment(-1.5 + t * 3, 0),
            end: Alignment(-0.5 + t * 3, 0),
            colors: const [Color(0xFFE9EFEF), Color(0xFFF7FAFA), Color(0xFFE9EFEF)],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, __) => ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          itemCount: widget.count,
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (_, __) => Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: AppColors.softShadow(0.6)),
            child: Row(children: [
              _bar(44, 44, _c.value),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _bar(160, 14, _c.value),
                  const SizedBox(height: 10),
                  _bar(double.infinity, 12, _c.value),
                  const SizedBox(height: 8),
                  _bar(110, 12, _c.value),
                ]),
              ),
            ]),
          ),
        ),
      );
}

/// Small rounded label, e.g. a price or a tag.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = AppColors.primary, this.icon, this.solid = false});
  final String text;
  final Color color;
  final IconData? icon;
  final bool solid;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: solid ? color : color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: solid ? Colors.white : color), const SizedBox(width: 5)],
          Text(text, style: TextStyle(color: solid ? Colors.white : color, fontWeight: FontWeight.w700, fontSize: 12)),
        ]),
      );
}

/// Icon per condition tag (used by patient quick-picks and doctor lead cards).
IconData conditionIcon(String? tag) => switch (tag) {
      'BACK_PAIN' => Icons.accessibility_new_rounded,
      'KNEE_JOINT' => Icons.directions_walk_rounded,
      'POST_SURGERY' => Icons.healing_rounded,
      'STROKE_NEURO' => Icons.psychology_alt_rounded,
      'SPORTS' => Icons.sports_soccer_rounded,
      'ELDERLY' => Icons.elderly_rounded,
      _ => Icons.medical_services_rounded,
    };

Color conditionColor(String? tag) => switch (tag) {
      'BACK_PAIN' => const Color(0xFF0EA5E9),
      'KNEE_JOINT' => AppColors.primary,
      'POST_SURGERY' => AppColors.violet,
      'STROKE_NEURO' => const Color(0xFFDB2777),
      'SPORTS' => AppColors.accent,
      'ELDERLY' => AppColors.warning,
      _ => AppColors.muted,
    };
