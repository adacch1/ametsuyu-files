import 'package:filebrowser_mobile/src/ui/ametsuyu_theme.dart';
import 'package:filebrowser_mobile/src/ui/floating_tabs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/l10n.dart';

void main() {
  final running = ValueNotifier(0);
  final tabs = [
    const AppTab('Files', Icons.folder_outlined, Icons.folder, Hue.sky),
    AppTab('Transfers', Icons.swap_vert, Icons.swap_vert, Hue.lantern,
        count: running),
    const AppTab('Links', Icons.link, Icons.link, Hue.hydrangea),
    const AppTab('Health', Icons.favorite_outline, Icons.favorite, Hue.leaf),
  ];

  Future<void> show(WidgetTester tester,
      {double width = 411,
      double text = 1,
      TextDirection direction = TextDirection.ltr}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 700);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    running.value = 0;
    var selected = 0;
    await tester.pumpWidget(l10nWrap(Directionality(
      textDirection: direction,
      child: StatefulBuilder(
        builder: (_, setState) => Scaffold(
          bottomNavigationBar: FloatingBar(
            child: FloatingTabs(
              tabs: tabs,
              selected: selected,
              onSelected: (tab) => setState(() => selected = tab),
            ),
          ),
        ),
      ),
    )));
  }

  Rect pill(WidgetTester tester) =>
      tester.getRect(find.byType(AnimatedContainer));
  Color icon(WidgetTester tester, String tab) =>
      IconTheme.of(tester.element(find.descendant(
              of: find.byTooltip(tab), matching: find.byType(Icon))))
          .color!;

  testWidgets('a screen reader gets the name and the state of every tab',
      (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester);
    await tester.tap(find.byTooltip('Links'));
    running.value = 3;
    await tester.pumpAndSettle();
    expect(find.text('Links'), findsOneWidget);
    expect(find.text('Files'), findsNothing);
    for (final (i, tab) in tabs.indexed) {
      expect(
          tester.getSemantics(find.byTooltip(tab.label)),
          isSemantics(
              label:
                  [tab.label, 'Tab ${i + 1} of 4', if (i == 1) '3'].join('\n'),
              isButton: true,
              hasSelectedState: true,
              isSelected: i == 2,
              hasTapAction: true));
    }
    handle.dispose();
  });

  for (final direction in TextDirection.values) {
    testWidgets('the front end of the pill runs ahead, ${direction.name}',
        (tester) async {
      await show(tester, direction: direction);
      final forward = direction == TextDirection.ltr;
      double front(Rect pill) => forward ? pill.right : -pill.left;
      double rear(Rect pill) => forward ? pill.left : -pill.right;
      final start = pill(tester);
      final light = icon(tester, 'Links');
      await tester.tap(find.byTooltip('Health'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final moving = pill(tester);
      expect(front(moving) - front(start),
          greaterThan(1.5 * (rear(moving) - rear(start))));
      // The pill covers the icons between both tabs on its way.
      expect(icon(tester, 'Transfers'), isNot(light));
      expect(icon(tester, 'Health'), light);
      await tester.pumpAndSettle();
      final end = pill(tester);
      expect(end.width, closeTo(start.width, 0.1));
      expect(rear(end), greaterThan(front(start)));
      expect(icon(tester, 'Transfers'), light);
      expect(icon(tester, 'Health'), isNot(light));
    });
  }

  testWidgets('a second tap turns the pill around on its way', (tester) async {
    await show(tester);
    final start = pill(tester);
    await tester.tap(find.byTooltip('Health'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(find.byTooltip('Files'));
    await tester.pumpAndSettle();
    expect(pill(tester).left, closeTo(start.left, 0.1));
    expect(pill(tester).right, closeTo(start.right, 0.1));
  });

  testWidgets('without animations, the pill jumps', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await show(tester);
    final start = pill(tester);
    await tester.tap(find.byTooltip('Health'));
    await tester.pump();
    final now = pill(tester);
    expect(now.left, greaterThan(start.right));
    await tester.pumpAndSettle();
    expect(pill(tester), now);
  });

  for (final (width, text) in [(320.0, 1.0), (320.0, 2.0), (411.0, 2.0)]) {
    testWidgets('names fit into the pill at $width dp and ${text}x text',
        (tester) async {
      await show(tester, width: width, text: text);
      for (final tab in tabs) {
        await tester.tap(find.byTooltip(tab.label));
        await tester.pumpAndSettle();
        final name = tester.getRect(find.text(tab.label));
        final ground = pill(tester);
        expect(ground.contains(name.topLeft), isTrue);
        expect(ground.contains(name.bottomRight), isTrue);
        final target = tester.getSize(find.byTooltip(tab.label));
        expect(target.height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
      }
    });
  }
}
