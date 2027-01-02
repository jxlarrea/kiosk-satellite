import 'package:flutter/material.dart';

import '../core/locale_dates.dart';
import '../l10n/messages.dart';
import '../managers/wake_word/pcm16.dart';
import '../managers/wake_word/wake_diagnostics.dart';
import '../managers/wake_word/wake_word_manager.dart';
import 'kit.dart';
import 'theme.dart';
import 'wake_audio_player.dart';

/// The program's own colors, the same in both themes. The remote admin
/// carries them in app.css (.ks-program).
const _ground = Color(0xFF1D3B3E);
const _body = Color(0xFFC9DCDD);

/// The KS-Wake Improvement Program at the top of the Wake word diagnostics
/// page: what it is and Join, or how to take part and Leave. Joining shows
/// the submit buttons of the recordings below. The remote admin draws the
/// same banner (wake_program.js).
class WakeProgramBanner extends StatefulWidget {
  const WakeProgramBanner({
    super.key,
    required this.wakeWord,
    required this.diagnosticsOn,
  });

  final WakeWordManager wakeWord;

  /// With diagnostics off there is nothing to submit yet and the banner
  /// says so.
  final bool diagnosticsOn;

  @override
  State<WakeProgramBanner> createState() => _WakeProgramBannerState();
}

