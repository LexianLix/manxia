import 'package:flutter/material.dart';
import 'localized_text.dart';
import 'manxia_motion_kit.dart';
import 'materials.dart';
import 'room_motion.dart';

/// Content stays quiet and solid; glass belongs to the floating control layer.
class RoomPageHeading extends StatelessWidget {
  const RoomPageHeading({
    super.key,
    required this.title,
    this.actions = const [],
  });
  final String title;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: LocalizedText(
            title,
            style: Theme.of(context).textTheme.headlineLarge,
          ),
        ),
        if (actions.isNotEmpty)
          MilkGlass(
            radius: 24,
            role: GlassRole.control,
            high: false,
            child: Row(mainAxisSize: MainAxisSize.min, children: actions),
          ),
      ],
    ),
  );
}

class RoomGroupedSection extends StatelessWidget {
  const RoomGroupedSection({
    super.key,
    required this.children,
    this.dividerIndent = 62,
  });
  final List<Widget> children;
  final double dividerIndent;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xff181A20) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: scheme.onSurface.withValues(alpha: dark ? .08 : .06),
          width: .7,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .20 : .035),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  thickness: .5,
                  indent: dividerIndent,
                  endIndent: 16,
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class RoomGlassBar extends StatelessWidget implements PreferredSizeWidget {
  const RoomGlassBar({
    super.key,
    required this.title,
    this.actions,
    this.large = false,
    this.automaticallyImplyLeading = true,
  });
  final String title;
  final List<Widget>? actions;
  final bool large, automaticallyImplyLeading;
  @override
  Size get preferredSize => Size.fromHeight(large ? 72 : 54);
  @override
  Widget build(BuildContext context) => AppBar(
    automaticallyImplyLeading: automaticallyImplyLeading,
    centerTitle: false,
    toolbarHeight: preferredSize.height,
    titleSpacing: large ? 22 : null,
    title: LocalizedText(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: large ? Theme.of(context).textTheme.headlineMedium : null,
    ),
    actions: actions,
    flexibleSpace: large
        ? null
        : const MilkGlass(
            radius: 0,
            role: GlassRole.chrome,
            child: SizedBox.expand(),
          ),
  );
}

class RoomTabs<T extends Object> extends StatelessWidget {
  const RoomTabs({
    super.key,
    required this.value,
    required this.labels,
    required this.onChanged,
    this.expand = false,
  });
  final T value;
  final Map<T, String> labels;
  final ValueChanged<T> onChanged;
  final bool expand;
  @override
  Widget build(BuildContext context) => ManxiaLensTabs<T>(
    key: MediaQuery.disableAnimationsOf(context) ? ValueKey(value) : null,
    value: value,
    labels: labels,
    onChanged: onChanged,
    expand: expand,
  );
}

/// A keyboard-accessible cover card whose feedback is confined to its visual
/// contents. The hit region and cover flight geometry stay full sized at rest.
class RoomCoverPanel extends StatefulWidget {
  const RoomCoverPanel({
    super.key,
    required this.onTap,
    this.onLongPress,
    required this.child,
    this.background,
  });

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;
  final Widget? background;

  @override
  State<RoomCoverPanel> createState() => _RoomCoverPanelState();
}

class _RoomCoverPanelState extends State<RoomCoverPanel> {
  bool pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final contrast = MediaQuery.highContrastOf(context);
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: const BorderRadius.all(Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [
                    Color.alphaBlend(
                      scheme.primary.withValues(alpha: .13),
                      scheme.surface,
                    ),
                    scheme.surfaceContainerLowest,
                  ],
                ),
              ),
              child: contrast ? null : widget.background,
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              onHighlightChanged: (value) => setState(() => pressed = value),
              child: AnimatedScale(
                scale: pressed && !MediaQuery.disableAnimationsOf(context)
                    ? .98
                    : 1,
                duration: RoomMotion.duration(context, RoomMotion.press),
                curve: RoomMotion.ease,
                child: widget.child,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
