import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Endless decorative animations would keep widget tests from settling.
final bool _ambientAllowed = !Platform.environment.containsKey('FLUTTER_TEST');

bool ambientMotion(BuildContext context) =>
    _ambientAllowed && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

const motionCurve = Curves.easeOutCubic;

/// Measures [context]'s bounding rectangle in global screen coordinates.
Rect? rectOf(BuildContext? context) {
  if (context == null || !context.mounted) return null;
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return null;
  final offset = box.localToGlobal(Offset.zero);
  if (!offset.dx.isFinite || !offset.dy.isFinite) return null;
  return offset & box.size;
}

/// Container-transform route that expands a page directly out of a tapped card
/// (and collapses cleanly back into that card on pop).
class ExpandCardRoute<T> extends PageRoute<T> {
  ExpandCardRoute({
    required this.builder,
    required this.sourceRect,
    required this.sourceColor,
    required this.destinationColor,
    this.sourceRadius = 28,
  });

  final WidgetBuilder builder;
  final Rect? sourceRect;
  final Color sourceColor;
  final Color destinationColor;
  final double sourceRadius;

  @override
  bool get opaque => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 360);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (animation.status == AnimationStatus.completed) {
      return child;
    }
    final size = MediaQuery.sizeOf(context);
    if (size.isEmpty) return child;
    final fullRect = Offset.zero & size;
    final origin = sourceRect ??
        Rect.fromCenter(
          center: fullRect.center,
          width: size.width * 0.86,
          height: size.height * 0.24,
        );
    final isReverse = animation.status == AnimationStatus.reverse;
    final curved = isReverse
        ? Curves.easeInCubic.transform(animation.value)
        : Curves.easeOutCubic.transform(animation.value);
    final currentRect = Rect.lerp(origin, fullRect, curved)!;
    final radius = lerpDouble(sourceRadius, 0, curved)!.clamp(0.0, 64.0);
    final bgColor = Color.lerp(
      sourceColor,
      destinationColor,
      (curved * 1.45).clamp(0.0, 1.0),
    )!;
    final contentOpacity = ((curved - 0.16) / 0.56).clamp(0.0, 1.0);

    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.48 * curved),
            ),
          ),
        ),
        Positioned.fromRect(
          rect: currentRect,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: ColoredBox(
              color: bgColor,
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: size.width,
                maxWidth: size.width,
                minHeight: size.height,
                maxHeight: size.height,
                child: Opacity(opacity: contentOpacity, child: child),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Default page transition for secondary pushes (dialogs/editors/onboarding):
/// lightweight slide + fade without creating extra animation listeners.
class SmoothPageTransitionsBuilder extends PageTransitionsBuilder {
  const SmoothPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final fade = animation.drive(CurveTween(curve: Curves.easeOutCubic));
    final slide = animation.drive(
      Tween(
        begin: route.fullscreenDialog
            ? const Offset(0, 0.06)
            : const Offset(0.06, 0),
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(position: slide, child: child),
    );
  }
}

/// Fades and slides its child in once, after an optional [delay].
class Reveal extends StatefulWidget {
  const Reveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offset = 18,
    this.duration = const Duration(milliseconds: 320),
    this.enabled = true,
  });
  final Widget child;
  final Duration delay;
  final double offset;
  final Duration duration;
  final bool enabled;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _total = widget.delay + widget.duration;
  late final _controller = AnimationController(
    vsync: this,
    duration: _total,
    value: widget.enabled ? 0 : 1,
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      _total.inMicroseconds == 0
          ? 0
          : widget.delay.inMicroseconds / _total.inMicroseconds,
      1,
      curve: Curves.easeOutCubic,
    ),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _controller.forward();
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) {
      if (_curve.value >= 1.0) return child!;
      return Opacity(
        opacity: _curve.value,
        child: Transform.translate(
          offset: Offset(0, widget.offset * (1 - _curve.value)),
          child: child,
        ),
      );
    },
  );
}

/// Shrinks a little while pressed and gives light haptic feedback.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.97,
    this.semanticLabel,
  });
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final String? semanticLabel;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool value) {
    if (_down != value && mounted) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => _set(true) : null,
          onTapUp: enabled ? (_) => _set(false) : null,
          onTapCancel: enabled ? () => _set(false) : null,
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  widget.onTap!();
                }
              : null,
          child: AnimatedScale(
            scale: _down ? widget.scale : 1,
            duration: Duration(milliseconds: _down ? 80 : 180),
            curve: Curves.easeOutCubic,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Animates a number smoothly when its value changes.
class CountUp extends StatelessWidget {
  const CountUp(
    this.value, {
    super.key,
    this.style,
    this.decimals = 0,
    this.duration = const Duration(milliseconds: 520),
  });
  final double value;
  final TextStyle? style;
  final int decimals;
  final Duration duration;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: value, end: value),
    duration: duration,
    curve: Curves.easeOutCubic,
    builder: (context, current, _) =>
        Text(current.toStringAsFixed(decimals), style: style),
  );
}

/// Three bouncing dots shown while the assistant is thinking.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key, this.color = Colors.white70});
  final Color color;

  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ambientMotion(context)) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Builder(
              builder: (context) {
                final t = math
                    .sin(((_controller.value - i * 0.16) % 1) * math.pi)
                    .clamp(0.0, 1.0);
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 8,
                  height: 8,
                  transform: Matrix4.translationValues(0, -5 * t, 0),
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: 0.4 + 0.6 * t),
                    shape: BoxShape.circle,
                  ),
                );
              },
            ),
        ],
      ),
    ),
  );
}
