import 'package:flutter/foundation.dart';

import '../voice_timers/voice_timer_manager.dart';

/// The kiosk's timers as a native dashboard's Timers card sees them: the
/// ones running or paused, the ones that finished, and the controls the
/// Timers view has. The container gives it the voice timers', this
/// kiosk's own and the ones other kiosks share.
abstract class DashboardTimers {
  /// The timers running or paused.
  ValueListenable<List<VoiceTimer>> get running;

  /// The timers that finished and ring until dismissed.
  ValueListenable<List<VoiceTimer>> get finished;

  /// Enable timers: off, the kiosk has no timers.
  bool get enabled;

  /// Whether a timer can be started from this kiosk's screen.
  bool get canStart;

  /// Whether [timer]'s time left can be changed.
  bool canEdit(VoiceTimer timer);

  /// Starts a timer of [seconds]. Answers the error, or null.
  Future<String?> start(int seconds);

  /// pause, resume, cancel or dismiss.
  void control(String id, String action);

  void setRemaining(String id, int seconds);

  /// Opens the full screen Timers view, as the kiosk menu does.
  Future<void> openView();
}
