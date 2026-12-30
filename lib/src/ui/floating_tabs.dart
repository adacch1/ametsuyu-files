import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import 'ametsuyu_theme.dart';

/// A page that [FloatingTabs] and [SideTabs] can open.
class AppTab {
  const AppTab(this.label, this.icon, this.selectedIcon, this.hue,
      {this.count});

  final String label;
  final IconData icon, selectedIcon;
  final Hue hue;

  /// A number on the icon. The number 0 hides it.
  final ValueListenable<int>? count;

  /// The icon with its number, which stands out from a pill in the same [hue].
  Widget _image(BuildContext context, IconData icon, {required bool onPill}) {
    final count = this.count;
    if (count == null) return Icon(icon);
    final (fill, ink) = hue.pill(context);
    // A larger number would cover the next tab.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: ValueListenableBuilder(
        valueListenable: count,
        child: Icon(icon),
        builder: (_, count, image) => Badge.count(
          count: count,
          isLabelVisible: count > 0,
          offset: const Offset(9, -8),
          backgroundColor: onPill ? ink : fill,
          textColor: onPill ? fill : ink,
          child: image,
        ),
      ),
    );
  }
}

/// Whether a phone lies on its side. Its page is too low for a bar at the foot.
bool liesDown(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.height < 480 && size.width > size.height;
}

/// A capsule that floats over the end of a page, which fades out behind it.
///
/// Use it as the bottom bar of a [Scaffold] with an extended body, so that the
/// page knows how much of its end is covered.
class FloatingBar extends StatelessWidget {
  const FloatingBar({super.key, this.header, this.child});

  /// The room that the capsule takes, without the insets of the system.
  static const room = _height + _gap;
  static const _height = 64.0;
  static const _gap = 12.0;

  /// Text over the capsule. The page is gone where the text starts.
  final Widget? header;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final sides = MediaQuery.paddingOf(context);
    final header = this.header;
    final child = this.child;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _Fade(Theme.of(context).colorScheme.surface,
            header == null ? _height : _fade),
        child: Padding(
          padding: EdgeInsets.fromLTRB(24 + sides.left, 0, 24 + sides.right,
              MediaQuery.viewPaddingOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (header != null)
              Padding(
                  padding: const EdgeInsets.only(top: _fade, bottom: _gap),
                  child: header),
            if (child != null)
              Container(
                height: _height,
                margin: const EdgeInsets.only(bottom: _gap),
                constraints: const BoxConstraints(maxWidth: 480),
                child: Material(
                  color: barColors(context).$1,
                  shape: const StadiumBorder(),
                  elevation: 6,
                  child: child,
                ),
              ),
          ]),
        ),
      ),
    );
  }

  static const _fade = 24.0;
}

class _Fade extends CustomPainter {
  const _Fade(this.page, this.length);

  final Color page;
  final double length;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.Gradient.linear(
            Offset.zero, Offset(0, length), [page.withValues(alpha: 0), page]));

  @override
  bool shouldRepaint(_Fade old) => old.page != page || old.length != length;
}

/// The tabs of the app in a [FloatingBar]. A pill in the color of the page
/// marks the selected tab, and only this tab shows its name.
///
/// The front end of the pill runs ahead of its rear end, so the pill stretches
/// like a liquid on its way.
class FloatingTabs extends StatefulWidget {
  const FloatingTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<AppTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  State<FloatingTabs> createState() => _FloatingTabsState();
}

class _FloatingTabsState extends State<FloatingTabs>
    with SingleTickerProviderStateMixin {
  // A tab is one unit wide. The selected one is wider, because it shows its
  // name.
  static const _wide = 2.4;
  static const _inset = 9.0;

  /// Counts the seconds since the last tap.
  late final _clock = AnimationController.unbounded(vsync: this);

  /// The two ends of the pill in units, and how far each tab is open.
  late List<SpringSimulation> _parts = [
    for (final value in _goal) _spring(value, value)
  ];

  List<double> get _goal => [
        widget.selected.toDouble(),
        widget.selected + _wide,
        for (var i = 0; i < widget.tabs.length; i++)
          i == widget.selected ? 1 : 0,
      ];

  static SpringSimulation _spring(double from, double to,
          {double speed = 0, double stiffness = 380}) =>
      SpringSimulation(
          SpringDescription.withDampingRatio(
              mass: 1, stiffness: stiffness, ratio: 0.8),
          from,
          to,
          speed,
          snapToEnd: true);

  @override
  void didUpdateWidget(FloatingTabs old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    final still = MediaQuery.disableAnimationsOf(context);
    final now = _clock.value;
    _parts = [
      for (final (i, to) in _goal.indexed)
        if (still)
          _spring(to, to)
        else
          _spring(_parts[i].x(now), to,
              speed: _parts[i].dx(now),
              stiffness: switch (i) {
                0 => to < _parts[i].x(now) ? 900 : 300,
                1 => to > _parts[i].x(now) ? 900 : 300,
                _ => 380,
              }),
    ];
    _clock.animateWith(_Clock(_parts));
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        role: ui.SemanticsRole.tabBar,
        container: true,
        explicitChildNodes: true,
        child: LayoutBuilder(
          builder: (context, size) => AnimatedBuilder(
            animation: _clock,
            builder: (context, _) => _tabs(size.maxWidth - 2 * _inset),
          ),
        ),
      );

  Widget _tabs(double width) {
    final now = _clock.value;
    final [left, right, ...open] = [for (final part in _parts) part.x(now)];
    final widths = [for (final part in open) 1 + (_wide - 1) * part];
    final unit = width / widths.reduce((a, b) => a + b);
    var edge = 0.0;
    final centers = [for (final width in widths) (edge += width) - width / 2];
    final (fill, ink) = widget.tabs[widget.selected].hue.pill(context);
    return Stack(children: [
      PositionedDirectional(
        top: _inset,
        bottom: _inset,
        start: _inset + left * unit,
        width: (right - left) * unit,
        child: AnimatedContainer(
          duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 150),
          decoration:
              ShapeDecoration(shape: const StadiumBorder(), color: fill),
        ),
      ),
      Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _inset),
          child: Row(children: [
            for (final (i, tab) in widget.tabs.indexed)
              _Tab(
                tab: tab,
                position: i,
                count: widget.tabs.length,
                selected: i == widget.selected,
                open: open[i].clamp(0, 1),
                // An icon turns dark while the pill is under it.
                ink: centers[i] > left && centers[i] < right ? ink : null,
                width: widths[i] * unit,
                room: _wide * unit - 2 * _inset,
                onTap: () => widget.onSelected(i),
              ),
          ]),
        ),
      ),
    ]);
  }
}

