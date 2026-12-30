import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../build_failure.dart';
import '../mdi_icon.dart';
import '../theme.dart';
import 'cover_card.dart';
import 'cover_more_info.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'dial_cards.dart';
import 'glass_material.dart';
import 'group_members.dart';
import 'wood_material.dart';
import 'light_more_info.dart';
import 'map_card.dart';
import 'more_info_history.dart';
import 'fan_card.dart';
import 'vacuum_card.dart';
import 'vacuum_rooms.dart';

export 'cover_more_info.dart' show coverHasPosition;
export 'light_more_info.dart' show kelvinColor;

/// The more info dialog of the entity in
/// [NativeDashboardManager.moreInfo], over the native dashboards. A hold on
/// a card opens it, and a tap where the card has nothing to toggle. Its
/// control words are Home Assistant's own, in the app's language.
class NativeMoreInfoLayer extends StatelessWidget {
  const NativeMoreInfoLayer({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: manager.moreInfo,
    builder: (context, id, _) => id == null
        ? const SizedBox.shrink()
        // It fills the room it is given rather than position itself: a
        // dashboard UI scale other than 100% sets it in a scaled box, not
        // directly in a Stack.
        : SizedBox.expand(
            // A dialog that could not be drawn says so and closes on a
            // tap, rather than leave a gray screen only Back clears.
            child: BuildFailureScope(
              note: l10n(context).nativeDashboardMoreInfoFailed,
              onTap: manager.closeMoreInfo,
              child: RepaintBoundary(
                child: MoreInfoDialog(
                  key: ValueKey(id),
                  manager: manager,
                  entityId: id,
                ),
              ),
            ),
          ),
  );
}

class MoreInfoDialog extends StatefulWidget {
  const MoreInfoDialog({
    super.key,
    required this.manager,
    required this.entityId,
  });

  final NativeDashboardManager manager;
  final String entityId;

  @override
  State<MoreInfoDialog> createState() => _MoreInfoDialogState();
}

/// The room above the dialog's first row and under its last, and on
/// either side of the line over the state.
const _footGap = 16.0;

class _MoreInfoDialogState extends State<MoreInfoDialog> {
  late final Future<String?> _area = widget.manager.areaName(widget.entityId);

  /// What a light's big control sets: `brightness`, `color` or `temp`.
  String _lightControl = 'brightness';

  /// Whether a cover's controls set its tilt rather than its position.
  bool _tiltPicked = false;

  /// The registry entry of a light or a cover, which holds a light's
  /// favorite colors and a group's members, and whether Home Assistant has
  /// answered.
  Map<String, Object?>? _entry;
  bool _entryRead = false;

  /// The members of the group in the dialog, and which of them Home
  /// Assistant hides, null until it has said.
  List<String> _members = const [];
  Set<String>? _hiddenMembers;

  /// The map of a person or a tracker: a Map card of the one entity, which
  /// follows it as it moves.
  late final _map = DashboardCard.fromJson({
    'type': 'map',
    'entities': [widget.entityId],
    'auto_fit': true,
  }, 'more-info-map');

  NativeDashboardManager get m => widget.manager;
  late Listenable _watched = _buildWatched();

  Listenable _buildWatched() => Listenable.merge([
    m.entities.watch(widget.entityId),
    m.words,
    m.precisions,
    m.moreInfoHistory,
  ]);

  @override
  void initState() {
    super.initState();
    if (const {'light', 'cover'}.contains(widget.entityId.split('.').first)) {
      // Asked with the area, which reads the same entry.
      unawaited(
        m.registryEntry(widget.entityId).catchError((Object _) => null).then((
          entry,
        ) {
          if (!mounted) return;
          setState(() {
            _entry = entry;
            _entryRead = true;
          });
        }),
      );
    }
  }

  @override
  void didUpdateWidget(MoreInfoDialog old) {
    super.didUpdateWidget(old);
    if (old.entityId != widget.entityId || old.manager != widget.manager) {
      _watched = _buildWatched();
    }
  }

  @override
  void dispose() {
    m.releaseEntities(this);
    super.dispose();
  }

  /// The control a light shows large: the one picked, while the light
  /// still offers it.
  String _lightControlOf(EntityState? s) => switch (_lightControl) {
    'color' when lightSupportsColor(s) => 'color',
    'temp' when lightSupportsTemperature(s) => 'temp',
    _ => 'brightness',
  };

  /// Whether a cover's controls set its tilt: picked, while the cover still
  /// tilts, or the only thing the cover does.
  bool _tiltShown(EntityState? s) =>
      coverTilts(s) && (_tiltPicked || !coverMoves(s));

