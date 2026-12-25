import 'localized_text.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'comic_image.dart';
import 'room_motion.dart';
import 'reader_zoom.dart';
import 'ai_super_resolution.dart';
import 'manga_translate_overlay.dart';
import 'panel_detector.dart';
import '../data/manga_translator.dart';

class ReaderControl extends ChangeNotifier {
  final Set<String> decodedUrls = {};
  VoidCallback? onDecoded;
  void decoded(String url) {
    if (decodedUrls.add(url)) onDecoded?.call();
  }

  int page = 0;
  int? target;
  double position = 0;
  Matrix4 transform = Matrix4.identity();
  int transformPage = 0;
  VoidCallback? onTransform;
  ValueChanged<Offset>? onZoom;
  bool Function(int direction)? onStepPanel;
  VoidCallback? onResetPanel;
  final ValueNotifier<({int current, int total, bool detected})?> panelStatus =
      ValueNotifier(null);
  final ValueNotifier<Rect?> activePanelRect = ValueNotifier(null);
  Future<Uint8List?> Function()? captureActivePagePng;

  @override
  void dispose() {
    panelStatus.dispose();
    activePanelRect.dispose();
    super.dispose();
  }
  void go(int value, {double position = 0}) {
    page = value;
    target = value;
    this.position = position;
    notifyListeners();
  }

  void settle(int value) {
    page = value;
    target = null;
  }
}

typedef PagePosition = void Function(int page, double fraction);
Future<ImageProvider> pageProvider(String url, bool web, int width) async =>
    ResizeImage(
      await comicImageProvider(url, web),
      width: width,
      height: 8192,
      policy: ResizeImagePolicy.fit,
    );

class PagedSurface extends StatefulWidget {
  const PagedSurface({
    super.key,
    required this.urls,
    required this.web,
    required this.startPage,
    required this.control,
    required this.onPosition,
    this.onReady,
    this.onLoadError,
    this.onImageError,
    this.onRetryPage,
    this.rtl = false,
    this.vertical = false,
    this.doublePage = false,
    this.coverShift = true,
    this.bookGutter = true,
    this.paper = false,
    this.crop = 0,
    this.autoCrop = false,
    this.guidedView = false,
    this.decodeWidth = 1800,
  });
  final List<String> urls;
  final bool web,
      rtl,
      vertical,
      doublePage,
      coverShift,
      bookGutter,
      paper,
      autoCrop,
      guidedView;

  /// Pure spread-slot pairing calculator (exposed for tests and reader layout).
  /// When [coverShift] is true, page 0 sits solo as the cover (`[0], [1,2], [3,4]...`).
  /// When [coverShift] is false, pages pair immediately from page 0 (`[0,1], [2,3]...`).
  /// Any page in [widePages] (`width > height * 1.12`) always claims a solo full-width slot.
  static List<List<int>> computeSpreadSlots({
    required int count,
    required bool doublePage,
    required bool coverShift,
    Set<int> widePages = const {},
  }) {
    if (!doublePage || count <= 0) {
      return [for (var i = 0; i < count; i++) [i]];
    }
    final slots = <List<int>>[];
    var i = 0;
    if (coverShift) {
      slots.add([0]);
      i = 1;
    }
    while (i < count) {
      if (widePages.contains(i)) {
        slots.add([i]);
        i++;
      } else if (i + 1 < count && !widePages.contains(i + 1)) {
        slots.add([i, i + 1]);
        i += 2;
      } else {
        slots.add([i]);
        i++;
      }
    }
    return slots;
  }
  final int startPage, decodeWidth;
  final double crop;
  final ReaderControl control;
  final PagePosition onPosition;
  final VoidCallback? onReady, onLoadError;
  final void Function(int, Object)? onImageError;
  final ValueChanged<int>? onRetryPage;
  @override
  State<PagedSurface> createState() => _PagedSurfaceState();
}

