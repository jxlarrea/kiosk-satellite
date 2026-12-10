import 'package:flutter/material.dart';

/// What takes the place of a widget that threw while it was built, as
/// [ErrorWidget.builder]. Flutter's own box in a release build is a blank
/// gray that takes every tap and says nothing, so a screenshot of it tells
/// nobody what went wrong. This one carries the error's first line. Under
/// a [BuildFailureScope] it shows the scope's note over a dark scrim and
/// runs the scope's action on a tap, so a dialog that could not be drawn
/// still closes with one.
class BuildFailure extends StatelessWidget {
  const BuildFailure({super.key, required this.details});

  final FlutterErrorDetails details;

  /// For [ErrorWidget.builder].
  static Widget builder(FlutterErrorDetails details) =>
      BuildFailure(details: details);

  /// Told of each failure as its box is built, with where it stands and
  /// the error's first line: what drew a tree off screen to check it
  /// learns here that a part of it failed.
  static final watchers =
      <void Function(BuildContext context, String message)>{};

  String get _message {
    try {
      return details.exceptionAsString().split('\n').first;
    } catch (_) {
      return 'Error';
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = _message;
    for (final watcher in watchers.toList()) {
      watcher(context, message);
    }
    final scope = context.getInheritedWidgetOfExactType<BuildFailureScope>();
    final exception = details.exception;
    if (scope == null) {
      return ErrorWidget.withDetails(
        message: message,
        error: exception is FlutterError ? exception : null,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: scope.onTap,
      child: ColoredBox(
        color: const Color(0x8A000000),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF2B2D31),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        scope.note,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Gives a [BuildFailure] under it a [note] to show and an [onTap] to run,
/// such as closing the dialog that could not be drawn.
class BuildFailureScope extends InheritedWidget {
  const BuildFailureScope({
    super.key,
    required this.note,
    required this.onTap,
    required super.child,
  });

  final String note;
  final VoidCallback onTap;

  @override
  bool updateShouldNotify(BuildFailureScope oldWidget) => false;
}