  /// The entities to list under a group's controls: its members that Home
  /// Assistant does not hide, as its own more info lists them. Their
  /// states are kept live while the dialog is up.
  List<String> _membersOf(EntityState? s) {
    final ids = _entryRead ? groupMembers(s, _entry) : const <String>[];
    if (!listEquals(ids, _members)) {
      _members = ids;
      _hiddenMembers = null;
      m.holdEntities(this, ids.toSet());
      unawaited(
        m.hiddenEntities(ids).catchError((Object _) => const <String>{}).then((
          hidden,
        ) {
          if (!mounted || !identical(_members, ids)) return;
          setState(() => _hiddenMembers = hidden);
        }),
      );
    }
    final hidden = _hiddenMembers;
    if (hidden == null) return const [];
    return [
      for (final id in ids)
        if (!hidden.contains(id)) id,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final screen = screenClassOf(size);
    final metrics = DashboardMetrics.of(
      screen,
    ).withTextScale(m.textScaleOf(m.viewOnScreen));
    final t = DashboardTheme.of(context, id: m.skinOnScreen);
    // The dashboard on screen, for the name its entities go by.
    // Its lights fade as those of the card that opened it.
    final scope = CardScope(
      m,
      t,
      metrics,
      dashboard: m.dashboardOnScreen,
      transition: m.moreInfoTransition,
    );
    // The dialog is a card of the theme: its surface and its colors.
    final panelColor = t.dialog ?? t.card;
    final dialog = Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: m.closeMoreInfo,
              // A lighter scrim on glass, so its colors still show.
              child: ColoredBox(
                color: t.glass
                    ? const Color(0x4D000000)
                    : const Color(0x8A000000),
              ),
            ),
          ),
        ),
        ListenableBuilder(
          listenable: _watched,
          builder: (context, _) {
            final s = m.entities.watch(widget.entityId).value;
            final phone = screen == ScreenClass.phone;
            final short = moreInfoShort(size);
            final domain = s?.domain ?? widget.entityId.split('.').first;
            final compactClimate = short && !phone && domain == 'climate';
            final dialogWidth = math.min(
              compactClimate ? 540.0 : 460.0,
              size.width - 32,
            );
            final content = _content(
              context,
              scope,
              s,
              size,
              screen,
              dialogWidth,
            );
            // A notebook dialog is a sheet of paper, nearly square.
            final round = t.sketch
                ? 6.0
                : t.wood
                ? 20.0
                : 28.0;
            final radius = phone
                ? BorderRadius.vertical(top: Radius.circular(round))
                : BorderRadius.circular(round);
            final vPad = compactClimate ? 12.0 : _footGap;
            Widget panel = RepaintBoundary(
              child: Material(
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
                // The history and close buttons keep the dialog's top right
                // corner on every layout. The header leaves room for them.
                child: Stack(
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: size.height - (phone ? 48 : 32),
                      ),
                      child: SingleChildScrollView(
                        padding: phone
                            ? const EdgeInsets.fromLTRB(24, 12, 24, _footGap)
                            : EdgeInsets.fromLTRB(28, vPad, 28, vPad),
                        child: content,
                      ),
                    ),
                    Positioned(
                      // In line with the area and the name.
                      top: phone ? 12 : _footGap - 8,
                      right: phone ? 8 : 12,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _HistoryButton(scope: scope),
                          IconButton(
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).closeButtonTooltip,
                            color: t.muted,
                            onPressed: m.closeMoreInfo,
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
            // Glass bends and frosts what lies under the dialog, as the
            // cards do with what lies under them: the dashboard, held still
            // while the dialog is up, so one picture of it is enough.
            if (t.glass) {
              panel = GlassBody(
                radius: radius,
                tint: panelColor,
                fallback: BoxDecoration(
                  color: panelColor,
                  borderRadius: radius,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .22),
                  ),
                ),
                child: panel,
              );
            }
            // Notebook draws its frame by hand, like its cards.
            if (t.sketch) {
              panel = CustomPaint(
                foregroundPainter: SketchBoxPainter(
                  color: t.cardBorder,
                  width: 1.8,
                ),
                child: panel,
              );
            }
            // A Wood dialog is a panel of the cards' wood, higher above
            // the page than they are.
            if (t.wood) {
              panel = WoodBody(
                dark: !t.daylight,
                radius: radius,
                raised: 2,
                child: panel,
              );
            }
            if (phone) {
              return Align(alignment: Alignment.bottomCenter, child: panel);
            }
            return Center(
              child: SizedBox(width: dialogWidth, child: panel),
            );
          },
        ),
      ],
    );
    // Glass is dark whatever the app's theme: its chips and buttons too.
    final base = t.glass ? buildTheme(Brightness.dark) : Theme.of(context);
    return Theme(
      data: dashboardMaterialTheme(
        t.glass
            ? base
            : base.copyWith(
                // Switches, menus and fields in the theme's colors.
                colorScheme: base.colorScheme.copyWith(
                  primary: t.primary,
                  surface: t.card,
                  onSurface: t.text,
                  onSurfaceVariant: t.muted,
                  surfaceContainerHigh: t.card,
                  surfaceContainerHighest: t.box,
                  outlineVariant: t.cardBorder,
                ),
              ),
        t,
      ),
      // The picture the dialog's glass looks through is taken once, when
      // the dialog comes up.
      child: t.glass ? GlassStill(child: dialog) : dialog,
    );
  }

  Widget _content(
    BuildContext context,
    CardScope scope,
    EntityState? s,
    Size size,
    ScreenClass screen,
    double dialogWidth,
  ) {
    final t = scope.theme;
    final phone = screen == ScreenClass.phone;
    final short = moreInfoShort(size);
    final domain = s?.domain ?? widget.entityId.split('.').first;
    final compactClimate = short && domain == 'climate';
    final gap = compactClimate ? 10.0 : 20.0;
    final footGap = compactClimate ? 10.0 : _footGap;
    final color = t.domainColor(s);
    // The tall control: brightness, position, a toggle or a temperature.
    final sliderHeight = math.min(phone ? 280.0 : 320.0, size.height - 420);
    // The room the dialog's content has across.
    final across = (phone ? size.width : dialogWidth) - (phone ? 48 : 56);
    final big = _big(
      context,
      scope,
      s,
      domain,
      color,
      sliderHeight,
      short,
      across,
    );
    final controls = _controls(context, scope, s, domain, color, short);
    // The area above the name, as Home Assistant's dialog shows it.
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Back to the group this entity was opened from.
        if (m.moreInfoFromGroup)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Transform.translate(
              offset: const Offset(-8, -4),
              child: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                color: t.muted,
                onPressed: scope.tapped(m.moreInfoBack),
                icon: const BackButtonIcon(),
              ),
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FutureBuilder<String?>(
                future: _area,
                builder: (context, snap) {
                  final name = snap.data;
                  if (name == null || name.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: t.muted,
                    ),
                  );
                },
              ),
              Text(
                scope.nameOf(s) ?? widget.entityId,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: t.text,
                ),
              ),
            ],
          ),
        ),
        // The history and close buttons sit over this corner of the dialog.
        const SizedBox(width: 88),
      ],
    );
    final grab = Center(
      child: Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: t.muted.withValues(alpha: .4),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
    if (m.moreInfoHistory.value) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (phone) grab,
          header,
          MoreInfoHistory(
            scope: scope,
            entityId: widget.entityId,
            state: s,
            // A short screen's graph gives way to what is around it.
            graphHeight: short ? (size.height - 310).clamp(120, 170) : 190,
            rows: short ? 4 : 5,
          ),
        ],
      );
    }
    // The state and how long it has held, under a line, with as much room
    // above the line as under the words.
    final word = _stateWord(scope, s);
    final since = s?.lastChanged;
    final footer = s == null || (word.isEmpty && since == null)
        ? const SizedBox(height: 8)
        : Container(
            margin: EdgeInsets.only(top: footGap),
            padding: EdgeInsets.only(top: footGap),
            decoration: BoxDecoration(
              // The text color, faint, as Home Assistant draws its
              // dividers: it reads as a line on either theme.
              border: Border(
                top: BorderSide(color: t.text.withValues(alpha: .1)),
              ),
            ),
            child: since == null
                ? Text(
                    word,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, color: t.muted),
                  )
                : RepaintBoundary(
                    child: ChangedAgoBuilder(
                      since: since,
                      preview: scope.preview,
                      builder: (context, ago) => Text(
                        word.isEmpty ? ago : '$word · $ago',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, color: t.muted),
                      ),
                    ),
                  ),
          );
    // Stacked, in Home Assistant's order: the header, the tall control,
    // the buttons, then the state.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (phone) grab,
        header,
        if (big != null) ...[
          SizedBox(height: gap),
          short ? big : Center(child: big),
        ],
        for (final c in controls) ...[SizedBox(height: gap), c],
        footer,
      ],
    );
  }

  /// The state of [s] in Home Assistant's words for the dialog footer.
  String _stateWord(CardScope scope, EntityState? s) {
    if (s == null) return '';
    // The box above it has the whole value.
    if (takesTypedValue(s.entityId) && s.state != 'unavailable') return '';
    // Their level shows on the control above it.
    return const {'light', 'cover', 'fan'}.contains(s.domain)
        ? scope.manager.stateWord(
            s.domain,
            s.state,
            deviceClass: s.deviceClass,
          )
        : stateText(scope, s);
  }

  Widget? _big(
    BuildContext context,
    CardScope scope,
    EntityState? s,
    String domain,
    Color color,
    double height,
    bool across,
    double width,
  ) {
    final t = scope.theme;
    final id = widget.entityId;
    final off = s == null || s.unavailable;
    switch (domain) {
      case 'light':
        final on = s?.state == 'on';
        void turnOn(Map<String, Object?> data) => unawaited(
          scope.run({
            'action': 'perform-action',
            'perform_action': 'light.turn_on',
            'target': {'entity_id': id},
            'data': data,
          }),
        );
        switch (_lightControlOf(s)) {
          // Home Assistant's color wheel, in the room the slider takes so
          // the dialog keeps its height, or a smaller one on a short
          // screen.
          case 'color':
            final room = across ? 200.0 : height + 52;
            return SizedBox(
              height: math.min(room, math.max(width, 120)),
              child: Center(
                child: LightColorWheel(
                  feel: scope.feedback,
                  theme: t,
                  diameter: math.max(
                    120,
                    [room, width, 320.0].reduce(math.min),
                  ),
                  value: lightHueSaturation(s),
                  label: _colorLabel,
                  enabled: !off,
                  onDone: (hs) => turnOn({
                    'hs_color': [hs.$1.round(), hs.$2.round()],
                  }),
                ),
              ),
            );
          // Warm to cool: from the top down, as Home Assistant draws it,
          // or from the left on a short screen.
          case 'temp':
            final (lo, hi) = lightKelvinRange(s);
            int kelvin(double v) {
              final k = across ? lo + (hi - lo) * v : hi - (hi - lo) * v;
              return ((k / 50).round() * 50).clamp(lo.ceil(), hi.floor());
            }
            final k = s?.attributes['color_temp_kelvin'];
            final shows =
                on && s?.attributes['color_mode'] == 'color_temp' && k is num;
            final at = shows ? ((k - lo) / (hi - lo)).clamp(0, 1) : .5;
            return _BigSlider(
              key: const ValueKey('temp'),
              feel: scope.feedback,
              theme: t,
              color: color,
              height: height,
              across: across,
              gradient: [
                for (var i = 0; i <= 6; i++)
                  kelvinColor(
                    (across ? lo + (hi - lo) * i / 6 : hi - (hi - lo) * i / 6)
                        .round(),
                  ),
              ],
              unset: !shows,
              value: (across ? at : 1 - at).toDouble(),
              label: _tempLabel,
              enabled: !off,
              onDone: (v) => turnOn({'color_temp_kelvin': kelvin(v)}),
              shown: (v) => '${kelvin(v)} K',
            );
        }
        if (!lightHasBrightness(s)) break;
        final b = s?.attributes['brightness'];
        return _BigSlider(
          key: const ValueKey('brightness'),
          feel: scope.feedback,
          theme: t,
          color: color,
          height: height,
          across: across,
          value: on ? (b is num ? (b / 255).clamp(0, 1).toDouble() : 1) : 0,
          label: _brightnessLabel,
          enabled: !off,
          onDone: (v) {
            final pct = (v * 100).round();
            unawaited(
              scope.run({
                'action': 'perform-action',
                'perform_action': pct == 0 ? 'light.turn_off' : 'light.turn_on',
                'target': {'entity_id': id},
                if (pct > 0) 'data': {'brightness_pct': pct},
              }),
            );
          },
          shown: (v) => on || v > 0
              ? '${(v * 100).round()}%'
              : m.stateWord('light', 'off'),
        );
      case 'cover':
        // The cover itself, as Home Assistant draws it: open as far as it
        // is, its edge dragged to where it should go. Or its slats, turned
        // as far as they are, while the controls set the tilt.
        final tilt = _tiltShown(s);
        final slats = coverTilt(s);
        final stateWord = s == null
            ? ''
            : m.stateWord('cover', s.state, deviceClass: s.deviceClass);
        return _CoverWindow(
          key: ValueKey(tilt ? 'tilt' : 'position'),
          feel: scope.feedback,
          theme: t,
          color: color,
          height: height,
          across: across,
          tilt: tilt,
          opens: coverOpens(m.moreInfoOpens),
          positioned: tilt ? coverHasTiltPosition(s) : coverHasPosition(s),
          value: tilt ? slats ?? .5 : coverPosition(s),
          known: !tilt || slats != null,
          word: tilt && slats != null
              ? '${(slats * 100).round()}%'
              : stateWord,
          label: tilt ? _tiltLabel : _positionLabel,
          enabled: !off,
          onDone: (v) {
            final (service, data) = coverSetService(s, v, tilt: tilt);
            unawaited(
              scope.run({
                'action': 'perform-action',
                'perform_action': service,
                'target': {'entity_id': id},
                'data': ?data,
              }),
            );
          },
        );
      // A fan that takes a speed: a bar across its speeds, off at the
      // start. One that takes none keeps the big toggle.
      case 'fan' when fanHasSpeed(s):
        int speed(double v) => fanSpeedAt(s, v);
        return _BigSlider(
          key: const ValueKey('fan-speed'),
          feel: scope.feedback,
          theme: t,
          color: color,
          height: height,
          across: across,
          value: (fanPercentage(s) ?? 0) / 100,
          // On with no speed reported, as in a preset mode such as auto.
          unset: fanPercentage(s) == null,
          label: m.attributeName('fan', 'percentage', 'Speed'),
          enabled: !off,
          snap: (v) => speed(v) / 100,
          onDone: (v) {
            if (s == null) return;
            unawaited(scope.run(fanSpeedAction(s, speed(v))));
          },
          shown: (v) =>
              speed(v) > 0 ? '${speed(v)}%' : m.stateWord('fan', 'off'),
        );
      case 'climate':
        return _Thermostat(
          manager: m,
          theme: t,
          state: s,
          color: color,
          compact: across,
        );
      // A person or a tracker that says where it is: on a map, as in Home
      // Assistant's dialog. The line under it has the state. A tap on the
      // marker opens nothing, since its more info is this one.
      case 'person' || 'device_tracker' when mapHasPosition(s):
        return SizedBox(
          width: width,
          height: moreInfoMapHeight(MediaQuery.sizeOf(context)),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.sketch ? 4 : 16),
            child: MapView(
              card: _map,
              scope: scope,
              interactive: true,
              tappable: false,
              fullscreen: true,
            ),
          ),
        );
      case 'scene' || 'script' || 'button' || 'input_button':
        return null;
      // An input select's options, the one picked checked.
      case 'input_select' || 'select'
          when s != null && selectOptions(s).isNotEmpty:
        return _OptionList(
          scope: scope,
          options: selectOptions(s),
          current: s.state,
          color: color,
          height: height,
          enabled: !off,
          onPick: (o) => pickSelectOption(scope, s, o),
        );
      // A text or a number, whole, which a tap edits.
      case 'input_text' || 'text' || 'input_number' || 'number'
          when s != null && s.state != 'unavailable':
        return _ValueBox(scope: scope, state: s, width: width);
    }
    if (toggleDomains.contains(domain) || domain == 'light') {
      return _BigToggle(
        feel: scope.feedback,
        theme: t,
        color: color,
        height: height,
        across: across,
        on: entityIsActive(s),
        enabled: !off,
        // Home Assistant's two buttons when it cannot tell the state.
        split: s?.state == 'unknown' || s?.attributes['assumed_state'] == true,
        onIcon: switch (domain) {
          'lock' => 'mdi:lock-open-variant',
          'light' => 'mdi:lightbulb-on',
          _ => s?.icon ?? domainIcon(s, fallbackDomain: domain),
        },
        offIcon: switch (domain) {
          'lock' => 'mdi:lock',
          'light' => 'mdi:lightbulb-off',
          _ => 'mdi:power',
        },
        onLabel: domain == 'lock'
            ? m.serviceName('lock', 'unlock', 'Unlock')
            : m.serviceName(_serviceDomain(domain), 'turn_on', 'Turn on'),
        offLabel: domain == 'lock'
            ? m.serviceName('lock', 'lock', 'Lock')
            : m.serviceName(_serviceDomain(domain), 'turn_off', 'Turn off'),
        onSet: (on) => unawaited(
          scope.run({
            'action': 'perform-action',
            'perform_action': domain == 'lock'
                ? (on ? 'lock.unlock' : 'lock.lock')
                // A light's own service, which takes the seconds it
                // fades over.
                : '${domain == 'light' ? 'light' : 'homeassistant'}'
                      '.${on ? 'turn_on' : 'turn_off'}',
            'target': {'entity_id': id},
          }),
        ),
      );
    }
    // Anything else shows its state large.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        stateText(scope, s),
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w400,
          color: t.text,
        ),
      ),
    );
  }

  /// The domain whose services name a toggle: its own when Home Assistant
  /// has them, else Home Assistant's generic ones.
  String _serviceDomain(String domain) =>
      const {'switch', 'fan', 'input_boolean', 'automation'}.contains(domain)
      ? domain
      : 'homeassistant';

  List<Widget> _controls(
    BuildContext context,
    CardScope scope,
    EntityState? s,
    String domain,
    Color color,
    bool short,
  ) {
    final t = scope.theme;
    final id = widget.entityId;
    final off = s == null || s.unavailable;
    Map<String, Object?> call(String service, [Map<String, Object?>? data]) => {
      'action': 'perform-action',
      'perform_action': service,
      'target': {'entity_id': id},
      'data': ?data,
    };
    switch (domain) {
      case 'light':
        final temps = lightSupportsTemperature(s);
        final colors = lightSupportsColor(s);
        final on = s?.state == 'on';
        final control = _lightControlOf(s);
        // An on and off light has only the big toggle, as in Home
        // Assistant. The power button stands in for it under a slider.
        final dims = lightHasBrightness(s);
        // What the big control sets, as Home Assistant's buttons pick it.
        Widget pick(String which, String icon, String label) => _CtrlButton(
          feel: scope.feedback,
          theme: t,
          icon: icon,
          label: label,
          selected: control == which,
          onTap: () => setState(() => _lightControl = which),
        );
        final buttons = [
          if (dims)
            _CtrlButton(
              feel: scope.feedback,
              theme: t,
              icon: 'mdi:power',
              label: m.serviceName(
                'light',
                on ? 'turn_off' : 'turn_on',
                on ? 'Turn off' : 'Turn on',
              ),
              fill: on ? t.controls.onFill(color) : null,
              onTap: off
                  ? null
                  : () => unawaited(
                      scope.run(call(on ? 'light.turn_off' : 'light.turn_on')),
                    ),
            ),
          if (temps || colors)
            pick('brightness', 'mdi:brightness-6', _brightnessLabel),
          if (colors) pick('color', 'mdi:palette', _colorLabel),
          if (temps) pick('temp', 'mdi:thermometer', _tempLabel),
        ];
        // The light's favorite colors, read from Home Assistant when the
        // dialog opens. A row is kept for them until then.
        final favorites = _entryRead ? lightFavoriteColors(s, _entry) : null;
        final members = _membersOf(s);
        return [
          if (buttons.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final (i, b) in buttons.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  b,
                ],
              ],
            ),
          if (favorites == null && (temps || colors))
            const SizedBox(height: 40)
          else if (favorites != null && favorites.isNotEmpty)
            _Swatches(
              feel: scope.feedback,
              theme: t,
              swatches: [
                for (final f in favorites)
                  (
                    label: lightFavoriteLabel(f, s, _colorLabel),
                    color: lightFavoriteSwatch(f, s),
                    picked: lightFavoriteIsCurrent(f, s),
                    onTap: off
                        ? null
                        : () => unawaited(scope.run(call('light.turn_on', f))),
                  ),
              ],
            ),
          if (members.isNotEmpty)
            LightGroupMembers(scope: scope, members: members),
        ];
      // The power button under a fan's speed bar, as under a light's
      // brightness, with its oscillation and direction beside it and its
      // preset modes under them. A fan with no speed has the big toggle.
      case 'fan':
        final on = s?.state == 'on';
        final modes = fanPresetModes(s);
        final buttons = [
          if (fanHasSpeed(s))
            _CtrlButton(
              feel: scope.feedback,
              theme: t,
              icon: 'mdi:power',
              label: m.serviceName(
                'fan',
                on ? 'turn_off' : 'turn_on',
                on ? 'Turn off' : 'Turn on',
              ),
              fill: on ? t.controls.onFill(color) : null,
              onTap: off
                  ? null
                  : () => unawaited(
                      scope.run(call(on ? 'fan.turn_off' : 'fan.turn_on')),
                    ),
            ),
          for (final c in fanSwitches(s, fanControls(s)))
            _CtrlButton(
              feel: scope.feedback,
              theme: t,
              icon: c.icon,
              label: fanAttributeLabel(scope, c.field, c.value),
              fill: c.on ? t.controls.onFill(color) : null,
              onTap: off
                  ? null
                  : () =>
                        unawaited(scope.run(call('fan.${c.service}', c.data))),
            ),
        ];
        return [
          if (buttons.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 12,
              children: buttons,
            ),
          if (modes.isNotEmpty)
            FanPresetDropdown(
              scope: scope,
              state: s,
              modes: modes,
              title: m.attributeName('fan', 'preset_mode', 'Preset mode'),
            ),
        ];
      case 'cover':
        Widget button(String icon, String service, String fallback) =>
            _CtrlButton(
              feel: scope.feedback,
              theme: t,
              icon: icon,
              label: m.serviceName('cover', service, fallback),
              onTap: off
                  ? null
                  : () => unawaited(scope.run(call('cover.$service'))),
            );
        final tilt = _tiltShown(s);
        // What the controls set, as Home Assistant's two buttons pick it.
        Widget pick(bool which, String icon, String label) => _CtrlButton(
          feel: scope.feedback,
          theme: t,
          icon: icon,
          label: label,
          selected: tilt == which,
          onTap: () => setState(() => _tiltPicked = which),
        );
        final tiltButtons = coverTiltButtons(s);
        final members = _membersOf(s);
        return [
          if (coverMoves(s) && coverTilts(s))
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 12,
              children: [
                pick(false, 'mdi:arrow-up-down', _positionLabel),
                pick(true, 'mdi:angle-acute', _tiltLabel),
              ],
            ),
          if (tilt && tiltButtons.isNotEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 12,
              children: [
                for (final b in tiltButtons)
                  button(b.icon, b.service, b.fallback),
              ],
            ),
          // The icons the Cover card gives them, by the cover's kind.
          if (!tilt)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(coverOpenIcon(s, m.moreInfoOpens), 'open_cover', 'Open'),
                const SizedBox(width: 12),
                button('mdi:stop', 'stop_cover', 'Stop'),
                const SizedBox(width: 12),
                button(
                  coverCloseIcon(s, m.moreInfoOpens),
                  'close_cover',
                  'Close',
                ),
              ],
            ),
          if (members.isNotEmpty)
            CoverGroupMembers(scope: scope, members: members, tilt: tilt),
        ];
      // A vacuum's commands, as a Vacuum card's buttons, and its fan speed
      // under them.
      case 'vacuum':
        final commands = vacuumCommands(s);
        final speeds = vacuumFanSpeeds(s);
        final speed = s?.attributes['fan_speed'];
        return [
          if (commands.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final c in commands)
                  // Faded while it has nothing to do, as on the card.
                  Opacity(
                    opacity: c.enabled ? 1 : .45,
                    child: _CtrlButton(
                      feel: scope.feedback,
                      theme: t,
                      icon: c.icon,
                      label: m.serviceName('vacuum', c.service, c.fallback),
                      onTap: !c.enabled
                          ? null
                          // Rooms are picked first.
                          : c.name == 'clean_area'
                          ? () => unawaited(showVacuumRooms(context, scope, id))
                          : () => unawaited(
                              scope.run(call('vacuum.${c.service}')),
                            ),
                    ),
                  ),
              ],
            ),
          if (speeds.isNotEmpty)
            ModeDropdown(
              scope: scope,
              modes: speeds,
              current: speed is String && speed.isNotEmpty ? speed : null,
              label: (o) => m.attributeWord('vacuum', 'fan_speed', o),
              title: m.attributeName('vacuum', 'fan_speed', 'Fan speed'),
              featureIcon: 'mdi:fan',
              onPick: (o) => unawaited(
                scope.run(call('vacuum.set_fan_speed', {'fan_speed': o})),
              ),
              enabled: !off,
            ),
        ];
      case 'climate':
        final hvacModes = switch (s?.attributes['hvac_modes']) {
          final List list => list.whereType<String>().toList(),
          _ => const <String>[],
        };
        final features = s?.supportedFeatures;
        final selects = <Widget>[
          for (final type in const [
            'climate-preset-modes',
            'climate-fan-modes',
            'climate-swing-modes',
            'climate-swing-horizontal-modes',
          ])
            if (climateModeFeatures[type] case final spec?
                when features == null || features & spec.bit != 0)
              if (s?.attributes[spec.list] case final List raw)
                if ([
                      for (final item in raw)
                        if (item is String) item,
                    ]
                    case final modes when modes.isNotEmpty)
                  ModeDropdown(
                    key: ValueKey('climate-${spec.field}'),
                    scope: scope,
                    modes: modes,
                    current: switch (s?.attributes[spec.field]) {
                      final String v when v.isNotEmpty => v,
                      _ => null,
                    },
                    label: (o) => m.attributeWord('climate', spec.field, o),
                    title: climateModeTitle(m, spec),
                    featureIcon: spec.featureIcon,
                    icon: spec.icon,
                    onPick: (o) {
                      scope.feedback(TouchFeedback.tap);
                      unawaited(
                        scope.run(
                          call('climate.${spec.service}', {spec.field: o}),
                        ),
                      );
                    },
                    enabled: !off,
                  ),
        ];
        return [
          if (hvacModes.isNotEmpty)
            Wrap(
              alignment: WrapAlignment.center,
              spacing: short ? 6 : 8,
              runSpacing: short ? 6 : 8,
              children: [
                for (final mode in hvacModes)
                  ChoiceChip(
                    label: Text(m.stateWord('climate', mode)),
                    selected: s?.state == mode,
                    visualDensity: short ? VisualDensity.compact : null,
                    materialTapTargetSize: short
                        ? MaterialTapTargetSize.shrinkWrap
                        : null,
                    // On Wood a chip is a well cut into the panel, and the
                    // mode that is on an inlay in the thermostat's color.
                    // The well is mixed with the panel's color here: a chip
                    // is drawn over the app's canvas color, which a
                    // see-through well would show.
                    color: t.wood
                        ? WidgetStateProperty.resolveWith(
                            (states) => states.contains(WidgetState.selected)
                                ? t.controls.onFill(color)
                                : Color.alphaBlend(t.controls.fill, t.card),
                          )
                        : null,
                    checkmarkColor: t.wood ? t.controls.onIcon(color) : null,
                    side: t.wood
                        ? BorderSide(color: t.controls.rim ?? t.cardBorder)
                        : null,
                    labelStyle: t.wood
                        ? TextStyle(
                            color: s?.state == mode
                                ? t.controls.onIcon(color)
                                : t.text,
                            shadows: const [],
                          )
                        : null,
                    onSelected: off
                        ? null
                        : (_) {
                            scope.feedback(TouchFeedback.tap);
                            unawaited(
                              scope.run(
                                call('climate.set_hvac_mode', {
                                  'hvac_mode': mode,
                                }),
                              ),
                            );
                          },
                  ),
              ],
            ),
          if (selects.length == 1)
            selects.single
          else if (short && selects.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                for (var i = 0; i < selects.length; i += 2)
                  if (i + 1 < selects.length)
                    Row(
                      spacing: 10,
                      children: [
                        Expanded(child: selects[i]),
                        Expanded(child: selects[i + 1]),
                      ],
                    )
                  else
                    selects[i],
              ],
            )
          else if (selects.isNotEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: selects,
            ),
        ];
      case 'scene' || 'script' || 'button' || 'input_button':
        final (service, fallback) = switch (domain) {
          'button' || 'input_button' => ('press', 'Press'),
          _ => ('turn_on', 'Turn on'),
        };
        return [
          FilledButton.icon(
            onPressed: off && domain != 'scene' && domain != 'script'
                ? null
                : scope.tapped(
                    () => unawaited(scope.run(call('$domain.$service'))),
                  ),
            icon: const Icon(Icons.play_arrow),
            label: Text(m.serviceName(domain, service, fallback)),
          ),
        ];
    }
    return const [];
  }

  String get _tempLabel => m.serviceName(
    'light',
    'turn_on',
    'Color temperature',
    field: 'color_temp_kelvin',
  );

  String get _colorLabel =>
      m.serviceName('light', 'turn_on', 'Color', field: 'rgb_color');

  String get _brightnessLabel =>
      m.serviceName('light', 'turn_on', 'Brightness', field: 'brightness_pct');

  String get _positionLabel =>
      m.attributeName('cover', 'current_position', 'Position');

  String get _tiltLabel =>
      m.attributeName('cover', 'current_tilt_position', 'Tilt position');
}

