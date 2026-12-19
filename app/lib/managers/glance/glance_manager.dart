import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../home_assistant/home_assistant_manager.dart';
import '../screensaver/screensaver_manager.dart' show parseScreensaverSchedule;
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';

/// One entity on the At a Glance row.
class GlanceEntity {
  const GlanceEntity({
    required this.entityId,
    required this.name,
    this.customName,
    this.attribute,
    this.state,
    this.attributeValue,
    this.icon,
    this.deviceClass,
    this.unit,
    this.precision,
    this.labels,
    this.action,
    this.confirmation = false,
  });

  /// Show confirmation: whether a tap action that confirms itself with a
  /// message (see [glanceActionConfirms]) shows it when it succeeds. Off by
  /// default, since the chip's own outline already confirms the tap, and a
  /// failure still says why. Part of the configuration, not the live data.
  final bool confirmation;

  final String entityId;

  /// What a tap on the entity runs, the same action object a gesture
  /// saves (GesturesManager.runGestureAction), or null for an entity that
  /// only shows its state and lets a tap dismiss the screensaver. Part of
  /// the configuration, not the live data.
  final Map<String, Object?>? action;

  /// The attribute to display instead of the state (issue #132), or null for
  /// the state itself. Part of the configuration, not the live data: it is
  /// chosen in the picker and stored with the entity.
  final String? attribute;

  /// The last known value of [attribute], already flattened to display text.
  /// Null while nothing has reported it (or [attribute] is null).
  final String? attributeValue;

  /// A name chosen by hand in the picker (issue #206), or null to follow
  /// Home Assistant. Part of the configuration, not the live data.
  final String? customName;

  /// Home Assistant's friendly name once it has reported one; until then the
  /// name saved when the entity was picked, so the row reads correctly from
  /// the first frame.
  final String name;

  /// What the row shows: the hand-chosen name when there is one, the
  /// Home Assistant name otherwise.
  String get displayName => customName ?? name;

  /// Null while the state is not known yet (nothing has reported it).
  final String? state;
  final String? icon;
  final String? deviceClass;
  final String? unit;

  /// The entity's Display precision from Home Assistant's entity registry,
  /// so a numeric state rounds the way the entity's own card would (issue
  /// #74). Null means none is set and the raw state shows as-is.
  final int? precision;

  /// Home Assistant's wording for the state, so a window sensor reads
  /// "Closed" in the server's language (issue #919). Null until it arrives.
  final EntityStateLabels? labels;

  GlanceEntity merge({
    String? name,
    String? state,
    String? attributeValue,
    String? icon,
    String? deviceClass,
    String? unit,
    int? precision,
    EntityStateLabels? labels,
  }) => GlanceEntity(
    entityId: entityId,
    name: name ?? this.name,
    customName: customName,
    attribute: attribute,
    state: state ?? this.state,
    attributeValue: attributeValue ?? this.attributeValue,
    icon: icon ?? this.icon,
    deviceClass: deviceClass ?? this.deviceClass,
    unit: unit ?? this.unit,
    precision: precision ?? this.precision,
    labels: labels ?? this.labels,
    action: action,
    confirmation: confirmation,
  );

  Map<String, Object?> toJson() => {
    'entity_id': entityId,
    'name': name,
    if (customName != null) 'custom_name': customName,
    if (attribute != null) 'attribute': attribute,
    if (action != null) 'action': action,
    if (confirmation) 'confirmation': true,
  };

  static GlanceEntity fromJson(Map<Object?, Object?> json) {
    final attribute = '${json['attribute'] ?? ''}';
    final customName = '${json['custom_name'] ?? ''}';
    final action = json['action'];
    return GlanceEntity(
      entityId: '${json['entity_id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      customName: customName.isEmpty ? null : customName,
      attribute: attribute.isEmpty ? null : attribute,
      // An action without a type is the cleared field: nothing to run.
      action: action is Map && '${action['type'] ?? ''}'.isNotEmpty
          ? Map<String, Object?>.from(action)
          : null,
      confirmation: json['confirmation'] == true,
    );
  }
}

/// Whether a tap action of [type] confirms itself with a short message on
/// screen: the Home Assistant actions, Toggle and plugin actions. Only
/// these offer Show confirmation in the entity editor.
bool glanceActionConfirms(String? type) => const {
  'toggle',
  'ha_service',
  'ha_script',
  'ha_automation',
  'ha_event',
  'plugin_action',
}.contains(type);

