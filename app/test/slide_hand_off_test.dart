import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/screensaver_view.dart';

/// Stands in for a video on a platform view: every mount is a new native
/// surface and every unmount destroys one.
class _Slide extends StatefulWidget {
  const _Slide(this.name, this.events);

  final String name;
  final List<String> events;

  @override
  State<_Slide> createState() => _SlideState();
}

class _SlideState extends State<_Slide> {
  @override
  void initState() {
    super.initState();
    widget.events.add('mount ${widget.name}');
  }

  @override
  void dispose() {
    widget.events.add('unmount ${widget.name}');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

void main() {
  const transitions = ['fade', 'slide', 'zoom', 'kenburns'];

  Widget show(String name, String transition, List<String> events) {
    final key = ValueKey(name);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        transitionBuilder: (child, animation) =>
            slideHandOff(transition, key, child, animation),
        child: KeyedSubtree(key: key, child: _Slide(name, events)),
      ),
    );
  }

  for (final first in transitions) {
    for (final second in transitions) {
      testWidgets('a slide shown with $first leaves with $second without '
          'mounting again', (tester) async {
        final events = <String>[];
        await tester.pumpWidget(show('a', first, events));
        await tester.pumpAndSettle();
        await tester.pumpWidget(show('b', second, events));
        await tester.pump(const Duration(milliseconds: 250));
        expect(events, ['mount a', 'mount b']);
        await tester.pumpAndSettle();
        expect(events, ['mount a', 'mount b', 'unmount a']);
      });
    }
  }

  testWidgets('each transition moves the slides its own way', (tester) async {
    Future<(double, Offset, double)> outgoing(String transition) async {
      final events = <String>[];
      await tester.pumpWidget(show('a', 'fade', events));
      await tester.pumpAndSettle();
      await tester.pumpWidget(show('b', transition, events));
      await tester.pump(const Duration(milliseconds: 250));
      final slide = find.byWidgetPredicate(
        (w) => w is _Slide && w.name == 'a',
      );
      T around<T extends Widget>() => tester.widget<T>(
        find.ancestor(of: slide, matching: find.byType(T)).first,
      );
      final result = (
        around<FadeTransition>().opacity.value,
        around<SlideTransition>().position.value,
        around<ScaleTransition>().scale.value,
      );
      await tester.pumpWidget(const SizedBox());
      return result;
    }

    final (fadeOpacity, fadeOffset, fadeScale) = await outgoing('fade');
    expect(fadeOpacity, closeTo(0.5, 0.01));
    expect(fadeOffset, Offset.zero);
    expect(fadeScale, 1);

    final (slideOpacity, slideOffset, slideScale) = await outgoing('slide');
    expect(slideOpacity, 1);
    expect(slideOffset.dx, closeTo(-0.5, 0.01));
    expect(slideScale, 1);

    final (zoomOpacity, zoomOffset, zoomScale) = await outgoing('zoom');
    expect(zoomOpacity, closeTo(0.5, 0.01));
    expect(zoomOffset, Offset.zero);
    expect(zoomScale, closeTo(1.04, 0.001));
  });
}