class _WakeProgramBannerState extends State<WakeProgramBanner>
    with SingleTickerProviderStateMixin {
  /// The bars rise once when someone joins.
  late final _rise = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
    value: 1,
  );
  late bool _joined = widget.wakeWord.inProgram.value;

  @override
  void initState() {
    super.initState();
    widget.wakeWord.inProgram.addListener(_changed);
  }

  @override
  void dispose() {
    widget.wakeWord.inProgram.removeListener(_changed);
    _rise.dispose();
    super.dispose();
  }

  void _changed() {
    final joined = widget.wakeWord.inProgram.value;
    if (joined == _joined) return;
    setState(() => _joined = joined);
    if (joined && !MediaQuery.disableAnimationsOf(context)) {
      _rise.forward(from: 0);
    }
  }

  Future<void> _join() async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (_) => const WakeProgramTermsDialog(),
    );
    if (accepted == true) await widget.wakeWord.setInProgram(true);
  }

  @override
  Widget build(BuildContext context) {
    final tight = tightPane(context);
    final phone = MediaQuery.sizeOf(context).width < 720;
    final body = TextStyle(
      fontFamily: Ks.displayFont,
      fontSize: tight ? 14 : 14.5,
      height: 1.5,
      color: _body,
    );
    final art = _ProgramArt(rise: _rise, small: tight);
    final actions = Wrap(
      spacing: 14,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_joined) ...[
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0x61FFFFFF)),
            ),
            onPressed: () => widget.wakeWord.setInProgram(false),
            child: Text(voiceText(context, 'Leave')),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              const Icon(
                Icons.check_circle_outline,
                size: 20,
                color: Color(0xFF7FD695),
              ),
              Flexible(
                child: Text(
                  voiceText(context, 'Joined'),
                  style: const TextStyle(
                    fontFamily: Ks.displayFont,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ] else
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: _ground,
            ),
            onPressed: _join,
            child: Text(voiceText(context, 'Join')),
          ),
      ],
    );
    final copy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: _title(context, tight ? 20 : 25)),
        const SizedBox(height: 8),
        if (!_joined)
          Text(
            voiceText(
              context,
              'Help improve KS-Wake by submitting recordings of false '
              'positives and near misses. Submissions are anonymous and only '
              'the wake word recordings you manually choose are sent. '
              'Available for KS-Wake wake words only.',
            ),
            style: body,
          )
        else if (!widget.diagnosticsOn)
          Text(
            voiceText(
              context,
              'Thank you for taking part. Turn on wake word diagnostics below '
              'to record activations and near misses. You can then submit '
              'them from this page.',
            ),
            style: body,
          )
        else ...[
          _howTo(context, body),
          const SizedBox(height: 14),
          Flex(
            direction: phone ? Axis.vertical : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: phone ? 12 : 24,
            children: [
              for (final (title, text) in const [
                (
                  'False positives',
                  'The kiosk activated but nobody said the wake word.',
                ),
                (
                  'Near misses',
                  'Someone said the wake word but the kiosk did not activate.',
                ),
              ])
                if (phone)
                  _kind(context, title, text)
                else
                  Expanded(child: _kind(context, title, text)),
            ],
          ),
        ],
        SizedBox(height: tight ? 16 : 20),
        if (tight)
          Row(
            spacing: 12,
            children: [
              Expanded(child: actions),
              art,
            ],
          )
        else
          actions,
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: Ks.cardGap),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _ground,
        borderRadius: BorderRadius.circular(Ks.radiusCard),
      ),
      child: tight
          ? Padding(padding: const EdgeInsets.all(20), child: copy)
          : Stack(
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    28,
                    28,
                    _ProgramArt.wide.width - _bleed + 20,
                    28,
                  ),
                  child: SizedBox(width: double.infinity, child: copy),
                ),
                Positioned(
                  top: 0,
                  right: -_bleed,
                  bottom: 0,
                  child: Center(child: art),
                ),
              ],
            ),
    );
  }

  /// How far the last bar runs out of the banner.
  static const _bleed = 10.0;

  /// KS-Wake in bold, wherever a language puts it in the name.
  Widget _title(BuildContext context, double size) {
    const brand = 'KS-Wake';
    final name = voiceText(context, 'KS-Wake Improvement Program');
    final at = name.indexOf(brand);
    return Text.rich(
      TextSpan(
        children: at < 0
            ? [TextSpan(text: name)]
            : [
                TextSpan(text: name.substring(0, at)),
                const TextSpan(
                  // Word joiners: a line never breaks at its hyphen.
                  text: 'KS\u2060-\u2060Wake',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: name.substring(at + brand.length)),
              ],
      ),
      style: TextStyle(
        fontFamily: Ks.displayFont,
        fontSize: size,
        height: 1.25,
        color: Colors.white,
      ),
    );
  }

  /// The sentence with the submit button's own icon in it.
  Widget _howTo(BuildContext context, TextStyle style) {
    const mark = '\uFFFC';
    final parts = l10n(context).voiceProgramHowTo(mark).split(mark);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: parts.first),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: 28,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: const BoxDecoration(
                color: Color(0x24FFFFFF),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.cloud_upload_outlined,
                size: 18,
                color: Colors.white,
                semanticLabel: voiceText(context, 'Submit to improve KS-Wake'),
              ),
            ),
          ),
          TextSpan(text: parts.skip(1).join()),
        ],
      ),
      style: style,
    );
  }

  Widget _kind(BuildContext context, String title, String text) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '${voiceText(context, title)}\n',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        TextSpan(text: voiceText(context, text)),
      ],
    ),
    style: const TextStyle(
      fontFamily: Ks.displayFont,
      fontSize: 13.5,
      height: 1.45,
      color: _body,
    ),
  );
}

/// The four bars of the Kiosk Satellite mark (branding/mark.svg), at its
/// proportions, as a wake word standing out of quiet room noise.
class _ProgramArt extends StatelessWidget {
  const _ProgramArt({required this.rise, required this.small});

  final Animation<double> rise;
  final bool small;

  static const wide = Size(8 * 29 + 29 * _width, 29 * _tall);
  static const _small = Size(6 * 15 + 15 * _width, 15 * _tall);

