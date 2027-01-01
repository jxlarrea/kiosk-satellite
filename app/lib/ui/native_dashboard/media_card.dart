import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../compass/compass_touch_claims.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_media.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart'
    show TouchFeedback;
import '../../managers/sendspin/ha_remote_player.dart';
import 'card_picture.dart' show allowAnimatedImage;
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'media_cover.dart';
import 'media_speakers.dart';
import 'scrolling_cards.dart';
import '../resized_image.dart';

/// A Mini media player card's measures, which it draws by and the layout
/// sizes it with: the artwork beside the track, the progress under them
/// and a row of controls.
class MiniPlayerSizes {
  const MiniPlayerSizes(this.m);

  final DashboardMetrics m;

  double get pad => m.inset;
  double get art => (m.rowHeight * 1.3).roundToDouble();

  /// The progress bar along the bottom edge, in the bottom padding.
  double get bar => 3;

  /// The round previous, play, next and library buttons, a bit smaller
  /// than a control on other cards.
  double get controls => (m.featureHeight * .8).roundToDouble();

  /// The room between the track and the controls under it.
  double get controlsGap => (m.gap * 1.75).roundToDouble();

  double get height => 2 * pad + art + controlsGap + controls;

  /// With its controls hidden, only the artwork and the track.
  double get bareHeight => 2 * pad + art;
}

/// The height a Mini media player card takes sized to its content at
/// [width].
double miniPlayerHeight(DashboardCard card, double width, DashboardMetrics m) {
  if (miniPlayerLayoutOf(card.config) case final layout?) {
    return PlayerCoverSizes(m).height(layout, width);
  }
  final z = MiniPlayerSizes(m);
  return card.config['show_controls'] == false ? z.bareHeight : z.height;
}

/// The sources the Home Assistant media player [s] can switch to, such as
/// the inputs of a TV, in its own order. Empty for one that takes none.
List<String> playerSources(EntityState? s) {
  if (s == null ||
      s.unavailable ||
      (s.supportedFeatures ?? 0) & HaRemotePlayer.featureSelectSource == 0) {
    return const [];
  }
  return {
    if (s.attributes['source_list'] case final List list)
      for (final source in list)
        if (source is String && source.trim().isNotEmpty) source,
  }.toList();
}

/// The kiosk's own player as a card, as the floating player shows it: the
/// square artwork beside the title, the artist and the speaker it plays
/// on, and with mini-media-player's `artwork: cover` the artwork over the
/// whole card behind them as well, the progress along its bottom edge,
/// previous, play or pause and next, the volume with a mute button where
/// the player takes one (`show_volume`) and a button into the Music
/// Library (`show_library`). A tap on the artwork or the title opens the
/// full screen Now Playing view. With nothing playing it says so and
/// keeps the way into the library.
///
/// While the kiosk's player plays in a group and the volume moves all of it,
/// the mute button is one that opens the group's speakers, each with its own
/// volume, and the mute with them (see [showGroupSpeakers]).
///
/// With an `entity` it shows that Home Assistant media player instead of
/// the one the kiosk follows. Its controls call the player's actions, a
/// tap on the artwork or the title opens its more info and the Music
/// Library button stays hidden, since the library plays on the kiosk's
/// player. A player Home Assistant can turn on or off gets a power button
/// in the card's top right corner (`show_power`), lit while it is on. A
/// player that is on with no track keeps play and its volume. One that
/// takes its volume only up and down gets a button for each in place of the
/// slider, which repeat while held. With
/// `show_source` a player with sources, such as a TV or a receiver, gets a
/// button that lists them, at the end of the controls or beside the power
/// button where there are none.
///
/// With `show_controls` off it is only the artwork and the track, with no
/// row under them. Its `layout` can also be `cover` or `poster`, which
/// [PlayerCover] draws: no controls either, and the power button only once
/// `show_power` is set.
///
/// A `tap_action` or a `hold_action` of the card's own runs anywhere on it
/// but its controls, with nothing playing too.
class MiniMediaPlayerCard extends StatefulWidget {
  const MiniMediaPlayerCard({
    super.key,
    required this.card,
    required this.scope,
  });

  final DashboardCard card;
  final CardScope scope;

  @override
  State<MiniMediaPlayerCard> createState() => _MiniMediaPlayerCardState();
}

class _MiniMediaPlayerCardState extends State<MiniMediaPlayerCard> {
  DashboardMedia? get _media => widget.scope.manager.media;

  /// The kiosk's player while the card follows it, and the Home Assistant
  /// media player's state while the card shows one.
  DashboardMedia? _followed;
  ValueListenable<EntityState?>? _entity;

  /// What the Home Assistant media player plays, as the kiosk's player
  /// reports it, or null when nothing does.
  Map<String, Object?>? _entityNow;

  Map<String, Object?>? get _now =>
      _entity == null ? _media?.nowPlaying.value : _entityNow;

  Uint8List? _art;
  String _artUrl = '';

  /// The artwork behind the card, small and blurred once for each track
  /// (see [blurredArtwork]), and the artwork it was made from.
  ui.Image? _backdrop;
  Uint8List? _backdropOf;