class _PagedSurfaceState extends State<PagedSurface>
    with SingleTickerProviderStateMixin {
  late final viewport = TransformationController(
    Matrix4.copy(widget.control.transform),
  );
  Drag? drag;
  ScrollHoldController? hold;
  Offset gestureTravel = Offset.zero;
  bool zoomed = false;
  late final zoom = ReaderZoomAnimation(this, viewport);
  void interactStart(ScaleStartDetails details) {
    zoom.stop();
    if (!controller.hasClients) return;
    gestureTravel = Offset.zero;
    if (widget.guidedView && _panelIndex >= 0 && details.pointerCount == 1) {
      hold ??= controller.position.hold(() => hold = null);
    } else if (zoomed || details.pointerCount > 1) {
      hold ??= controller.position.hold(() => hold = null);
    } else {
      widget.control.target = null;
      drag = controller.position.drag(
        DragStartDetails(
          globalPosition: details.focalPoint,
          localPosition: details.localFocalPoint,
        ),
        () => drag = null,
      );
    }
  }

  void interactUpdate(ScaleUpdateDetails details) {
    if (!controller.hasClients) return;
    gestureTravel += details.focalPointDelta;
    if (zoomed ||
        details.pointerCount > 1 ||
        details.scale != 1 ||
        (widget.guidedView && _panelIndex >= 0)) {
      drag?.cancel();
      drag = null;
      hold ??= controller.position.hold(() => hold = null);
      return;
    }
    drag ??= controller.position.drag(
      DragStartDetails(
        globalPosition: details.focalPoint,
        localPosition: details.localFocalPoint,
      ),
      () => drag = null,
    );
    final primary = widget.vertical ? gestureTravel.dy : gestureTravel.dx;
    final cross = widget.vertical ? gestureTravel.dx : gestureTravel.dy;
    if (primary.abs() < cross.abs()) return;
    final delta = widget.vertical
        ? details.focalPointDelta.dy
        : details.focalPointDelta.dx;
    drag!.update(
      DragUpdateDetails(
        delta: widget.vertical ? Offset(0, delta) : Offset(delta, 0),
        primaryDelta: delta,
        globalPosition: details.focalPoint,
        localPosition: details.localFocalPoint,
      ),
    );
  }

  void interactEnd(ScaleEndDetails details) {
    final active = drag;
    drag = null;
    if (widget.guidedView &&
        _panelIndex >= 0 &&
        details.pointerCount == 0 &&
        gestureTravel.dx.abs() >= 54 &&
        gestureTravel.dx.abs() > gestureTravel.dy.abs() * 1.3) {
      active?.cancel();
      hold?.cancel();
      hold = null;
      final swipedLeft = gestureTravel.dx < 0;
      final stepDir = widget.rtl ? (swipedLeft ? -1 : 1) : (swipedLeft ? 1 : -1);
      final stepped = _stepPanel(stepDir);
      if (!stepped && controller.hasClients) {
      final target = ((controller.page ?? 0).round() + stepDir)
          .clamp(0, math.max(0, _spreadSlots.length - 1))
          .toInt();
        if (target != (controller.page ?? 0).round()) {
          controller.animateToPage(
            target,
            duration: RoomMotion.duration(context, RoomMotion.page),
            curve: RoomMotion.ease,
          );
        } else {
          _resetPanel();
        }
      }
      return;
    }
    if (details.pointerCount > 0) {
      active?.cancel();
    } else {
      var speed = widget.vertical
          ? details.velocity.pixelsPerSecond.dy
          : details.velocity.pixelsPerSecond.dx;
      final primary = widget.vertical ? gestureTravel.dy : gestureTravel.dx;
      final cross = widget.vertical ? gestureTravel.dx : gestureTravel.dy;
      if (primary.abs() < cross.abs() ||
          speed.abs() < controller.position.physics.minFlingVelocity) {
        speed = 0;
      }
      active?.end(
        DragEndDetails(
          velocity: Velocity(
            pixelsPerSecond: widget.vertical
                ? Offset(0, speed)
                : Offset(speed, 0),
          ),
          primaryVelocity: speed,
        ),
      );
    }
    hold?.cancel();
    hold = null;
  }

  void transformed() {
    widget.control.transform = Matrix4.copy(viewport.value);
    if (controller.hasClients) {
      widget.control.transformPage = page((controller.page ?? 0).round());
    }
    widget.control.onTransform?.call();
    final value = viewport.value.getMaxScaleOnAxis() > 1.001;
    if (mounted && value != zoomed) setState(() => zoomed = value);
  }

  final prepared = <int, String>{};
  final _widePages = <int>{};
  final _pagePanels = <int, PanelDetectionResult>{};
  final _detectingPages = <int>{};
  final _pageImages = <int, ui.Image>{};
  int _panelIndex = -1;
  int? _pendingAutoEnterDir;
  String? announced;
  String identity(int index) =>
      '${widget.urls[index]}|${widget.decodeWidth}|${widget.autoCrop}';

  /// Smart spread slots: regular single pages pair up in doublePage mode,
  /// honoring [widget.coverShift], while wide double-page spreads
  /// (width > height * 1.12) always get their own full-width solo slot.
  List<List<int>> get _spreadSlots => PagedSurface.computeSpreadSlots(
    count: widget.urls.length,
    doublePage: widget.doublePage,
    coverShift: widget.coverShift,
    widePages: _widePages,
  );

  Set<int> get initialPages {
    final slots = _spreadSlots;
    final slotIdx = view(widget.startPage)
        .clamp(0, math.max(0, slots.length - 1))
        .toInt();
    if (slots.isEmpty) return {0};
    return slots[slotIdx].toSet();
  }

  int _activePageIndex() => controller.hasClients
      ? page((controller.page ?? 0).round()).clamp(
          0,
          math.max(0, widget.urls.length - 1),
        )
      : widget.startPage.clamp(0, math.max(0, widget.urls.length - 1));

  void _schedulePanelDetection(int index, {int? autoEnterDir}) {
    if (!widget.guidedView) return;
    if (_pagePanels.containsKey(index)) {
      if (autoEnterDir != null && index == _activePageIndex()) {
        _pendingAutoEnterDir = null;
        _stepPanel(autoEnterDir);
      }
      return;
    }
    final img = _pageImages[index];
    if (img == null) {
      if (autoEnterDir != null) _pendingAutoEnterDir = autoEnterDir;
      return;
    }
    if (!_detectingPages.add(index)) return;
    ComicPanelDetector.detectDetailedFromImage(img, rtl: widget.rtl).then((
      result,
    ) {
      _detectingPages.remove(index);
      if (!mounted) return;
      _pagePanels[index] = result;
      if (widget.guidedView && index == _activePageIndex()) {
        final dir = autoEnterDir ?? _pendingAutoEnterDir;
        if (dir != null) {
          _pendingAutoEnterDir = null;
          _stepPanel(dir);
        }
      }
    });
  }

  void _onImageInfo(int index, ui.Image img) {
    _pageImages[index] = img;
    final isWide = img.width > img.height * 1.12;
    if (isWide && !_widePages.contains(index)) {
      if (mounted) setState(() => _widePages.add(index));
    }
    if (widget.guidedView) {
      _schedulePanelDetection(
        index,
        autoEnterDir: index == _activePageIndex() ? _pendingAutoEnterDir : null,
      );
    }
  }

  Rect _imageRectForActiveSlot(int activeIdx, Size vpSize) {
    final slots = _spreadSlots;
    final slotIdx = controller.hasClients
        ? (controller.page ?? 0)
              .round()
              .clamp(0, math.max(0, slots.length - 1))
              .toInt()
        : view(activeIdx);
    final imgs = slots.isEmpty ? [activeIdx] : List<int>.from(slots[slotIdx]);
    if (widget.rtl) imgs.sort((a, b) => b.compareTo(a));
    final img = _pageImages[activeIdx];
    final targetBounds = imgs.length == 2
        ? (imgs.first == activeIdx
              ? Rect.fromLTWH(0, 0, vpSize.width / 2, vpSize.height)
              : Rect.fromLTWH(
                  vpSize.width / 2,
                  0,
                  vpSize.width / 2,
                  vpSize.height,
                ))
        : Offset.zero & vpSize;
    if (img == null) return targetBounds;
    final align = imgs.length == 1
        ? Alignment.center
        : imgs.first == activeIdx
        ? Alignment.centerRight
        : Alignment.centerLeft;
    return align.inscribe(
      applyBoxFit(
        BoxFit.contain,
        Size(img.width.toDouble(), img.height.toDouble()),
        targetBounds.size,
      ).destination,
      targetBounds,
    );
  }

  bool _stepPanel(int direction) {
    if (!widget.guidedView || !controller.hasClients) return false;
    final activeIdx = _activePageIndex();
    final cached = _pagePanels[activeIdx];
    if (cached == null && _pageImages.containsKey(activeIdx)) {
      // Trigger real detection immediately if the page was already decoded
      // before Guided View was turned on!
      _schedulePanelDetection(activeIdx, autoEnterDir: direction);
    }
    final result =
        cached ??
        PanelDetectionResult(
          panels: ComicPanelDetector.fallbackPanels(rtl: widget.rtl),
          detected: false,
        );
    final panels = result.panels;
    if (panels.isEmpty) return false;
    final next = _panelIndex < 0
        ? (direction > 0 ? 0 : panels.length - 1)
        : _panelIndex + direction;
    if (next < 0 || next >= panels.length) {
      _panelIndex = -1;
      _pendingAutoEnterDir = direction;
      widget.control.panelStatus.value = null;
      widget.control.activePanelRect.value = null;
      return false;
    }
    _panelIndex = next;
    _pendingAutoEnterDir = null;
    widget.control.panelStatus.value = (
      current: next + 1,
      total: panels.length,
      detected: result.detected,
    );
    final box = context.findRenderObject() as RenderBox?;
    final vpSize = box?.size ?? MediaQuery.sizeOf(context);
    final imgRect = _imageRectForActiveSlot(activeIdx, vpSize);
    final normalized = panels[next];
    final matrix = ComicPanelDetector.viewportMatrixForPanel(
      normalizedPanel: normalized,
      imageRect: imgRect,
      viewportSize: vpSize,
    );
    final panelInImage = Rect.fromLTRB(
      imgRect.left + normalized.left * imgRect.width,
      imgRect.top + normalized.top * imgRect.height,
      imgRect.left + normalized.right * imgRect.width,
      imgRect.top + normalized.bottom * imgRect.height,
    );
    widget.control.activePanelRect.value = MatrixUtils.transformRect(
      matrix,
      panelInImage,
    );
    zoom.animate(
      matrix,
      MediaQuery.disableAnimationsOf(context),
      duration: const Duration(milliseconds: 380),
    );
    return true;
  }

  void _resetPanel() {
    _panelIndex = -1;
    _pendingAutoEnterDir = null;
    widget.control.panelStatus.value = null;
    widget.control.activePanelRect.value = null;
    if (zoomed || viewport.value != Matrix4.identity()) {
      zoom.animate(
        Matrix4.identity(),
        MediaQuery.disableAnimationsOf(context),
        duration: const Duration(milliseconds: 300),
      );
    }
  }

  Future<Uint8List?> _captureActivePng() async {
    final activeIdx = controller.hasClients
        ? page((controller.page ?? 0).round())
        : widget.startPage;
    final img = _pageImages[activeIdx];
    if (img == null) return null;
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  void ready(int index) {
    if (!mounted) return;
    prepared[index] = identity(index);
    checkReady();
  }

  void checkReady() {
    if (!mounted) return;
    final required = initialPages;
    if (!required.every((p) => prepared[p] == identity(p))) return;
    final key = required.map(identity).join('|');
    if (announced == key) return;
    announced = key;
    widget.onReady?.call();
  }

  late PageController controller = PageController(
    initialPage: view(widget.startPage),
  );
  int view(int p) {
    final slots = _spreadSlots;
    for (var i = 0; i < slots.length; i++) {
      if (slots[i].contains(p)) return i;
    }
    return 0;
  }

  int page(int v) {
    final slots = _spreadSlots;
    if (slots.isEmpty) return 0;
    return slots[v.clamp(0, slots.length - 1)].first;
  }
  @override
  void initState() {
    super.initState();
    viewport.addListener(transformed);
    widget.control.onZoom = (global) {
      if (widget.guidedView) {
        if (_panelIndex >= 0) {
          _resetPanel();
        } else {
          _stepPanel(1);
        }
        return;
      }
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        zoom.toggle(
          box.globalToLocal(global),
          MediaQuery.disableAnimationsOf(context),
        );
      }
    };
    widget.control.onStepPanel = _stepPanel;
    widget.control.onResetPanel = _resetPanel;
    widget.control.captureActivePagePng = _captureActivePng;
    zoomed = viewport.value.getMaxScaleOnAxis() > 1.001;
    widget.control.addListener(jump);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final target = widget.control.target;
    if (MediaQuery.disableAnimationsOf(context)) zoom.finish();
    if (target != null && MediaQuery.disableAnimationsOf(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.control.target == target &&
            controller.hasClients) {
          controller.jumpToPage(view(target));
          widget.control.settle(page(view(target)));
        }
      });
    }
  }

  void jump() {
    zoom.stop();
    if (controller.hasClients) {
      if (zoomed) viewport.value = Matrix4.identity();
      final target = view(widget.control.page);
      if (MediaQuery.disableAnimationsOf(context)) {
        controller.jumpToPage(target);
        widget.control.settle(page(target));
        return;
      }
      final distance = (target - (controller.page ?? target)).abs();
      controller.animateToPage(
        target,
        duration: Duration(
          milliseconds: (RoomMotion.page.inMilliseconds * math.sqrt(distance))
              .round()
              .clamp(100, 340),
        ),
        curve: RoomMotion.ease,
      );
    }
  }

  @override
  void didUpdateWidget(PagedSurface old) {
    super.didUpdateWidget(old);
    if (old.doublePage != widget.doublePage) {
      final prior = controller;
      controller = PageController(initialPage: view(widget.startPage));
      WidgetsBinding.instance.addPostFrameCallback((_) => prior.dispose());
    }
    if (old.rtl != widget.rtl) {
      _pagePanels.clear();
      _detectingPages.clear();
    }
    if (!old.guidedView && widget.guidedView) {
      final idx = _activePageIndex();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !widget.guidedView) return;
        _schedulePanelDetection(idx, autoEnterDir: 1);
        if (idx + 1 < widget.urls.length) _schedulePanelDetection(idx + 1);
        if (idx - 1 >= 0) _schedulePanelDetection(idx - 1);
      });
    } else if (old.guidedView && !widget.guidedView) {
      _resetPanel();
    }
    if (prepared.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) checkReady();
      });
    }
  }

  @override
  void dispose() {
    drag?.cancel();
    hold?.cancel();
    widget.control.removeListener(jump);
    widget.control.onZoom = null;
    widget.control.onStepPanel = null;
    widget.control.onResetPanel = null;
    widget.control.captureActivePagePng = null;
    zoom.dispose();
    viewport.dispose();
    controller.dispose();
    super.dispose();
  }

  Widget picture(
    String url, {
    required int index,
    double curl = 0,
    Alignment alignment = Alignment.center,
  }) => PagePicture(
    pageNumber: index + 1,
    url,
    web: widget.web,
    crop: widget.crop,
    autoCrop: widget.autoCrop,
    decodeWidth: widget.decodeWidth,
    curl: curl,
    alignment: alignment,
    onImageDecoded: (img) => _onImageInfo(index, img),
    onReady: (_) {
      widget.control.decoded(url);
      ready(index);
    },
    onImageError: (error) => widget.onImageError?.call(index, error),
    onRetry: widget.onRetryPage == null
        ? null
        : () => widget.onRetryPage!(index),
    onLoadError: () {
      if (initialPages.contains(index)) widget.onLoadError?.call();
    },
  );
  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return RepaintBoundary(
      child: MediaQuery(
        // Scale's pan threshold is twice touchSlop. Match the normal scroll
        // threshold here, while leaving child taps/long presses unchanged.
        data: media.copyWith(
          gestureSettings: DeviceGestureSettings(
            touchSlop: (media.gestureSettings.touchSlop ?? kTouchSlop) / 2,
          ),
        ),
        child: InteractiveViewer(
          transformationController: viewport,
          minScale: 1,
          maxScale: 4,
          panEnabled: zoomed,
          onInteractionStart: interactStart,
          onInteractionUpdate: interactUpdate,
          onInteractionEnd: interactEnd,
          // One recognizer owns both gestures. Single-finger deltas drive the
          // actual scroll position; a pinch remains inside InteractiveViewer.
          child: MediaQuery(
            data: media,
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification.depth != 0) return false;
                if (notification is ScrollStartNotification &&
                    notification.dragDetails != null) {
                  widget.control.target = null;
                } else if (notification is ScrollEndNotification &&
                    controller.hasClients) {
                  widget.control.settle(page((controller.page ?? 0).round()));
                }
                return false;
              },
              child: PageView.builder(
                // Delegate pointer drags to the single outer recognizer;
                // keep scroll physics, wheel input and semantic actions.
                scrollBehavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: const <PointerDeviceKind>{},
                  scrollbars: false,
                ),
                key: ValueKey(
                  '${widget.rtl}-${widget.vertical}-${widget.doublePage}-${widget.coverShift}',
                ),
                controller: controller,
                reverse: widget.rtl && !widget.vertical,
                scrollDirection: widget.vertical
                    ? Axis.vertical
                    : Axis.horizontal,
                itemCount: _spreadSlots.length,
                onPageChanged: (v) {
                  final nextIdx = page(v);
                  final enterDir = widget.guidedView ? _pendingAutoEnterDir : null;
                  _panelIndex = -1;
                  widget.control.panelStatus.value = null;
                  widget.control.activePanelRect.value = null;
                  if (zoomed) viewport.value = Matrix4.identity();
                  widget.onPosition(nextIdx, 0);
                  if (widget.guidedView) {
                    _schedulePanelDetection(nextIdx, autoEnterDir: enterDir);
                    if (nextIdx + 1 < widget.urls.length) {
                      _schedulePanelDetection(nextIdx + 1);
                    }
                  }
                },
                itemBuilder: (context, i) {
                  final slots = _spreadSlots;
                  final images = List<int>.from(
                    slots[i.clamp(0, math.max(0, slots.length - 1))],
                  );
                  if (widget.rtl) images.sort((a, b) => b.compareTo(a));
                  final spreadRow = Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final entry in images.indexed)
                        Expanded(
                          child: picture(
                            widget.urls[entry.$2],
                            index: entry.$2,
                            alignment: images.length == 1
                                ? Alignment.center
                                : entry.$1 == 0
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                          ),
                        ),
                    ],
                  );
                  final content = images.length == 2 && widget.bookGutter
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            spreadRow,
                            const _BookSpineGutterShadow(),
                          ],
                        )
                      : spreadRow;
                  if (!widget.paper || widget.vertical) {
                    return content;
                  }
                  return AnimatedBuilder(
                    animation: controller,
                    builder: (context, _) {
                      final progress =
                          !MediaQuery.disableAnimationsOf(context) &&
                              controller.hasClients &&
                              controller.position.hasContentDimensions
                          ? (controller.page ?? i.toDouble()) - i
                          : 0.0;
                      // The image mesh owns the fold and shadow. A second clipping
                      // curve/rotation used to cut across it and darken whole pages.
                      final curledRow = Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final entry in images.indexed)
                            Expanded(
                              child: picture(
                                widget.urls[entry.$2],
                                index: entry.$2,
                                curl: progress <= 0
                                    ? 0
                                    : widget.rtl
                                    ? -progress
                                    : progress,
                                alignment: images.length == 1
                                    ? Alignment.center
                                    : entry.$1 == 0
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                              ),
                            ),
                        ],
                      );
                      if (images.length == 2 && widget.bookGutter) {
                        return Stack(
                          fit: StackFit.expand,
                          children: [curledRow, const _BookSpineGutterShadow()],
                        );
                      }
                      return curledRow;
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StripSurface extends StatefulWidget {
  const StripSurface({
    super.key,
    required this.urls,
    required this.web,
    required this.startPage,
    required this.position,
    required this.control,
    required this.onPosition,
    this.onReady,
    this.onLoadError,
    this.onImageError,
    this.onRetryPage,
    this.speed = 0,
    this.crop = 0,
    this.autoCrop = false,
    this.decodeWidth = 1800,
  });
  final List<String> urls;
  final bool web, autoCrop;
  final int startPage, decodeWidth;
  final double position, speed, crop;
  final ReaderControl control;
  final PagePosition onPosition;
  final VoidCallback? onReady, onLoadError;
  final void Function(int, Object)? onImageError;
  final ValueChanged<int>? onRetryPage;
  @override
  State<StripSurface> createState() => _StripSurfaceState();
}

