import 'dart:async';

import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/locale_dates.dart';
import '../l10n/messages.dart';
import '../managers/wake_word/pcm16.dart';
import '../managers/wake_word/wake_diagnostics.dart';
import '../managers/wake_word/wake_submission.dart';
import 'kit.dart';
import 'theme.dart';
import 'toast.dart';
import 'wake_audio_player.dart';
import 'wake_program.dart';

/// The activations and near misses wake word diagnostics saved, as two
/// groups, newest first, the stop word's among them marked as such, each row
/// with its scores, the clip's levels, a button that plays the clip on the
/// kiosk and, in the KS-Wake Improvement Program, one that submits a KS-Wake
/// clip. One player for both, so two clips never play over each other. Sits
/// under the switch on the Wake word diagnostics page; the remote admin
/// draws the same groups from getWakeWordActivations.
class WakeDiagnosticsLists extends StatefulWidget {
  const WakeDiagnosticsLists({super.key, required this.container});

  final AppContainer container;

  @override
  State<WakeDiagnosticsLists> createState() => _WakeDiagnosticsListsState();
}

class _WakeDiagnosticsListsState extends State<WakeDiagnosticsLists> {
  late final WakeAudioPlayer _player = WakeAudioPlayer(widget.container);

  WakeWordDiagnostics get _diagnostics => widget.container.wakeWord.diagnostics;

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle(WakeActivation a) async {
    if (_player.playing == a.id) {
      await _player.stop();
      return;
    }
    final file = await _diagnostics.clip(a.id);
    final ok = file != null && await _player.play(a.id, file: file);
    if (!ok && mounted) {
      showToast(
        context,
        title: voiceText(context, 'Could not play the sound.'),
        kind: ToastKind.error,
      );
    }
  }

  Future<List<double>> _levels(WakeActivation a) async {
    final file = await _diagnostics.clip(a.id);
    return file == null ? const [] : pcm16Outline(await file.readAsBytes(), 16);
  }

  /// The recordings on their way out, for their rows' spinners.
  final _sending = <String>{};

  Future<void> _submit(WakeActivation a) async {
    final wakeWord = widget.container.wakeWord;
    final levels = _levels(a);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => WakeSubmitDialog(
        activation: a,
        player: _player,
        onPlay: () => _toggle(a),
        levels: levels,
      ),
    );
    if (!mounted) return;
    if (_player.playing == a.id) unawaited(_player.stop());
    if (confirmed != true) return;
    setState(() => _sending.add(a.id));
    final failure = await wakeWord.submitRecording(a.id);
    if (!mounted) return;
    setState(() => _sending.remove(a.id));
    final reason = switch (failure) {
      WakeSubmitFailure.offline =>
        'Check the internet connection and try again.',
      WakeSubmitFailure.busy =>
        'Too many recordings were submitted. Try again later.',
      WakeSubmitFailure.refused => 'The recording was not accepted.',
      _ => null,
    };
    showToast(
      context,
      title: voiceText(
        context,
        failure == null
            ? 'Recording submitted'
            : 'Could not submit the recording.',
      ),
      message: failure == null
          ? voiceText(context, 'Thank you for helping improve KS-Wake.')
          : reason == null
          ? null
          : voiceText(context, reason),
      kind: failure == null ? ToastKind.success : ToastKind.error,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _diagnostics,
      _player,
      widget.container.wakeWord.inProgram,
    ]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._group(
          context,
          'Activations',
          _diagnostics.activations,
          'No wake word activations recorded yet.',
        ),
        ..._group(
          context,
          'Near misses',
          _diagnostics.nearMisses,
          'No near misses recorded yet.',
        ),
      ],
    ),
  );

  List<Widget> _group(
    BuildContext context,
    String title,
    List<WakeActivation> entries,
    String empty,
  ) => [
    SectionHeading(voiceText(context, title)),
    SettingsCard(
      children: entries.isEmpty
          ? [HintRow(voiceText(context, empty))]
          : [for (final a in entries) _row(context, a)],
    ),
  ];

  Widget _submitButton(BuildContext context, WakeActivation a) {
    final scheme = Theme.of(context).colorScheme;
    final sending = _sending.contains(a.id);
    return IconButton(
      tooltip: voiceText(
        context,
        a.submitted
            ? 'Submitted'
            : a.canSubmit
            ? 'Submit to improve KS-Wake'
            : 'Only KS-Wake recordings can be submitted.',
      ),
      onPressed: a.submitted || !a.canSubmit || sending
          ? null
          : () => _submit(a),
      color: scheme.secondary,
      disabledColor: !a.submitted
          ? null
          : Theme.of(context).brightness == Brightness.dark
          ? ksSage
          : ksSageOnLight,
      icon: sending
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(
              a.submitted
                  ? Icons.cloud_done_outlined
                  : Icons.cloud_upload_outlined,
            ),
    );
  }

  Widget _row(BuildContext context, WakeActivation a) {
    final theme = Theme.of(context);
    final playing = _player.playing == a.id;
    final muted = theme.colorScheme.onSurfaceVariant;
    return SettingsRow(
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          IconButton.filledTonal(
            tooltip: voiceText(context, playing ? 'Stop' : 'Play'),
            onPressed: () => _toggle(a),
            icon: Icon(playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
          ),
          if (widget.container.wakeWord.inProgram.value)
            _submitButton(context, a),
        ],
      ),
      title: Text(a.wakeWord.isEmpty ? a.engine : a.wakeWord),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: a.stop
                  ? '${voiceText(context, 'Stop word')} · ${shortDateTime(a.at)}'
                  : shortDateTime(a.at),
            ),
            TextSpan(text: '\n${activationStats(context, a)}'),
            if (a.clipped > 0)
              TextSpan(
                text: '  ${voiceText(context, 'Clipped')}',
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (a.decoded != null)
              TextSpan(
                text: '\n${voiceText(context, 'Heard')} [${a.decoded}]',
                style: TextStyle(color: muted, fontFamily: 'monospace'),
              ),
          ],
        ),
      ),
      onTap: () => _toggle(a),
    );
  }
}

/// "Score 0.912 · Threshold 0.650 · Peak level -3.1 dBFS · Average level
/// -31.2 dBFS", leaving out what the engine did not report.
String activationStats(BuildContext context, WakeActivation a) {
  String db(double v) =>
      v.isFinite ? '${v.toStringAsFixed(1)} dBFS' : '-∞ dBFS';
  return [
    if (a.score != null)
      '${voiceText(context, 'Score')} ${a.score!.toStringAsFixed(3)}',
    if (a.threshold != null)
      '${voiceText(context, 'Threshold')} ${a.threshold!.toStringAsFixed(3)}',
    '${voiceText(context, 'Peak level')} ${db(a.peakDb)}',
    '${voiceText(context, 'Average level')} ${db(a.rmsDb)}',
  ].join(' · ');
}
