import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Shared Motion UI constants and helpers following the app's
/// minimal, smooth 60 FPS motion language.
class MotionSpec {
  MotionSpec._();

  static const Duration fast = Duration(milliseconds: 200);
  static const Duration standard = Duration(milliseconds: 250);
  static const Duration page = Duration(milliseconds: 280);
  static const Duration closeFast = Duration(milliseconds: 170);
  static const Duration staggerStep = Duration(milliseconds: 50);

  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve easeIn = Curves.easeInCubic;

  static const double pressScale = 0.96;
  static const double slideOffsetPx = 14.0;
  static const double dialogInitialScale = 0.95;

  /// Balanced spring for button/card release without excessive bounce.
  static const SpringDescription releaseSpring = SpringDescription(
    mass: 1.0,
    stiffness: 460.0,
    damping: 28.0,
  );

  /// Returns true when the platform or user requests reduced motion.
  static bool reduceMotion(BuildContext context) {
    final media = MediaQuery.maybeOf(context);
    if (media == null) return false;
    return media.disableAnimations || media.accessibleNavigation;
  }

  /// Computes a clamped stagger delay (+50ms per item, capped at 8 items)
  /// so long lists remain snappy.
  static Duration staggerDelayFor(int index, {int maxSteps = 8}) {
    final clamped = index < 0 ? 0 : (index > maxSteps ? maxSteps : index);
    return staggerStep * clamped;
  }

  /// Resolves a transform origin [Alignment] from a widget's [BuildContext]
  /// relative to the overlay/screen, useful for origin-aware dialog transitions.
  static Alignment? alignmentFromContext(BuildContext? context) {
    if (context == null) return null;
    final renderObj = context.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return null;
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
    final screenSize = overlay is RenderBox && overlay.hasSize
        ? overlay.size
        : MediaQuery.maybeSizeOf(context);
    if (screenSize == null ||
        screenSize.width <= 0 ||
        screenSize.height <= 0) {
      return null;
    }
    final topLeft = renderObj.localToGlobal(
      Offset.zero,
      ancestor: overlay is RenderBox ? overlay : null,
    );
    final center = topLeft + Offset(renderObj.size.width / 2, renderObj.size.height / 2);
    final ax = ((center.dx / screenSize.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final ay = ((center.dy / screenSize.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    return Alignment(ax, ay);
  }
}

/// Wraps any button or interactive card with a smooth press-down scale (0.96)
/// anchored near the pressed pointer position and a spring release back to 1.0.
///
/// Does not alter layout dimensions or intercept child button `onPressed` /
/// `InkWell` callbacks (uses [Listener] pointer events).
class MotionPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final double pressedScale;
  final bool usePressedOpacity;

  const MotionPressable({
    super.key,
    required this.child,
    this.onTap,
    this.enabled = true,
    this.pressedScale = MotionSpec.pressScale,
    this.usePressedOpacity = true,
  });

  @override
  State<MotionPressable> createState() => _MotionPressableState();
}

class _MotionPressableState extends State<MotionPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  Alignment _origin = Alignment.center;
  bool _isPressed = false;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(
      vsync: this,
      value: 1.0,
    );
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _updateOrigin(Offset localPosition) {
    final renderBox = context.findRenderObject();
    if (renderBox is! RenderBox || !renderBox.hasSize) {
      _origin = Alignment.center;
      return;
    }
    final size = renderBox.size;
    if (size.width <= 0 || size.height <= 0) {
      _origin = Alignment.center;
      return;
    }
    // Keep origin subtle around the pressed point so scaling stays balanced.
    final dx = ((localPosition.dx / size.width) * 2.0 - 1.0).clamp(-0.6, 0.6);
    final dy = ((localPosition.dy / size.height) * 2.0 - 1.0).clamp(-0.6, 0.6);
    _origin = Alignment(dx, dy);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!widget.enabled || MotionSpec.reduceMotion(context)) return;
    _updateOrigin(event.localPosition);
    if (!_isPressed) {
      setState(() => _isPressed = true);
    }
    _scaleCtrl.animateTo(
      widget.pressedScale,
      duration: const Duration(milliseconds: 110),
      curve: MotionSpec.easeOut,
    );
  }

  void _releaseSpring() {
    if (_isPressed && mounted) {
      setState(() => _isPressed = false);
    }
    if (MotionSpec.reduceMotion(context)) {
      _scaleCtrl.value = 1.0;
      return;
    }
    final sim = SpringSimulation(
      MotionSpec.releaseSpring,
      _scaleCtrl.value,
      1.0,
      0.0,
    );
    _scaleCtrl.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MotionSpec.reduceMotion(context);
    Widget content = widget.child;

    if (widget.onTap != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        child: content,
      );
    }

    if (reduce) {
      return content;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      onPointerUp: (_) => _releaseSpring(),
      onPointerCancel: (_) => _releaseSpring(),
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _scaleCtrl,
          child: widget.usePressedOpacity
              ? AnimatedOpacity(
                  opacity: _isPressed ? 0.92 : 1.0,
                  duration: const Duration(milliseconds: 100),
                  curve: MotionSpec.easeOut,
                  child: content,
                )
              : content,
          builder: (context, child) {
            return Transform.scale(
              scale: _scaleCtrl.value,
              alignment: _origin,
              child: child,
            );
          },
        ),
      ),
    );
  }
}

