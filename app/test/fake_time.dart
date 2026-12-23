import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

/// A test whose timers run on made up time, so one that waits milliseconds
/// for a shortened timeout reads the same on a busy machine. [body] cannot
/// wait for real work, such as a file or a server.
void fakeTimeTest(String name, Future<void> Function() body) => test(name, () {
  fakeAsync((async) {
    (Object, StackTrace)? failed;
    var done = false;
    body()
        .onError<Object>((e, stack) => failed = (e, stack))
        .whenComplete(() => done = true);
    for (var ms = 0; !done && ms < 60000; ms++) {
      async.elapse(const Duration(milliseconds: 1));
    }
    if (failed case (final e, final stack)) Error.throwWithStackTrace(e, stack);
    expect(done, isTrue, reason: 'still waiting after a minute');
  });
});