/// Whether the screen is too short for the dialog's tall sliders and
/// toggles, such as an Echo Show in landscape: they lie across instead.
bool moreInfoShort(Size size) =>
    screenClassOf(size) == ScreenClass.compact ||
    (size.width > size.height && size.height < 720);

/// How tall the map in a person's or a tracker's more info is on a screen
/// of [size]: what a short screen such as an Echo Show's leaves between the
/// name and the state.
double moreInfoMapHeight(Size size) => (size.height - 230).clamp(140.0, 280.0);

/// The domains the dialog switches with one big toggle.
const toggleDomains = {
  'switch',
  'input_boolean',
  'fan',
  'automation',
  'siren',
  'humidifier',
  'lock',
};

/// The time [changedAgo] goes by. Tests set their own.
@visibleForTesting
DateTime Function() changedAgoClock = DateTime.now;

/// How long ago [since] was, in the app's words: "just now",
/// "12 minutes ago".
String changedAgo(BuildContext context, DateTime since) {
  final l = l10n(context);
  final s = changedAgoClock().difference(since).inSeconds;
  if (s < 10) return cameraText(context, 'just now');
  if (s < 60) return l.cameraSecondsAgo('$s');
  final min = s ~/ 60;
  if (min < 60) {
    return min == 1
        ? cameraText(context, '1 minute ago')
        : l.cameraMinutesAgo('$min');
  }
  final h = min ~/ 60;
  if (h < 24) {
    return h == 1 ? cameraText(context, '1 hour ago') : l.cameraHoursAgo('$h');
  }
  final d = h ~/ 24;
  return d == 1 ? cameraText(context, '1 day ago') : l.cameraDaysAgo('$d');
}