class _StripSurfaceState extends State<StripSurface> {
  final zoomTargets = <Object, bool Function(Offset)>{};
  final _stripImages = <int, ui.Image>{};
  final scroll = ItemScrollController();
  final positions = ItemPositionsListener.create();
  final offset = ScrollOffsetController();
  Timer? timer;
  bool restored = false;
  bool restoring = false;
  late final initialPage = widget.startPage;
  late final initialFraction = widget.position;
  double height = 600;

  Future<Uint8List?> _captureActivePng() async {
    final visible = positions.itemPositions.value
        .where((p) => p.itemTrailingEdge > 0 && p.itemLeadingEdge < 1)
        .toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    for (final pos in visible) {
      final img = _stripImages[pos.index];
      if (img != null) {
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        if (data != null) return data.buffer.asUint8List();
      }
    }
    final fallback = _stripImages[widget.control.page];
    if (fallback != null) {
      final data = await fallback.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    positions.itemPositions.addListener(report);
    widget.control.addListener(jump);
    widget.control.onZoom = (point) {
      for (final open in zoomTargets.values.toList().reversed) {
        if (open(point)) break;
      }
    };
    widget.control.captureActivePagePng = _captureActivePng;
    auto();
  }

  void report() {
    if (!restored || restoring) return;
    final visible =
        positions.itemPositions.value
            .where((p) => p.itemTrailingEdge > 0 && p.itemLeadingEdge < 1)
            .toList()
          ..sort((a, b) => a.index.compareTo(b.index));
    if (visible.isEmpty) return;
    final first = visible.first;
    final size = first.itemTrailingEdge - first.itemLeadingEdge;
    widget.onPosition(
      first.index,
      size <= 0 ? 0 : (-first.itemLeadingEdge / size).clamp(0, 1),
    );
  }

  void jump() {
    if (scroll.isAttached) {
      final target = widget.control.page.clamp(0, widget.urls.length - 1);
      if (MediaQuery.disableAnimationsOf(context)) {
        scroll.jumpTo(index: target);
        widget.control.settle(target);
      } else {
        scroll
            .scrollTo(
              index: target,
              duration: RoomMotion.page,
              curve: RoomMotion.ease,
            )
            .then((_) {
              if (mounted && widget.control.target == target) {
                widget.control.settle(target);
              }
            });
      }
    }
  }

  void restore(double contentHeight) {
    if (restored || restoring || !mounted) return;
    restoring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (scroll.isAttached) {
        // Match continuous strips: anchor absolutely after decode rather than
        // adding a relative offset while adjacent placeholders are growing.
        scroll.jumpTo(
          index: initialPage,
          alignment: -initialFraction * contentHeight / height,
        );
        await WidgetsBinding.instance.endOfFrame;
      }
      if (mounted) {
        restored = true;
        restoring = false;
        widget.onReady?.call();
        report();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void auto() {
    timer?.cancel();
    if (widget.speed > 0) {
      timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted &&
            scroll.isAttached &&
            positions.itemPositions.value.isNotEmpty) {
          offset.animateScroll(
            offset: widget.speed / 10,
            duration: const Duration(milliseconds: 100),
          );
        }
      });
    }
  }

