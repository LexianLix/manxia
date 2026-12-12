import 'package:flutter/material.dart';

/// Zero-overhead 120Hz pass-through replacement for legacy per-card scroll
/// opacity wrappers. Eliminates per-tile saveLayer allocations and scroll-tick
/// markNeedsPaint calls so bookroom & catalog grids scroll at native 120fps.
class ScrollArrival extends StatelessWidget {
  const ScrollArrival({super.key, required this.identity, required this.child});
  final String identity;
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: child);
}
