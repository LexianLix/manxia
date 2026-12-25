import 'package:flutter/material.dart';

/// A shared rhythm: direct manipulation, short feedback, then spatial travel.
abstract final class RoomMotion {
  static const press = Duration(milliseconds: 120);
  static const feedback = Duration(milliseconds: 180);
  static const page = Duration(milliseconds: 320);
  static const scene = Duration(milliseconds: 280);
  static const arrival = Duration(milliseconds: 420);
  static const cover = Duration(milliseconds: 340);
  static const book = Duration(milliseconds: 380);
  static const bookReturn = Duration(milliseconds: 300);
  static const flight = Duration(milliseconds: 440);
  static const settle = SpringDescription(mass: 1, stiffness: 360, damping: 30);
  static const ease = Cubic(.16, 1, .3, 1);
  static const travel = Cubic(.2, .75, .25, 1);

  /// Fade through the shared backdrop instead of drawing two readable pages
  /// over each other. The raw weight still drives position and layout.
  static double contentOpacity(double weight) =>
      ((weight - .5) * 2).clamp(0, 1);

  static double routeEnter(double progress) =>
      ((progress - .5) * 2).clamp(0, 1);
  static double routeCovered(double progress) => (1 - progress * 2).clamp(0, 1);
  static double detailHeading(double progress) =>
      const Interval(.30, .86, curve: ease).transform(progress);

  static Duration duration(BuildContext context, Duration value) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : value;

  static AnimationStyle sheet(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: page,
          reverseDuration: feedback,
          curve: ease,
          reverseCurve: ease,
        );
}

/// Shared by ordinary routes so reading, downloads and library management
/// enter and return with the same rhythm. System reduced motion is immediate.
class RoomPageTransitions extends PageTransitionsBuilder {
  const RoomPageTransitions();
  @override
  DelegatedTransitionBuilder get delegatedTransition => _coverPrevious;

  static Widget _coverPrevious(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    bool allowSnapshotting,
    Widget? child,
  ) => AnimatedBuilder(
    animation: secondary,
    child: child,
    builder: (context, child) {
      if (MediaQuery.disableAnimationsOf(context)) {
        return Offstage(
          offstage:
              secondary.status == AnimationStatus.forward ||
              secondary.status == AnimationStatus.completed,
          child: child,
        );
      }
      final t = RoomMotion.ease.transform(secondary.value);
      return FractionalTranslation(
        translation: Offset(-.16 * t, 0),
        child: Transform.scale(
          scale: 1.0 - .05 * t,
          alignment: Alignment.center,
          child: child,
        ),
      );
    },
  );
  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);
  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (_, child) {
        if (reduced) {
          final covered =
              secondaryAnimation.status == AnimationStatus.forward ||
              secondaryAnimation.status == AnimationStatus.completed;
          return Offstage(
            offstage: covered || animation.status == AnimationStatus.reverse,
            child: child,
          );
        }
        // Pure GPU transform slide — zero full-screen Opacity saveLayer!
        // Paint an opaque surface behind the entering route while sliding so
        // transparent Scaffolds never ghost over the previous route.
        final t = RoomMotion.ease.transform(animation.value);
        final depth = RoomMotion.ease.transform(secondaryAnimation.value);
        final sliding = animation.value < 1 && animation.value > 0;
        return FractionalTranslation(
          translation: Offset((1 - t) - .16 * depth, 0),
          child: Transform.scale(
            scale: 1.0 - .05 * depth,
            alignment: Alignment.center,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .16 * depth),
              ),
              child: sliding
                  ? DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .18),
                            blurRadius: 24,
                            offset: const Offset(-6, 0),
                          ),
                        ],
                      ),
                      child: child!,
                    )
                  : child!,
            ),
          ),
        );
      },
    );
  }
}

/// Keeps the reading viewport fixed while chrome slides over its edges.
class ReaderChrome extends StatelessWidget {
  const ReaderChrome({
    super.key,
    required this.visible,
    required this.top,
    required this.child,
  });
  final bool visible, top;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(
      begin: MediaQuery.disableAnimationsOf(context) && visible ? 1.0 : 0.0,
      end: visible ? 1.0 : 0.0,
    ),
    duration: RoomMotion.duration(context, RoomMotion.scene),
    curve: RoomMotion.ease,
    child: child,
    builder: (_, t, child) => Offstage(
      offstage: t == 0,
      child: IgnorePointer(
        ignoring: !visible || t <= .5,
        child: ExcludeSemantics(
          excluding: !visible || t <= .5,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * (top ? -26 : 26)),
            child: Transform.scale(
              scale: .955 + .045 * t,
              alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
              child: Opacity(opacity: t, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}