  @override
  void didUpdateWidget(StripSurface old) {
    super.didUpdateWidget(old);
    if (old.speed != widget.speed) auto();
  }

  @override
  void dispose() {
    timer?.cancel();
    positions.itemPositions.removeListener(report);
    widget.control.removeListener(jump);
    widget.control.onZoom = null;
    widget.control.captureActivePagePng = null;
    _stripImages.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) => LayoutBuilder(
    builder: (c, b) {
      height = b.maxHeight;
      return ScrollablePositionedList.builder(
        itemScrollController: scroll,
        itemPositionsListener: positions,
        scrollOffsetController: offset,
        initialScrollIndex: initialPage.clamp(0, widget.urls.length - 1),
        minCacheExtent: height * .6,
        itemCount: widget.urls.length,
        padding: EdgeInsets.zero,
        itemBuilder: (c, i) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: PagePicture(
              pageNumber: i + 1,
              widget.urls[i],
              registerZoom: (owner, open) {
                if (open == null) {
                  zoomTargets.remove(owner);
                } else {
                  zoomTargets[owner] = open;
                }
              },
              web: widget.web,
              strip: true,
              crop: widget.crop,
              autoCrop: widget.autoCrop,
              decodeWidth: widget.decodeWidth,
              onImageDecoded: (img) {
                _stripImages[i] = img;
                if (_stripImages.length > 16) {
                  _stripImages.remove(_stripImages.keys.first);
                }
              },
              onReady: (height) {
                widget.control.decoded(widget.urls[i]);
                if (i == initialPage) restore(height);
              },
              onLoadError: i == initialPage ? widget.onLoadError : null,
              onImageError: (error) => widget.onImageError?.call(i, error),
              onRetry: widget.onRetryPage == null
                  ? null
                  : () => widget.onRetryPage!(i),
            ),
          ),
        ),
      );
    },
  );
}

