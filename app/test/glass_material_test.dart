import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/native_dashboard/glass_material.dart';

/// Lets the shaders load and the pictures be taken, which happens outside
/// the test's own clock.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump();
  }
}

Widget body() => GlassBody(
  radius: BorderRadius.circular(20),
  tint: const Color(0x6B1C1C1E),
  fallback: const BoxDecoration(color: Color(0xFF123456)),
  child: const SizedBox(width: 200, height: 120),
);

bool fallbackShown(WidgetTester tester) => tester
    .widgetList<DecoratedBox>(find.byType(DecoratedBox))
    .any(
      (box) => box.decoration == const BoxDecoration(color: Color(0xFF123456)),
    );

void main() {
  testWidgets('a glass body with no scene above it is its fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: body()),
      ),
    );
    await settle(tester);
    expect(fallbackShown(tester), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scene takes a sharp and a blurred picture of its source', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    GlassPlate? plate;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassScene(
          enabled: true,
          child: Builder(
            builder: (context) {
              plate = GlassScene.maybeOf(context);
              return Stack(
                fit: StackFit.expand,
                children: [
                  const GlassSource(
                    child: ColoredBox(color: Color(0xFF204060)),
                  ),
                  Center(child: body()),
                ],
              );
            },
          ),
        ),
      ),
    );
    await settle(tester);
    // One pixel a point for the sharp one, an eighth of that each way for
    // the blurred one.
    expect(plate!.sharp!.width, 800);
    expect(plate!.sharp!.height, 480);
    expect(plate!.soft!.width, 100);
    expect(plate!.soft!.height, 60);
    // The body draws glass now, not its fallback.
    expect(fallbackShown(tester), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scene that is off takes no pictures', (tester) async {
    GlassPlate? plate;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassScene(
          enabled: false,
          child: Builder(
            builder: (context) {
              plate = GlassScene.maybeOf(context);
              return Stack(
                children: [
                  const GlassSource(
                    child: ColoredBox(color: Color(0xFF204060)),
                  ),
                  body(),
                ],
              );
            },
          ),
        ),
      ),
    );
    await settle(tester);
    expect(plate, isNull);
    expect(fallbackShown(tester), isTrue);
  });

  testWidgets('glass over what is on screen looks through one picture of it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dialog = ValueNotifier(false);
    addTearDown(dialog.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const GlassStillSource(child: ColoredBox(color: Color(0xFF204060))),
            ValueListenableBuilder(
              valueListenable: dialog,
              builder: (context, open, _) => open
                  ? GlassStill(child: Center(child: body()))
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
    await settle(tester);
    // Nothing is drawn in glass until something comes up over the source.
    expect(find.byType(GlassBody), findsNothing);
    dialog.value = true;
    await settle(tester);
    expect(find.byType(GlassBody), findsOneWidget);
    expect(fallbackShown(tester), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only the panes in or entering the picture draw as the view '
      'scrolls', (tester) async {
    tester.view.physicalSize = const Size(800, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GlassScene(
          enabled: true,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const GlassSource(child: ColoredBox(color: Color(0xFF204060))),
              SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    // Six cards of 300, so two of them are on screen.
                    for (var i = 0; i < 6; i++)
                      SizedBox(
                        height: 300,
                        child: GlassBody(
                          radius: BorderRadius.circular(20),
                          tint: const Color(0x6B1C1C1E),
                          fallback: const BoxDecoration(
                            color: Color(0xFF123456),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
    final panes = tester
        .renderObjectList(
          find.byWidgetPredicate((w) => '${w.runtimeType}' == '_GlassPane'),
        )
        .toList();
    expect(panes, hasLength(6));
    expect(panes.any((p) => p.debugNeedsPaint), isFalse);

    // A small scroll: the cards on screen draw at their new place. The
    // ones far below it are left alone.
    scroll.jumpTo(40);
    expect(panes[0].debugNeedsPaint, isTrue);
    expect(panes[1].debugNeedsPaint, isTrue);
    expect(panes[4].debugNeedsPaint, isFalse);
    expect(panes[5].debugNeedsPaint, isFalse);
    await tester.pump();

    // Down to the last cards: they come into the picture and draw. The
    // first one draws once more as it leaves.
    scroll.jumpTo(1300);
    expect(panes[5].debugNeedsPaint, isTrue);
    expect(panes[0].debugNeedsPaint, isTrue);
    await tester.pump();
    scroll.jumpTo(1320);
    expect(panes[5].debugNeedsPaint, isTrue);
    expect(panes[0].debugNeedsPaint, isFalse);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a picture under the glass has the rim at the card edges only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    // A card of 200 by 120 whose picture is 60 high, [top] from its top.
    Widget card(double top, {bool framed = true}) {
      final content = SizedBox(
        width: 200,
        height: 120,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: 60,
              child: const UnderGlass(painter: _Plain()),
            ),
          ],
        ),
      );
      return MediaQuery(
        data: const MediaQueryData(size: Size(300, 300)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: shot,
              child: framed
                  ? GlassFrame(
                      radius: BorderRadius.circular(20),
                      child: content,
                    )
                  : content,
            ),
          ),
        ),
      );
    }

    Future<Color Function(int x, int y)> drawn() async {
      final box =
          shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = (await tester.runAsync(() async {
        final image = await box.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data;
      }))!;
      return (x, y) {
        final at = (y * 200 + x) * 4;
        return Color.fromARGB(
          bytes.getUint8(at + 3),
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      };
    }

    // Lighter than the plain picture, as only the rim makes it.
    bool lit(Color c) => c.a == 1 && c.g > _Plain.color.g + .05;

    await tester.pumpWidget(card(0));
    await settle(tester);
    var at = await drawn();
    expect(lit(at(100, 0)), isTrue, reason: 'the card top');
    expect(lit(at(0, 40)), isTrue, reason: 'the left edge');
    expect(lit(at(199, 40)), isTrue, reason: 'the right edge');
    expect(at(100, 30), _Plain.color, reason: 'the middle is as drawn');
    expect(at(100, 59), _Plain.color, reason: 'the picture ends in the card');
    expect(at(0, 0).a, 0, reason: 'the corner is round');

    // Moved to the foot of the card, its edges move with it.
    await tester.pumpWidget(card(60));
    await settle(tester);
    at = await drawn();
    expect(at(100, 60), _Plain.color);
    expect(lit(at(100, 119)), isTrue);
    expect(at(199, 119).a, 0);

    // In no glass card it is only the picture.
    await tester.pumpWidget(card(0, framed: false));
    await settle(tester);
    at = await drawn();
    expect(at(100, 0), _Plain.color);
    expect(at(0, 0), _Plain.color);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a glass pane skips the top covered by a picture under glass', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    Widget card(double? pictureHeight) => MediaQuery(
      data: const MediaQueryData(size: Size(300, 300)),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: GlassScene(
          enabled: true,
          child: Stack(
            children: [
              const Positioned.fill(
                child: GlassSource(child: ColoredBox(color: Color(0xFFCC4422))),
              ),
              Center(
                child: RepaintBoundary(
                  key: shot,
                  child: SizedBox(
                    width: 200,
                    height: 120,
                    child: GlassBody(
                      radius: BorderRadius.circular(20),
                      tint: const Color(0x6B1C1C1E),
                      fallback: const BoxDecoration(color: Color(0xFF123456)),
                      child: GlassFrame(
                        radius: BorderRadius.circular(20),
                        child: Stack(
                          children: [
                            if (pictureHeight != null)
                              Positioned(
                                left: 0,
                                right: 0,
                                top: 0,
                                height: pictureHeight,
                                child: const UnderGlass(painter: _Plain()),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Future<Color Function(int x, int y)> drawn() async {
      final box =
          shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = (await tester.runAsync(() async {
        final image = await box.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data;
      }))!;
      return (x, y) {
        final at = (y * 200 + x) * 4;
        return Color.fromARGB(
          bytes.getUint8(at + 3),
          bytes.getUint8(at),
          bytes.getUint8(at + 1),
          bytes.getUint8(at + 2),
        );
      };
    }

    // Half covered: the picture shows above, the tinted glass below with no
    // transparent gap at the seam.
    await tester.pumpWidget(card(60));
    await settle(tester);
    var at = await drawn();
    expect(at(100, 30), _Plain.color);
    expect(at(100, 59).a, 1);
    expect(at(100, 60).a, 1);
    expect(at(100, 90).r > at(100, 90).b, isTrue);

    // Fully covered and then uncovered again: the glass returns in full.
    await tester.pumpWidget(card(120));
    await settle(tester);
    at = await drawn();
    expect(at(100, 90), _Plain.color);

    await tester.pumpWidget(card(null));
    await settle(tester);
    at = await drawn();
    expect(at(100, 30).r > at(100, 30).b, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('moving art under glass draws its liquid rim overlay cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    final tick = ValueNotifier<int>(0);
    addTearDown(tick.dispose);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(300, 300)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: shot,
              child: GlassFrame(
                radius: BorderRadius.circular(20),
                child: SizedBox(
                  width: 200,
                  height: 120,
                  child: UnderGlass(
                    painter: const _Plain(),
                    moving: _MovingPlain(tick),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    tick.value = 1;
    await tester.pump();
    final box =
        shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = (await tester.runAsync(() async {
      final image = await box.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data;
    }))!;
    Color at(int x, int y) {
      final i = (y * 200 + x) * 4;
      return Color.fromARGB(
        bytes.getUint8(i + 3),
        bytes.getUint8(i),
        bytes.getUint8(i + 1),
        bytes.getUint8(i + 2),
      );
    }

    expect(at(100, 0).g, greaterThan(_Plain.color.g + .05));
    expect(at(100, 60), _Plain.color);
    expect(at(0, 0).a, 0);
    expect(glassMaterialBusy, isFalse);
    expect(tester.takeException(), isNull);
  });
}

class _Plain extends CustomPainter {
  const _Plain();

  static const color = Color(0xFF336699);

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = color);

  @override
  bool shouldRepaint(_Plain old) => false;
}

class _MovingPlain extends CustomPainter {
  const _MovingPlain(Listenable repaint) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, Paint()..color = _Plain.color);

  @override
  bool shouldRepaint(_MovingPlain old) => false;
}
