import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_media.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'group_members.dart';
import 'wood_material.dart';

/// Opens the volumes of the group the kiosk's player plays in, from the
/// Mini media player card: the group's with its mute, then one for each of
/// its speakers. It is a dialog in the skin of the dashboard under it, from
/// the bottom edge on a phone, and goes with that dashboard.
Future<void> showGroupSpeakers(
  BuildContext context,
  CardScope scope,
  DashboardMedia media,
) => showOverDashboard<void>(
  context,
  scope.manager,
  barrierColor: scope.theme.glass
      ? const Color(0x4D000000)
      : const Color(0x8A000000),
  (_) => _GroupSpeakers(card: scope, media: media),
);

class _GroupSpeakers extends StatefulWidget {
  const _GroupSpeakers({required this.card, required this.media});

  final CardScope card;
  final DashboardMedia media;

  @override
  State<_GroupSpeakers> createState() => _GroupSpeakersState();
}

class _GroupSpeakersState extends State<_GroupSpeakers> {
  DashboardMedia get _media => widget.media;

  List<GroupSpeaker>? _speakers;
  bool _failed = false;

  /// The next read of the speakers, and the end of the dialog once the
  /// player has left its group for good.
  Timer? _reread;
  Timer? _ended;
  (int?, bool, Object?)? _seen;

  /// Counts the reads, so an answer that a later one overtook is dropped.
  int _reads = 0;

  @override
  void initState() {
    super.initState();
    _seen = _state;
    _media.nowPlaying.addListener(_changed);
    unawaited(_read());
  }

  @override
  void dispose() {
    _media.nowPlaying.removeListener(_changed);
    _reread?.cancel();
    _ended?.cancel();
    super.dispose();
  }

  (int?, bool, Object?) get _state => (
    _media.volumeLevel,
    _media.muted,
    _media.nowPlaying.value?['groupOthers'],
  );

  void _changed() {
    if (!_media.grouped) {
      // A change of track can leave the group out for a moment.
      _ended ??= Timer(const Duration(seconds: 2), () {
        if (mounted) Navigator.of(context).maybePop();
      });
      return;
    }
    _ended?.cancel();
    _ended = null;
    final now = _state;
    if (now == _seen) return;
    _seen = now;
    setState(() {});
    // Moved from here or from another room: the speakers' own levels moved
    // with it.
    _readSoon();
  }

  void _readSoon() {
    _reread?.cancel();
    _reread = Timer(
      const Duration(milliseconds: 700),
      () => unawaited(_read()),
    );
  }

  Future<void> _read() async {
    final read = ++_reads;
    final speakers = await _media.readSpeakers().catchError((Object _) => null);
    if (!mounted || read != _reads) return;
    setState(() {
      _speakers = speakers ?? _speakers;
      _failed = _speakers == null;
    });
  }