Rect detectWhiteMargins(Uint8List bytes, int width, int height) {
  bool row(int y) {
    var white = 0, total = 0;
    for (var x = 0; x < width; x += math.max(1, width ~/ 32)) {
      final p = (y * width + x) * 4;
      total++;
      if (bytes[p] > 246 && bytes[p + 1] > 246 && bytes[p + 2] > 246) white++;
    }
    return white / total > .98;
  }

  bool col(int x) {
    var white = 0, total = 0;
    for (var y = 0; y < height; y += math.max(1, height ~/ 32)) {
      final p = (y * width + x) * 4;
      total++;
      if (bytes[p] > 246 && bytes[p + 1] > 246 && bytes[p + 2] > 246) white++;
    }
    return white / total > .98;
  }

  var top = 0, bottom = height - 1, left = 0, right = width - 1;
  while (top < height * .15 && row(top)) {
    top++;
  }
  while (bottom > height * .85 && row(bottom)) {
    bottom--;
  }
  while (left < width * .15 && col(left)) {
    left++;
  }
  while (right > width * .85 && col(right)) {
    right--;
  }
  return Rect.fromLTRB(
    left.toDouble(),
    top.toDouble(),
    (right + 1).toDouble(),
    (bottom + 1).toDouble(),
  );
}