/// Runs until every part has arrived.
class _Clock extends Simulation {
  _Clock(this.parts);

  final List<Simulation> parts;

  @override
  double x(double time) => time;

  @override
  double dx(double time) => 1;

  @override
  bool isDone(double time) => parts.every((part) => part.isDone(time));
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.tab,
    required this.position,
    required this.count,
    required this.selected,
    required this.open,
    required this.ink,
    required this.width,
    required this.room,
    required this.onTap,
  });

  final AppTab tab;
  final int position, count;
  final bool selected;

  /// How much of the name shows, from 0 to 1.
  final double open;

  /// The color on the pill, or null while the pill is somewhere else.
  final Color? ink;

  /// The width of this tab, and the most that its icon and its name may take.
  final double width, room;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final light = barColors(context).$2;
    final color = ink ?? light;
    final place = MaterialLocalizations.of(context)
        .tabLabel(tabIndex: position + 1, tabCount: count);
    return SizedBox(
      width: width,
      height: FloatingBar._height,
      child: MergeSemantics(
        child: Semantics(
          role: ui.SemanticsRole.tab,
          selected: selected,
          button: true,
          label: '${tab.label}\n$place',
          child: Tooltip(
            message: tab.label,
            excludeFromSemantics: true,
            preferBelow: false,
            verticalOffset: 42,
            child: _TabInk(
              onTap: onTap,
              overlayColor:
                  WidgetStatePropertyAll(light.withValues(alpha: 0.12)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconTheme.merge(
                    data: IconThemeData(color: color, size: _iconSize),
                    child: tab._image(
                        context, selected ? tab.selectedIcon : tab.icon,
                        onPill: ink != null),
                  ),
                  if (open > 0) _name(context, color),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _name(BuildContext context, Color color) => ExcludeSemantics(
        child: ClipRect(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: open,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: room - _iconSize),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  // A count needs room between the icon and the name.
                  padding: EdgeInsetsDirectional.only(
                      start: tab.count == null ? 8 : 12),
                  child: Text(tab.label,
                      style: Theme.of(context)
                          .textTheme
                          .labelLarge!
                          .copyWith(color: color.withValues(alpha: open))),
                ),
              ),
            ),
          ),
        ),
      );

  static const _iconSize = 24.0;
}

/// Takes taps on the whole height of the bar, and lights up in the shape of the
/// pill. The pill itself answers the tap, so there is no ripple.
class _TabInk extends InkResponse {
  const _TabInk({super.onTap, super.overlayColor, super.child})
      : super(
            containedInkWell: true,
            highlightShape: BoxShape.rectangle,
            splashFactory: NoSplash.splashFactory,
            customBorder: const StadiumBorder());

  @override
  RectCallback? getRectCallback(RenderBox referenceBox) =>
      () => const EdgeInsets.symmetric(vertical: _FloatingTabsState._inset)
          .deflateRect(Offset.zero & referenceBox.size);
}

/// The tabs at the side of a phone that lies on its side.
class SideTabs extends StatelessWidget {
  const SideTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final List<AppTab> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final tint = tabs[selected].hue.of(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: NavigationRail(
        backgroundColor: Theme.of(context).colorScheme.surface,
        indicatorColor: tint.fill,
        selectedIconTheme: IconThemeData(color: tint.ink),
        labelType: NavigationRailLabelType.all,
        groupAlignment: 0,
        scrollable: true,
        selectedIndex: selected,
        onDestinationSelected: onSelected,
        destinations: [
          for (final tab in tabs)
            NavigationRailDestination(
              icon: tab._image(context, tab.icon, onPill: false),
              selectedIcon: tab._image(context, tab.selectedIcon, onPill: true),
              label: Text(tab.label),
            ),
        ],
      ),
    );
  }
}