/// The domains a Toggle tap action works on, the ones Home Assistant can
/// flip with one service: their own toggle, play/pause for a media
/// player and lock or unlock for a lock, which has no toggle of its own.
const glanceToggleDomains = {
  'light',
  'switch',
  'fan',
  'input_boolean',
  'cover',
  'valve',
  'humidifier',
  'siren',
  'lock',
  'media_player',
};

/// Whether [entityId]'s domain can take a Toggle tap action.
bool glanceCanToggle(String entityId) =>
    glanceToggleDomains.contains(entityId.split('.').first);

/// The service a Toggle tap action calls for [entity] as it reads now, or
/// null when it can't toggle: a domain without a toggle, or a state that
/// says nothing about which way to go (not known yet, unavailable). A lock
/// unlocks when locked or locking and locks from every other state, jammed
/// and open included.
({String domain, String service})? glanceToggleService(GlanceEntity entity) {
  final domain = entity.entityId.split('.').first;
  final state = entity.state;
  if (!glanceToggleDomains.contains(domain)) return null;
  if (state == null || state == 'unavailable') return null;
  return switch (domain) {
    'lock' => (
      domain: domain,
      service: state == 'locked' || state == 'locking' ? 'unlock' : 'lock',
    ),
    'media_player' => (domain: domain, service: 'media_play_pause'),
    _ => (domain: domain, service: 'toggle'),
  };
}

/// What came of a tap on an entity with a tap action, for the chip's
/// feedback: the action ran, it was not allowed (Lockdown Mode, or Vision
/// Match did not see one of the chosen people) or it ran and failed.
enum GlanceTapOutcome { ran, refused, failed }

/// An attribute value as display text. Attributes are free-form JSON: a
/// whole number sheds the ".0" a double parse gives it, everything else
/// shows as it is. Deliberately no unit or precision — those belong to the
/// state, not to attributes.
String glanceAttributeText(Object? value) {
  if (value == null) return '';
  if (value is num) {
    final n = value.toDouble();
    return n == n.roundToDouble() ? '${n.round()}' : '$value';
  }
  return '$value';
}

/// The screensaver's At a Glance row: which entities it shows and what they
/// currently read (issue #37).
///
/// State comes from a Home Assistant subscription of this app's own, opened
/// while the screensaver is up and closed when it goes away. Deliberately not
/// read off the dashboard page: the page's update filter (issue #8) exists to
/// stop weak tablets processing entities they do not display, and forcing
/// these back through it would give back the very work it saves — a pinned
/// power meter would have cost a full `hass.states` rebuild every second.
/// `subscribe_entities` takes an entity list, so this socket carries these
/// entities and nothing else.
class GlanceManager extends Manager {
  GlanceManager(super.bus, super.commands, super.log, this._settings, this._ha);

  final SettingsManager _settings;
  final HomeAssistantManager _ha;

  /// Runs a tap action. Wired by the composition root to
  /// GesturesManager.runGestureAction, the runner every chosen action
  /// goes through. Null runs nothing.
  Future<CommandResult> Function(Map<String, Object?> action)? runAction;

  /// Whether the active user's role overrides Disable At a Glance tap actions.
  bool Function() roleAllowsGlance = _never;
  static bool _never() => false;

  @override
  String get name => 'glance';

  /// The row as it should currently render. Empty when the feature is off or
  /// nothing is configured.
  final entities = ValueNotifier<List<GlanceEntity>>(const []);

  StreamSubscription<SettingChanged>? _settingsSub;
  StreamSubscription<ScreensaverStateChanged>? _screensaverSub;
  StreamSubscription<NetworkStateChanged>? _networkSub;
  StreamSubscription<FullscreenViewChanged>? _sendspinSub;
  StreamSubscription<FaceInViewChanged>? _facesSub;

  /// Everyone Face Recognition names in view, for Detect faces, with
  /// their names and the person at the kiosk, for the action card.
  Set<String> _inView = const {};
  final _names = <String, String>{};
  String? _atKiosk;
  GlanceSubscription? _live;
  Timer? _retry;
  bool _screensaverActive = false;
  bool _nowPlayingActive = false;

