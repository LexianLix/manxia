import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../data/comic.dart';
import '../data/dm5_source.dart';
import '../data/library.dart';
import 'detail_page.dart';
import 'book_object.dart';
import 'living_shelf.dart';
import 'room_motion.dart';

/// Every result, including an alternative source, opens with the same book
/// route. The tapped Hero tag remains owned by the still-visible source page.
PageRoute<void> comicDetailRoute(
  BuildContext context, {
  required Comic comic,
  required Library library,
  required Dm5Source source,
  required bool web,
  Object? flightTag,
  Rect? origin,
}) {
  final animate = library.motion && !MediaQuery.disableAnimationsOf(context);
  return PageRouteBuilder<void>(
    opaque: true,
    allowSnapshotting: false,
    transitionDuration: animate ? RoomMotion.book : Duration.zero,
    reverseTransitionDuration: animate ? RoomMotion.bookReturn : Duration.zero,
    pageBuilder: (_, _, _) => DetailPage(
      comic: comic,
      library: library,
      source: source,
      web: web,
      flightTag: flightTag,
      bookNumber: math.max(
        1,
        library.books.indexWhere((b) => b.path == comic.path) + 1,
      ),
    ),
    transitionsBuilder: (_, animation, secondary, child) => OpenBookTransition(
      animation: animation,
      secondaryAnimation: secondary,
      comic: comic,
      web: web,
      origin: origin,
      library: library,
      child: child,
    ),
  );
}

/// Uses the same reversible timeline on Push and Pop. The incoming viewport
/// can decode its saved page while the single cover is in flight.
PageRoute<void> comicResumeRoute(
  BuildContext context, {
  required Comic cover,
  required Rect? origin,
  required Library library,
  required bool web,
  required WidgetBuilder reader,
}) {
  if (origin == null ||
      origin.isEmpty ||
      !library.motion ||
      !library.option<bool>('bookOpening', true) ||
      MediaQuery.disableAnimationsOf(context)) {
    return MaterialPageRoute(builder: reader);
  }
  return PageRouteBuilder<void>(
    allowSnapshotting: false,
    transitionDuration: RoomMotion.book,
    reverseTransitionDuration: RoomMotion.bookReturn,
    pageBuilder: (context, _, _) => reader(context),
    transitionsBuilder: (context, progress, _, child) => AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) {
        final t = progress.value;
        if (t == 1 || MediaQuery.disableAnimationsOf(context)) return child!;
        final motion = BookFlightPose(t);
        final screen = MediaQuery.sizeOf(context);
        final height = math.min(screen.height * .76, screen.width * 1.22);
        final destination = Rect.fromCenter(
          center: screen.center(Offset.zero),
          width: height / 1.5,
          height: height,
        );
        final bounds = Rect.lerp(origin, destination, motion.travel)!;
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: Opacity(
                opacity: BookFlightPose.phase(t, 0, .27),
                child: ColoredBox(color: Theme.of(context).colorScheme.surface),
              ),
            ),
            IgnorePointer(
              ignoring: t < .88,
              child: ExcludeSemantics(
                excluding: t < .88,
                child: Opacity(
                  opacity: BookFlightPose.phase(t, .30, .84),
                  child: child,
                ),
              ),
            ),
            if (t < .98)
              Positioned.fromRect(
                rect: bounds,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Opacity(
                      opacity: 1 - BookFlightPose.phase(t, .48, .98),
                      child: BookObject(
                        cover,
                        web: web,
                        animateCover: false,
                        opening: motion.unfold,
                        flattening: .6 * (1 - motion.flatten),
                        transparentBody: true,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