  /// The mark's bar width and its tallest bar, in units of their spacing.
  static const _width = 81.5 / 119.5;
  static const _tall = 404 / 119.5;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: small ? _small : wide,
        painter: _ArtPainter(rise, small),
      ),
    ),
  );
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.rise, this.small) : super(repaint: rise);

  final Animation<double> rise;
  final bool small;

  static const _quiet = Color(0xFF3A5B5E);
  static const _word = [
    (81.5, _quiet),
    (150.0, _quiet),
    (252.0, Color(0xFF18BCF2)),
    (209.0, Color(0xFFF2B705)),
    (404.0, Color(0xFF3FBF5F)),
    (214.0, Color(0xFFE8604C)),
  ];
  static const _wideBars = [
    ..._word,
    (135.0, _quiet),
    (175.0, _quiet),
    (81.5, _quiet),
  ];
  static const _smallBars = [..._word, (110.0, _quiet)];

  @override
  void paint(Canvas canvas, Size size) {
    final bars = small ? _smallBars : _wideBars;
    final pitch = small ? 15.0 : 29.0;
    final width = pitch * _ProgramArt._width;
    final paint = Paint();
    for (final (i, (height, color)) in bars.indexed) {
      // Each bar starts a little after the one before it.
      final t = ((rise.value * 850 - i * 30) / 600).clamp(0.0, 1.0);
      final tall =
          (height / 119.5 * pitch) *
          (.25 + .75 * Curves.easeOutBack.transform(t));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * pitch,
            (size.height - tall) / 2,
            width,
            tall < width ? width : tall,
          ),
          Radius.circular(width / 2),
        ),
        paint..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ArtPainter old) => old.small != small || old.rise != rise;
}

/// One point of a program dialog: an icon, a name and what it means.
class _Point extends StatelessWidget {
  const _Point({
    required this.icon,
    required this.title,
    required this.text,
    this.color,
  });

  final IconData icon;
  final String title;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 14,
      children: [
        Icon(icon, size: 22, color: color ?? theme.colorScheme.secondary),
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
              Text(voiceText(context, text), style: _muted(theme)),
            ],
          ),
        ),
      ],
    );
  }
}

TextStyle? _muted(ThemeData theme) => theme.textTheme.bodyMedium?.copyWith(
  color: theme.colorScheme.onSurfaceVariant,
  height: 1.4,
);

/// A program dialog: title and buttons stay put, the body scrolls.
class _ProgramDialog extends StatelessWidget {
  const _ProgramDialog({
    required this.title,
    required this.confirm,
    required this.children,
  });

  final String title;
  final String confirm;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    title: Text(voiceText(context, title)),
    content: SizedBox(
      width: 512,
      child: EdgeFade(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: children,
          ),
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
        child: Text(voiceText(context, confirm)),
      ),
    ],
  );
}

/// How submitted recordings are used, shown by Join. Pops true when
/// accepted. The remote admin shows the same text (wake_program.js). Raise
/// [WakeSubmitter.termsVersion] when it changes in a way people have to
/// accept again.
class WakeProgramTermsDialog extends StatelessWidget {
  const WakeProgramTermsDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _ProgramDialog(
      title: 'Join the KS-Wake Improvement Program',
      confirm: 'Accept and join',
      children: [
        Text(
          voiceText(
            context,
            'Recordings you submit go to the author of Kiosk Satellite. '
            'Please read how they are used before you join.',
          ),
          style: _muted(theme),
        ),
        const _Point(
          icon: Icons.graphic_eq,
          title: 'What is sent',
          text:
              'Only the recordings you submit. Each one is 3 seconds long and '
              'has everything the microphone heard, including voices. The '
              'wake word, its scores, the microphone settings, the device '
              'model, the app version and your language are sent with it.',
        ),
        const _Point(
          icon: Icons.shield_outlined,
          title: 'Anonymous',
          text:
              "Your name, your kiosk's name, your accounts and your IP "
              'address are not stored. The IP address is only used to look '
              'up your country and region, which help with accents. A random '
              'ID that is only used for submissions shows which recordings '
              'came from the same kiosk.',
        ),
        const _Point(
          icon: Icons.auto_awesome_outlined,
          title: 'How it is used',
          text:
              'Recordings are used to improve wake words. They help validate '
              'the models. Some are also used to train improved versions of '
              'existing models.',
        ),
        const _Point(
          icon: Icons.copyright,
          title: 'Ownership',
          text:
              'All wake word models remain the property of the author of '
              'Kiosk Satellite, including models improved with your '
              'recordings.',
        ),
        Text(
          voiceText(
            context,
            'Joining turns on wake word diagnostics. You can leave at any '
            'time. Recordings you already submitted are kept.',
          ),
          style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
        ),
      ],
    );
  }
}