  @override
  Future<void> init() async {
    _load();
    _settingsSub = bus.on<SettingChanged>().listen((event) {
      if (event.key != defs.screensaverGlanceEntities.key &&
          event.key != defs.screensaverGlanceEnabled.key &&
          event.key != defs.screensaverGlanceNowPlaying.key &&
          // A schedule entry can turn the row on for its own hours, so the
          // schedule decides whether the entities load just as the switch
          // does.
          event.key != defs.screensaverSchedule.key &&
          event.key != defs.screensaverScheduleEnabled.key) {
        return;
      }
      _load();
      // A changed list means a different subscription; rebuild it if the
      // screensaver is up, so an edit shows without waiting for the next one.
      if (_screensaverActive) unawaited(_open());
    });
    _screensaverSub = bus.on<ScreensaverStateChanged>().listen((event) {
      _screensaverActive = event.active;
      if (event.active) {
        unawaited(_open());
      } else {
        _close();
      }
    });
    // The network returned: a subscription the outage killed (or left
    // half-open) should not wait out the 20s retry timer, or hold a dead
    // socket that never errors. Reopen fresh; _open tears down any
    // remnant first.
    _networkSub = bus.on<NetworkStateChanged>().listen((event) {
      if (!event.up || !_screensaverActive) return;
      if (_live == null || _live!.isClosed) unawaited(_open());
    });
    // The full-screen Now Playing view can carry the row too (issue #209),
    // and it stands in for ANY screensaver mode while music plays. The view
    // coming or going mid-screensaver changes whether the row is on screen,
    // so the subscription follows it, but only when the configured mode
    // would not hold one open anyway.
    _sendspinSub = bus.on<FullscreenViewChanged>().listen((event) {
      if (event.view != 'nowPlaying') return;
      if (_nowPlayingActive == event.shown) return;
      _nowPlayingActive = event.shown;
      if (!_screensaverActive || _modeWantsRow) return;
      unawaited(_open());
    });

    _facesSub = bus.on<FaceInViewChanged>().listen((e) {
      _inView = {for (final p in e.people) p.id, ?e.id};
      for (final p in e.people) {
        if (p.name.isNotEmpty) _names[p.id] = p.name;
      }
      if (e.id != null && e.name.isNotEmpty) _names[e.id!] = e.name;
      _atKiosk = e.id;
    });

    commands.register(
      Command(
        name: 'glanceStatus',
        description: 'The At a Glance entities and their last known states.',
        handler: (_) async => CommandResult.ok({
          'enabled': _settings.get(defs.screensaverGlanceEnabled),
          'live': _live != null && !_live!.isClosed,
          'entities': [
            for (final entity in entities.value)
              {
                'entity_id': entity.entityId,
                'name': entity.displayName,
                'state': entity.state,
                if (entity.attribute != null) ...{
                  'attribute': entity.attribute,
                  'attribute_value': entity.attributeValue,
                },
                if (entity.action != null) 'action': entity.action,
              },
          ],
        }),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    await _settingsSub?.cancel();
    await _screensaverSub?.cancel();
    await _networkSub?.cancel();
    await _sendspinSub?.cancel();
    await _facesSub?.cancel();
    _retry?.cancel();
    _close();
    entities.dispose();
  }

  /// Whether the row is configured to appear at all: the switch, or a
  /// schedule entry that turns it on for its own hours while the switch is
  /// off. Without the second half the entities would never load and such an
  /// entry would show an empty row.
  bool get _rowConfigured {
    if (_settings.get(defs.screensaverGlanceEnabled)) return true;
    if (!_settings.get(defs.screensaverScheduleEnabled)) return false;
    return parseScreensaverSchedule(
      _settings.get(defs.screensaverSchedule),
    ).any((e) => e['glance'] == true);
  }

  /// The configured entities, keeping any live state already collected for
  /// ids that survived the edit.
  void _load() {
    if (!_rowConfigured) {
      entities.value = const [];
      return;
    }
    final previous = {
      for (final entity in entities.value) entity.entityId: entity,
    };
    final next = <GlanceEntity>[];
    try {
      final decoded = jsonDecode(_settings.get(defs.screensaverGlanceEntities));
      if (decoded is List) {
        for (final item in decoded.take(defs.screensaverGlanceMax)) {
          if (item is! Map) continue;
          final entity = GlanceEntity.fromJson(item);
          if (entity.entityId.isEmpty) continue;
          // Live state carries over only while the configuration agrees: an
          // edit that changed the displayed attribute or the name must not
          // keep showing the old choice until the next update.
          final kept = previous[entity.entityId];
          next.add(
            kept != null &&
                    kept.attribute == entity.attribute &&
                    kept.customName == entity.customName
                // A new tap action needs no new state: the live values
                // carry over under it.
                ? GlanceEntity(
                    entityId: kept.entityId,
                    name: kept.name,
                    customName: kept.customName,
                    attribute: kept.attribute,
                    state: kept.state,
                    attributeValue: kept.attributeValue,
                    icon: kept.icon,
                    deviceClass: kept.deviceClass,
                    unit: kept.unit,
                    precision: kept.precision,
                    labels: kept.labels,
                    action: entity.action,
                    confirmation: entity.confirmation,
                  )
                : entity,
          );
        }
      }
    } catch (error) {
      log.warn(name, 'invalid entity list: $error');
    }
    entities.value = next;
  }

  /// A tap on [entity]'s chip: runs its tap action when the kiosk allows
  /// it. The chip calls this and shows the outcome. Lockdown Mode refuses
  /// unless Allow At a Glance tap actions is on, kiosk mode refuses with
  /// Disable At a Glance tap actions, and Detect faces on Chosen people
  /// refuses unless one of them is recognized at the kiosk. Only chosen
  /// people dismiss it needs no check here: that screensaver takes no
  /// touches at all, the row's included.
  Future<GlanceTapOutcome> tap(GlanceEntity entity) async {
    final action = entity.action;
    final run = runAction;
    if (action == null || run == null) return GlanceTapOutcome.refused;
    if (_settings.get(defs.lockdownEnabled) &&
        !(_settings.visible(defs.lockdownAllowGlance) &&
            _settings.get(defs.lockdownAllowGlance))) {
      log.info(name, '${entity.entityId} tap skipped: Lockdown Mode is on');
      return GlanceTapOutcome.refused;
    }
    if (_settings.get(defs.kioskEnabled) &&
        _settings.get(defs.kioskDisableGlanceActions) &&
        !roleAllowsGlance()) {
      log.info(
        name,
        '${entity.entityId} tap skipped: Disable At a Glance tap actions',
      );
      return GlanceTapOutcome.refused;
    }
    if (!tapAllowed) {
      log.info(
        name,
        '${entity.entityId} tap skipped: none of the people chosen under '
        'Detect faces is recognized at the kiosk',
      );
      return GlanceTapOutcome.refused;
    }
    // Face Recognition let it through: the recognition card says so, for
    // the person it let through.
    final allowedFor = _allowedPerson;
    if (allowedFor != null) {
      bus.publish(
        FaceGlanceActionAllowed(id: allowedFor, name: _names[allowedFor] ?? ''),
      );
    }
    var runs = action;
    if (action['type'] == 'toggle') {
      // Toggle names no entity: it is the chip's own, and which service
      // flips it depends on the state the chip shows right now.
      final call = glanceToggleService(entity);
      if (call == null) {
        log.warn(
          name,
          '${entity.entityId} tap: cannot toggle from state ${entity.state}',
        );
        return GlanceTapOutcome.failed;
      }
      runs = {
        'type': 'ha_service',
        'domain': call.domain,
        'service': call.service,
        'entityId': entity.entityId,
      };
    }
    // Show confirmation off: the runner skips the message on success.
    if (!entity.confirmation) runs = {...runs, 'quiet': true};
    log.info(name, '${entity.entityId} tapped: ${runs['type']}');
    final result = await run(runs);
    return result.ok ? GlanceTapOutcome.ran : GlanceTapOutcome.failed;
  }

  /// Ground Control Vision Match > Detect faces: on Chosen people, a tap
  /// runs only while one of them is recognized at the kiosk.
  @visibleForTesting
  bool get tapAllowed {
    if (!_settings.visible(defs.screensaverGlanceFaceWho) ||
        _settings.get(defs.screensaverGlanceFaceWho) != 'people') {
      return true;
    }
    return defs.chosenInView(
      _inView,
      _settings.get(defs.screensaverGlanceFacePeople),
    );
  }

  /// The person Detect faces on Chosen people let a tap through for: the
  /// person at the kiosk when they qualify, otherwise the first who does.
  /// Null on Anyone, where Face Recognition decided nothing.
  String? get _allowedPerson {
    if (!_settings.visible(defs.screensaverGlanceFaceWho) ||
        _settings.get(defs.screensaverGlanceFaceWho) != 'people') {
      return null;
    }
    final chosen = {
      for (final p in defs.decodeVoiceMatchPeople(
        _settings.get(defs.screensaverGlanceFacePeople),
      ))
        p.id,
    };
    bool qualifies(String id) => chosen.isEmpty || chosen.contains(id);
    final atKiosk = _atKiosk;
    if (atKiosk != null && _inView.contains(atKiosk) && qualifies(atKiosk)) {
      return atKiosk;
    }
    for (final id in _inView) {
      if (qualifies(id)) return id;
    }
    return null;
  }

  /// Whether the configured screensaver mode draws the row: every mode but
  /// the camera grid, where a status row would sit over a live feed, the
  /// same line the corner widgets draw. Black with "Hide all extras" never
  /// does (issue #151), so holding entity state live for it would be pure
  /// cost.
  bool get _modeWantsRow {
    final mode = _settings.get(defs.screensaverMode);
    if (mode == 'camera') return false;
    return mode != 'black' || !_settings.get(defs.screensaverBlackHideExtras);
  }

  /// Whether the full-screen Now Playing view is on screen AND is
  /// configured to carry the row (issue #209).
  bool get _nowPlayingWantsRow =>
      _nowPlayingActive && _settings.get(defs.screensaverGlanceNowPlaying);

  Future<void> _open() async {
    _close();
    if (!_modeWantsRow && !_nowPlayingWantsRow) return;
    final ids = [for (final entity in entities.value) entity.entityId];
    if (ids.isEmpty) return;
    final live = await _ha.subscribeEntities(
      ids,
      _applyState,
      onPrecision: _applyPrecisions,
      onStateLabels: _applyLabels,
    );
    if (live == null) {
      // Home Assistant unreachable, mid-restart, whatever: the row keeps
      // showing what it last knew and tries again shortly, for as long as
      // the screensaver is still up.
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 20), () {
        if (_screensaverActive) unawaited(_open());
      });
      return;
    }
    // The screensaver may have gone away while the socket was opening.
    if (!_screensaverActive) {
      await live.close();
      return;
    }
    // A socket that dies after establishing (HA restart, network drop)
    // previously froze the row until the next screensaver session; reopen
    // after a beat instead. The delay keeps a flapping server from turning
    // this into a tight connect loop; a failed reopen falls back to the
    // 20s timer above.
    live.onClosed = () {
      if (!_screensaverActive || _live != live) return;
      log.debug(name, 'subscription dropped; reopening');
      _retry?.cancel();
      _retry = Timer(const Duration(seconds: 5), () {
        if (_screensaverActive) unawaited(_open());
      });
    };
    _live = live;
    log.debug(name, 'watching ${ids.length} entities');
  }