/// Animates a card or list item once on mount with fade (0 -> 1) and
/// subtle upward slide (14px -> 0) over 250ms using [Curves.easeOutCubic],
/// with optional +50ms stagger per [index].
///
/// Rebuilds from parent `setState` will NOT replay the animation as long as
/// the widget remains mounted (e.g. with a stable [Key]).
class MotionFadeSlideIn extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration duration;
  final Duration? delay;
  final double offsetY;
  final bool enabled;

  const MotionFadeSlideIn({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = MotionSpec.standard,
    this.delay,
    this.offsetY = MotionSpec.slideOffsetPx,
    this.enabled = true,
  });

  @override
  State<MotionFadeSlideIn> createState() => _MotionFadeSlideInState();
}

class _MotionFadeSlideInState extends State<MotionFadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<double> _slideY;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(
      parent: _ctrl,
      curve: MotionSpec.easeOut,
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(curved);
    _slideY = Tween<double>(begin: widget.offsetY, end: 0.0).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;

    if (!widget.enabled || MotionSpec.reduceMotion(context)) {
      _ctrl.value = 1.0;
      return;
    }

    final delay = widget.delay ?? MotionSpec.staggerDelayFor(widget.index);
    if (delay == Duration.zero) {
      _ctrl.forward();
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MotionSpec.reduceMotion(context)) {
      return widget.child;
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          return Opacity(
            opacity: _fade.value.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, _slideY.value),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

/// Smooth fade switcher for search results and filtered list states
/// without re-animating unchanged items.
class MotionSearchSwitcher extends StatelessWidget {
  final Widget child;
  final Duration duration;

  const MotionSearchSwitcher({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
  });

  @override
  Widget build(BuildContext context) {
    if (MotionSpec.reduceMotion(context)) {
      return child;
    }
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: MotionSpec.easeOut,
      switchOutCurve: MotionSpec.easeIn,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: child,
        );
      },
      child: child,
    );
  }
}

/// Shows a dialog with smooth fade + scale (0.95 -> 1.0, 250ms enter, 170ms exit)
/// optionally anchored near [originContext]'s position.
Future<T?> showMotionDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  BuildContext? originContext,
  Alignment? originAlignment,
  bool barrierDismissible = true,
  Color barrierColor = Colors.black54,
  String? barrierLabel,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  final reduce = MotionSpec.reduceMotion(context);
  final resolvedAlignment =
      originAlignment ?? MotionSpec.alignmentFromContext(originContext) ?? Alignment.center;

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel:
        barrierLabel ?? MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    transitionDuration: reduce ? Duration.zero : MotionSpec.standard,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return SafeArea(child: Builder(builder: builder));
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      if (reduce) return child;
      final isReversing = animation.status == AnimationStatus.reverse;
      final curved = CurvedAnimation(
        parent: animation,
        curve: isReversing ? MotionSpec.easeIn : MotionSpec.easeOut,
      );
      final scaleTween = Tween<double>(
        begin: MotionSpec.dialogInitialScale,
        end: 1.0,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: scaleTween.animate(curved),
          alignment: resolvedAlignment,
          child: child,
        ),
      );
    },
  );
}

/// Shows a modal bottom sheet with a smooth 250ms easeOutCubic slide-up
/// and a fast, responsive close animation.
Future<T?> showMotionBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  Color? barrierColor,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = false,
  RouteSettings? routeSettings,
}) {
  final reduce = MotionSpec.reduceMotion(context);
  final controller = AnimationController(
    vsync: Navigator.of(context, rootNavigator: useRootNavigator),
    duration: reduce ? Duration.zero : MotionSpec.standard,
    reverseDuration: reduce ? Duration.zero : MotionSpec.closeFast,
  );

  return showModalBottomSheet<T>(
    context: context,
    builder: builder,
    backgroundColor: backgroundColor,
    elevation: elevation,
    shape: shape,
    clipBehavior: clipBehavior,
    constraints: constraints,
    barrierColor: barrierColor,
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    useSafeArea: useSafeArea,
    routeSettings: routeSettings,
    transitionAnimationController: controller,
  ).whenComplete(controller.dispose);
}

