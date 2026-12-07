import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/build_failure.dart';

class _Throws extends StatelessWidget {
  const _Throws();

  @override
  Widget build(BuildContext context) => throw StateError('the card broke');
}

void main() {
  late ErrorWidgetBuilder previous;
  setUp(() {
    previous = ErrorWidget.builder;
    ErrorWidget.builder = BuildFailure.builder;
  });
  tearDown(() => ErrorWidget.builder = previous);

  testWidgets('a widget that throws shows its error', (tester) async {
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: _Throws()),
    );
    expect(tester.takeException(), isStateError);
    final box = tester.widget<ErrorWidget>(find.byType(ErrorWidget));
    expect(box.message, contains('the card broke'));
  });

  testWidgets('under a scope it shows the note and runs the tap', (
    tester,
  ) async {
    var closed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: BuildFailureScope(
          note: 'This could not be shown. Tap to close.',
          onTap: () => closed++,
          child: const _Throws(),
        ),
      ),
    );
    expect(tester.takeException(), isStateError);
    expect(find.text('This could not be shown. Tap to close.'), findsOneWidget);
    expect(find.textContaining('the card broke'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    expect(closed, 1);
  });
}