  Future<void> _mute() async {
    await _media.toggleMute();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final manager = widget.card.manager;
    final size = MediaQuery.sizeOf(context);
    final screen = screenClassOf(size);
    final phone = screen == ScreenClass.phone;
    final m = DashboardMetrics.of(
      screen,
    ).withTextScale(manager.textScaleOf(manager.viewOnScreen));
    final t = DashboardTheme.of(context, id: widget.card.theme.id);
    final scope = CardScope(manager, t, m);
    // A dialog of the theme, as more info is.
    final panelColor = t.dialog ?? t.card;
    final round = t.sketch
        ? 6.0
        : t.wood
        ? 20.0
        : 28.0;
    final radius = phone
        ? BorderRadius.vertical(top: Radius.circular(round))
        : BorderRadius.circular(round);
    final pad = phone ? 18.0 : 24.0;
    final muted = _media.muted;
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (phone)
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                color: t.muted.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, phone ? 4 : 12, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  l.librarySpeakers,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
              ),
              IconButton(
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                color: t.muted,
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              pad,
              4,
              pad,
              22 + (phone ? MediaQuery.paddingOf(context).bottom : 0),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SpeakerRow(
                  key: const ValueKey('group-row'),
                  scope: scope,
                  name: l.libraryGroupAll,
                  icon: muted ? 'mdi:volume-off' : 'mdi:volume-high',
                  lit: muted,
                  filled: true,
                  stacked: phone,
                  onIcon: () => unawaited(_mute()),
                  iconLabel: muted ? l.mediaUnmute : l.mediaMute,
                  volume: _media.volumeLevel,
                  onVolume: (v) {
                    unawaited(_media.setVolume(v));
                    _readSoon();
                  },
                ),
                const SizedBox(height: 12),
                ..._members(context, scope, l, muted: muted, stacked: phone),
              ],
            ),
          ),
        ),
      ],
    );
    Widget panel = Material(
      // On glass the pane under it carries the color and the rim.
      // On wood the panel under it is the surface.
      color: t.glass || t.wood ? Colors.transparent : panelColor,
      shape: RoundedRectangleBorder(borderRadius: radius),
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: t.text,
        shadows: t.textShadows,
        fontFamily: t.fontFamily,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height - (phone ? 48 : 32)),
        child: content,
      ),
    );
    if (t.glass) {
      panel = GlassStill(
        child: GlassBody(
          radius: radius,
          tint: panelColor,
          fallback: BoxDecoration(
            color: panelColor,
            borderRadius: radius,
            border: Border.all(color: Colors.white.withValues(alpha: .22)),
          ),
          child: panel,
        ),
      );
    }
    // Notebook draws its frame by hand, like its cards.
    if (t.sketch) {
      panel = CustomPaint(
        foregroundPainter: SketchBoxPainter(color: t.cardBorder, width: 1.8),
        child: panel,
      );
    }
    // On Wood it is a panel of the cards' wood.
    if (t.wood) {
      panel = WoodBody(
        dark: !t.daylight,
        radius: radius,
        raised: 2,
        child: panel,
      );
    }
    return Align(
      alignment: phone ? Alignment.bottomCenter : Alignment.center,
      child: SizedBox(
        width: phone ? size.width : math.min(460, size.width - 32),
        child: panel,
      ),
    );
  }

  List<Widget> _members(
    BuildContext context,
    CardScope scope,
    UiStrings l, {
    required bool muted,
    required bool stacked,
  }) {
    final speakers = _speakers;
    if (speakers == null) {
      return [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: _failed
                ? Text(
                    mediaText(context, 'The group could not be read.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: scope.theme.muted),
                  )
                : SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: scope.theme.muted,
                    ),
                  ),
          ),
        ),
      ];
    }
    return [
      for (final (i, s) in speakers.indexed)
        Padding(
          key: ValueKey(s.id),
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: _SpeakerRow(
            scope: scope,
            name: s.name,
            icon: s.thisDevice ? 'mdi:tablet' : 'mdi:speaker',
            stacked: stacked,
            dimmed: muted,
            enabled: s.available,
            volume: s.volume,
            onVolume: (v) {
              unawaited(_media.setSpeakerVolume(s.id, v));
              _readSoon();
            },
          ),
        ),
    ];
  }
}

/// A volume of the group: an icon, a name and a slider with its level
/// beside them, or under them where the dialog is as narrow as a phone. It
/// looks like the row of a light or a cover group's member in more info.
class _SpeakerRow extends StatelessWidget {
  const _SpeakerRow({
    super.key,
    required this.scope,
    required this.name,
    required this.icon,
    required this.volume,
    required this.onVolume,
    required this.stacked,
    this.filled = false,
    this.lit = false,
    this.dimmed = false,
    this.enabled = true,
    this.onIcon,
    this.iconLabel,
  });

  final CardScope scope;
  final String name;
  final String icon;

  /// From 0 to 100, or null for a speaker that takes none: no slider.
  final int? volume;
  final ValueChanged<int> onVolume;
  final bool stacked;

  /// Whether the row has a fill in place of its outline, as the group's.
  final bool filled;

  /// Whether the icon is lit, as the mute is while it is on.
  final bool lit;

  /// Whether the slider fades, as a speaker's does while the group is
  /// muted. It still takes a touch.
  final bool dimmed;
  final bool enabled;
  final VoidCallback? onIcon;
  final String? iconLabel;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final level = volume;
    Widget disc = CardDisc(
      scope: scope,
      icon: icon,
      color: t.primary,
      active: lit,
      size: 40,
    );
    if (onIcon != null) {
      disc = Semantics(
        button: true,
        label: iconLabel,
        child: InkResponse(
          onTap: scope.tapped(onIcon),
          radius: 28,
          child: disc,
        ),
      );
    }
    final label = Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 14.5,
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: t.text,
      ),
    );
    Widget slider(double width) => Semantics(
      label: name,
      child: Opacity(
        opacity: dimmed && enabled ? .5 : 1,
        child: GroupMemberSlider(
          width: width,
          enabled: enabled,
          child: FeatureSlider(
            scope: scope,
            value: (level! / 100).clamp(0, 1).toDouble(),
            color: t.primary,
            showValue: true,
            onSet: (v) => onVolume((v * 100).round().clamp(0, 100)),
          ),
        ),
      ),
    );
    return Material(
      color: filled ? t.text.withValues(alpha: .07) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: filled
            ? BorderSide.none
            : BorderSide(color: t.text.withValues(alpha: .12)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: LayoutBuilder(
          builder: (context, box) {
            final head = Row(
              children: [
                disc,
                const SizedBox(width: 12),
                Expanded(child: label),
                if (level != null && !stacked) ...[
                  const SizedBox(width: 12),
                  slider((box.maxWidth * .51).roundToDouble()),
                ],
              ],
            );
            return level != null && stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      head,
                      const SizedBox(height: 8),
                      slider(box.maxWidth),
                    ],
                  )
                : head;
          },
        ),
      ),
    );
  }
}
