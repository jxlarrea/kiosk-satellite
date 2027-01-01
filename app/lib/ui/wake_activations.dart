import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/locale_dates.dart';
import '../l10n/messages.dart';
import '../managers/wake_word/wake_diagnostics.dart';
import '../managers/wake_word/wake_submission.dart';
import 'kit.dart';
import 'toast.dart';
import 'wake_audio_player.dart';

/// The activations and near misses wake word diagnostics saved, as two
/// groups, newest first, the stop word's among them marked as such, each row
/// with its scores, the clip's levels, a button that plays the clip on the
/// kiosk and one that submits a KS-Wake clip to improve its wake words. One
/// player for both, so two clips never play over each other. Sits under the switch on the Wake word
/// diagnostics page; the remote admin draws the same groups from
/// getWakeWordActivations.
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

  /// The recordings on their way out, for their rows' spinners.
  final _sending = <String>{};

  Future<void> _submit(WakeActivation a) async {
    final wakeWord = widget.container.wakeWord;
    final accepted =
        wakeWord.submissionTermsAccepted ||
        await showDialog<bool>(
              context: context,
              builder: (_) => const WakeSubmissionTermsDialog(),
            ) ==
            true;
    if (!accepted || !mounted) return;
    setState(() => _sending.add(a.id));
    final failure = await wakeWord.submitRecording(a.id, acceptTerms: true);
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
    listenable: Listenable.merge([_diagnostics, _player]),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if ([
          ..._diagnostics.activations,
          ..._diagnostics.nearMisses,
        ].any((a) => a.canSubmit))
          HintRow(
            voiceText(
              context,
              'Submit false activations and missed wake words to help improve '
              'KS-Wake.',
            ),
            inset: false,
          ),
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
      disabledColor: a.submitted ? scheme.primary : null,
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

/// How submitted recordings are used, shown before the first one goes out.
/// Pops true when accepted. The remote admin shows the same text
/// (wake_activations.js). Raise [WakeSubmitter.termsVersion] when it
/// changes in a way people have to accept again.
class WakeSubmissionTermsDialog extends StatelessWidget {
  const WakeSubmissionTermsDialog({super.key});

  static const _sections = [
    (
      Icons.graphic_eq,
      'What is sent',
      'The 3 second recording with everything the microphone heard, '
          'including voices. The wake word, its scores, the microphone '
          'settings, the device model, the app version and your language '
          'are sent with it.',
    ),
    (
      Icons.shield_outlined,
      'Anonymous',
      "Your name, your kiosk's name, your accounts and your IP address are "
          'not stored. The IP address is only used to look up your country '
          'and region, which help with accents. A random ID that is only '
          'used for submissions shows which recordings came from the same '
          'kiosk.',
    ),
    (
      Icons.auto_awesome_outlined,
      'How it is used',
      'Recordings are used to improve wake words. They help validate the '
          'models. Some are also used to train improved versions of existing '
          'models.',
    ),
    (
      Icons.copyright,
      'Ownership',
      'All wake word models remain the property of the author of Kiosk '
          'Satellite, including models improved with your recordings.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.4,
    );
    return AlertDialog(
      title: Text(voiceText(context, 'Help improve KS-Wake')),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Text(
                voiceText(
                  context,
                  'Your recording goes to the author of Kiosk Satellite. '
                  'Please read how it is used before you submit your first '
                  'one.',
                ),
                style: muted,
              ),
              for (final (icon, title, text) in _sections)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 14,
                  children: [
                    Icon(icon, size: 22, color: theme.colorScheme.primary),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            voiceText(context, title),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(voiceText(context, text), style: muted),
                        ],
                      ),
                    ),
                  ],
                ),
              Text(
                voiceText(
                  context,
                  'Listen to each recording first. Only submit it if everyone '
                  'you can hear agrees.',
                ),
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n(context).commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(voiceText(context, 'Accept and submit')),
        ),
      ],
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