class PagePicture extends StatefulWidget {
  const PagePicture(
    this.url, {
    super.key,
    required this.web,
    this.strip = false,
    this.crop = 0,
    this.autoCrop = false,
    this.decodeWidth = 1800,
    this.onReady,
    this.onImageDecoded,
    this.onLoadError,
    this.onImageError,
    this.onRetry,
    this.registerZoom,
    this.knownAspect,
    this.pageNumber,
    this.curl = 0,
    this.alignment = Alignment.center,
  });
  final String url;
  final bool web, strip, autoCrop;
  final double crop;
  final int decodeWidth;
  final ValueChanged<double>? onReady;
  final ValueChanged<ui.Image>? onImageDecoded;
  final VoidCallback? onLoadError;
  final ValueChanged<Object>? onImageError;
  final VoidCallback? onRetry;
  final double curl;
  final void Function(Object, bool Function(Offset)?)? registerZoom;
  final double? knownAspect;
  final int? pageNumber;
  final Alignment alignment;
  @override
  State<PagePicture> createState() => _PagePictureState();
}

class _PagePictureState extends State<PagePicture> {
  ImageStream? stream;
  ImageStreamListener? listener;
  ui.Image? image;
  ImageInfo? frame;
  Rect? trim;
  String? error;
  int request = 0;
  int decodedRequest = -1;
  bool announced = false;
  List<Color> _bubbleColors = const [];
  MangaTranslationResult? _sampledFor;