  /// Whether the track's artwork is still being fetched.
  bool _artPending = false;

  /// The artwork as the Cover and Poster layouts draw it, what it was asked
  /// to be made from and the last artwork that was made ready. The one
  /// before stays up until the next is ready.
  PlayerArt? _cover;
  ({Uint8List art, int px, bool faded})? _coverWanted;
  Uint8List? _coverDone;

  /// The volume while a finger sets it, and a little after, until the
  /// player reports it back.
  double? _volume;
  Timer? _volumeSettle;
  DateTime _volumeSent = DateTime(0);

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(MiniMediaPlayerCard old) {
    super.didUpdateWidget(old);
    if (old.card.entity != widget.card.entity ||
        old.scope.manager != widget.scope.manager) {
      _listen();
    }
    if (miniPlayerLayoutOf(widget.card.config) == null) _dropCover();
  }

  /// Follows the card's Home Assistant media player, or the kiosk's
  /// player when it has none.
  void _listen() {
    _followed?.nowPlaying.removeListener(_follow);
    _entity?.removeListener(_entityChanged);
    _followed = null;
    _entity = null;
    _entityNow = null;
    if (widget.card.entity case final id?) {
      _entity = widget.scope.manager.entities.watch(id)
        ..addListener(_entityChanged);
      _entityChanged();
    } else {
      _followed = _media?..nowPlaying.addListener(_follow);
      _follow();
    }
  }

  void _entityChanged() {
    _entityNow = _entityPlays(_entity?.value);
    _follow();
  }

  /// What [s] plays, read as the kiosk reads a Home Assistant media
  /// player it follows, with its artwork at its full address. A player
  /// that plays with no title, such as an Android TV app over ADB or an LG
  /// TV, goes by the name of its app, else its source, else its own name.
  /// An idle player that still has its track, such as a Music Assistant
  /// player a while after a pause, keeps showing it, so play starts its
  /// queue again.
  Map<String, Object?>? _entityPlays(EntityState? s) {
    if (s == null || s.unavailable) return null;
    var attributes = s.attributes;
    String word(String key) => '${attributes[key] ?? ''}'.trim();
    final active = const {'playing', 'buffering', 'paused'}.contains(s.state);
    if (active && word('media_title').isEmpty) {
      attributes = {
        ...attributes,
        'media_title': [
          word('app_name'),
          word('source'),
          s.friendlyName,
        ].firstWhere((name) => name.isNotEmpty),
      };
    }
    final now = HaRemotePlayer.snapshotFrom(
      state: s.state,
      attributes: attributes,
      baseUrl: '',
      // The card was given this player, so its last track is no surprise.
      sawPlayback: true,
      showInputs: true,
    );
    if (now == null) return null;
    final art = widget.scope.manager.haImage(now['artworkUrl'] as String?);
    return {...now, 'artworkUrl': art?.uri.toString() ?? ''};
  }

  /// Calls the Home Assistant media player's [action], and tells whether
  /// Home Assistant took it.
  Future<bool> _call(String action, [Map<String, Object?> data = const {}]) =>
      widget.scope.run({
        'action': 'perform-action',
        'perform_action': 'media_player.$action',
        'target': {'entity_id': widget.card.entity},
        'data': data,
      });

  /// Opens the list of [sources] beside the button of [context], the one
  /// [current] checked, and switches the player to the one tapped. The one
  /// it is on is sent too, since not every player knows its own source.
  Future<void> _pickSource(
    BuildContext context,
    List<String> sources,
    String? current,
  ) async {
    final scope = widget.scope;
    final picked = await showSkinMenu(
      context,
      scope,
      options: sources,
      current: current,
      alignRight: true,
    );
    if (picked == null || !mounted) return;
    scope.feedback(TouchFeedback.tap);
    await _call('select_source', {'source': picked});
  }

  @override
  void dispose() {
    _followed?.nowPlaying.removeListener(_follow);
    _entity?.removeListener(_entityChanged);
    _volumeSettle?.cancel();
    _backdrop?.dispose();
    _dropCover();
    super.dispose();
  }

  void _dropCover() {
    _cover?.dispose();
    _cover = null;
    _coverWanted = null;
    _coverDone = null;
  }

  /// Makes [art] ready for the Cover or the Poster layout with its short
  /// side [px] pixels, once for each track, and again when the card grows
  /// past what it has.
  void _bakeCover(Uint8List art, {required int px, required bool faded}) {
    final had = _coverWanted;
    if (had != null &&
        identical(had.art, art) &&
        had.faded == faded &&
        had.px >= px) {
      return;
    }
    final wanted = (art: art, px: px, faded: faded);
    _coverWanted = wanted;
    unawaited(
      countedArtwork(PlayerArt.from(art, px: px, faded: faded)).then((made) {
        if (!mounted || _coverWanted != wanted) {
          made?.dispose();
          return;
        }
        setState(() {
          _cover?.dispose();
          _cover = made;
          _coverDone = art;
        });
      }),
    );
  }

