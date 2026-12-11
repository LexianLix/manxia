import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../data/frame_budget.dart';
import 'materials.dart';

/// Budgets expensive material passes using real engine build/raster timings,
/// rather than a device-name blacklist or a permanent preference downgrade.
class AdaptiveGlass extends StatefulWidget {
  const AdaptiveGlass({
    super.key,
    required this.high,
    this.tiltEnabled = false,
    required this.child,
  });
  final bool high;
  final bool tiltEnabled;
  final Widget child;
  @override
  State<AdaptiveGlass> createState() => _AdaptiveGlassState();
}

class _AdaptiveGlassState extends State<AdaptiveGlass>
    with WidgetsBindingObserver {
  final budget = FrameBudget();
  final tilt = ValueNotifier<Offset>(Offset.zero);
  StreamSubscription<AccelerometerEvent>? tiltSub;
  bool listening = false;
  bool tiltListening = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    listen(widget.high);
    syncTilt(widget.high && widget.tiltEnabled);
  }

  void listen(bool enabled) {
    if (enabled == listening) return;
    listening = enabled;
    if (enabled) {
      SchedulerBinding.instance.addTimingsCallback(record);
    } else {
      SchedulerBinding.instance.removeTimingsCallback(record);
      budget.pause();
    }
  }

  void syncTilt(bool enabled) {
    final mobile =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS) &&
        WidgetsBinding.instance.runtimeType.toString() ==
            'WidgetsFlutterBinding';
    final allow = enabled && mobile;
    if (allow == tiltListening) return;
    tiltListening = allow;
    final old = tiltSub;
    tiltSub = null;
    if (old != null) {
      unawaited(old.cancel().catchError((Object _) {}));
    }
    if (allow) {
      try {
        tiltSub =
            accelerometerEventStream(
              samplingPeriod: SensorInterval.uiInterval,
            ).listen((e) {
              if (!mounted || !tiltListening) return;
              final next = Offset(
                (e.x / 6).clamp(-1.0, 1.0),
                (e.y / 6).clamp(-1.0, 1.0),
              );
              final prev = tilt.value;
              final smooth = Offset(
                prev.dx + (next.dx - prev.dx) * .18,
                prev.dy + (next.dy - prev.dy) * .18,
              );
              if ((smooth - prev).distanceSquared > .0004) {
                tilt.value = smooth;
              }
            }, onError: (_) {});
      } catch (_) {
        tiltListening = false;
      }
    } else if (tilt.value != Offset.zero) {
      tilt.value = Offset.zero;
    }
  }

  void record(List<FrameTiming> frames) {
    if (!listening) return;
    for (final frame in frames) {
      budget.observe(
        frame.buildDuration.inMicroseconds,
        frame.rasterDuration.inMicroseconds,
      );
    }
  }

  @override
  void didUpdateWidget(AdaptiveGlass old) {
    super.didUpdateWidget(old);
    final resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    listen(widget.high && resumed);
    syncTilt(widget.high && widget.tiltEnabled && resumed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    listen(widget.high && resumed);
    syncTilt(widget.high && widget.tiltEnabled && resumed);
  }

  @override
  void dispose() {
    listen(false);
    syncTilt(false);
    WidgetsBinding.instance.removeObserver(this);
    budget.dispose();
    tilt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: budget,
    child: widget.child,
    builder: (_, tier, child) => ValueListenableBuilder<Offset>(
      valueListenable: tilt,
      child: child,
      builder: (_, tiltValue, inner) => GlassPerformanceScope(
        high: widget.high,
        refraction: tier == 0,
        blurScale: tier == 0
            ? 1
            : tier == 1
            ? .65
            : .4,
        tilt: tier == 0 ? tiltValue : Offset.zero,
        child: inner!,
      ),
    ),
  );
}