/// Identifies the [changedAgo] bucket for [since] at [now] without reading
/// localizations. Two moments share a bucket if and only if [changedAgo]
/// produces the same text for them.
int changedAgoBucket(DateTime since, [DateTime? now]) {
  final s = (now ?? changedAgoClock()).difference(since).inSeconds;
  if (s < 10) return 0;
  if (s < 60) return s;
  if (s < 3600) return 60 + s ~/ 60;
  if (s < 86400) return 3600 + s ~/ 3600;
  return 86400 + s ~/ 86400;
}

/// How long from [now] until [changedAgo] for [since] changes to its next
/// step: 10 seconds after [since], each second up to a minute, then each
/// minute, hour and day.
Duration changedAgoNextDelay(DateTime since, [DateTime? now]) {
  final elapsed = (now ?? changedAgoClock()).difference(since);
  final s = elapsed.inSeconds;
  final nextStep = s < 10
      ? const Duration(seconds: 10)
      : s < 60
      ? Duration(seconds: s + 1)
      : s < 3600
      ? Duration(minutes: s ~/ 60 + 1)
      : s < 86400
      ? Duration(hours: s ~/ 3600 + 1)
      : Duration(days: s ~/ 86400 + 1);
  final wait = nextStep - elapsed + const Duration(milliseconds: 5);
  return wait < const Duration(milliseconds: 5)
      ? const Duration(milliseconds: 5)
      : wait;
}