  /// Blurs [art] for the background, once. The last backdrop stays until
  /// the new one is ready, so a track change never flashes.
  void _blurBackdrop(Uint8List art) {
    _backdropOf = art;
    unawaited(
      countedArtwork(blurredArtwork(art)).then((image) {
        if (!mounted || _backdropOf != art) {
          image?.dispose();
          return;
        }
        setState(() {
          _backdrop?.dispose();
          _backdrop = image;
        });
      }),
    );
  }

  /// Fetches new artwork when the track changes.
  void _follow() {
    final now = _now;
    final url = '${now?['artworkUrl'] ?? ''}';
    if (url != _artUrl) {
      _artUrl = url;
      _art = null;
      _artPending = url.isNotEmpty;
      if (url.isNotEmpty) {
        unawaited(
          countedArtwork(_media?.artwork(url) ?? Future.value()).then((bytes) {
            if (!mounted || _artUrl != url) return;
            setState(() {
              _art = bytes;
              _artPending = false;
              if (bytes == null) _dropCover();
            });
          }),
        );
      } else {
        _dropCover();
      }
    }
    if (mounted) setState(() {});
  }

  /// Sends the volume at most every 150 ms while it moves, and the last.
  void _setVolume(double v, {bool last = false}) {
    setState(() => _volume = v);
    final now = DateTime.now();
    if (last || now.difference(_volumeSent).inMilliseconds >= 150) {
      _volumeSent = now;
      unawaited(
        _entity != null
            ? _call('volume_set', {'volume_level': v.round() / 100})
            : _media?.setVolume(v.round()),
      );
    }
    _volumeSettle?.cancel();
    if (last) {
      _volumeSettle = Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _volume = null);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final l = l10n(context);
    final z = MiniPlayerSizes(m);
    final media = _media;
    final entity = _entity?.value;
    final ha = _entity != null;
    final now = _now;
    final playing = now?['playing'] == true;
    final config = widget.card.config;
    final layout = miniPlayerLayoutOf(config);
    // The Cover and Poster layouts have no controls of their own.
    final controls = layout == null && config['show_controls'] != false;
    final supported =
        (now?['supportedCommands'] as List?)?.map((e) => '$e').toSet() ??
        const <String>{};
    final features = entity?.supportedFeatures ?? 0;
    // A Home Assistant media player that is on with no track still takes
    // play and its volume. A Sonos drops a station's track a while after
    // it stops and goes idle with no title, and play starts the station
    // again.
    final resting =
        ha &&
        now == null &&
        const {'idle', 'paused', 'on'}.contains(entity?.state);
    // A Home Assistant media player names all it takes, so none is none.
    bool has(String command) => now == null
        ? resting &&
              command == 'play' &&
              features & HaRemotePlayer.featurePlay != 0
        : (supported.isEmpty && !ha) || supported.contains(command);
    final restingVolume =
        resting && features & HaRemotePlayer.featureVolumeSet != 0
        ? switch (entity?.attributes['volume_level']) {
            final num n => n,
            _ => null,
          }
        : null;
    Future<void> control(String command) => ha
        ? _call(switch (command) {
            'previous' => 'media_previous_track',
            'next' => 'media_next_track',
            _ => 'media_$command',
          })
        : media!.control(command);
    final reported = '${now?['title'] ?? ''}';
    // A Home Assistant media player that goes by its own name for want of a
    // title says it once, as the title.
    final named = ha && now != null && reported == entity?.friendlyName.trim();
    final title = named ? scope.nameOf(entity) ?? reported : reported;
    final artist = [
      now?['artist'],
      now?['album'],
    ].where((v) => v != null && '$v'.isNotEmpty).join(' · ');
    // A player in a group says how many more speakers play with it.
    final own = switch ((media?.playerName ?? '', now?['groupOthers'])) {
      (final name, final int others) when name.isNotEmpty => l.libraryGroupName(
        name,
        '$others',
      ),
      (final name, _) => name,
    };
    // That count stays whole where the line is too short for the name.
    final ownName = media?.playerName ?? '';
    final count = !ha && own != ownName && own.startsWith(ownName)
        ? own.substring(ownName.length)
        : '';
    final player = now == null || named
        ? ''
        : ha
        ? scope.nameOf(entity) ?? ''
        : own;
    final library =
        controls &&
        !ha &&
        config['show_library'] != false &&
        (media?.libraryAvailable ?? false);
    final volume =
        controls &&
        config['show_volume'] != false &&
        (now == null
            ? restingVolume != null
            : ha
            ? has('volume') && now['volume'] is num
            : media?.volumeAvailable ?? false);
    // A player that takes its volume only up and down, such as a TV that
    // plays through a receiver. Up and down need no level and no track.
    final steps =
        controls &&
        ha &&
        config['show_volume'] != false &&
        features & HaRemotePlayer.featureVolumeStep != 0 &&
        features & HaRemotePlayer.featureVolumeSet == 0 &&
        const {
          'on',
          'idle',
          'playing',
          'paused',
          'buffering',
        }.contains(entity?.state);
    final volumeLevel = !ha
        ? media?.volumeLevel
        : now == null
        ? restingVolume == null
              ? null
              : (restingVolume * 100).round()
        : (now['volume'] as num?)?.toInt();
    final silenced = !ha
        ? media?.muted ?? false
        : (now == null
                  ? entity?.attributes['is_volume_muted']
                  : now['muted']) ==
              true;
    // A Home Assistant media player mutes only when it says it can.
    final mutes =
        (volume || steps) &&
        (!ha || features & HaRemotePlayer.featureVolumeMute != 0);
    // A group's speakers each have a volume of their own.
    final grouped = volume && !ha && (media?.grouped ?? false);
    // A Home Assistant media player's power: on from off or standby, off
    // from anything else, each where the player takes it. The button
    // stays while the player takes neither now, so the title keeps its
    // width as the player turns on and off.
    final off = entity?.state == 'off';
    final asleep = off || entity?.state == 'standby';
    final power =
        ha &&
        (layout == null
            ? config['show_power'] != false
            : config['show_power'] == true) &&
        features &
                (HaRemotePlayer.featureTurnOn |
                    HaRemotePlayer.featureTurnOff) !=
            0;
    final powerAction = asleep && features & HaRemotePlayer.featureTurnOn != 0
        ? 'turn_on'
        : !off && features & HaRemotePlayer.featureTurnOff != 0
        ? 'turn_off'
        : null;
    final sources = ha && config['show_source'] == true
        ? playerSources(entity)
        : const <String>[];
    final source = switch (entity?.attributes['source']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    };
    final ctl = t.controls;
    final art = _art;
    // mini-media-player's artwork: cover lays it over the whole card as
    // well, blurred under a shade the words and controls read on in white.
    final behind =
        layout == null &&
        config['artwork'] == 'cover' &&
        art != null &&
        now != null;
    // The power button on a Cover's or a Poster's artwork takes the color of
    // the ground under the words, so it reads on a bright picture too.
    final ground = layout != null && now != null
        ? _cover?.tone ?? groundTone(t.primary)
        : null;
    if (behind && !identical(_backdropOf, art)) _blurBackdrop(art);
    final backdrop = _backdrop;
    final apart = widget.card.bare && !behind;
    final text = behind ? Colors.white : t.text;
    final muted = behind ? Colors.white.withValues(alpha: .75) : t.muted;
    final buttonFill = behind ? Colors.white.withValues(alpha: .16) : ctl.fill;
    final icon = behind ? Colors.white : ctl.icon;
    final track = behind ? Colors.white.withValues(alpha: .28) : ctl.track;
    // On the Default theme's light cards Home Assistant's full blue is
    // loud for a volume and a track position, so they take it half
    // blended into the card, the knob a little stronger to stay found.
    final quiet = t.id == 'default' && t.haColors && !t.dark;
    // Linen's slider fill is close to its card by day, so there they are
    // darker shades of the card.
    final shaded = t.linen && t.lifted && !t.dark && !behind;
    final fill = behind
        ? Colors.white
        : quiet
        ? Color.lerp(t.card, t.primary, .5)!
        : shaded
        ? Color.lerp(t.card, t.text, .4)!
        : ctl.sliderFill(t.primary);
    final knob = quiet
        ? Color.lerp(t.card, t.primary, .7)!
        : shaded
        ? Color.lerp(t.card, t.text, .6)!
        : fill;
    // The progress is the card's bottom edge. Linen's off-white track is
    // the page's color by day and would cut the card off there.
    final edge = shaded && !apart;
    // The artwork and the track open the full screen player, or a Home
    // Assistant media player's more info. An action of the card's own runs
    // anywhere on it but its controls, whether or not something plays.
    final id = widget.card.entity;
    final ownTap = config['tap_action'] is Map;
    final ownHold = config['hold_action'] is Map;
    final tap = ownTap || now != null
        ? runCardAction(scope, tapAction(widget.card, id), id)
        : null;
    final hold = runCardAction(scope, holdAction(widget.card, id), id);
    final cache = (z.art * MediaQuery.devicePixelRatioOf(context)).round();

    // The theme's rim, on a round button.
    final rim = ctl.shape(Size.square(z.controls)).side;

    // [lit] is for the power button while its player is on. It takes the
    // skin's fill for a control that is on and a stronger white on the
    // artwork.
    Widget button(
      IconData glyph,
      String label,
      VoidCallback? onTap, {
      bool? lit,
      String? value,
    }) {
      final size = Size.square(z.controls);
      final on = lit ?? false;
      final picture = behind || ground != null;
      final ink = ground != null
          ? Colors.white
          : on && !behind
          ? ctl.onIcon(t.primary)
          : icon;
      final shape = t.linen && !picture
          ? ctl.shape(size, on: on, accent: t.primary)
          : CircleBorder(
              side: picture
                  ? BorderSide.none
                  : on
                  ? ctl.shape(size, on: true, accent: t.primary).side
                  : rim,
            );
      return Semantics(
        button: true,
        toggled: lit,
        label: label,
        value: value,
        child: SizedBox.fromSize(
          size: size,
          child: LiftedControl(
            theme: t,
            on: ctl.lifted && !picture,
            corners: ctl.corners(size),
            child: Material(
              color: ground != null
                  ? ground.withValues(alpha: .8)
                  : !on
                  ? buttonFill
                  : behind
                  ? Colors.white.withValues(alpha: .34)
                  : ctl.onFill(t.primary),
              shape: shape,
              child: InkWell(
                customBorder: shape,
                onTap: onTap == null ? null : scope.tapped(onTap),
                child: Icon(
                  glyph,
                  size: z.controls * .6,
                  color: onTap == null ? ink.withValues(alpha: .35) : ink,
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget powerButton() => button(
      Icons.power_settings_new,
      asleep
          ? scope.manager.serviceName('media_player', 'turn_on', 'Turn on')
          : scope.manager.serviceName('media_player', 'turn_off', 'Turn off'),
      powerAction == null ? null : () => unawaited(_call(powerAction)),
      lit: !asleep,
    );

    // Its own context, for the list to open beside it.
    Widget sourceButton() => Builder(
      builder: (context) => button(
        Icons.input,
        scope.manager.attributeName('media_player', 'source', 'Source'),
        () => unawaited(_pickSource(context, sources, source)),
        value: source,
      ),
    );

    Widget stepButton(IconData glyph, String service, String label) {
      Future<bool> step() => _call(service);
      return _HoldToRepeat(
        onStart: () => scope.feedback(TouchFeedback.tap),
        step: step,
        child: button(
          glyph,
          scope.manager.serviceName('media_player', service, label),
          () => unawaited(step()),
        ),
      );
    }

    if (layout != null) {
      final length = (now?['durationMs'] as num?)?.toInt() ?? 0;
      return CardShell(
        scope: scope,
        child: LayoutBuilder(
          builder: (context, box) {
            final size = box.biggest;
            final scaler = MediaQuery.textScalerOf(context);
            if (art != null && now != null) {
              final side = layout == 'poster'
                  ? PlayerCover.posterSide(scope, size, scaler)
                  : null;
              final faded = side == null && PlayerCover.wide(size);
              final drawn = side ?? (faded ? size.height : size.longestSide);
              // In steps, so a card being resized is not made again at
              // every size.
              final px =
                  (drawn * MediaQuery.devicePixelRatioOf(context) / 160)
                      .ceil() *
                  160;
              _bakeCover(
                art,
                px: px.clamp(160, scope.manager.smallDevice ? 640 : 1120),
                faded: faded,
              );
            }
            return PlayerCover(
              scope: scope,
              layout: layout,
              size: size,
              playing: now != null,
              paused: now != null && !playing,
              title: title,
              artist: '${now?['artist'] ?? ''}',
              album: '${now?['album'] ?? ''}',
              player: named
                  ? ''
                  : ha
                  ? scope.nameOf(entity) ?? ''
                  : own,
              art: _cover,
              loading:
                  _artPending || (art != null && !identical(_coverDone, art)),
              tv: entity?.attributes['device_class'] == 'tv',
              progress: now == null || length <= 0
                  ? null
                  : _PlaybackProgress(
                      now: now,
                      track: Colors.white.withValues(alpha: .26),
                      fill: Colors.white,
                    ),
              onTap: tap,
              onHold: hold,
              buttons: [
                if (sources.isNotEmpty) sourceButton(),
                if (power) powerButton(),
              ],
            );
          },
        ),
      );
    }

    final corner = [
      if (!controls && sources.isNotEmpty) sourceButton(),
      if (power) powerButton(),
    ];
    final content = Padding(
      // With no card the room over the artwork is spare, so half of it goes
      // between the controls and the progress.
      padding: apart
          ? EdgeInsets.fromLTRB(z.pad, z.pad * .5, z.pad, z.pad * 1.5)
          : EdgeInsets.all(z.pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // Alone, the track stands in the middle of a taller card.
        mainAxisAlignment: controls
            ? MainAxisAlignment.start
            : MainAxisAlignment.center,
        children: [
          SizedBox(
            height: z.art,
            child: LayoutBuilder(
              builder: (context, box) {
                final stacked =
                    corner.length > 1 &&
                    box.maxWidth - z.art - m.inset - 2 * (z.controls + m.gap) <
                        z.art;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _TrackTouch(
                        // The card under it takes the touches then.
                        through: ownTap,
                        onTap: tap,
                        onHold: hold,
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                (m.radius * .6).clamp(4, 14),
                              ),
                              child: SizedBox.square(
                                dimension: z.art,
                                child: art != null
                                    ? allowAnimatedImage(
                                        context,
                                        Image(
                                          image: resizedMemoryImage(
                                            art,
                                            width: cache,
                                          ),
                                          fit: BoxFit.cover,
                                          gaplessPlayback: true,
                                        ),
                                      )
                                    : ColoredBox(
                                        color: t.box,
                                        child: Icon(
                                          Icons.music_note,
                                          size: z.art * .45,
                                          color: t.muted,
                                        ),
                                      ),
                              ),
                            ),
                            SizedBox(width: m.inset),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    now == null
                                        ? l.libraryNothingPlaying
                                        : title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: now == null
                                        ? scope.bodyText.copyWith(color: muted)
                                        : scope.titleText.copyWith(color: text),
                                  ),
                                  if (artist.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: scope.secondaryText.copyWith(
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                  if (player.isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.speaker_outlined,
                                          size: m.state + 2,
                                          color: muted,
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            player.substring(
                                              0,
                                              player.length - count.length,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: scope.secondaryText.copyWith(
                                              color: muted,
                                            ),
                                          ),
                                        ),
                                        if (count.isNotEmpty)
                                          Text(
                                            count,
                                            maxLines: 1,
                                            style: scope.secondaryText.copyWith(
                                              color: muted,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // The power button in the card's top right corner. With no
                    // controls to end, the sources go beside it, or under it
                    // where the two would leave the title no room.
                    if (corner.isNotEmpty) ...[
                      SizedBox(width: m.gap),
                      Flex(
                        direction: stacked ? Axis.vertical : Axis.horizontal,
                        mainAxisSize: MainAxisSize.min,
                        spacing: stacked
                            ? math.min(m.gap, z.art - 2 * z.controls)
                            : m.gap,
                        children: stacked ? corner.reversed.toList() : corner,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          if (controls) SizedBox(height: z.controlsGap),
          if (controls)
            SizedBox(
              height: z.controls,
              child: LayoutBuilder(
                builder: (context, box) {
                  // A card too narrow for all of them keeps the button at
                  // the end, and the volume makes way for it.
                  final end = sources.isNotEmpty || library;
                  final plain =
                      3 * z.controls +
                      2 * m.gap +
                      (end ? m.inset + z.controls : 0);
                  final spare = box.maxWidth - plain;
                  final mute = mutes && (!end || spare >= m.gap + z.controls);
                  // The volume's two buttons and the speaker between them,
                  // at the end and well clear of next, so a finger that
                  // misses one does not skip the track.
                  final stepped = steps && spare >= 3.5 * z.controls;
                  final slider =
                      volume &&
                      (!end ||
                          spare >=
                              (mute ? m.gap + z.controls : m.inset) +
                                  (grouped ? m.gap : 0) +
                                  24);
                  final apart = !end || spare >= m.inset
                      ? m.inset
                      : math.max(0.0, (spare + m.inset) / 2);
                  return Row(
                    children: [
                      button(
                        Icons.skip_previous,
                        l.mediaPreviousTrack,
                        has('previous')
                            ? () => unawaited(control('previous'))
                            : null,
                      ),
                      SizedBox(width: m.gap),
                      button(
                        playing ? Icons.pause : Icons.play_arrow,
                        playing ? l.mediaPause : l.mediaPlay,
                        has(playing ? 'pause' : 'play')
                            ? () =>
                                  unawaited(control(playing ? 'pause' : 'play'))
                            : null,
                      ),
                      SizedBox(width: m.gap),
                      button(
                        Icons.skip_next,
                        l.mediaNextTrack,
                        has('next') ? () => unawaited(control('next')) : null,
                      ),
                      if (stepped) ...[
                        const Spacer(),
                        stepButton(
                          Icons.remove,
                          'volume_down',
                          'Turn down volume',
                        ),
                      ] else
                        SizedBox(width: mute ? m.gap : apart),
                      // The speaker mutes and unmutes, as the one beside the
                      // Now Playing view's volume.
                      if (mute && grouped) ...[
                        button(
                          silenced
                              ? Icons.volume_off_rounded
                              : Icons.speaker_group_outlined,
                          l.librarySpeakers,
                          // The card's own context: the dialog outlives the
                          // button for a moment when the group ends.
                          () => unawaited(
                            showGroupSpeakers(this.context, scope, media!),
                          ),
                        ),
                        if (slider) SizedBox(width: m.gap),
                      ] else if (mute)
                        Semantics(
                          button: true,
                          label: silenced ? l.mediaUnmute : l.mediaMute,
                          child: InkResponse(
                            onTap: scope.tapped(
                              () => unawaited(
                                ha
                                    ? _call('volume_mute', {
                                        'is_volume_muted': !silenced,
                                      })
                                    : media!.toggleMute().then((_) {
                                        if (mounted) setState(() {});
                                      }),
                              ),
                            ),
                            radius: z.controls * .55,
                            child: SizedBox.square(
                              dimension: z.controls,
                              child: Icon(
                                silenced
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                size: z.controls * .6,
                                color: muted,
                              ),
                            ),
                          ),
                        )
                      else if (stepped)
                        SizedBox.square(
                          dimension: z.controls,
                          child: Icon(
                            Icons.volume_up_rounded,
                            size: z.controls * .6,
                            color: muted,
                          ),
                        ),
                      if (stepped)
                        stepButton(Icons.add, 'volume_up', 'Turn up volume')
                      else
                        Expanded(
                          child: slider
                              ? _VolumeSlider(
                                  value:
                                      _volume ??
                                      (volumeLevel ?? 0).toDouble().clamp(
                                        0,
                                        100,
                                      ),
                                  track: track,
                                  fill: fill,
                                  knob: knob,
                                  label: l.mediaVolume,
                                  onChanged: _setVolume,
                                  onEnd: (v) => _setVolume(v, last: true),
                                )
                              : const SizedBox(),
                        ),
                      if (sources.isNotEmpty) ...[
                        SizedBox(width: apart),
                        sourceButton(),
                      ],
                      if (library) ...[
                        SizedBox(width: apart),
                        button(
                          Icons.library_music_outlined,
                          l.libraryTitle,
                          () => unawaited(
                            scope.run(const {
                              'action': 'navigate',
                              'navigation_path': 'ks://music-library',
                            }),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );

    return CardShell(
      scope: scope,
      // The corners would cut the ends of a progress on its own.
      clip: !apart,
      child: Stack(
        children: [
          if (behind) ...[
            // The small blurred picture stretched across the card: a plain
            // picture to draw, with no filter run per frame.
            if (backdrop != null)
              Positioned.fill(
                child: RepaintBoundary(
                  child: RawImage(
                    image: backdrop,
                    fit: BoxFit.cover,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
            // Darker where the words are.
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xC8000000), Color(0x73000000)],
                  ),
                ),
              ),
            ),
          ],
          // The ink under the whole card, as a tile's: the controls sit
          // above it and take their own taps.
          if (ownTap || ownHold)
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  // With no card there are no edges to cut the ink.
                  borderRadius: apart ? BorderRadius.circular(m.radius) : null,
                  onTap: ownTap ? tap : null,
                  onLongPress: hold,
                ),
              ),
            ),
          content,
          // The track's progress along the card's bottom edge, as
          // mini-media-player draws it. With no card and no artwork behind
          // there is no edge, so it is a track of its own as wide as the
          // artwork and the controls over it. On Notebook it lies on the
          // ink, which runs a little inside the card's edge.
          Positioned(
            left: apart ? z.pad : 0,
            right: apart ? z.pad : 0,
            bottom: t.sketch && !apart ? SketchBoxPainter.inset : 0,
            height: z.bar,
            child: _PlaybackProgress(
              now: now,
              track: now == null
                  ? const Color(0x00000000)
                  : edge
                  ? Color.lerp(t.card, t.text, .1)!
                  : track,
              fill: fill,
              round: apart,
            ),
          ),
        ],
      ),
    );
  }
}

/// The artwork and the track of a Mini media player, which take the card's
/// own [onTap] and [onHold], or with [through] leave the touches to the card
/// under them.
class _TrackTouch extends StatelessWidget {
  const _TrackTouch({
    required this.through,
    required this.onTap,
    required this.onHold,
    required this.child,
  });

  final bool through;
  final VoidCallback? onTap;
  final VoidCallback? onHold;
  final Widget child;

  @override
  Widget build(BuildContext context) => through
      ? IgnorePointer(child: child)
      : GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPress: onHold,
          child: child,
        );
}

/// [art] as a Mini media player's background: decoded about 96 pixels wide and
/// blurred once into a picture of that size, which the card stretches
/// across itself. The stretch softens it further, and drawing it costs
/// no more than any picture, where a blur filter on the card would run
/// again with every frame it draws. Null when the artwork does not decode.
Future<ui.Image?> blurredArtwork(Uint8List art) async {
  try {
    final codec = await instantiateResizedCodec(art, targetWidth: 96);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final source = frame.image;
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImage(
      source,
      Offset.zero,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 2.5,
          sigmaY: 2.5,
          tileMode: TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final blurred = await picture.toImage(source.width, source.height);
    picture.dispose();
    source.dispose();
    return blurred;
  } catch (_) {
    return null;
  }
}

/// How far [now] has played, 0 to 1, moved on from the last report while it
/// plays.
double _playbackProgressOf(Map<String, Object?>? now) {
  if (now == null) return 0;
  final duration = (now['durationMs'] as num?)?.toInt() ?? 0;
  if (duration <= 0) return 0;
  var position = (now['positionMs'] as num?)?.toInt() ?? 0;
  final at = (now['receivedAt'] as num?)?.toInt();
  if (now['playing'] == true && at != null) {
    position += DateTime.now().millisecondsSinceEpoch - at;
  }
  return (position / duration).clamp(0.0, 1.0);
}

/// Self-contained playback progress bar that ticks once a second inside its
/// own [RepaintBoundary] while playing and in sight, without rebuilding
/// [MiniMediaPlayerCard].
class _PlaybackProgress extends StatefulWidget {
  const _PlaybackProgress({
    required this.now,
    required this.track,
    required this.fill,
    this.round = false,
  });

  final Map<String, Object?>? now;
  final Color track;
  final Color fill;
  final bool round;

  @override
  State<_PlaybackProgress> createState() => _PlaybackProgressState();
}

class _PlaybackProgressState extends State<_PlaybackProgress>
    with ViewportSightMixin {
  final _repaint = ValueNotifier<int>(0);
  Timer? _tick;

  bool get _active {
    final now = widget.now;
    return cardInSight &&
        now != null &&
        now['playing'] == true &&
        ((now['durationMs'] as num?)?.toInt() ?? 0) > 0;
  }

  @override
  void onSightChanged() {
    _sync();
    if (sightInitialized && cardInSight && widget.now?['playing'] == true) {
      _repaint.value++;
    }
  }

  @override
  void didUpdateWidget(_PlaybackProgress old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_active && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) _repaint.value++;
      });
    } else if (!_active && _tick != null) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: IgnorePointer(
      child: CustomPaint(
        painter: _ProgressBar(
          now: widget.now,
          repaint: _repaint,
          track: widget.track,
          fill: widget.fill,
          round: widget.round,
        ),
      ),
    ),
  );
}

/// The track's progress: a thin track filled to where it has played, with
/// [round] ends where it stands on its own.
class _ProgressBar extends CustomPainter {
  const _ProgressBar({
    required this.now,
    required Listenable repaint,
    required this.track,
    required this.fill,
    this.round = false,
  }) : super(repaint: repaint);

  final Map<String, Object?>? now;
  final Color track;
  final Color fill;
  final bool round;

  @override
  void paint(Canvas canvas, Size size) {
    final value = _playbackProgressOf(now);
    void bar(double width, Color color) {
      final rect = Offset.zero & Size(width, size.height);
      final paint = Paint()..color = color;
      round
          ? canvas.drawRRect(
              RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
              paint,
            )
          : canvas.drawRect(rect, paint);
    }

    bar(size.width, track);
    if (value <= 0) return;
    // Round ends need the room of a dot to look right.
    bar(math.max(size.width * value, round ? size.height : 0), fill);
  }

  @override
  bool shouldRepaint(_ProgressBar old) =>
      !identical(old.now, now) ||
      old.track != track ||
      old.fill != fill ||
      old.round != round;
}

/// Runs [step] again and again while [child] is held, each once the one
/// before is through, and stops when the finger lifts or a step fails. A
/// tap is the child's own.
class _HoldToRepeat extends StatefulWidget {
  const _HoldToRepeat({
    required this.onStart,
    required this.step,
    required this.child,
  });

  final VoidCallback onStart;
  final Future<bool> Function() step;
  final Widget child;

  @override
  State<_HoldToRepeat> createState() => _HoldToRepeatState();
}

class _HoldToRepeatState extends State<_HoldToRepeat> {
  /// The least time from one step to the next, so a volume that rises
  /// stays easy to stop.
  static const _pace = Duration(milliseconds: 200);

  Timer? _next;
  bool _held = false;

  /// Counts the holds, so an answer to the last one starts nothing.
  int _hold = 0;

  void _start() {
    _held = true;
    _hold++;
    widget.onStart();
    unawaited(_step(_hold));
  }

  Future<void> _step(int hold) async {
    final since = Stopwatch()..start();
    final ok = await widget.step();
    if (!ok || !mounted || !_held || hold != _hold) return;
    final left = _pace - since.elapsed;
    _next = Timer(left.isNegative ? Duration.zero : left, () => _step(hold));
  }

  void _stop() {
    _held = false;
    _next?.cancel();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  // A finger that moves while it holds is never a Compass swipe.
  Widget build(BuildContext context) => CompassClaimTouches(
    child: Listener(
      onPointerUp: (_) => _stop(),
      onPointerCancel: (_) => _stop(),
      child: GestureDetector(
        excludeFromSemantics: true,
        onLongPress: _start,
        child: widget.child,
      ),
    ),
  );
}

/// The player's volume, 0 to 100: a slim track filled to the level with a
/// knob, set by a tap or a drag along it.
class _VolumeSlider extends StatelessWidget {
  const _VolumeSlider({
    required this.value,
    required this.track,
    required this.fill,
    required this.knob,
    required this.label,
    required this.onChanged,
    required this.onEnd,
  });

  final double value;
  final Color track;
  final Color fill;
  final Color knob;
  final String label;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onEnd;

  @override
  // A drag on the slider moves it, never a Compass swipe.
  Widget build(BuildContext context) => CompassClaimTouches(
    child: LayoutBuilder(
      builder: (context, box) {
        double at(double x) => (x / box.maxWidth * 100).clamp(0, 100);
        var last = value;
        return Semantics(
          slider: true,
          label: label,
          value: '${value.round()}%',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => onEnd(at(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) =>
                onChanged(last = at(d.localPosition.dx)),
            onHorizontalDragEnd: (_) => onEnd(last),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(box.maxWidth, box.maxHeight),
                // The knob in the fill's color or a stronger one: a white
                // one was lost on a light card.
                painter: _VolumePainter(
                  value: value / 100,
                  track: track,
                  fill: fill,
                  knob: knob,
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _VolumePainter extends CustomPainter {
  const _VolumePainter({
    required this.value,
    required this.track,
    required this.fill,
    required this.knob,
  });

  final double value;
  final Color track;
  final Color fill;
  final Color knob;

  @override
  void paint(Canvas canvas, Size size) {
    const h = 6.0, k = 8.0;
    final y = size.height / 2;
    final left = k, right = size.width - k;
    final x = left + (right - left) * value;
    final r = const Radius.circular(h / 2);
    canvas
      ..drawRRect(
        RRect.fromLTRBR(left, y - h / 2, right, y + h / 2, r),
        Paint()..color = track,
      )
      ..drawRRect(
        RRect.fromLTRBR(left, y - h / 2, x, y + h / 2, r),
        Paint()..color = fill,
      )
      ..drawCircle(Offset(x, y), k, Paint()..color = knob);
  }

  @override
  bool shouldRepaint(_VolumePainter old) =>
      old.value != value ||
      old.track != track ||
      old.fill != fill ||
      old.knob != knob;
}