// =============================================================================
// Skeleton / Shimmer Loading
// =============================================================================

/// Provides a single shared shimmer sweep animation for descendant
/// [MotionSkeletonBox] placeholders, respecting reduced motion and Light/Dark themes.
class MotionSkeletonShimmer extends StatefulWidget {
  final Widget child;
  final Duration duration;

  const MotionSkeletonShimmer({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 1300),
  });

  @override
  State<MotionSkeletonShimmer> createState() => _MotionSkeletonShimmerState();
}

class _MotionSkeletonShimmerState extends State<MotionSkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MotionSpec.reduceMotion(context)) {
      _ctrl.stop();
      _ctrl.value = 0.0;
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MotionSpec.reduceMotion(context)) {
      return widget.child;
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          return _SkeletonShimmerScope(
            progress: _ctrl.value,
            child: child!,
          );
        },
      ),
    );
  }
}

class _SkeletonShimmerScope extends InheritedWidget {
  final double progress;

  const _SkeletonShimmerScope({
    required this.progress,
    required super.child,
  });

  static double? of(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_SkeletonShimmerScope>()
        ?.progress;
  }

  @override
  bool updateShouldNotify(_SkeletonShimmerScope oldWidget) {
    return oldWidget.progress != progress;
  }
}

/// Rounded skeleton placeholder block that animates smoothly inside a
/// [MotionSkeletonShimmer] (or renders a soft static placeholder when standalone).
class MotionSkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double borderRadius;

  const MotionSkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = 10,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? const Color(0xFF243129)
        : const Color(0xFFE6EEE7);
    final highlightColor = isDark
        ? const Color(0xFF314438)
        : const Color(0xFFF3F8F3);

    final progress = _SkeletonShimmerScope.of(context);
    final BoxDecoration decoration;

    if (progress == null || MotionSpec.reduceMotion(context)) {
      decoration = BoxDecoration(
        color: baseColor,
        borderRadius: BorderRadius.circular(borderRadius),
      );
    } else {
      // Smooth diagonal shimmer sweep from -1.5 to +2.5
      final slide = -1.5 + (progress * 4.0);
      decoration = BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment(slide - 1.0, -0.25),
          end: Alignment(slide + 1.0, 0.25),
          colors: [baseColor, highlightColor, baseColor],
          stops: const [0.1, 0.5, 0.9],
        ),
      );
    }

    return Container(
      width: width,
      height: height,
      decoration: decoration,
    );
  }
}

/// Card-shaped skeleton placeholder matching Phonebook report/dashboard/KTH cards.
class MotionSkeletonCard extends StatelessWidget {
  final bool compact;

  const MotionSkeletonCard({
    super.key,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E2822) : Colors.white;
    final borderCol = isDark
        ? const Color(0xFF2E3D34)
        : const Color(0xFFE6EEE7);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 14 : 18),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(compact ? 16 : 20),
        border: Border.all(color: borderCol),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MotionSkeletonBox(
                width: compact ? 44 : 48,
                height: compact ? 44 : 48,
                borderRadius: 13,
              ),
              const SizedBox(width: 13),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MotionSkeletonBox(height: 15, borderRadius: 8),
                    SizedBox(height: 8),
                    MotionSkeletonBox(width: 140, height: 12, borderRadius: 6),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              MotionSkeletonBox(
                width: compact ? 56 : 70,
                height: 24,
                borderRadius: 12,
              ),
            ],
          ),
          if (!compact) ...[
            const SizedBox(height: 14),
            const MotionSkeletonBox(width: 220, height: 12, borderRadius: 6),
            const SizedBox(height: 8),
            const MotionSkeletonBox(width: 170, height: 12, borderRadius: 6),
          ],
        ],
      ),
    );
  }
}

/// Vertical list of [MotionSkeletonCard]s sharing a single [MotionSkeletonShimmer].
class MotionSkeletonList extends StatelessWidget {
  final int itemCount;
  final bool compact;
  final double spacing;

  const MotionSkeletonList({
    super.key,
    this.itemCount = 3,
    this.compact = false,
    this.spacing = 12,
  });

  @override
  Widget build(BuildContext context) {
    return MotionSkeletonShimmer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(itemCount, (index) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: index == itemCount - 1 ? 0 : spacing,
            ),
            child: MotionSkeletonCard(compact: compact),
          );
        }),
      ),
    );
  }
}