class _AppResumeNotifier extends ChangeNotifier with WidgetsBindingObserver {
  int _listeners = 0;

  @override
  void addListener(VoidCallback listener) {
    if (_listeners == 0) WidgetsBinding.instance.addObserver(this);
    _listeners++;
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _listeners--;
    if (_listeners == 0) WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) notifyListeners();
  }
}

/// Fires when the app resumes from background or hardware sleep so visible
/// relative timestamps catch up after monotonic timers were paused.
final Listenable changedAgoResumed = _AppResumeNotifier();

/// Builds [builder] with [changedAgo] for [since] and updates only at the
/// boundaries where that text changes while on screen. Under a covering
/// screensaver, on an offstage view or in an editor preview ([preview]), no
/// timer runs and the text catches up as soon as [TickerMode] enables again.
class ChangedAgoBuilder extends StatefulWidget {
  const ChangedAgoBuilder({
    super.key,
    required this.since,
    this.preview = false,
    required this.builder,
  });

  final DateTime? since;
  final bool preview;
  final Widget Function(BuildContext context, String ago) builder;

  @visibleForTesting
  static int debugActiveTimers = 0;

  @override
  State<ChangedAgoBuilder> createState() => _ChangedAgoBuilderState();
}

class _ChangedAgoBuilderState extends State<ChangedAgoBuilder> {
  Timer? _tick;
  bool _shown = false;
  bool _listeningResume = false;
  int? _drawnBucket;
  int _earlyRetries = 0;

  void _setListeningResume(bool want) {
    if (want == _listeningResume) return;
    _listeningResume = want;
    if (want) {
      changedAgoResumed.addListener(_onResumed);
    } else {
      changedAgoResumed.removeListener(_onResumed);
    }
  }

  void _clearTick() {
    if (_tick != null) {
      _tick!.cancel();
      _tick = null;
      ChangedAgoBuilder.debugActiveTimers--;
    }
  }

  void _arm(DateTime since, DateTime now, {Duration minWait = Duration.zero}) {
    _clearTick();
    var wait = changedAgoNextDelay(since, now);
    if (wait < minWait) wait = minWait;
    ChangedAgoBuilder.debugActiveTimers++;
    _tick = Timer(wait, _onTick);
  }

  void _onTick() {
    if (_tick != null) {
      _tick = null;
      ChangedAgoBuilder.debugActiveTimers--;
    }
    if (!mounted || !_shown || widget.since == null) return;
    final since = widget.since!;
    final now = changedAgoClock();
    if (changedAgoBucket(since, now) != _drawnBucket) {
      _earlyRetries = 0;
      setState(() {});
    } else {
      _earlyRetries++;
      _arm(
        since,
        now,
        minWait: Duration(milliseconds: 16 << _earlyRetries.clamp(0, 12)),
      );
    }
  }

  void _onResumed() {
    if (!mounted || !_shown || widget.since == null) return;
    _clearTick();
    _earlyRetries = 0;
    final since = widget.since!;
    final now = changedAgoClock();
    if (changedAgoBucket(since, now) != _drawnBucket) {
      setState(() {});
    } else {
      _arm(since, now);
    }
  }

  void _syncVisibility() {
    final active = !widget.preview && TickerMode.valuesOf(context).enabled;
    _shown = active;
    _setListeningResume(active && widget.since != null);
    if (!active || widget.since == null) {
      _clearTick();
      _earlyRetries = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncVisibility();
  }

  @override
  void didUpdateWidget(ChangedAgoBuilder old) {
    super.didUpdateWidget(old);
    if (old.since != widget.since || old.preview != widget.preview) {
      _clearTick();
      _earlyRetries = 0;
    }
    _syncVisibility();
  }

  @override
  void dispose() {
    _clearTick();
    _setListeningResume(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final since = widget.since;
    if (since == null) {
      _drawnBucket = null;
      return widget.builder(context, '');
    }
    final now = changedAgoClock();
    _drawnBucket = changedAgoBucket(since, now);
    if (_shown && _tick == null) {
      _arm(since, now);
    }
    return widget.builder(context, changedAgo(context, since));
  }
}

/// A tall slider: brightness or position. It follows the finger and
/// [onDone] runs once when the finger lifts.
class _BigSlider extends StatefulWidget {
  const _BigSlider({
    super.key,
    this.gradient,
    this.unset = false,
    required this.feel,
    required this.across,
    required this.theme,
    required this.color,
    required this.height,
    required this.value,
    required this.label,
    required this.enabled,
    required this.onDone,
    required this.shown,
    this.snap,
  });

  /// Plays the haptics and the theme's sound for a touch.
  final ValueChanged<TouchFeedback> feel;

  final DashboardTheme theme;
  final Color color;
  final double height;
  final double value;
  final String label;
  final bool enabled;
  final ValueChanged<double> onDone;
  final String Function(double value) shown;

  /// Where a pick at a value comes to rest, for a bar with fixed stops
  /// such as a fan's speeds: the bar settles there when the finger lifts.
  final double Function(double value)? snap;

  /// Lies across, full width, on a short screen.
  final bool across;

  /// The colors along the bar, from its start to its end, for a slider
  /// that picks among them, such as a color temperature: the bar shows
  /// them all and a handle marks the value, in place of a fill.
  final List<Color>? gradient;

  /// The value is not known, as a color temperature is while the light
  /// shows a color: no number and no handle until a touch picks one.
  final bool unset;

  @override
  State<_BigSlider> createState() => _BigSliderState();
}

class _BigSliderState extends State<_BigSlider> {
  double? _drag;
  late final _ticks = StepTicks(() => widget.feel(TouchFeedback.tick));

  /// Where the last pick went, shown until Home Assistant's state reaches
  /// it so the bar does not jump back while the light changes.
  double? _sent;

  @override
  void didUpdateWidget(_BigSlider old) {
    super.didUpdateWidget(old);
    if (_sent != null && (widget.value - _sent!).abs() < .02) _sent = null;
    if (old.value != widget.value && _drag == null) _sent = null;
  }

  void _done(double picked) {
    final snap = widget.snap;
    final v = snap?.call(picked) ?? picked;
    setState(() {
      _drag = null;
      // A stop the bar is already at changes no state to wait for.
      _sent = snap != null && (widget.value - v).abs() < .02 ? null : v;
    });
    widget.onDone(v);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme, ctl = t.controls;
    final value = _drag ?? _sent ?? widget.value;
    final across = widget.across;
    final gradient = widget.gradient;
    final known = !widget.unset || _drag != null || _sent != null;
    final text = known ? widget.shown(value) : '';
    // The unit after the number, smaller: a percent sign or kelvin.
    final unit = text.endsWith('%')
        ? '%'
        : text.endsWith(' K')
        ? ' K'
        : '';
    final number = text.substring(0, text.length - unit.length);
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: number),
              if (unit.isNotEmpty)
                TextSpan(
                  text: unit,
                  style: TextStyle(fontSize: 20, color: t.muted),
                ),
            ],
          ),
          style: TextStyle(fontSize: 40, height: 1, color: t.text),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            // Upright: 120 wide and as tall as the dialog allows. Across:
            // the dialog's width and 72 high.
            final w = across ? box.maxWidth : 120.0;
            final h = across ? 72.0 : widget.height;
            double at(Offset p) => across
                ? (p.dx / w).clamp(0, 1).toDouble()
                : (1 - p.dy / h).clamp(0, 1).toDouble();
            void move(Offset p) {
              final v = at(p);
              _ticks.move(v);
              setState(() => _drag = v);
            }

            void lifted() {
              if (!_ticks.end()) widget.feel(TouchFeedback.tap);
              _done(_drag ?? value);
            }

            void tapped(double v) {
              widget.feel(TouchFeedback.tap);
              _done(v);
            }

            final on = widget.enabled;
            return Semantics(
              slider: true,
              label: widget.label,
              value: text,
              increasedValue: widget.shown((value + .1).clamp(0, 1)),
              decreasedValue: widget.shown((value - .1).clamp(0, 1)),
              onIncrease: on ? () => tapped((value + .1).clamp(0, 1)) : null,
              onDecrease: on ? () => tapped((value - .1).clamp(0, 1)) : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: on && !across
                    ? (d) => move(d.localPosition)
                    : null,
                onVerticalDragUpdate: on && !across
                    ? (d) => move(d.localPosition)
                    : null,
                onVerticalDragEnd: on && !across ? (_) => lifted() : null,
                onHorizontalDragStart: on && across
                    ? (d) => move(d.localPosition)
                    : null,
                onHorizontalDragUpdate: on && across
                    ? (d) => move(d.localPosition)
                    : null,
                onHorizontalDragEnd: on && across ? (_) => lifted() : null,
                onTapUp: on ? (d) => tapped(at(d.localPosition)) : null,
                child: ClipRRect(
                  borderRadius: ctl.corners(Size(w, h)),
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: gradient == null
                              ? ColoredBox(color: ctl.track)
                              : DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: across
                                          ? Alignment.centerLeft
                                          : Alignment.bottomCenter,
                                      end: across
                                          ? Alignment.centerRight
                                          : Alignment.topCenter,
                                      colors: gradient,
                                    ),
                                  ),
                                ),
                        ),
                        if (gradient == null)
                          across
                              ? Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: w * value,
                                  child: ColoredBox(
                                    color: ctl.sliderFill(widget.color),
                                  ),
                                )
                              : Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 0,
                                  height: h * value,
                                  child: ColoredBox(
                                    color: ctl.sliderFill(widget.color),
                                  ),
                                ),
                        if (gradient != null && known)
                          // A handle across the bar, where the value is.
                          across
                              ? Positioned(
                                  top: 8,
                                  bottom: 8,
                                  left: (w * value - 4).clamp(6, w - 14),
                                  width: 8,
                                  child: _handle(),
                                )
                              : Positioned(
                                  left: 12,
                                  right: 12,
                                  bottom: (h * value - 4).clamp(6, h - 14),
                                  height: 8,
                                  child: _handle(),
                                )
                        else if (gradient == null)
                          across
                              ? Positioned(
                                  top: 22,
                                  bottom: 22,
                                  left: (w * value - 12).clamp(8, w - 12),
                                  width: 4,
                                  child: _knob(t),
                                )
                              : Positioned(
                                  left: 36,
                                  right: 36,
                                  bottom: (h * value - 12).clamp(8, h - 12),
                                  height: 4,
                                  child: _knob(t),
                                ),
                        // The rim on top, so the fill stays inside it.
                        if (ctl.rim != null)
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: ctl.shape(Size(w, h)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
      ),
    );
  }

  Widget _knob(DashboardTheme t) => DecoratedBox(
    decoration: BoxDecoration(
      color: t.controls.knob(widget.color),
      borderRadius: BorderRadius.circular(2),
    ),
  );

  /// White with a shadow, to read over any color of a gradient.
  Widget _handle() => const DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.all(Radius.circular(4)),
      boxShadow: [BoxShadow(color: Color(0x73000000), blurRadius: 4)],
    ),
  );
}