/// What to submit and what not, with the recording itself to listen to.
/// Shown before each submission. Pops true to send it.
class WakeSubmitDialog extends StatelessWidget {
  const WakeSubmitDialog({
    super.key,
    required this.activation,
    required this.player,
    required this.onPlay,
    required this.levels,
  });

  final WakeActivation activation;
  final WakeAudioPlayer player;
  final VoidCallback onPlay;

  /// How loud the clip is along its length ([pcm16Outline]).
  final Future<List<double>> levels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final success = theme.brightness == Brightness.dark
        ? ksSage
        : ksSageOnLight;
    final a = activation;
    final name = a.wakeWord.isEmpty ? a.engine : a.wakeWord;
    return _ProgramDialog(
      title: 'Submit this recording?',
      confirm: 'Submit',
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            spacing: 14,
            children: [
              ListenableBuilder(
                listenable: player,
                builder: (context, _) {
                  final playing = player.playing == a.id;
                  return IconButton.filledTonal(
                    tooltip: voiceText(context, playing ? 'Stop' : 'Play'),
                    onPressed: onPlay,
                    icon: Icon(
                      playing ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    ),
                  );
                },
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      name,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${voiceText(context, a.nearMiss ? 'Near miss' : 'Activation')}'
                      ' · ${shortDateTime(a.at)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 13,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (MediaQuery.sizeOf(context).width >= 560)
                FutureBuilder(
                  future: levels,
                  builder: (context, snapshot) => CustomPaint(
                    size: const Size(124, 32),
                    painter: _ClipPainter(
                      levels: snapshot.data ?? const [],
                      word: a.wordInClip,
                      quiet: scheme.outline,
                      loud: scheme.secondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _Point(
          icon: Icons.check_circle_outline,
          color: success,
          title: 'Submit false positives',
          text: 'The kiosk activated but nobody said the wake word.',
        ),
        _Point(
          icon: Icons.check_circle_outline,
          color: success,
          title: 'Submit near misses too',
          text:
              'Someone said the wake word but the kiosk did not activate. '
              'These help just as much.',
        ),
        _Point(
          icon: Icons.highlight_off,
          color: scheme.error,
          title: 'Do not submit correct detections',
          text:
              'Someone said the wake word and the kiosk activated as it '
              'should.',
        ),
        Text(
          voiceText(
            context,
            'Listen to the recording first. Only submit it if everyone you '
            'can hear agrees.',
          ),
          style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
        ),
      ],
    );
  }
}

/// The clip as bars, the ones where KS-Wake placed the word in color.
class _ClipPainter extends CustomPainter {
  _ClipPainter({
    required this.levels,
    required this.word,
    required this.quiet,
    required this.loud,
  });

  final List<double> levels;

  /// Where the word is, as parts of the clip's length.
  final (double, double)? word;
  final Color quiet;
  final Color loud;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final (i, level) in levels.indexed) {
      final tall = 4 + (size.height - 4) * level;
      final at = (i + .5) / levels.length;
      final inWord = word != null && at >= word!.$1 && at <= word!.$2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * 8, (size.height - tall) / 2, 4, tall),
          const Radius.circular(2),
        ),
        paint..color = inWord ? loud : quiet,
      );
    }
  }

  @override
  bool shouldRepaint(_ClipPainter old) =>
      old.levels != levels || old.quiet != quiet || old.loud != loud;
}