  void _ensureBubbleColors(ui.Image bitmap, MangaTranslationResult result) {
    if (identical(_sampledFor, result)) return;
    _sampledFor = result;
    sampleBubbleColors(bitmap, result.bubbles).then((colors) {
      if (mounted && identical(_sampledFor, result)) {
        setState(() => _bubbleColors = colors);
      }
    });
  }
  bool zoomAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null ||
        !box.hasSize ||
        image == null ||
        !(Offset.zero & box.size).contains(box.globalToLocal(global))) {
      return false;
    }
    openZoom(global);
    return true;
  }

  @override
  void initState() {
    super.initState();
    widget.registerZoom?.call(this, zoomAt);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (stream == null) load();
  }

  @override
  void didUpdateWidget(PagePicture old) {
    super.didUpdateWidget(old);
    if (old.crop != widget.crop) announced = false;
    if (old.registerZoom != widget.registerZoom) {
      old.registerZoom?.call(this, null);
      widget.registerZoom?.call(this, zoomAt);
    }
    if (old.url != widget.url ||
        old.web != widget.web ||
        old.autoCrop != widget.autoCrop ||
        old.decodeWidth != widget.decodeWidth) {
      load();
    }
  }

  Future<void> load() async {
    announced = false;
    final generation = ++request;
    setState(() => error = null);
    if (listener != null) stream?.removeListener(listener!);
    try {
      final provider = await pageProvider(
        widget.url,
        widget.web,
        widget.decodeWidth,
      );
      if (!mounted || generation != request) return;
      stream = provider.resolve(createLocalImageConfiguration(context));
      listener = ImageStreamListener(
        (info, _) async {
          Rect? crop;
          if (widget.autoCrop) {
            final data = await info.image.toByteData();
            if (data != null) {
              crop = detectWhiteMargins(
                data.buffer.asUint8List(),
                info.image.width,
                info.image.height,
              );
            }
          }
          if (!mounted || generation != request) {
            info.dispose();
            return;
          }
          final previous = frame;
          frame = info;
          setState(() {
            decodedRequest = generation;
            image = info.image;
            trim = crop;
            error = null;
            _sampledFor = null;
            _bubbleColors = const [];
          });
          widget.onImageDecoded?.call(info.image);
          previous?.dispose();
        },
        onError: (Object e, StackTrace? _) {
          if (mounted && generation == request) {
            setState(() => error = '这一页加载失败');
            widget.onLoadError?.call();
            widget.onImageError?.call(e);
          }
        },
      );
      stream!.addListener(listener!);
    } catch (error) {
      if (mounted && generation == request) {
        setState(
          () => this.error = widget.url.startsWith('offline:')
              ? '离线图片不存在或无法读取'
              : '这一页加载失败',
        );
        widget.onLoadError?.call();
        widget.onImageError?.call(error);
      }
    }
  }

  @override
  void dispose() {
    request++;
    widget.registerZoom?.call(this, null);
    if (listener != null) stream?.removeListener(listener!);
    frame?.dispose();
    super.dispose();
  }

  void openZoom([Offset? global]) {
    final bitmap = image;
    if (bitmap == null) return;
    var source =
        trim ??
        Rect.fromLTWH(0, 0, bitmap.width.toDouble(), bitmap.height.toDouble());
    source = source.deflate(
      math.min(source.width, source.height) * widget.crop.clamp(0, .18),
    );
    final box = context.findRenderObject() as RenderBox?;
    final tap = global != null && box != null
        ? box.globalToLocal(global)
        : null;
    final fraction = tap != null && box != null
        ? Offset(
            (tap.dx / box.size.width).clamp(0, 1),
            (tap.dy / box.size.height).clamp(0, 1),
          )
        : null;
    final preview = bitmap.clone();
    showDialog<void>(
      context: context,
      animationStyle: RoomMotion.sheet(context),
      builder: (_) =>
          _ImageZoomDialog(image: preview, source: source, point: fraction),
    );
  }

  Widget placeholder(double fallback, Widget child) {
    final aspect = widget.knownAspect;
    if (widget.strip && aspect != null && aspect.isFinite && aspect > 0) {
      return AspectRatio(aspectRatio: aspect, child: child);
    }
    return SizedBox(height: widget.strip ? fallback : null, child: child);
  }

  @override
  Widget build(BuildContext c) {
    if (error != null) {
      return placeholder(
        260,
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.broken_image_outlined, color: Colors.grey),
              const SizedBox(height: 12),
              LocalizedText(
                widget.pageNumber == null ? error! : '第 {page} 页 · {error}',
                arguments: {'page': widget.pageNumber ?? 0, 'error': error!},
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              TextButton(
                onPressed: widget.onRetry ?? load,
                child: const LocalizedText('重新加载图片'),
              ),
            ],
          ),
        ),
      );
    }
    if (image == null) {
      return placeholder(
        300,
        Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Theme.of(c).colorScheme.primary,
          ),
        ),
      );
    }
    final bitmap = image!;
    var source =
        trim ??
        Rect.fromLTWH(0, 0, bitmap.width.toDouble(), bitmap.height.toDouble());
    source = source.deflate(
      math.min(source.width, source.height) * widget.crop.clamp(0, .18),
    );
    return LayoutBuilder(
      builder: (c, b) {
        final width = b.maxWidth;
        final natural = width * source.height / source.width;
        final height = widget.strip ? natural : b.maxHeight;
        if (!announced && widget.onReady != null && decodedRequest == request) {
          announced = true;
          final generation = request;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && generation == request && error == null) {
              widget.onReady?.call(height);
            }
          });
        }
        final sr = SuperResScope.of(c);
        final translationScope = PageTranslationScope.maybeOf(c);
        final pageTranslation =
            translationScope != null &&
                translationScope.visible &&
                translationScope.displayMode == 'bubble'
            ? translationScope.results[widget.url]
            : null;
        if (pageTranslation != null) {
          _ensureBubbleColors(bitmap, pageTranslation);
        }
        final boxSize = Size(width, height);
        final fitted = applyBoxFit(BoxFit.contain, source.size, boxSize);
        final imageRect = widget.alignment.inscribe(
          fitted.destination,
          Offset.zero & boxSize,
        );
        return GestureDetector(
          onLongPress: openZoom,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                SuperResImageFilter(
                  mode: sr.mode,
                  strength: sr.strength,
                  child: CustomPaint(
                    painter: _PicturePainter(
                      bitmap,
                      source,
                      widget.curl,
                      widget.alignment,
                      highQuality: sr.mode != SuperResMode.off,
                    ),
                  ),
                ),
                if (pageTranslation != null &&
                    pageTranslation.bubbles.isNotEmpty)
                  PageBubbleLayer(
                    imageRect: imageRect,
                    result: pageTranslation,
                    bubbleColors: _bubbleColors,
                    onInspect: translationScope?.onInspect,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PicturePainter extends CustomPainter {
  _PicturePainter(
    this.image,
    this.source,
    this.curl,
    this.alignment, {
    this.highQuality = false,
  });
  final ui.Image image;
  final Rect source;
  final double curl;
  final Alignment alignment;
  final bool highQuality;
  @override
  void paint(Canvas canvas, Size size) {
    final fitted = applyBoxFit(BoxFit.contain, source.size, size);
    final rect = alignment.inscribe(fitted.destination, Offset.zero & size);
    if (curl.abs() > .002) {
      final t = curl.abs().clamp(0.0, 1.0);
      final positions = <Offset>[], textures = <Offset>[];
      final colors = <Color>[], indices = <int>[];
      const segments = 40;
      final edge = 1 - t * .85;
      final radius = rect.width * (.13 + .2 * t);
      for (var i = 0; i <= segments; i++) {
        final u = i / segments;
        final fold = ((u - edge) * rect.width / radius).clamp(
          0.0,
          math.pi * .92,
        );
        final x = u < edge
            ? u * rect.width
            : edge * rect.width + math.sin(fold) * radius;
        final z = (1 - math.cos(fold)) * radius;
        final perspective = 1 / (1 + z / 1300);
        final light = (.65 + .35 * math.cos(fold)).clamp(.4, 1.0);
        for (final v in [0.0, 1.0]) {
          positions.add(
            Offset(
              rect.left + (curl >= 0 ? x : rect.width - x),
              rect.center.dy + (v - .5) * rect.height * perspective,
            ),
          );
          textures.add(
            Offset(
              source.left + (curl >= 0 ? u : 1 - u) * source.width,
              source.top + v * source.height,
            ),
          );
          colors.add(
            Color.fromRGBO(
              (255 * light).round(),
              (255 * light).round(),
              (255 * light).round(),
              1,
            ),
          );
        }
        if (i < segments) {
          final k = i * 2;
          indices.addAll([k, k + 1, k + 2, k + 2, k + 1, k + 3]);
        }
      }
      final outline = Path()..moveTo(positions.first.dx, positions.first.dy);
      for (var i = 0; i < positions.length; i += 2) {
        outline.lineTo(positions[i].dx, positions[i].dy);
      }
      for (var i = positions.length - 1; i >= 1; i -= 2) {
        outline.lineTo(positions[i].dx, positions[i].dy);
      }
      outline.close();
      canvas.drawShadow(
        outline,
        Colors.black.withValues(alpha: .5 * t),
        12 * t,
        false,
      );
      // The bent front exposes the paper back, not a transparent hole between
      // sheets. Keep this inside the image bounds, including letterboxing.
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: curl >= 0 ? Alignment.centerRight : Alignment.centerLeft,
            end: curl >= 0 ? Alignment.centerLeft : Alignment.centerRight,
            colors: const [
              Color(0xffd9d6ca),
              Color(0xfff5f2e8),
              Color(0xfffaf8f1),
            ],
            stops: const [0, .16, 1],
          ).createShader(rect),
      );
      final mesh = ui.Vertices(
        ui.VertexMode.triangles,
        positions,
        textureCoordinates: textures,
        colors: colors,
        indices: indices,
      );
      canvas.drawVertices(
        mesh,
        BlendMode.modulate,
        Paint()
          ..shader = ui.ImageShader(
            image,
            TileMode.clamp,
            TileMode.clamp,
            Matrix4.identity().storage,
          )
          ..filterQuality = FilterQuality.medium,
      );
      mesh.dispose();
      return;
    }
    canvas.drawImageRect(
      image,
      source,
      rect,
      Paint()
        ..filterQuality = highQuality ? FilterQuality.high : FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.image != image ||
      old.source != source ||
      old.curl != curl ||
      old.alignment != alignment ||
      old.highQuality != highQuality;
}

class _ImageZoomDialog extends StatefulWidget {
  const _ImageZoomDialog({
    required this.image,
    required this.source,
    this.point,
  });
  final ui.Image image;
  final Rect source;
  final Offset? point;
  @override
  State<_ImageZoomDialog> createState() => _ImageZoomDialogState();
}

class _ImageZoomDialogState extends State<_ImageZoomDialog>
    with SingleTickerProviderStateMixin {
  final viewport = TransformationController();
  late final zoom = ReaderZoomAnimation(this, viewport);
  bool placed = false;
  Offset tap = Offset.zero;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) zoom.finish();
  }

  @override
  void dispose() {
    zoom.dispose();
    viewport.dispose();
    widget.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: Colors.black,
    child: Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              if (!placed && widget.point != null) {
                placed = true;
                final size = Size(box.maxWidth, box.maxHeight);
                final fitted = applyBoxFit(
                  BoxFit.contain,
                  widget.source.size,
                  size,
                ).destination;
                final rect = Alignment.center.inscribe(
                  fitted,
                  Offset.zero & size,
                );
                final point =
                    rect.topLeft +
                    Offset(
                      widget.point!.dx * rect.width,
                      widget.point!.dy * rect.height,
                    );
                final scale = (size.width / fitted.width).clamp(2.4, 8.0);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  zoom.animate(
                    Matrix4.identity()
                      ..translateByDouble(
                        (size.width / 2 - point.dx * scale).clamp(
                          -size.width * (scale - 1),
                          0,
                        ),
                        (size.height / 2 - point.dy * scale).clamp(
                          -size.height * (scale - 1),
                          0,
                        ),
                        0,
                        1,
                      )
                      ..scaleByDouble(scale, scale, 1, 1),
                    MediaQuery.disableAnimationsOf(context),
                  );
                });
              }
              return GestureDetector(
                onDoubleTapDown: (d) => tap = d.localPosition,
                onDoubleTap: () =>
                    zoom.toggle(tap, MediaQuery.disableAnimationsOf(context)),
                child: InteractiveViewer(
                  transformationController: viewport,
                  minScale: 1,
                  maxScale: 8,
                  onInteractionStart: (_) => zoom.stop(),
                  child: SizedBox.expand(
                    child: CustomPaint(
                      painter: _PicturePainter(
                        widget.image,
                        widget.source,
                        0,
                        Alignment.center,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: IconButton(
              tooltip: translate('关闭大图', Localizations.localeOf(context)),
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ),
        ),
      ],
    ),
  );
}

/// Subtle physical tankobon spine crease shadow rendered down the center seam
/// of paired double-page spreads.
class _BookSpineGutterShadow extends StatelessWidget {
  const _BookSpineGutterShadow();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: SizedBox(
        key: const ValueKey('book-spine-gutter'),
        width: 34,
        height: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.black.withValues(alpha: 0.0),
                Colors.black.withValues(alpha: 0.10),
                Colors.black.withValues(alpha: 0.22),
                Colors.black.withValues(alpha: 0.10),
                Colors.black.withValues(alpha: 0.0),
              ],
              stops: const [0.0, 0.34, 0.5, 0.66, 1.0],
            ),
          ),
        ),
      ),
    ),
  );
}