/// A cover as Home Assistant's more info draws it: a window, the cover
/// over it as far as it is closed, and the cover's edge as a line to drag
/// where it should go. A blind comes down from the top, a curtain closes
/// from both sides. Without a position the drag still runs, and the cover
/// snaps fully open or closed when let go. The percentage, or the state
/// without a position, sits above it.
///
/// With [tilt] it draws the cover's slats instead, turned as far as they
/// are, and a drag up opens them.
class _CoverWindow extends StatefulWidget {
  const _CoverWindow({
    super.key,
    this.tilt = false,
    this.known = true,
    required this.feel,
    required this.theme,
    required this.color,
    required this.height,
    required this.across,
    required this.opens,
    required this.positioned,
    required this.value,
    required this.word,
    required this.label,
    required this.enabled,
    required this.onDone,
  });

  final ValueChanged<TouchFeedback> feel;
  final DashboardTheme theme;
  final Color color;
  final double height;
  final bool across;

  /// Shows and sets the tilt of the slats rather than the position.
  final bool tilt;

  /// How it opens: `left`, `right`, `both`, `up` or `down`.
  final String opens;

  /// Whether [value] is what the cover reports. Without that, [word] shows
  /// in place of a percentage until a touch picks one.
  final bool known;

  /// Whether the cover takes a position: without one it snaps to the ends.
  final bool positioned;

  /// How far open it is, 0 closed to 1 open.
  final double value;
  final String word;
  final String label;
  final bool enabled;
  final ValueChanged<double> onDone;

  @override
  State<_CoverWindow> createState() => _CoverWindowState();
}

class _CoverWindowState extends State<_CoverWindow> {
  double? _drag;
  late final _ticks = StepTicks(() => widget.feel(TouchFeedback.tick));

  /// Where the last drag left it, until Home Assistant's state gets there.
  double? _sent;

  @override
  void didUpdateWidget(_CoverWindow old) {
    super.didUpdateWidget(old);
    if (_sent != null && (widget.value - _sent!).abs() < .02) _sent = null;
    if (old.value != widget.value && _drag == null) _sent = null;
  }

  void _done(double v) {
    // Without a position it goes all the way, one end or the other.
    final to = widget.positioned ? v : (v >= .5 ? 1.0 : 0.0);
    setState(() {
      _drag = null;
      _sent = to;
    });
    widget.onDone(to);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final value = _drag ?? _sent ?? widget.value;
    final percent = (value * 100).round();
    // A cover with a position says how far open it is, one without its
    // state. The line keeps its height either way, so nothing under it
    // moves while the cover is dragged.
    final showPercent =
        widget.positioned && (widget.known || _drag != null || _sent != null);
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
        SizedBox(
          height: 46,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  children: showPercent
                      ? [
                          TextSpan(text: '$percent'),
                          TextSpan(
                            text: '%',
                            style: TextStyle(fontSize: 20, color: t.muted),
                          ),
                        ]
                      : [TextSpan(text: widget.word)],
                ),
                maxLines: 1,
                style: TextStyle(
                  fontSize: showPercent ? 40 : 28,
                  height: 1.15,
                  color: t.text,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            final across = widget.across;
            final w = across ? math.min(box.maxWidth, 260.0) : 150.0;
            final h = across ? 112.0 : widget.height;
            // How far open a touch at [p] means, where the cover's edge
            // would be: from the side or the top it gathers on, or apart
            // from the middle for a pair.
            final x = ((p0) =>
                ((p0.dx - 10) / (w - 20)).clamp(0, 1).toDouble());
            final y = ((p0) =>
                ((p0.dy - 10) / (h - 20)).clamp(0, 1).toDouble());
            double at(Offset p) => switch (widget.tilt ? 'up' : widget.opens) {
              'both' =>
                ((p.dx - w / 2).abs() / (w / 2 - 10)).clamp(0, 1).toDouble(),
              'right' => x(p),
              'up' => 1 - y(p),
              'down' => y(p),
              _ => 1 - x(p),
            };
            // Without a position the cover's edge sticks to the ends as it
            // is dragged, fully open or fully closed.
            void move(Offset p) {
              final at0 = at(p);
              final v = widget.positioned ? at0 : (at0 >= .5 ? 1.0 : 0.0);
              _ticks.move(v);
              setState(() => _drag = v);
            }

            void lifted() {
              if (!_ticks.end()) widget.feel(TouchFeedback.tap);
              _done(_drag ?? value);
            }

            final on = widget.enabled;
            // Dragged across or up and down, as the cover moves.
            final curtain =
                !widget.tilt &&
                const {'left', 'right', 'both'}.contains(widget.opens);
            final glass = Color.alphaBlend(
              t.text.withValues(alpha: .05),
              t.controls.track,
            );
            return Semantics(
              slider: true,
              label: widget.label,
              value: showPercent ? '$percent%' : widget.word,
              increasedValue: widget.positioned
                  ? '${math.min(100, percent + 10)}%'
                  : '100%',
              decreasedValue: widget.positioned
                  ? '${math.max(0, percent - 10)}%'
                  : '0%',
              onIncrease: on
                  ? () => _done(
                      (value + (widget.positioned ? .1 : 1)).clamp(0, 1),
                    )
                  : null,
              onDecrease: on
                  ? () => _done(
                      (value - (widget.positioned ? .1 : 1)).clamp(0, 1),
                    )
                  : null,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: on && !curtain
                    ? (d) => move(d.localPosition)
                    : null,
                onVerticalDragUpdate: on && !curtain
                    ? (d) => move(d.localPosition)
                    : null,
                onVerticalDragEnd: on && !curtain ? (_) => lifted() : null,
                onHorizontalDragStart: on && curtain
                    ? (d) => move(d.localPosition)
                    : null,
                onHorizontalDragUpdate: on && curtain
                    ? (d) => move(d.localPosition)
                    : null,
                onHorizontalDragEnd: on && curtain ? (_) => lifted() : null,
                onTapUp: on
                    ? (d) {
                        widget.feel(TouchFeedback.tap);
                        _done(at(d.localPosition));
                      }
                    : null,
                child: CustomPaint(
                  size: Size(w, h),
                  painter: widget.tilt
                      ? _TiltPainter(
                          open: value,
                          frame: t.controls.track,
                          glass: glass,
                          slat: t.controls.sliderFill(widget.color),
                          rim: t.controls.rim,
                          corners: t.controls.corners(Size(w, h)),
                        )
                      : _CoverPainter(
                          open: value,
                          opens: widget.opens,
                          frame: t.controls.track,
                          glass: glass,
                          mullion: t.muted.withValues(alpha: .35),
                          cover: t.controls.sliderFill(widget.color),
                          line: t.controls.knob(widget.color),
                          rim: t.controls.rim,
                          corners: t.controls.corners(Size(w, h)),
                        ),
                ),
              ),
            );
          },
        ),
      ],
      ),
    );
  }
}

/// The window and the cover over it, [open] 0 closed to 1 open, gathering
/// the way [opens] says.
class _CoverPainter extends CustomPainter {
  const _CoverPainter({
    required this.open,
    required this.opens,
    required this.frame,
    required this.glass,
    required this.mullion,
    required this.cover,
    required this.line,
    required this.rim,
    required this.corners,
  });