  void _close() {
    _retry?.cancel();
    _retry = null;
    final live = _live;
    _live = null;
    if (live != null) unawaited(live.close());
  }

  /// Display precisions from the entity registry, fetched over the
  /// subscription's own socket when it opens. Entities absent from the map
  /// keep whatever they had; a fetched precision survives later state
  /// updates the same way a known icon does.
  void _applyPrecisions(Map<String, int> precisions) {
    if (precisions.isEmpty) return;
    entities.value = [
      for (final entity in entities.value)
        entity.merge(precision: precisions[entity.entityId]),
    ];
  }

  void _applyLabels(EntityStateLabels labels) {
    entities.value = [
      for (final entity in entities.value) entity.merge(labels: labels),
    ];
  }

  /// One entity's state from the subscription. Attributes arrive only when
  /// they change, so a name or icon already known is kept rather than lost.
  void _applyState(String entityId, Map<String, Object?> state) {
    final index = entities.value.indexWhere(
      (entity) => entity.entityId == entityId,
    );
    if (index < 0) return;
    final attributes = (state['attributes'] as Map?) ?? const {};
    final entity = entities.value[index];
    final updated = entity.merge(
      state: state['state'] as String?,
      name: attributes['friendly_name'] as String?,
      icon: attributes['icon'] as String?,
      deviceClass: attributes['device_class'] as String?,
      unit: attributes['unit_of_measurement'] as String?,
      // Only when this update actually carries the watched attribute: the
      // subscription diffs attributes, so an update about something else
      // must not erase the value already known.
      attributeValue:
          entity.attribute != null && attributes.containsKey(entity.attribute)
          ? glanceAttributeText(attributes[entity.attribute])
          : null,
    );
    entities.value = [
      for (final (i, entity) in entities.value.indexed)
        if (i == index) updated else entity,
    ];
  }
}