  final double open;
  final String opens;
  final Color frame;
  final Color glass;
  final Color mullion;
  final Color cover;
  final Color line;
  final Color? rim;
  final BorderRadius corners;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = corners.toRRect(Offset.zero & size);
    canvas.drawRRect(outer, Paint()..color = frame);
    // The glass, in four panes.
    const inset = 10.0;
    final pane = Rect.fromLTRB(
      inset,
      inset,
      size.width - inset,
      size.height - inset,
    );
    final glassBox = RRect.fromRectAndRadius(pane, const Radius.circular(6));
    canvas.drawRRect(glassBox, Paint()..color = glass);
    final bar = Paint()
      ..color = mullion
      ..strokeWidth = 3;
    canvas.drawLine(pane.topCenter, pane.bottomCenter, bar);
    canvas.drawLine(pane.centerLeft, pane.centerRight, bar);
    canvas.save();
    canvas.clipRRect(glassBox);
    final fill = Paint()..color = cover;
    final fold = Paint()
      ..color = Color.alphaBlend(const Color(0x22000000), cover)
      ..strokeWidth = 1.5;
    final edge = Paint()
      ..color = line
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final shut = 1 - open;
    if (opens == 'left' || opens == 'right') {
      // One panel, gathering to its side, its folds upright.
      final width = pane.width * shut;
      final r = opens == 'left'
          ? Rect.fromLTWH(pane.left, pane.top, width, pane.height)
          : Rect.fromLTWH(pane.right - width, pane.top, width, pane.height);
      canvas.drawRect(r, fill);
      for (var x = r.left + 7; x < r.right - 2; x += 9) {
        canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), fold);
      }
      canvas.restore();
      final x = opens == 'left' ? r.right : r.left;
      canvas.drawLine(
        Offset(x, pane.top + 6),
        Offset(x, pane.bottom - 6),
        edge,
      );
    } else if (opens == 'down') {
      // A blind up from the bottom, opening down.
      final up = pane.height * shut;
      final r = Rect.fromLTWH(pane.left, pane.bottom - up, pane.width, up);
      canvas.drawRect(r, fill);
      for (var y = r.bottom - 8; y > r.top + 2; y -= 9) {
        canvas.drawLine(Offset(r.left, y), Offset(r.right, y), fold);
      }
      canvas.restore();
      canvas.drawLine(
        Offset(pane.left + 6, r.top),
        Offset(pane.right - 6, r.top),
        edge,
      );
    } else if (opens == 'both') {
      // Two panels, each over half the window as far as it is shut.
      final each = pane.width / 2 * shut;
      final left = Rect.fromLTWH(pane.left, pane.top, each, pane.height);
      final right = Rect.fromLTWH(
        pane.right - each,
        pane.top,
        each,
        pane.height,
      );
      for (final r in [left, right]) {
        canvas.drawRect(r, fill);
        for (var x = r.left + 7; x < r.right - 2; x += 9) {
          canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), fold);
        }
      }
      canvas.restore();
      // The edges to drag, a little over the window.
      for (final x in [pane.left + each, pane.right - each]) {
        canvas.drawLine(
          Offset(x, pane.top + 6),
          Offset(x, pane.bottom - 6),
          edge,
        );
      }
    } else {
      // A blind down from the top, its slats as lines.
      final down = pane.height * shut;
      final r = Rect.fromLTWH(pane.left, pane.top, pane.width, down);
      canvas.drawRect(r, fill);
      for (var y = r.top + 8; y < r.bottom - 2; y += 9) {
        canvas.drawLine(Offset(r.left, y), Offset(r.right, y), fold);
      }
      canvas.restore();
      // Its bottom edge, the line to drag.
      final y = pane.top + down;
      canvas.drawLine(
        Offset(pane.left + 6, y),
        Offset(pane.right - 6, y),
        edge,
      );
    }
    if (rim != null) {
      canvas.drawRRect(
        outer.deflate(.75),
        Paint()
          ..color = rim!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.open != open ||
      old.opens != opens ||
      old.cover != cover ||
      old.frame != frame ||
      old.line != line;
}

/// The window with a cover's slats over it, [open] 0 shut to 1 edge on,
/// and at its right the track of the handle that turns them, as Home
/// Assistant draws a tilt.
class _TiltPainter extends CustomPainter {
  const _TiltPainter({
    required this.open,
    required this.frame,
    required this.glass,
    required this.slat,
    required this.rim,
    required this.corners,
  });

  final double open;
  final Color frame;
  final Color glass;
  final Color slat;
  final Color? rim;
  final BorderRadius corners;

  @override
  void paint(Canvas canvas, Size size) {
    final outer = corners.toRRect(Offset.zero & size);
    canvas.drawRRect(outer, Paint()..color = frame);
    final pane = (Offset.zero & size).deflate(10);
    final glassBox = RRect.fromRectAndRadius(pane, const Radius.circular(6));
    canvas.drawRRect(glassBox, Paint()..color = glass);
    canvas.save();
    canvas.clipRRect(glassBox);
    // Whole slats from top to bottom, which thin as they turn.
    final count = (pane.height / 16).round();
    final pitch = pane.height / count;
    final thick = pitch + (3 - pitch) * open;
    final fill = Paint()..color = slat;
    final fold = Paint()
      ..color = Color.alphaBlend(const Color(0x33000000), slat)
      ..strokeWidth = 1.5;
    for (var i = 0; i < count; i++) {
      final top = pane.top + pitch * i + (pitch - thick) / 2;
      canvas.drawRect(
        Rect.fromLTWH(pane.left, top, pane.width, thick),
        fill,
      );
      final foot = top + thick - .75;
      canvas.drawLine(Offset(pane.left, foot), Offset(pane.right, foot), fold);
    }
    canvas.restore();
    // The handle is where a touch sets it, by the pane's height.
    final x = pane.right - 17;
    canvas.drawRRect(
      RRect.fromLTRBR(
        x - 9,
        pane.top + 6,
        x + 9,
        pane.bottom - 6,
        const Radius.circular(9),
      ),
      Paint()..color = const Color(0x59000000),
    );
    final y = (pane.bottom - pane.height * open).clamp(
      pane.top + 15,
      pane.bottom - 15,
    );
    canvas.drawCircle(Offset(x, y), 7, Paint()..color = Colors.white);
    if (rim != null) {
      canvas.drawRRect(
        outer.deflate(.75),
        Paint()
          ..color = rim!
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_TiltPainter old) =>
      old.open != open ||
      old.slat != slat ||
      old.frame != frame ||
      old.glass != glass ||
      old.rim != rim ||
      old.corners != corners;
}

/// Home Assistant's toggle: a tall switch whose lit half shows the state
/// and its icon, upper for on and lower for off, or across on a short
/// screen with on to the right. A tap anywhere turns it the other way and
/// a swipe turns it on or off. When [split], each half is its own button
/// that shows its icon, as Home Assistant draws it when it cannot tell the
/// state.
class _BigToggle extends StatefulWidget {
  const _BigToggle({
    required this.feel,
    required this.across,
    required this.theme,
    required this.color,
    required this.height,
    required this.on,
    required this.enabled,
    required this.split,
    required this.onIcon,
    required this.offIcon,
    required this.onLabel,
    required this.offLabel,
    required this.onSet,
  });

  /// Plays the haptics and the theme's sound for a touch.
  final ValueChanged<TouchFeedback> feel;

  final DashboardTheme theme;
  final Color color;
  final double height;
  final bool on;
  final bool enabled;
  final bool split;
  final String onIcon;
  final String offIcon;
  final String onLabel;
  final String offLabel;
  final ValueChanged<bool> onSet;
  final bool across;

  @override
  State<_BigToggle> createState() => _BigToggleState();
}

class _BigToggleState extends State<_BigToggle> {
  /// How far the current swipe has gone, toward on when positive.
  double _drag = 0;

  void _set(bool on) {
    widget.feel(TouchFeedback.tap);
    widget.onSet(on);
  }

  void _dragged(double delta) => _drag += widget.across ? delta : -delta;

  void _dragEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final toward = v.abs() > 200 ? (widget.across ? v : -v) : _drag;
    _drag = 0;
    if (toward.abs() < 16) return;
    final on = toward > 0;
    if (on != widget.on) _set(on);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final ctl = w.theme.controls;
    Widget half(bool forOn) {
      final lit = w.on == forOn;
      final face = ColoredBox(
        color: lit
            ? (forOn ? ctl.onFill(w.color) : ctl.fill)
            : Colors.transparent,
        child: Center(
          child: lit || w.split
              ? MdiIcon(
                  name: forOn ? w.onIcon : w.offIcon,
                  size: 30,
                  color: lit ? ctl.icon : ctl.mutedIcon,
                  fallback: Icons.power_settings_new,
                )
              : null,
        ),
      );
      return Expanded(
        child: w.split
            ? Semantics(
                button: true,
                selected: lit,
                label: forOn ? w.onLabel : w.offLabel,
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: w.enabled ? () => _set(forOn) : null,
                    child: face,
                  ),
                ),
              )
            : face,
      );
    }

    final size = w.across
        ? const Size(400, 72)
        : Size(120, math.min(w.height, 260));
    final halves = w.across
        ? Row(children: [half(false), half(true)])
        : Column(children: [half(true), half(false)]);
    return Container(
      width: w.across ? double.infinity : 120,
      height: size.height,
      foregroundDecoration: ShapeDecoration(shape: ctl.shape(size)),
      child: ClipRRect(
        borderRadius: ctl.corners(size),
        child: ColoredBox(
          color: ctl.track,
          child: w.split
              ? halves
              : Semantics(
                  button: true,
                  toggled: w.on,
                  label: w.on ? w.offLabel : w.onLabel,
                  excludeSemantics: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: w.enabled ? () => _set(!w.on) : null,
                      child: GestureDetector(
                        onVerticalDragUpdate: !w.enabled || w.across
                            ? null
                            : (d) => _dragged(d.delta.dy),
                        onVerticalDragEnd: !w.enabled || w.across
                            ? null
                            : _dragEnd,
                        onHorizontalDragUpdate: !w.enabled || !w.across
                            ? null
                            : (d) => _dragged(d.delta.dx),
                        onHorizontalDragEnd: !w.enabled || !w.across
                            ? null
                            : _dragEnd,
                        child: halves,
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// The button beside the dialog's close one that shows the entity's history
/// in place of its controls, on a disc while it does.
class _HistoryButton extends StatelessWidget {
  const _HistoryButton({required this.scope});

  final CardScope scope;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, m = scope.manager;
    final on = m.moreInfoHistory.value;
    final (fill, ink) = historyPicked(t);
    return Semantics(
      selected: on,
      child: IconButton(
        tooltip: l10n(context).nativeDashboardsHistory,
        style: IconButton.styleFrom(backgroundColor: on ? fill : null),
        onPressed: scope.tapped(m.toggleMoreInfoHistory),
        icon: MdiIcon(
          name: 'mdi:chart-box-outline',
          size: 24,
          color: on ? ink : t.muted,
          fallback: Icons.insert_chart_outlined,
        ),
      ),
    );
  }
}

/// A rounded square control: power, open, what a light's big control sets.
class _CtrlButton extends StatelessWidget {
  const _CtrlButton({
    required this.feel,
    required this.theme,
    required this.icon,
    required this.label,
    required this.onTap,
    this.fill,
    this.selected = false,
  });

  /// Plays the haptics and the theme's sound for a touch.
  final ValueChanged<TouchFeedback> feel;

  final DashboardTheme theme;
  final String icon;
  final String label;
  final VoidCallback? onTap;
  final Color? fill;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final ctl = t.controls;
    const size = Size.square(56);
    // A picked tab wears the theme's primary rim.
    final shape = selected
        ? RoundedRectangleBorder(
            borderRadius: ctl.corners(size),
            side: BorderSide(color: t.primary, width: 2),
          )
        : ctl.shape(size);
    return Semantics(
      button: true,
      selected: selected || fill != null,
      label: label,
      child: Tooltip(
        message: label,
        child: Material(
          color: fill ?? ctl.fill,
          shape: shape,
          child: InkWell(
            customBorder: shape,
            onTap: onTap == null
                ? null
                : () {
                    feel(TouchFeedback.tap);
                    onTap!();
                  },
            child: SizedBox(
              width: 56,
              height: 56,
              child: Center(
                child: MdiIcon(
                  name: icon,
                  size: 26,
                  color: fill != null || selected ? ctl.icon : ctl.mutedIcon,
                  fallback: Icons.circle_outlined,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

typedef _Swatch = ({
  String label,
  Color color,
  bool picked,
  VoidCallback? onTap,
});

/// A light's favorite colors: a row of round swatches, the one the light
/// shows now ringed.
class _Swatches extends StatelessWidget {
  const _Swatches({
    required this.feel,
    required this.theme,
    required this.swatches,
  });

  /// Plays the haptics and the theme's sound for a touch.
  final ValueChanged<TouchFeedback> feel;

  final DashboardTheme theme;
  final List<_Swatch> swatches;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final s in swatches)
              Semantics(
                button: true,
                selected: s.picked,
                label: s.label,
                child: GestureDetector(
                  onTap: s.onTap == null
                      ? null
                      : () {
                          feel(TouchFeedback.tap);
                          s.onTap!();
                        },
                  // The one picked sits inside a ring, apart from it, so
                  // the ring reads around a swatch of any color.
                  child: Container(
                    width: 40,
                    height: 40,
                    padding: EdgeInsets.all(s.picked ? 5 : 0),
                    decoration: s.picked
                        ? BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: t.primary, width: 2),
                          )
                        : null,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s.color,
                        border: Border.all(color: t.cardBorder),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A climate entity's target temperature with steps down and up, and the
/// room's temperature under it. Taps gather for a moment and go to Home
/// Assistant as one call. A thermostat that holds a range shows its low and
/// its high target, and the steps move the one tapped last.
class _Thermostat extends StatefulWidget {
  const _Thermostat({
    required this.manager,
    required this.theme,
    required this.state,
    required this.color,
    this.compact = false,
  });

  final NativeDashboardManager manager;
  final DashboardTheme theme;
  final EntityState? state;
  final Color color;
  final bool compact;

  @override
  State<_Thermostat> createState() => _ThermostatState();
}

class _ThermostatState extends State<_Thermostat> {
  late final _draft = ClimateTargetDraft(
    widget.manager,
    () => mounted ? setState(() {}) : null,
  );

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  /// The end of a range the steps move.
  String _end = ClimateTargetDraft.low;

  String get _key => ClimateTargetDraft.isRange(widget.state)
      ? _end
      : ClimateTargetDraft.single;

  String _shown(double v) => ClimateTargetDraft.shown(widget.state, v);

  void _step(double by) {
    final s = widget.state;
    final target = _draft.target(s, _key);
    if (s == null || target == null) return;
    widget.manager.feedback(TouchFeedback.tap, sound: widget.theme.tapSound);
    _draft.set(s, target + by, key: _key);
  }

  void _pick(String end) {
    widget.manager.feedback(TouchFeedback.tap, sound: widget.theme.tapSound);
    setState(() => _end = end);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final m = widget.manager;
    final range = ClimateTargetDraft.isRange(widget.state);
    final target = _draft.target(widget.state, _key);
    final current = ClimateTargetDraft.number(
      widget.state,
      'current_temperature',
    );
    final step = ClimateTargetDraft.step(widget.state);
    final off = widget.state == null || widget.state!.unavailable;
    final compact = widget.compact;
    final setName = climateTargetName(m, _key);
    final targetStyle = TextStyle(
      fontSize: compact ? 36 : 48,
      height: 1,
      color: t.text,
    );
    Widget stepButton(IconData icon, double by) => Semantics(
      button: true,
      label: target == null ? setName : '$setName ${_shown(target + by)}',
      child: IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: t.controls.fill,
          foregroundColor: t.controls.icon,
          minimumSize: compact ? const Size.square(38) : null,
          padding: compact ? EdgeInsets.zero : null,
          tapTargetSize: compact ? MaterialTapTargetSize.shrinkWrap : null,
          side: t.controls.rim == null
              ? null
              : BorderSide(color: t.controls.rim!, width: t.controls.rimWidth),
        ),
        iconSize: compact ? 22 : 28,
        onPressed: off || target == null ? null : () => _step(by),
        icon: Icon(icon),
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 0 : 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            setName,
            style: TextStyle(fontSize: compact ? 12.5 : 13.5, color: t.muted),
          ),
          SizedBox(height: compact ? 4 : 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              stepButton(Icons.remove, -step),
              SizedBox(width: range ? 8 : (compact ? 16 : 20)),
              if (range)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: ClimateRangeTargets(
                      manager: m,
                      state: widget.state,
                      low: _draft.target(widget.state, ClimateTargetDraft.low),
                      high: _draft.target(
                        widget.state,
                        ClimateTargetDraft.high,
                      ),
                      picked: _end,
                      onPick: off ? null : _pick,
                      style: targetStyle,
                      muted: t.muted,
                      gap: compact ? 18 : 24,
                    ),
                  ),
                )
              else
                Text(target == null ? '' : _shown(target), style: targetStyle),
              SizedBox(width: range ? 8 : (compact ? 16 : 20)),
              stepButton(Icons.add, step),
            ],
          ),
          if (current != null) ...[
            SizedBox(height: compact ? 4 : 10),
            Text(
              '${m.attributeName('climate', 'current_temperature', 'Current temperature')} ${_shown(current)}',
              style: TextStyle(fontSize: compact ? 12.5 : 13.5, color: t.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A text or a number in more info with a pencil at its end: a tap asks for
/// another. A long text wraps and the dialog scrolls.
class _ValueBox extends StatelessWidget {
  const _ValueBox({
    required this.scope,
    required this.state,
    required this.width,
  });

  final CardScope scope;
  final EntityState state;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final text = stateText(scope, state);
    return SizedBox(
      width: width,
      child: Material(
        color: t.box,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: const ValueKey('more-info-value'),
          borderRadius: BorderRadius.circular(14),
          onTap: runCardAction(scope, const {
            'action': 'edit-value',
          }, state.entityId),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text.isEmpty
                        ? l10n(context).nativeDashboardsValueEmpty
                        : text,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.4,
                      color: text.isEmpty ? t.muted : t.text,
                    ),
                  ),
                ),
                EditIcon(scope),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An input select's options in more info, one under the other, the one
/// picked tinted and checked. A tap picks another. A long list scrolls in
/// the room the big controls take.
class _OptionList extends StatelessWidget {
  const _OptionList({
    required this.scope,
    required this.options,
    required this.current,
    required this.color,
    required this.height,
    required this.enabled,
    required this.onPick,
  });

  final CardScope scope;
  final List<String> options;
  final String current;
  final Color color;
  final double height;
  final bool enabled;
  final ValueChanged<String> onPick;

  static const _row = 52.0;
  static const _gap = 6.0;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme;
    final tall = options.length * (_row + _gap);
    return SizedBox(
      height: math.min(math.max(height, _row * 3), tall),
      child: ListView.separated(
        padding: EdgeInsets.zero,
        itemCount: options.length,
        separatorBuilder: (_, _) => const SizedBox(height: _gap),
        itemBuilder: (context, i) {
          final o = options[i];
          final picked = o == current;
          return Material(
            color: picked ? color.withValues(alpha: t.dark ? .28 : .18) : t.box,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: enabled ? () => onPick(o) : null,
              child: SizedBox(
                height: _row,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          o,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: picked
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: t.text,
                          ),
                        ),
                      ),
                      if (picked) Icon(Icons.check, color: color, size: 22),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
