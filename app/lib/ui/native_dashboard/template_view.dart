import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../managers/calendar/calendar_model.dart';
import '../../managers/native_dashboards/dashboard_media.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_todo.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../managers/native_dashboards/plugin_cards.dart';
import '../../managers/todo/todo_model.dart';
import '../compass/compass_touch_claims.dart';
import '../mdi_icon.dart';
import 'clock_card.dart' show cardFontFamily;
import 'dashboard_cards.dart';
import 'dashboard_skins.dart';
import 'dashboard_theme.dart';
import 'more_info.dart'
    show changedAgo, changedAgoBucket, changedAgoNextDelay, changedAgoResumed;
import 'scrolling_cards.dart';
import 'template_cards.dart';
import 'template_expr.dart';
import 'texture_view.dart';
import 'vector_view.dart';
import 'card_picture.dart';

/// A card drawn from a template: a tree of building blocks whose values
/// bind to the card's entity, its settings, the skin, the time and the
/// dashboard with the expression language of [TemplateValue]. Flutter
/// draws it at the display's frame rate, its animations included, and no
/// plugin code runs. A skin that replaces a built-in card's look and a
/// plugin card both draw through it.
///
/// [helpers] is `card` in the template: what the built-in card would show,
/// such as its name, icon, color and state, so a skin's look for it reads
/// as the card does. The card keeps its own tap and hold where the
/// template sets none, and its material comes from the skin's card shell
/// unless the template's root sets `"shell": false`.
/// Dispatches header actions into a mounted standalone [TemplateCardView]
/// so manifest header buttons can run declarative actions defined under
/// root `"actions": {"<actionId>": {...}}`.
class TemplateViewActionController {
  bool Function(String actionId)? _runner;

  bool trigger(String actionId) => _runner?.call(actionId) ?? false;
}

class TemplateCardView extends StatefulWidget {
  const TemplateCardView({
    super.key,
    required this.template,
    required DashboardCard this.card,
    required this.scope,
    this.helpers = const {},
    this.asset,
    this.config,
    this.plugin,
    this.locals,
  }) : standalone = false,
       onAction = null,
       actionController = null;

  const TemplateCardView.standalone({
    super.key,
    required this.template,
    required this.scope,
    this.helpers = const {},
    this.asset,
    this.config,
    this.plugin,
    this.locals,
    this.onAction,
    this.actionController,
  }) : card = null,
       standalone = true;

  final Map<String, Object?> template;
  final DashboardCard? card;
  final CardScope scope;
  final Map<String, Object?> helpers;
  final bool standalone;

  /// Values the template reads by name, such as those a popup was opened
  /// with.
  final Map<String, Object?>? locals;
  final Future<bool> Function(Map<String, Object?> action, {String? entity})?
  onAction;
  final TemplateViewActionController? actionController;

  /// The registry key of an image under the template's plugin assets.
  final String Function(String name)? asset;

  /// The card's settings as the template reads them, the card's own by
  /// default: a plugin card's with its defaults filled in.
  final Map<String, Object?>? config;

  /// The plugin that brings the template, whose published data it reads
  /// as `data`.
  final String? plugin;

  @override
  State<TemplateCardView> createState() => _TemplateCardViewState();
}

class _TemplateCardViewState extends State<TemplateCardView> {
  /// The entities the last build read, listened to and kept subscribed.
  final _watched = <String, ValueListenable<EntityState?>>{};
  Timer? _tick;
  bool _shown = true;
  bool _listeningResume = false;
  bool _seconds = false;
  bool _minutes = false;
  List<DateTime> _agos = const [];
  String _drawnTimeSig = '';
  int _earlyRetries = 0;
  String? _forecastOf;
  ValueListenable<List<Map>?>? _forecast;

  /// The dashboard's open view, followed while the template reads `views`
  /// or `view`.
  ValueListenable<String?>? _view;

  /// What the template's plugin publishes for it.
  ValueListenable<Map<String, Object?>>? _data;

  /// The kiosk's player, followed while the template reads `player`.
  ValueListenable<Map<String, Object?>?>? _player;

  /// The player whose queue the template reads, held fetched meanwhile.
  DashboardMedia? _queueOf;

  /// The kiosk's calendars, followed while the template reads `calendars`,
  /// and the list last drawn. Their events move it too, so a change
  /// redraws only when the list itself changed.
  Listenable? _calendars;
  String? _calendarsDrawn;

  /// Home Assistant's to-do lists, read while the template reads
  /// `todo_lists`, and the list last drawn. Their items move it too.
  DashboardTodo? _todo;
  String? _todoDrawn;

  /// The first expression that did not work in the last draw, with why,
  /// which edit mode shows over the card.
  final _failure = ValueNotifier<String?>(null);

  /// The card types and expressions already in the app log, so one that
  /// fails on every draw is there once.
  static final _logged = <String>{};

  Listenable? _users;
  _Scope? _lastScope;

  @override
  void initState() {
    super.initState();
    _listenData();
    if (widget.standalone) {
      dashboardSkins.addListener(_changed);
    }
    _bindController(widget.actionController);
  }

  void _bindController(TemplateViewActionController? controller) {
    if (controller == null) return;
    controller._runner = _runHeaderAction;
  }

  bool _runHeaderAction(String actionId) {
    final rootActions = widget.template['actions'];
    if (rootActions is! Map) return false;
    final raw = rootActions[actionId];
    if (raw is! Map) return false;
    final scope = _lastScope;
    if (scope == null || !mounted) return false;
    final block = _Block(scope, widget.asset);
    final input = raw['input'];
    if (input is Map) {
      if (raw['action'] == 'none') return true;
      final rest = {...raw}..remove('input');
      block._ask(
        block._resolve(input).cast<String, Object?>(),
        (value) => mounted
            ? _Block(
                scope.with_({'value': value}),
                widget.asset,
              )._resolve(rest).cast<String, Object?>()
            : null,
      );
      return true;
    }
    final resolved = block._carded(block._resolve(raw).cast<String, Object?>());
    scope.card.feedback(TouchFeedback.tap);
    unawaited(block._dispatch(resolved, entity: scope.entityId));
    return true;
  }

  /// A plugin card tells the plugin whether it is on screen: not on a
  /// view kept built out of sight, under the screensaver or in an
  /// editor's preview.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown = !widget.scope.preview && TickerMode.valuesOf(context).enabled;
    _presence();
    _syncClock();
  }

  void _presence() {
    final card = widget.card;
    if (card == null) return;
    final type = card.type;
    if (!isPluginCardType(type) || widget.scope.preview) return;
    pluginCardPresence.shown(this, type, _shown);
  }

  @override
  void didUpdateWidget(TemplateCardView old) {
    super.didUpdateWidget(old);
    if (old.standalone != widget.standalone) {
      if (old.standalone) dashboardSkins.removeListener(_changed);
      if (widget.standalone) dashboardSkins.addListener(_changed);
    }
    if (!identical(old.actionController, widget.actionController)) {
      if (old.actionController?._runner == _runHeaderAction) {
        old.actionController?._runner = null;
      }
      _bindController(widget.actionController);
    }
    if (old.scope.preview != widget.scope.preview) {
      _shown = !widget.scope.preview && TickerMode.valuesOf(context).enabled;
      _syncClock();
    }
    if (old.card?.type != widget.card?.type) {
      if (old.card != null) {
        pluginCardPresence.shown(this, old.card!.type, false);
      }
      _presence();
    }
    if (old.plugin != widget.plugin) {
      _data?.removeListener(_changed);
      _listenData();
    }
  }

  void _listenData() {
    final plugin = widget.plugin;
    _data = plugin == null ? null : pluginCardData.of(plugin);
    _data?.addListener(_changed);
  }

  @override
  void dispose() {
    if (widget.actionController?._runner == _runHeaderAction) {
      widget.actionController?._runner = null;
    }
    if (widget.standalone) {
      dashboardSkins.removeListener(_changed);
    }
    if (widget.card != null) {
      pluginCardPresence.shown(this, widget.card!.type, false);
    }
    _users?.removeListener(_changed);
    _data?.removeListener(_changed);
    _view?.removeListener(_changed);
    _player?.removeListener(_changed);
    _calendars?.removeListener(_calendarsChanged);
    _releaseTodo();
    _releaseQueue();
    _setListeningResume(false);
    _tick?.cancel();
    _failure.dispose();
    for (final w in _watched.values) {
      w.removeListener(_changed);
    }
    widget.scope.manager.releaseEntities(this);
    if (_forecastOf != null) {
      _forecast?.removeListener(_changed);
      widget.scope.manager.releaseForecast(_forecastOf!);
    }
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _calendarsChanged() {
    if (_calendarList() != _calendarsDrawn) _changed();
  }

  String _calendarList() {
    final cal = widget.scope.manager.calendar;
    return cal == null ? '' : '${pluginCalendars(cal.calendars, cal.hidden)}';
  }

  void _todoChanged() {
    if (_todoList() != _todoDrawn) _changed();
  }

  String _todoList() {
    final todo = widget.scope.manager.todo;
    return todo == null ? '' : '${pluginTodoLists(todo.all)}';
  }

  void _releaseTodo() {
    _todo?.changes.removeListener(_todoChanged);
    _todo?.unwatch(this);
    _todo = null;
  }

  /// Follows what the build just read: its entities, the time and the
  /// forecast, and lets go of what it no longer reads.
  void _follow(_Scope s) {
    final ids = s.entities;
    for (final id in [..._watched.keys]) {
      if (!ids.contains(id)) _watched.remove(id)!.removeListener(_changed);
    }
    for (final id in ids) {
      if (_watched.containsKey(id)) continue;
      final w = widget.scope.manager.entities.watch(id);
      w.addListener(_changed);
      _watched[id] = w;
    }
    widget.scope.manager.holdEntities(this, ids);
    if (s.seconds != _seconds ||
        s.minutes != _minutes ||
        !listEquals(s.agos, _agos)) {
      _seconds = s.seconds;
      _minutes = s.minutes;
      _agos = List.unmodifiable(s.agos);
      _earlyRetries = 0;
      _tick?.cancel();
      _tick = null;
    }
    _drawnTimeSig = _timeSignature();
    _syncClock();
    final view = s.views ? widget.scope.viewPath : null;
    if (view != _view) {
      _view?.removeListener(_changed);
      _view = view?..addListener(_changed);
    }
    final player = s.player ? widget.scope.manager.media?.nowPlaying : null;
    if (player != _player) {
      _player?.removeListener(_changed);
      _player = player?..addListener(_changed);
    }
    final calendars = s.calendars
        ? widget.scope.manager.calendar?.changes
        : null;
    if (calendars != _calendars) {
      _calendars?.removeListener(_calendarsChanged);
      _calendars = calendars?..addListener(_calendarsChanged);
    }
    if (calendars != null) _calendarsDrawn = _calendarList();
    final todo = s.todo ? widget.scope.manager.todo : null;
    if (todo != _todo) {
      _releaseTodo();
      // The lists and none of their items.
      _todo = todo
        ?..changes.addListener(_todoChanged)
        ..watch(this, entities: const {});
    }
    if (todo != null) _todoDrawn = _todoList();
    final queueOf = s.queue ? widget.scope.manager.media : null;
    if (queueOf != _queueOf) {
      _releaseQueue();
      _queueOf = queueOf
        ?..queue.addListener(_changed)
        ..queueUpNext.addListener(_changed)
        ..holdQueue(this);
    }
    final users = s.user ? widget.scope.manager.users?.changes : null;
    if (users != _users) {
      _users?.removeListener(_changed);
      _users = users?..addListener(_changed);
    }
    final weather = s.forecastOf;
    if (weather != _forecastOf) {
      if (_forecastOf != null) {
        _forecast?.removeListener(_changed);
        widget.scope.manager.releaseForecast(_forecastOf!);
      }
      _forecastOf = weather;
      _forecast = weather == null
          ? null
          : widget.scope.manager.watchForecast(weather);
      _forecast?.addListener(_changed);
    }
  }

  /// Says which of the template's expressions did not work in the draw
  /// [s] is of: each once in the app log and the first to edit mode.
  void _report(_Scope s) {
    final failures = s.failures;
    if (failures == null) {
      _failure.value = null;
      return;
    }
    final manager = widget.scope.manager;
    final type = widget.card?.type ?? 'view:${widget.plugin ?? 'plugin'}';
    final plugin = widget.plugin;
    final from = isPluginCardType(type) || plugin == null
        ? type
        : '$type from the plugin $plugin';
    for (final MapEntry(key: expression, value: why) in failures.entries) {
      if (_logged.length >= 256 || !_logged.add('$from\n$expression')) continue;
      manager.log.warn(
        manager.name,
        'The template of $from has an expression that does not work: '
        '$expression ($why)',
      );
    }
    _failure.value = _failureText(s);
  }

  /// The first expression that did not work in the draw [s] is of, over
  /// why. Null when all of them worked.
  static String? _failureText(_Scope s) {
    final first = s.failures?.entries.firstOrNull;
    return first == null ? null : '${first.key}\n${first.value}';
  }

  void _releaseQueue() {
    _queueOf
      ?..queue.removeListener(_changed)
      ..queueUpNext.removeListener(_changed)
      ..releaseQueue(this);
    _queueOf = null;
  }

  void _setListeningResume(bool want) {
    if (want == _listeningResume) return;
    _listeningResume = want;
    if (want) {
      changedAgoResumed.addListener(_onResumed);
    } else {
      changedAgoResumed.removeListener(_onResumed);
    }
  }

  String _timeSignature() {
    final now = DateTime.now();
    return [
      if (_seconds) 's:${now.second}',
      if (_minutes)
        'm:${now.year}-${now.month}-${now.day}-${now.hour}-${now.minute}',
      for (final t in _agos) 'a:${changedAgoBucket(t)}',
    ].join('|');
  }

  void _onResumed() {
    if (!mounted || !_shown) return;
    _tick?.cancel();
    _tick = null;
    _earlyRetries = 0;
    if (_timeSignature() != _drawnTimeSig) {
      setState(() {});
    } else {
      _syncClock();
    }
  }

  void _syncClock() {
    final active = _shown && (_seconds || _minutes || _agos.isNotEmpty);
    _setListeningResume(active);
    if (!active) {
      _tick?.cancel();
      _tick = null;
      _earlyRetries = 0;
      return;
    }
    if (_tick == null) _schedule();
  }

  void _schedule() {
    _tick?.cancel();
    _tick = null;
    if (!_shown || (!_seconds && !_minutes && _agos.isEmpty)) return;
    Duration? wait;
    void pick(Duration d) {
      if (wait == null || d < wait!) wait = d;
    }

    final now = DateTime.now();
    if (_seconds) {
      pick(Duration(milliseconds: 1000 - now.millisecond + 5));
    }
    if (_minutes) {
      pick(
        Duration(seconds: 60 - now.second, milliseconds: -now.millisecond + 5),
      );
    }
    if (_agos.isNotEmpty) {
      for (final t in _agos) {
        pick(changedAgoNextDelay(t));
      }
    }
    if (wait == null) return;
    if (_earlyRetries > 0) {
      final minWait = Duration(milliseconds: 16 << _earlyRetries.clamp(0, 12));
      if (wait! < minWait) wait = minWait;
    }
    _tick = Timer(wait!, () {
      _tick = null;
      if (!mounted || !_shown) return;
      if (_timeSignature() != _drawnTimeSig) {
        _earlyRetries = 0;
        setState(() {});
      } else {
        _earlyRetries++;
        _schedule();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final card = widget.card;
    final config = widget.config ?? card?.config ?? const {};
    final entity = config['entity'] is String
        ? config['entity'] as String
        : card?.entity;
    final s = _Scope(
      context: context,
      card: scope,
      config: config,
      entityId: entity,
      helpers: widget.helpers,
      forecast: _forecast?.value,
      data: _data?.value ?? const {},
      plugin: widget.plugin,
      locals: widget.locals,
      onAction: widget.onAction,
      iconFlash: card?.ruled?.iconFlash,
    );
    _lastScope = s;
    final root = widget.template;
    final body = _Block(s, widget.asset).build(root);
    // Read after the build, which is when the scope learned what it reads.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _follow(s);
      _report(s);
    });
    if (widget.standalone || card == null) {
      return body;
    }
    Widget out = body;
    // The card's own tap and hold where the template sets none.
    if (root['tap'] == null && root['hold'] == null) {
      out = Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: runCardAction(scope, tapAction(card, entity), entity),
          onLongPress: runCardAction(scope, holdAction(card, entity), entity),
          child: out,
        ),
      );
    }
    // A plugin's card sized to its content is laid out as tall as its
    // template wants and reports that height, which the view then lays
    // out around, as it does around a Markdown card.
    if (isPluginCardType(card.type) && card.autoHeight) {
      final content = out;
      out = reportCardHeight(card, content);
    }
    // Edit mode names an expression that does not work, which otherwise
    // reads as null and leaves the card as if it had no data. What this
    // build met shows in the same draw, since an editor's preview is drawn
    // once. What a drawing meets while it paints comes a frame later.
    if (cardEditing(scope)) {
      final met = _failureText(s);
      out = Stack(
        fit: StackFit.passthrough,
        children: [
          out,
          Positioned.fill(
            child: ValueListenableBuilder<String?>(
              valueListenable: _failure,
              builder: (context, later, _) {
                final failure = met ?? later;
                if (failure == null) return const SizedBox.shrink();
                // Over the bottom of the card. On a short card it covers
                // all of it and its first lines are the ones that stay.
                return IgnorePointer(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: SizedBox(
                      width: double.infinity,
                      child: ColoredBox(
                        color: scope.theme.card,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(
                            failure,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: scope.secondaryText.copyWith(
                              color: const Color(0xFFE5484D),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
    if (root['shell'] == false) return out;
    final state = entity == null ? null : scope.manager.entities[entity];
    return CardShell(
      scope: scope,
      on: entityIsActive(state),
      unavailable: state?.unavailable ?? false,
      child: out,
    );
  }
}

// ── Scope ──────────────────────────────────────────────────────────

/// What a template's expressions read, recording what they read so the
/// card follows it: entities, the time and the forecast.
class _Scope implements TemplateScope, TemplateFailures {
  _Scope({
    required this.context,
    required this.card,
    required this.config,
    required this.entityId,
    required this.helpers,
    required this.forecast,
    this.data = const {},
    this.plugin,
    Map<String, Object?>? locals,
    this.onAction,
    this.iconFlash,
  }) : locals = locals ?? const {};

  final BuildContext context;
  final CardScope card;
  final Map<String, Object?> config;
  final String? entityId;
  final Map<String, Object?> helpers;
  final List<Map>? forecast;
  final Map<String, Object?> data;

  /// The plugin that brings the template, whose renderers its `texture`
  /// blocks show.
  final String? plugin;
  final Map<String, Object?> locals;
  final Future<bool> Function(Map<String, Object?> action, {String? entity})?
  onAction;
  final FlashSpec? iconFlash;

  final entities = <String>{};
  bool seconds = false;
  bool minutes = false;
  final agos = <DateTime>[];
  bool views = false;
  bool user = false;
  bool player = false;
  bool queue = false;
  bool calendars = false;
  bool todo = false;
  String? forecastOf;

  /// The expressions that did not work in this draw, each with why: the
  /// first few, since one mistake in a repeated block fails once a row.
  Map<String, String>? failures;

  @override
  void failed(String expression, String error) {
    final all = _root.failures ??= {};
    if (all.length < 8) all.putIfAbsent(expression, () => error);
  }

  _Scope with_(Map<String, Object?> more) {
    final child = _Scope(
      context: context,
      card: card,
      config: config,
      entityId: entityId,
      helpers: helpers,
      forecast: forecast,
      data: data,
      plugin: plugin,
      locals: {...locals, ...more},
      onAction: onAction,
    );
    // What the child reads, the parent follows.
    child._parent = this;
    return child;
  }

  _Scope? _parent;
  _Scope get _root => _parent?._root ?? this;

  static final _dateFormats = <(String, String?), DateFormat>{};

  static DateFormat _cachedDateFormat(String pattern, String? locale) {
    final key = (pattern, locale);
    if (_dateFormats[key] case final cached?) return cached;
    if (_dateFormats.length > 64) _dateFormats.clear();
    return _dateFormats[key] = DateFormat(pattern, locale);
  }

  final _entityMaps = <String, Map<String, Object?>>{};
  Map<String, Object?>? _skinMap;
  Map<String, Object?>? _sizeMap;
  Map<String, Object?>? _userMap;

  EntityState? _state(String? id) {
    if (id == null || id.isEmpty || !id.contains('.')) return null;
    _root.entities.add(id);
    return card.manager.entities[id];
  }

  Map<String, Object?>? _entityMap(EntityState? st) => st == null
      ? null
      : (_root._entityMaps[st.entityId] ??= {
          'id': st.entityId,
          'state': st.state,
          'attributes': st.attributes,
          'domain': st.domain,
          'name': card.nameOf(st),
          'icon': st.icon ?? domainIcon(st),
          'active': entityIsActive(st),
          'unavailable': st.unavailable,
          'text': stateText(card, st),
          'last_changed': st.lastChanged?.toIso8601String(),
        });

  Color _skin(String key) {
    final t = card.theme;
    return switch (key) {
      'text' => t.text,
      'muted' => t.muted,
      'primary' => t.primary,
      'card' => t.card,
      'box' => t.box,
      'background' => t.background,
      'border' => t.cardBorder,
      'fill' => t.fill,
      'inactive' => t.inactive ?? t.muted,
      _ => t.text,
    };
  }

  @override
  Object? name(String name) {
    if (locals.containsKey(name)) return locals[name];
    switch (name) {
      case 'entity':
        return _entityMap(_state(entityId));
      case 'card':
        return _card ??= _cardHelpers();
      case 'config':
        return config;
      case 'skin':
        return _root._skinMap ??= {
          for (final k in const [
            'text',
            'muted',
            'primary',
            'card',
            'box',
            'background',
            'border',
            'fill',
            'inactive',
          ])
            k: _skin(k),
          'dark': card.theme.dark,
        };
      case 'size':
        return _root._sizeMap ??= () {
          final m = card.metrics;
          return <String, Object?>{
            'title': m.title,
            'name': m.name,
            'state': m.state,
            'disc': m.disc,
            'inset': m.inset,
            'pad': m.pad,
            'gap': m.gap,
            'radius': m.radius,
            'row': m.rowHeight,
            'feature': m.featureHeight,
          };
        }();
      case 'now':
        _root.minutes = true;
        return _NowMap(this);
      case 'views':
        _root.views = true;
        final d = card.dashboard;
        final current = card.viewPath?.value ?? d?.views.firstOrNull?.path;
        return [
          if (d != null)
            for (final v in d.views)
              {
                'path': v.path,
                'title': v.title,
                'icon': v.icon,
                'current': v.path == current,
              },
        ];
      case 'view':
        _root.views = true;
        final d = card.dashboard;
        final path = card.viewPath?.value;
        final v = d?.view(path);
        return v == null ? null : {'path': v.path, 'title': v.title};
      case 'forecast':
        final weather = textOf(config['forecast_entity']) ?? entityId;
        if (weather != null && weather.startsWith('weather.')) {
          _root.forecastOf = weather;
        }
        return forecast ?? const [];
      case 'data':
        return data;
      case 'player':
        _root.player = true;
        return _PlayerMap(this);
      case 'calendars':
        _root.calendars = true;
        final cal = card.manager.calendar;
        return cal == null
            ? const []
            : pluginCalendars(cal.calendars, cal.hidden);
      case 'todo_lists':
        _root.todo = true;
        final todo = card.manager.todo;
        return todo == null ? const [] : pluginTodoLists(todo.all);
      case 'user':
        _root.user = true;
        return _root._userMap ??= () {
          final u = card.manager.users;
          if (u == null) {
            return const <String, Object?>{
              'id': 'guest',
              'name': 'Guest',
              'isGuest': true,
              'is_guest': true,
              'color': '',
              'personEntity': '',
              'person_entity': '',
              'role': 'guest',
            };
          }
          final active = u.activeUser;
          final role = u.activeRole;
          return <String, Object?>{
            'id': active.id,
            'name': active.name,
            'isGuest': active.isGuest,
            'is_guest': active.isGuest,
            'color': active.color,
            'personEntity': active.personEntity,
            'person_entity': active.personEntity,
            'role': role.id,
            'roleName': role.name,
            'role_name': role.name,
            'isAdmin': role.permissions.admin,
            'is_admin': role.permissions.admin,
          };
        }();
    }
    return null;
  }

  @override
  Object? call(String fn, List<Object?> a) {
    String? id(int i) => i < a.length && a[i] is String ? a[i] as String : null;
    switch (fn) {
      case 'state':
        return _state(id(0))?.state;
      case 'attr':
        return _state(id(0))?.attributes[id(1)];
      case 'entity':
        return _entityMap(_state(id(0)));
      case 'active':
        return entityIsActive(_state(id(0)));
      case 'name':
        return card.nameOf(_state(id(0)));
      case 'icon':
        final st = _state(id(0));
        return st?.icon ??
            domainIcon(st, fallbackDomain: id(0)?.split('.').first);
      case 'text':
        final st = _state(id(0));
        return st == null ? '' : stateText(card, st);
      case 'color':
        // A color by its Home Assistant name, a skin color or CSS.
        final v = a.isEmpty ? null : a[0];
        if (v is Color) return v;
        return card.theme.namedColor(v) ?? parseSkinColor(v);
      case 'domain_color':
        return card.theme.domainColor(_state(id(0)));
      case 'mix':
        final x = _color(a.isEmpty ? null : a[0]);
        final y = _color(a.length > 1 ? a[1] : null);
        final t = (a.length > 2 ? toNum(a[2]) : .5) ?? .5;
        if (x == null || y == null) return x ?? y;
        return Color.lerp(x, y, t.toDouble().clamp(0, 1));
      case 'alpha':
        final c = _color(a.isEmpty ? null : a[0]);
        final v = (a.length > 1 ? toNum(a[1]) : 1) ?? 1;
        return c?.withValues(alpha: v.toDouble().clamp(0, 1));
      case 'date':
        final t = _time(a.isEmpty ? null : a[0]);
        final pattern = a.length > 1 ? toText(a[1]) : 'yMMMd';
        if (t == null) return '';
        return _cachedDateFormat(pattern, _locale()).format(t);
      case 'time':
        final t = _time(a.isEmpty ? null : a[0]);
        if (t == null) return '';
        final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
        return _cachedDateFormat(h24 ? 'HH:mm' : 'h:mm a', _locale()).format(t);
      case 'ago':
        final t = _time(a.isEmpty ? null : a[0]);
        if (t != null) _root.agos.add(t);
        return t == null ? '' : changedAgo(context, t);
      case 'minutes_until' ||
          'hours_until' ||
          'days_until' ||
          'minutes_since' ||
          'hours_since' ||
          'days_since':
        final t = _time(a.isEmpty ? null : a[0]);
        if (t == null) return null;
        _root.minutes = true;
        final now = DateTime.now();
        return switch (fn) {
          'minutes_until' => t.difference(now).inMinutes,
          'hours_until' => t.difference(now).inHours,
          'days_until' => calendarDaysBetween(now, t),
          'minutes_since' => now.difference(t).inMinutes,
          'hours_since' => now.difference(t).inHours,
          _ => calendarDaysBetween(t, now),
        };
    }
    return basicTemplateFunction(fn, a);
  }

  Map<String, Object?>? _card;

  /// What the built-in card would show for its entity: its name, icon and
  /// color, whether it is on, its state in words and a value from 0 to 1
  /// for a slider or fill, such as a light's brightness.
  Map<String, Object?> _cardHelpers() {
    final st = _state(entityId);
    final t = card.theme;
    final own = t.namedColor(config['color']);
    final attrs = st?.attributes ?? const {};
    double? level;
    if (st != null && !st.unavailable) {
      switch (st.domain) {
        case 'light':
          final b = toNum(attrs['brightness']);
          level = st.state == 'on' ? (b == null ? 1 : b / 255) : 0;
        case 'cover':
          final p = toNum(attrs['current_position']);
          if (p != null) level = p / 100;
        case 'fan':
          final p = toNum(attrs['percentage']);
          level = st.state == 'on' ? (p == null ? 1 : p / 100) : 0;
        case 'media_player':
          final v = toNum(attrs['volume_level']);
          if (v != null) level = v.toDouble();
        case 'input_number' || 'number':
          final x = toNum(st.state), lo = toNum(attrs['min']);
          final hi = toNum(attrs['max']);
          if (x != null && lo != null && hi != null && hi > lo) {
            level = (x - lo) / (hi - lo);
          }
        default:
          level = entityIsActive(st) ? 1 : 0;
      }
    }
    return {
      ...helpers,
      'name': config['name'] ?? card.nameOf(st) ?? entityId ?? '',
      'icon':
          config['icon'] ??
          st?.icon ??
          domainIcon(st, fallbackDomain: entityId?.split('.').first),
      'color': own ?? t.domainColor(st),
      'active': entityIsActive(st),
      'unavailable': st?.unavailable ?? false,
      'state': st == null
          ? ''
          : stateText(card, st, content: config['state_content']),
      'level': level?.clamp(0.0, 1.0),
    };
  }

  String _locale() => Localizations.localeOf(context).toLanguageTag();

  DateTime? _time(Object? v) {
    if (v is DateTime) return v;
    if (v is Map && v['iso'] is String) {
      return DateTime.tryParse(v['iso'] as String)?.toLocal();
    }
    if (v is num) {
      return DateTime.fromMillisecondsSinceEpoch(
        (v < 1e11 ? v * 1000 : v).round(),
      );
    }
    if (v is String) return DateTime.tryParse(v)?.toLocal();
    return null;
  }
}

/// `now` in a template: its parts, and reading `second` ticks the card
/// each second rather than each minute.
/// The kiosk's own player, as the Mini media player card shows it: what
/// the speaker picked under Settings > Media Player plays. Reading
/// `position` or `progress` while it plays draws the card again each
/// second.
class _PlayerMap extends MapBase<String, Object?> {
  _PlayerMap(this.scope);

  final _Scope scope;

  static const _keys = [
    'active',
    'title',
    'artist',
    'album',
    'artwork',
    'playing',
    'state',
    'position',
    'duration',
    'progress',
    'volume',
    'muted',
    'name',
    'commands',
    'library',
    'queue',
    'up_next',
  ];

  DashboardMedia? get _media => scope.card.manager.media;

  @override
  Object? operator [](Object? key) {
    final media = _media;
    final now = media?.nowPlaying.value;
    final playing = now?['playing'] == true;
    String? text(String k) {
      final v = now?[k];
      return v == null || '$v'.isEmpty ? null : '$v';
    }

    double seconds(String k) => ((now?[k] as num?) ?? 0) / 1000;
    double position() {
      var ms = (now?['positionMs'] as num?)?.toDouble() ?? 0;
      final at = (now?['receivedAt'] as num?)?.toInt();
      if (playing && at != null) {
        scope._root.seconds = true;
        ms += DateTime.now().millisecondsSinceEpoch - at;
      }
      final duration = (now?['durationMs'] as num?)?.toDouble() ?? 0;
      return (duration > 0 ? ms.clamp(0, duration) : math.max(0, ms)) / 1000;
    }

    switch (key) {
      case 'active':
        return now != null;
      case 'title' || 'artist' || 'album':
        return text('$key');
      case 'artwork':
        final url = text('artworkUrl');
        return url == null ? null : 'player:$url';
      case 'playing':
        return playing;
      case 'state':
        return now == null
            ? 'idle'
            : playing
            ? 'playing'
            : 'paused';
      case 'position':
        return now == null ? null : position();
      case 'duration':
        final d = seconds('durationMs');
        return now == null || d <= 0 ? null : d;
      case 'progress':
        final d = seconds('durationMs');
        return now == null || d <= 0 ? null : (position() / d).clamp(0, 1);
      case 'volume':
        if (now == null || !(media?.volumeAvailable ?? false)) return null;
        final level = media!.volumeLevel;
        return level == null ? null : (level / 100).clamp(0, 1);
      case 'muted':
        return media?.muted ?? false;
      case 'name':
        final name = media?.playerName ?? '';
        return now == null || name.isEmpty ? null : name;
      case 'commands':
        return [
          for (final c in (now?['supportedCommands'] as List? ?? const []))
            '$c',
        ];
      case 'library':
        return media?.libraryAvailable ?? false;
      case 'queue':
        // From the playing item on: what has played stays in the Now
        // Playing view's panel.
        scope._root.queue = true;
        return [
          for (final row in media?.queue.value ?? const <Map>[])
            if (row['played'] != true)
              {
                'id': row['id'],
                'title': row['title'],
                'artist': '${row['artist'] ?? ''}'.isEmpty
                    ? null
                    : row['artist'],
                'artwork': row['artworkUrl'] == null
                    ? null
                    : 'player:${row['artworkUrl']}',
                'duration': row['durationMs'] is num
                    ? (row['durationMs'] as num) / 1000
                    : null,
                'current': row['current'] == true,
              },
        ];
      case 'up_next':
        scope._root.queue = true;
        return media?.queueUpNext.value ?? 0;
    }
    return null;
  }

  @override
  Iterable<String> get keys => _keys;

  @override
  void operator []=(String key, Object? value) =>
      throw UnsupportedError('read only');

  @override
  void clear() => throw UnsupportedError('read only');

  @override
  Object? remove(Object? key) => throw UnsupportedError('read only');
}

class _NowMap extends MapBase<String, Object?> {
  _NowMap(this.scope) : at = DateTime.now();

  final _Scope scope;
  final DateTime at;

  @override
  Object? operator [](Object? key) {
    switch (key) {
      case 'second':
        scope._root.seconds = true;
        return at.second;
      case 'minute':
        return at.minute;
      case 'hour':
        return at.hour;
      case 'day':
        return at.day;
      case 'month':
        return at.month;
      case 'year':
        return at.year;
      case 'weekday':
        return at.weekday;
      case 'iso':
        return at.toIso8601String();
      case 'ms':
        return at.millisecondsSinceEpoch;
    }
    return null;
  }

  @override
  void operator []=(String key, Object? value) {}
  @override
  void clear() {}
  @override
  Iterable<String> get keys => const [
    'second',
    'minute',
    'hour',
    'day',
    'month',
    'year',
    'weekday',
    'iso',
    'ms',
  ];
  @override
  Object? remove(Object? key) => null;
}

Color? _color(Object? v) {
  if (v is Color) return v;
  return parseSkinColor(v);
}

// ── Blocks ─────────────────────────────────────────────────────────

/// Parsed values, per block map and key, so a card drawn again parses
/// nothing again.
final _parsed = Expando<Map<String, TemplateValue>>();

class _Block {
  _Block(this.s, this.asset);

  final _Scope s;
  final String Function(String name)? asset;

  /// The block whose `let` this scope already holds.
  Map? _bound;

  Object? v(Map block, String key) {
    final cache = _parsed[block] ??= {};
    return (cache[key] ??= TemplateValue.cached(block[key])).of(s);
  }

  double? n(Map block, String key) => toNum(v(block, key))?.toDouble();
  String? t(Map block, String key) {
    final x = v(block, key);
    return x == null ? null : toText(x);
  }

  Color? colorOf(Object? x) {
    if (x is Color) return x;
    if (x is String && x.startsWith('skin.')) return s._skin(x.substring(5));
    return s.card.theme.namedColor(x) ?? parseSkinColor(x);
  }

  Color? c(Map block, String key) => colorOf(v(block, key));

  Alignment? align(Object? x) {
    if (x is List && x.length == 2) {
      final dx = toNum(
        x[0] is String ? TemplateValue.cached(x[0]).of(s) : x[0],
      )?.toDouble();
      final dy = toNum(
        x[1] is String ? TemplateValue.cached(x[1]).of(s) : x[1],
      )?.toDouble();
      if (dx != null && dy != null && dx.isFinite && dy.isFinite) {
        return Alignment(dx, dy);
      }
    }
    return switch (x) {
      'top-left' => Alignment.topLeft,
      'top' => Alignment.topCenter,
      'top-right' => Alignment.topRight,
      'left' => Alignment.centerLeft,
      'center' => Alignment.center,
      'right' => Alignment.centerRight,
      'bottom-left' => Alignment.bottomLeft,
      'bottom' => Alignment.bottomCenter,
      'bottom-right' => Alignment.bottomRight,
      _ => null,
    };
  }

  EdgeInsets? insets(Object? x) {
    if (x is num) return EdgeInsets.all(x.toDouble());
    if (x is List && x.length == 2) {
      return EdgeInsets.symmetric(
        vertical: toNum(x[0])?.toDouble() ?? 0,
        horizontal: toNum(x[1])?.toDouble() ?? 0,
      );
    }
    if (x is List && x.length == 4) {
      double e(int i) => toNum(x[i])?.toDouble() ?? 0;
      return EdgeInsets.fromLTRB(e(3), e(0), e(1), e(2));
    }
    return null;
  }

  Duration? duration(Map block) {
    final a = block['animate'];
    if (a == null || a == false) return null;
    if (a is num) return Duration(milliseconds: a.toInt().clamp(0, 5000));
    if (a is Map) {
      return Duration(
        milliseconds: (toNum(a['duration']) ?? 250).toInt().clamp(0, 5000),
      );
    }
    return const Duration(milliseconds: 250);
  }

  List<Widget> children(Map block) => [
    for (final child in (block['children'] as List? ?? const []))
      if (child is Map) build(child),
  ];

  /// [block] drawn, with what every block has: visibility, opacity, its
  /// own actions and a spin.
  Widget build(Map block) {
    // `let` names values the block and everything in it read by name,
    // each worked out once per draw and able to read those before it:
    // the doors left open, counted in one place and listed in another.
    final let = block['let'];
    if (let is Map && let.isNotEmpty && !identical(_bound, block)) {
      var scope = s;
      for (final e in let.entries) {
        scope = scope.with_({
          '${e.key}': TemplateValue.cached(e.value).of(scope),
        });
      }
      return (_Block(scope, asset).._bound = block).build(block);
    }
    if (block.containsKey('visible') && !truthy(v(block, 'visible'))) {
      return const _Hidden();
    }
    Widget w = switch (block['type']) {
      'box' => _box(block),
      'row' || 'column' => _flex(block),
      'scroll' => _scroll(block),
      'grid' => _grid(block),
      'stack' => _stack(block),
      'text' => _text(block),
      'icon' => _icon(block),
      'image' => _image(block),
      'path' => _path(block),
      'arc' => _arc(block),
      'progress' => _progress(block),
      'slider' => _slider(block),
      'toggle' => _toggle(block),
      'checkbox' => _checkbox(block),
      'spacer' => SizedBox(width: n(block, 'size'), height: n(block, 'size')),
      'repeat' => _repeat(block),
      'vector' => _vector(block),
      'texture' => _texture(block),
      _ => const SizedBox.shrink(),
    };
    final opacity = n(block, 'opacity');
    if (opacity != null && opacity < 1) {
      final d = duration(block);
      w = d == null
          ? Opacity(opacity: opacity.clamp(0, 1), child: w)
          : AnimatedOpacity(
              opacity: opacity.clamp(0, 1),
              duration: d,
              child: w,
            );
    }
    final spin = block['spin'];
    if (spin is Map &&
        truthy(TemplateValue.cached(spin['while'] ?? true).of(s))) {
      final speed =
          toNum(TemplateValue.cached(spin['speed'] ?? 90).of(s)) ?? 90;
      w = _Spin(degreesPerSecond: speed.toDouble(), child: w);
    }
    w = _actions(block, w);
    return w;
  }

  Widget _actions(Map block, Widget w) {
    final entity = s.entityId;
    VoidCallback? gesture(String key) {
      final a = block[key];
      if (a is! Map) return null;
      // An action that asks for a text, a date or a time first is worked
      // out once it has the answer, which it reads as `value`.
      final input = a['input'];
      if (input is Map) {
        if (a['action'] == 'none') return null;
        final rest = {...a}..remove('input');
        return () => _ask(
          _resolve(input).cast<String, Object?>(),
          (value) => s.context.mounted
              ? _Block(
                  s.with_({'value': value}),
                  asset,
                )._resolve(rest).cast<String, Object?>()
              : null,
        );
      }
      // What a popup is given is worked out at the tap, not on each draw.
      if (a['let'] is Map && opensPopup(a, s)) {
        return () {
          s.card.feedback(TouchFeedback.tap);
          unawaited(
            _dispatch(
              _carded(_resolve(a).cast<String, Object?>()),
              entity: entity,
            ),
          );
        };
      }
      final resolved = _carded(_resolve(a).cast<String, Object?>());
      final override = s._root.onAction;
      if (override != null) {
        if (resolved['action'] == 'none') return null;
        return () {
          s.card.feedback(TouchFeedback.tap);
          unawaited(_dispatch(resolved, entity: entity));
        };
      }
      return runCardAction(s.card, resolved, entity);
    }

    final tap = gesture('tap'), hold = gesture('hold');
    final doubleTap = gesture('double_tap');
    if (tap == null && hold == null && doubleTap == null) return w;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      onLongPress: hold,
      onDoubleTap: doubleTap,
      child: w,
    );
  }

  /// Asks for what [input], an action's `input`, describes, then runs the
  /// action [then] makes of the answer. Nothing runs when the dialog is
  /// left or [then] gives no action, as for a card that has gone since.
  void _ask(
    Map<String, Object?> input,
    Map<String, Object?>? Function(String? value) then,
  ) {
    final manager = s.card.manager, entity = s.entityId;
    s.card.feedback(TouchFeedback.tap);
    unawaited(() async {
      final answer = await manager.askInput(input);
      if (answer == null) return;
      final action = then(answer.value);
      if (action == null) return;
      await _dispatch(_carded(action), entity: entity);
    }());
  }

  Future<bool> _dispatch(Map<String, Object?> action, {String? entity}) async {
    final override = s._root.onAction;
    if (override != null && await override(action, entity: entity)) {
      return true;
    }
    return s.card.run(action, entity: entity);
  }

  /// [action] with the card's settings when it is `popup`, which opens the
  /// popup the card's plugin brings for it. Its `let` is copied, so the
  /// popup keeps what was tapped whatever the card shows next.
  Map<String, Object?> _carded(Map<String, Object?> action) =>
      action['action'] == 'popup'
      ? {
          ...action,
          'card': s.config,
          if (action['let'] case final Map let) 'let': plainTemplateValue(let),
        }
      : action;

  /// An action with its expressions worked out: [resolveTemplateAction].
  Map _resolve(Map a) => resolveTemplateAction(a, s);

  Widget _box(Map b) {
    final fill = v(b, 'fill');
    Gradient? gradient;
    Color? color;
    if (fill is Map && fill['gradient'] is Map) {
      gradient = _gradient(fill['gradient'] as Map);
    } else {
      color = c(b, 'fill');
    }
    final radius = n(b, 'radius');
    final borderWidth = n(b, 'border_width');
    final borderColor = c(b, 'border');
    final decoration = BoxDecoration(
      color: color,
      gradient: gradient,
      borderRadius: radius == null ? null : BorderRadius.circular(radius),
      border: borderColor == null
          ? null
          : Border.all(color: borderColor, width: borderWidth ?? 1),
    );
    final kids = children(b);
    final child = b['child'] is Map
        ? build(b['child'] as Map)
        : kids.isEmpty
        ? null
        : kids.length == 1
        ? kids.first
        : Column(mainAxisSize: MainAxisSize.min, children: kids);
    final d = duration(b);
    final clip = radius != null && b['clip'] == true
        ? Clip.antiAlias
        : Clip.none;
    if (d != null) {
      return AnimatedContainer(
        duration: d,
        curve: Curves.easeOutCubic,
        width: n(b, 'width'),
        height: n(b, 'height'),
        padding: insets(v(b, 'padding')),
        margin: insets(v(b, 'margin')),
        alignment: align(v(b, 'align')),
        decoration: decoration,
        clipBehavior: clip,
        child: child,
      );
    }
    return Container(
      width: n(b, 'width'),
      height: n(b, 'height'),
      padding: insets(v(b, 'padding')),
      margin: insets(v(b, 'margin')),
      alignment: align(v(b, 'align')),
      decoration: decoration,
      clipBehavior: clip,
      child: child,
    );
  }

  Gradient? _gradient(Map g) {
    Object? at(String k) => TemplateValue.cached(g[k]).of(s);
    final rawColors = at('colors');
    if (rawColors is! List) return null;
    final rawStops = at('stops');
    var stopsValid = rawStops is List && rawStops.length == rawColors.length;
    final colors = <Color>[];
    final stops = <double>[];
    for (var i = 0; i < rawColors.length; i++) {
      final item = rawColors[i];
      final parsed = colorOf(
        item is String ? TemplateValue.cached(item).of(s) : item,
      );
      if (parsed == null) continue;
      colors.add(parsed);
      if (stopsValid) {
        final rawStop = (rawStops as List)[i];
        final sv = toNum(
          rawStop is String ? TemplateValue.cached(rawStop).of(s) : rawStop,
        )?.toDouble();
        if (sv != null && sv.isFinite) {
          stops.add(sv.clamp(0.0, 1.0));
        } else {
          stopsValid = false;
        }
      }
    }
    if (colors.length < 2) return null;
    final effectiveStops = stopsValid && stops.length == colors.length
        ? stops
        : null;
    Alignment where(String k, Alignment d) => align(at(k)) ?? d;
    double? numAt(String k) {
      final x = toNum(at(k))?.toDouble();
      return x != null && x.isFinite ? x : null;
    }

    return switch (at('type')) {
      'radial' => RadialGradient(
        center: where('center', Alignment.center),
        radius: math.max(0.0, numAt('radius') ?? .5),
        colors: colors,
        stops: effectiveStops,
      ),
      'sweep' => SweepGradient(
        center: where('center', Alignment.center),
        startAngle: (numAt('startAngle') ?? 0) * math.pi / 180,
        endAngle: (numAt('endAngle') ?? 360) * math.pi / 180,
        colors: colors,
        stops: effectiveStops,
      ),
      _ => LinearGradient(
        begin: where('begin', Alignment.topCenter),
        end: where('end', Alignment.bottomCenter),
        colors: colors,
        stops: effectiveStops,
      ),
    };
  }

  Widget _flex(Map b) {
    final row = b['type'] == 'row';
    final gap = n(b, 'gap') ?? 0;
    final items = <Widget>[];
    // A hidden child takes no room: no gap before it and no share of the
    // room left. It keeps its place in the list, and its gap one of no
    // size, so the children after it keep their state when it shows.
    var shown = false;
    for (final child in (b['children'] as List? ?? const [])) {
      if (child is! Map) continue;
      final w = build(child);
      final hidden = w is _Hidden;
      if (items.isNotEmpty && gap > 0) {
        final g = hidden || !shown ? 0.0 : gap;
        items.add(SizedBox(width: row ? g : 0, height: row ? 0 : g));
      }
      shown = shown || !hidden;
      final flex = toNum(child['flex'])?.toInt();
      items.add(
        hidden
            ? w
            : flex != null && flex > 0
            ? Expanded(flex: flex, child: w)
            : child['type'] == 'spacer' && child['size'] == null
            ? const Spacer()
            : w,
      );
    }
    final main = switch (v(b, 'justify')) {
      'center' => MainAxisAlignment.center,
      'end' => MainAxisAlignment.end,
      'between' => MainAxisAlignment.spaceBetween,
      'around' => MainAxisAlignment.spaceAround,
      _ => MainAxisAlignment.start,
    };
    final cross = switch (v(b, 'align')) {
      'start' => CrossAxisAlignment.start,
      'end' => CrossAxisAlignment.end,
      'stretch' => CrossAxisAlignment.stretch,
      _ => CrossAxisAlignment.center,
    };
    final fill = b['fill'] == true;
    final scroll = v(b, 'scroll');
    final out = row
        ? Row(
            mainAxisAlignment: main,
            crossAxisAlignment: cross,
            mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
            children: items,
          )
        : Column(
            mainAxisAlignment: main,
            crossAxisAlignment: cross,
            mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
            children: items,
          );
    if (scroll == true || scroll == 'vertical' || scroll == 'horizontal') {
      final axis = scroll == 'horizontal' || (scroll == true && row)
          ? Axis.horizontal
          : Axis.vertical;
      return SingleChildScrollView(
        scrollDirection: axis,
        padding: insets(v(b, 'padding')),
        child: out,
      );
    }
    return out;
  }

  Widget _scroll(Map b) {
    final horizontal = v(b, 'direction') == 'horizontal';
    final gap = n(b, 'gap') ?? 0;
    final pad = insets(v(b, 'padding'));
    List<Widget> rawKids;
    if (b['items'] != null && b['template'] is Map) {
      final items = v(b, 'items');
      final name = b['as'] is String ? b['as'] as String : 'item';
      final itemTemplate = b['template'] as Map;
      rawKids = items is List
          ? [
              for (final (i, item) in items.take(100).indexed)
                _Block(
                  s.with_({name: item, 'index': i}),
                  asset,
                ).build(itemTemplate),
            ]
          : const [];
    } else if (b['child'] is Map) {
      rawKids = [build(b['child'] as Map)];
    } else {
      rawKids = children(b);
    }
    final spaced = <Widget>[];
    var shown = false;
    for (final k in rawKids) {
      final hidden = k is _Hidden;
      if (spaced.isNotEmpty && gap > 0 && !hidden && shown) {
        spaced.add(
          SizedBox(width: horizontal ? gap : 0, height: horizontal ? 0 : gap),
        );
      }
      if (!hidden) shown = true;
      spaced.add(k);
    }
    final cross = switch (v(b, 'align')) {
      'start' => CrossAxisAlignment.start,
      'end' => CrossAxisAlignment.end,
      'center' => CrossAxisAlignment.center,
      _ => horizontal ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
    };
    return SingleChildScrollView(
      scrollDirection: horizontal ? Axis.horizontal : Axis.vertical,
      padding: pad,
      child: horizontal
          ? Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: cross,
              children: spaced,
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: cross,
              children: spaced,
            ),
    );
  }

  Widget _grid(Map b) {
    final fixedCols = toNum(v(b, 'columns'))?.toInt();
    final minTileWidth = n(b, 'min_tile_width') ?? 240;
    final baseGap = n(b, 'gap') ?? 12;
    final crossGap = n(b, 'cross_gap') ?? baseGap;
    final mainGap = n(b, 'main_gap') ?? baseGap;
    final tileHeight = n(b, 'tile_height');
    final aspect = n(b, 'aspect');
    final pad = insets(v(b, 'padding'));

    final List<Widget> tiles;
    if (b['items'] != null && b['template'] is Map) {
      final items = v(b, 'items');
      final name = b['as'] is String ? b['as'] as String : 'item';
      final itemTemplate = b['template'] as Map;
      tiles = items is List
          ? [
              for (final (i, item) in items.take(100).indexed)
                _Block(
                  s.with_({name: item, 'index': i}),
                  asset,
                ).build(itemTemplate),
            ].where((w) => w is! _Hidden).toList()
          : const [];
    } else {
      tiles = [
        for (final k in children(b))
          if (k is! _Hidden) k,
      ];
    }
    if (tiles.isEmpty) return const SizedBox.shrink();

    Widget layoutFor(int cols) {
      final columns = cols.clamp(1, 12);
      final rows = <Widget>[];
      for (var r = 0; r < tiles.length; r += columns) {
        if (r > 0 && mainGap > 0) {
          rows.add(SizedBox(height: mainGap));
        }
        final rowCells = <Widget>[];
        for (var cIdx = 0; cIdx < columns; cIdx++) {
          if (cIdx > 0 && crossGap > 0) {
            rowCells.add(SizedBox(width: crossGap));
          }
          final idx = r + cIdx;
          if (idx < tiles.length) {
            Widget cell = tiles[idx];
            if (tileHeight != null) {
              cell = SizedBox(height: tileHeight, child: cell);
            } else if (aspect != null && aspect > 0) {
              cell = AspectRatio(aspectRatio: aspect, child: cell);
            }
            rowCells.add(Expanded(child: cell));
          } else {
            rowCells.add(const Expanded(child: SizedBox.shrink()));
          }
        }
        rows.add(
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: rowCells),
        );
      }
      Widget out = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      );
      if (pad != null) out = Padding(padding: pad, child: out);
      return out;
    }

    if (fixedCols != null && fixedCols > 0) {
      return layoutFor(fixedCols);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final avail = box.hasBoundedWidth
            ? math.max(0.0, box.maxWidth - (pad?.horizontal ?? 0))
            : minTileWidth * 2;
        final cols = math.max(
          1,
          ((avail + crossGap) / (math.max(80.0, minTileWidth) + crossGap))
              .floor(),
        );
        return layoutFor(cols);
      },
    );
  }

  // A stack fills its space. Where that has no end, as in a row, it takes
  // the size of its largest child instead, and `width` and `height` size it.
  Widget _stack(Map b) {
    final width = n(b, 'width');
    final height = n(b, 'height');
    final stack = LayoutBuilder(
      builder: (context, box) => Stack(
        fit: box.hasBoundedWidth && box.hasBoundedHeight
            ? StackFit.expand
            : StackFit.loose,
        children: _stacked(b),
      ),
    );
    return width == null && height == null
        ? stack
        : SizedBox(width: width, height: height, child: stack);
  }

  List<Widget> _stacked(Map b) => [
    for (final child in (b['children'] as List? ?? const []))
      if (child is Map)
        child['position'] is Map
            ? Positioned(
                left: toNum((child['position'] as Map)['left'])?.toDouble(),
                top: toNum((child['position'] as Map)['top'])?.toDouble(),
                right: toNum((child['position'] as Map)['right'])?.toDouble(),
                bottom: toNum((child['position'] as Map)['bottom'])?.toDouble(),
                child: build(child),
              )
            : Align(
                alignment: align(child['align']) ?? Alignment.center,
                child: build(child),
              ),
  ];

  Widget _text(Map b) {
    final raw = b['text'];
    final style = TextStyle(
      fontSize: n(b, 'size') ?? s.card.metrics.name,
      fontWeight: switch (v(b, 'weight')) {
        'light' => FontWeight.w300,
        'medium' => FontWeight.w500,
        'semibold' => FontWeight.w600,
        'bold' => FontWeight.w700,
        _ => FontWeight.w400,
      },
      color: c(b, 'color') ?? s.card.theme.text,
      height: n(b, 'line_height'),
      letterSpacing: n(b, 'spacing'),
      fontFamily: cardFontFamily(v(b, 'font')) ?? s.card.theme.fontFamily,
      shadows: s.card.theme.textShadows,
    );
    final textAlign = switch (v(b, 'align')) {
      'center' => TextAlign.center,
      'end' || 'right' => TextAlign.end,
      _ => TextAlign.start,
    };
    final lines = n(b, 'max_lines')?.toInt() ?? 1;
    // `items` is a list of names drawn as far as they fit, with a count
    // of the rest: "Garage, Patio +2". With no names the block draws its
    // `text`, as an app that does not know `items` always does.
    final items = b.containsKey('items') ? v(b, 'items') : null;
    if (items is List) {
      final names = [
        for (final item in items)
          if (toText(item).trim().isNotEmpty) toText(item).trim(),
      ];
      if (names.isNotEmpty) {
        final more = b.containsKey('more')
            ? (_parsed[b] ??= {})['more'] ??= TemplateValue.cached(b['more'])
            : null;
        return _FitList(
          names: names,
          separator: b.containsKey('separator')
              ? t(b, 'separator') ?? ''
              : ', ',
          more: (rest) => more == null
              ? '+$rest'
              : toText(more.of(s.with_({'rest': rest}))),
          style: style,
          textAlign: textAlign,
          maxLines: lines,
        );
      }
    }
    Text text(String words) => Text(
      words,
      style: style,
      textAlign: textAlign,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
    );
    // Words Home Assistant renders, as the Markdown and Template cards'.
    if (raw is String && !raw.startsWith('=') && isTemplate(raw)) {
      return TemplatedBuilder(
        manager: s.card.manager,
        fields: {'text': raw},
        variables: {'config': s.config, 'entity': ?s.entityId},
        builder: (context, values, _) => text(values['text'] ?? ''),
      );
    }
    return text(t(b, 'text') ?? '');
  }

  Widget _icon(Map b) {
    final glyph = MdiIcon(
      name: t(b, 'icon') ?? 'mdi:help-circle-outline',
      size: n(b, 'size') ?? s.card.metrics.disc * .6,
      color: c(b, 'color') ?? s.card.theme.text,
      fallback: Icons.circle_outlined,
    );
    final flash = s.iconFlash;
    if (flash == null || !'${b['icon'] ?? ''}'.contains('card.icon')) {
      return glyph;
    }
    return FlashSlot(spec: flash, preview: s.card.preview, child: glyph);
  }

  Widget _image(Map b) {
    final src = t(b, 'src') ?? '';
    final fit = switch (v(b, 'fit')) {
      'contain' => BoxFit.contain,
      'fill' => BoxFit.fill,
      _ => BoxFit.cover,
    };
    Widget image;
    if (src.startsWith('asset:') && asset != null) {
      image = _AssetImage(key: asset!(src.substring(6)), fit: fit);
    } else if (src.startsWith('player:')) {
      // The kiosk's player's artwork, which need not come from Home
      // Assistant.
      final media = s.card.manager.media;
      image = media == null
          ? const SizedBox.shrink()
          : _PlayerArtwork(media: media, url: src.substring(7), fit: fit);
    } else {
      final at = s.card.manager.haImage(src);
      image = at == null
          ? const SizedBox.shrink()
          : CardPicture(
              url: at.uri.toString(),
              headers: at.headers,
              fit: fit,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            );
    }
    final radius = n(b, 'radius');
    if (radius != null) {
      image = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: image,
      );
    }
    return SizedBox(width: n(b, 'width'), height: n(b, 'height'), child: image);
  }

  Widget _path(Map b) {
    final d = t(b, 'd') ?? '';
    final box = b['view_box'];
    final w = box is List && box.length == 2 ? toNum(box[0])!.toDouble() : 24.0;
    final h = box is List && box.length == 2 ? toNum(box[1])!.toDouble() : 24.0;
    return SizedBox(
      width: n(b, 'width'),
      height: n(b, 'height'),
      child: CustomPaint(
        painter: _PathPainter(
          path: MdiIcons.parsed(d),
          viewBox: Size(w, h),
          fill: c(b, 'fill'),
          stroke: c(b, 'stroke'),
          strokeWidth: n(b, 'stroke_width') ?? 1,
        ),
      ),
    );
  }

  /// A value from 0 to 1 that eases to each new value when the block
  /// animates.
  Widget _eased(Map b, double value, Widget Function(double v) draw) {
    final d = duration(b);
    if (d == null) return draw(value);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value),
      duration: d,
      curve: Curves.easeOutCubic,
      builder: (_, x, _) => draw(x),
    );
  }

  Widget _arc(Map b) {
    final value = (n(b, 'value') ?? 0).clamp(0.0, 1.0);
    final color = c(b, 'color') ?? s.card.theme.primary;
    final track = c(b, 'track') ?? s.card.theme.box;
    final start = n(b, 'start') ?? 135;
    final sweep = n(b, 'sweep') ?? 270;
    final width = n(b, 'width') ?? 8;
    final size = n(b, 'size');
    return SizedBox(
      width: size,
      height: size,
      child: _eased(
        b,
        value,
        (x) => CustomPaint(
          painter: _ArcPainter(
            value: x,
            color: color,
            track: track,
            start: start,
            sweep: sweep,
            width: width,
          ),
        ),
      ),
    );
  }

  Widget _progress(Map b) {
    final value = (n(b, 'value') ?? 0).clamp(0.0, 1.0);
    final vertical = v(b, 'direction') == 'up';
    final color = c(b, 'color') ?? s.card.theme.primary;
    final track = c(b, 'track') ?? s.card.theme.box;
    final radius = n(b, 'radius') ?? 999;
    final thickness = n(b, 'height') ?? 6;
    return SizedBox(
      width: vertical ? thickness : n(b, 'width'),
      height: vertical ? n(b, 'width') : thickness,
      child: _eased(
        b,
        value,
        (x) => ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: track),
              FractionallySizedBox(
                alignment: vertical
                    ? Alignment.bottomCenter
                    : AlignmentDirectional.centerStart,
                widthFactor: vertical ? 1 : x,
                heightFactor: vertical ? x : 1,
                child: ColoredBox(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(Map b) {
    final min = n(b, 'min') ?? 0, max = n(b, 'max') ?? 100;
    final value = (n(b, 'value') ?? min).clamp(min, max);
    final change = b['on_change'];
    return CompassClaimTouches(
      child: _TemplateSlider(
        value: value,
        min: min,
        max: max,
        step: n(b, 'step'),
        color: c(b, 'color') ?? s.card.theme.primary,
        track: c(b, 'track') ?? s.card.theme.box,
        height: n(b, 'height') ?? s.card.metrics.featureHeight,
        radius: n(b, 'radius') ?? 12,
        vertical: v(b, 'direction') == 'up',
        onEnd: change is! Map
            ? null
            : (x) {
                final action = _Block(
                  s.with_({'value': x}),
                  asset,
                )._resolve(change).cast<String, Object?>();
                s.card.feedback(TouchFeedback.tap);
                unawaited(_dispatch(action, entity: s.entityId));
              },
      ),
    );
  }

  Widget _toggle(Map b) {
    final on = truthy(v(b, 'value'));
    final change = b['on_change'];
    return GestureDetector(
      onTap: () {
        s.card.feedback(TouchFeedback.tap);
        final action = change is Map
            ? _Block(
                s.with_({'value': !on}),
                asset,
              )._resolve(change).cast<String, Object?>()
            : const {'action': 'toggle'};
        unawaited(_dispatch(action, entity: s.entityId));
      },
      child: IgnorePointer(
        child: DashboardSwitch(
          scope: s.card,
          value: on,
          onChanged: (_) {},
          accent: c(b, 'color'),
        ),
      ),
    );
  }

  /// A checkbox the skin draws. Its `on_change` runs with the new
  /// `value`. Without one it only shows its value, and a touch goes to
  /// the block's own `tap` or to the card.
  Widget _checkbox(Map b) {
    final on = truthy(v(b, 'value'));
    final change = b['on_change'];
    return DashboardCheckbox(
      scope: s.card,
      value: on,
      size: n(b, 'size'),
      accent: c(b, 'color'),
      onChanged: change is! Map
          ? null
          : (next) {
              s.card.feedback(TouchFeedback.tap);
              final action = _Block(
                s.with_({'value': next}),
                asset,
              )._resolve(change).cast<String, Object?>();
              unawaited(_dispatch(action, entity: s.entityId));
            },
    );
  }

  /// A drawing the app paints and animates itself: see [VectorView].
  Widget _vector(Map b) => SizedBox(
    width: n(b, 'width'),
    height: n(b, 'height'),
    child: VectorView(
      block: b,
      scope: s,
      asset: asset,
      small: s.card.manager.smallDevice,
      fontFamily: s.card.theme.fontFamily,
      run: (action) {
        s.card.feedback(TouchFeedback.tap);
        unawaited(_dispatch(_carded(action), entity: s.entityId));
      },
      ask: _ask,
    ),
  );

  /// A surface a plugin's renderer draws into: see [PluginTextureView].
  Widget _texture(Map b) {
    final plugin = s.plugin;
    final renderer = b['renderer'];
    if (plugin == null || renderer is! String) return const SizedBox.shrink();
    final args = b['args'];
    return SizedBox(
      width: n(b, 'width'),
      height: n(b, 'height'),
      child: PluginTextureView(
        plugin: plugin,
        renderer: renderer,
        args: args is Map ? _resolve(args).cast<String, Object?>() : const {},
        touch: b['touch'] == true,
        scale: s.card.manager.uiScale.value,
      ),
    );
  }

  Widget _repeat(Map b) {
    final items = v(b, 'items');
    final name = b['as'] is String ? b['as'] as String : 'item';
    final template = b['template'];
    if (items is! List || template is! Map) return const SizedBox.shrink();
    final kids = [
      for (final (i, item) in items.take(50).indexed)
        _Block(s.with_({name: item, 'index': i}), asset).build(template),
    ];
    final gap = n(b, 'gap') ?? 0;
    // An item whose template is hidden takes no room, as in a row or a
    // column: the gap before it has no size.
    final first = kids.indexWhere((k) => k is! _Hidden);
    double before(int i) => i <= first || kids[i] is _Hidden ? 0 : gap;
    return switch (v(b, 'direction')) {
      'wrap' => Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final k in kids)
            if (k is! _Hidden) k,
        ],
      ),
      'row' => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, k) in kids.indexed) ...[
            if (i > 0) SizedBox(width: before(i)),
            b['fill'] == true && k is! _Hidden ? Expanded(child: k) : k,
          ],
        ],
      ),
      _ => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, k) in kids.indexed) ...[
            if (i > 0) SizedBox(height: before(i)),
            k,
          ],
        ],
      ),
    };
  }
}

/// What a block with `visible` false builds: nothing. A row, a column and
/// a repeat tell it from a block that is only empty and leave out its gap.
class _Hidden extends SizedBox {
  const _Hidden() : super.shrink();
}

/// An image under the plugin's assets, decoded once by the skins.
class _AssetImage extends StatelessWidget {
  const _AssetImage({required String key, required this.fit}) : name = key;
  final String name;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final image = skinImage(name);
    if (image == null) return const SizedBox.shrink();
    return RawImage(
      image: image,
      fit: fit,
      filterQuality: FilterQuality.medium,
    );
  }
}

/// The most names of a list [fitListText] tries to draw. A longer list
/// still counts every name it leaves out.
const fitListMost = 50;

/// What a `text` block with `items` draws: as many of [names] as [fits]
/// allows, joined by [separator], then [more] of how many are left out,
/// such as "Garage, Patio +2". [fits] says whether some words fit the
/// block's width and lines.
///
/// Every name is drawn when they all fit, and then there is no count.
/// When not even the first name fits beside the count, that name is cut
/// with an ellipsis and the count stays whole: "Garage si… +2". When
/// no part of it fits, the count stands alone and covers every name.
String fitListText(
  List<String> names, {
  required String separator,
  required String Function(int rest) more,
  required bool Function(String words) fits,
}) {
  if (names.isEmpty) return '';
  // One name has nothing to count: the block cuts it as any text.
  if (names.length == 1) return names.first;
  if (names.length <= fitListMost && fits(names.join(separator))) {
    return names.join(separator);
  }
  final counts = <int, String>{};
  String count(int rest) => counts[rest] ??= more(rest);
  String beside(String words, int rest) {
    final c = count(rest);
    return c.isEmpty ? words : '$words $c';
  }

  String shown(int n) =>
      beside(names.take(n).join(separator), names.length - n);
  // The most names that fit with their count. A count can get narrower
  // as it drops, "+10" to "+9", so the search settles on a number of
  // names that fits and whose next does not.
  var lo = 0;
  var hi = math.min(names.length - 1, fitListMost) + 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) ~/ 2;
    if (fits(shown(mid))) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  if (lo > 0) return shown(lo);
  // Not even one name: as much of the first as fits, by whole characters.
  final first = names.first.characters;
  String cut(int k) =>
      beside('${first.take(k).toString().trimRight()}\u2026', names.length - 1);
  lo = 0;
  hi = first.length;
  while (hi - lo > 1) {
    final mid = (lo + hi) ~/ 2;
    if (fits(cut(mid))) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  if (lo > 0) return cut(lo);
  final all = count(names.length);
  return all.isEmpty ? names.first : all;
}

/// A `text` block's `items`: the names that fit its width and lines and a
/// count of the rest, worked out again whenever the room changes. The
/// names are measured as [Text] draws them, with the same style, scale
/// and ellipsis, so what is picked is what fits on this screen.
class _FitList extends StatelessWidget {
  const _FitList({
    required this.names,
    required this.separator,
    required this.more,
    required this.style,
    required this.textAlign,
    required this.maxLines,
  });

  final List<String> names;
  final String separator;
  final String Function(int rest) more;
  final TextStyle style;
  final TextAlign textAlign;
  final int maxLines;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final inherited = DefaultTextStyle.of(context);
      var drawn = inherited.style.merge(style);
      if (MediaQuery.boldTextOf(context)) {
        drawn = drawn.merge(const TextStyle(fontWeight: FontWeight.bold));
      }
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      final locale = Localizations.maybeLocaleOf(context);
      final heights =
          inherited.textHeightBehavior ??
          DefaultTextHeightBehavior.maybeOf(context);
      bool fits(String words) {
        // With no end to the width, as in a row without `flex`, all fit.
        if (!box.hasBoundedWidth) return true;
        final painter = TextPainter(
          text: TextSpan(text: words, style: drawn),
          textAlign: textAlign,
          textDirection: direction,
          textScaler: scaler,
          maxLines: maxLines,
          ellipsis: '\u2026',
          locale: locale,
          textWidthBasis: inherited.textWidthBasis,
          textHeightBehavior: heights,
        )..layout(maxWidth: box.maxWidth);
        final whole = !painter.didExceedMaxLines;
        painter.dispose();
        return whole;
      }

      return Text(
        fitListText(names, separator: separator, more: more, fits: fits),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    },
  );
}

/// Turns its child at a steady speed, as a fan's blades while it is on.
class _Spin extends StatefulWidget {
  const _Spin({required this.degreesPerSecond, required this.child});
  final double degreesPerSecond;
  final Widget child;

  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin>
    with SingleTickerProviderStateMixin, ViewportSightMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: _period,
  );

  Duration get _period => Duration(
    milliseconds: (360000 / widget.degreesPerSecond.abs().clamp(1, 3600))
        .round(),
  );

  void _syncSpin() {
    if (cardInSight) {
      if (!_turn.isAnimating) _turn.repeat();
    } else if (_turn.isAnimating) {
      _turn.stop();
    }
  }

  @override
  void onSightChanged() => _syncSpin();

  @override
  void didUpdateWidget(_Spin old) {
    super.didUpdateWidget(old);
    if (old.degreesPerSecond != widget.degreesPerSecond) {
      _turn.duration = _period;
      if (cardInSight) _turn.repeat();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: RotationTransition(
      turns: widget.degreesPerSecond < 0 ? ReverseAnimation(_turn) : _turn,
      child: RepaintBoundary(child: widget.child),
    ),
  );
}

class _PathPainter extends CustomPainter {
  const _PathPainter({
    required this.path,
    required this.viewBox,
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
  });
  final Path path;
  final Size viewBox;
  final Color? fill;
  final Color? stroke;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final k = math.min(
      size.width / viewBox.width,
      size.height / viewBox.height,
    );
    canvas
      ..save()
      ..translate(
        (size.width - viewBox.width * k) / 2,
        (size.height - viewBox.height * k) / 2,
      )
      ..scale(k);
    if (fill != null) canvas.drawPath(path, Paint()..color = fill!);
    if (stroke != null) {
      canvas.drawPath(
        path,
        Paint()
          ..color = stroke!
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth / k
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PathPainter old) =>
      old.path != path ||
      old.fill != fill ||
      old.stroke != stroke ||
      old.strokeWidth != strokeWidth ||
      old.viewBox != viewBox;
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter({
    required this.value,
    required this.color,
    required this.track,
    required this.start,
    required this.sweep,
    required this.width,
  });
  final double value;
  final Color color;
  final Color track;
  final double start;
  final double sweep;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width, size.height) / 2 - width / 2;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    final a0 = start * math.pi / 180, a = sweep * math.pi / 180;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, a0, a, false, p..color = track);
    if (value > 0) canvas.drawArc(rect, a0, a * value, false, p..color = color);
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.start != start ||
      old.sweep != sweep ||
      old.width != width;
}

/// A template's slider: the value follows the finger, and the action runs
/// with `value` when it lifts, as the dashboard's own sliders do.
class _TemplateSlider extends StatefulWidget {
  const _TemplateSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.color,
    required this.track,
    required this.height,
    required this.radius,
    required this.vertical,
    required this.onEnd,
  });

  final double value;
  final double min;
  final double max;
  final double? step;
  final Color color;
  final Color track;
  final double height;
  final double radius;
  final bool vertical;
  final ValueChanged<double>? onEnd;

  @override
  State<_TemplateSlider> createState() => _TemplateSliderState();
}

class _TemplateSliderState extends State<_TemplateSlider> {
  double? _dragging;

  double _at(Offset p, Size size) {
    final f = widget.vertical ? 1 - (p.dy / size.height) : p.dx / size.width;
    var x = widget.min + (widget.max - widget.min) * f.clamp(0.0, 1.0);
    final step = widget.step;
    if (step != null && step > 0) x = (x / step).round() * step;
    return x.clamp(widget.min, widget.max);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = Size(
        box.maxWidth.isFinite ? box.maxWidth : 200,
        widget.vertical
            ? (box.maxHeight.isFinite ? box.maxHeight : 120)
            : widget.height,
      );
      final shown = _dragging ?? widget.value;
      final range = widget.max - widget.min;
      final f = range <= 0
          ? 0.0
          : ((shown - widget.min) / range).clamp(0.0, 1.0);
      void move(Offset p) => setState(() => _dragging = _at(p, size));
      void end() {
        final x = _dragging;
        if (x != null) widget.onEnd?.call(x);
        Future<void>.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _dragging = null);
        });
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          move(d.localPosition);
          end();
        },
        onHorizontalDragUpdate: widget.vertical
            ? null
            : (d) => move(d.localPosition),
        onHorizontalDragEnd: widget.vertical ? null : (_) => end(),
        onVerticalDragUpdate: widget.vertical
            ? (d) => move(d.localPosition)
            : null,
        onVerticalDragEnd: widget.vertical ? (_) => end() : null,
        child: SizedBox.fromSize(
          size: size,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: widget.track),
                FractionallySizedBox(
                  alignment: widget.vertical
                      ? Alignment.bottomCenter
                      : AlignmentDirectional.centerStart,
                  widthFactor: widget.vertical ? 1 : f,
                  heightFactor: widget.vertical ? f : 1,
                  child: ColoredBox(color: widget.color),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// The artwork of the kiosk's player at [url], fetched as the floating
/// player fetches it. The last track's stays until the next one loads,
/// so a track change never flashes. Nothing when there is none.
class _PlayerArtwork extends StatefulWidget {
  const _PlayerArtwork({
    required this.media,
    required this.url,
    required this.fit,
  });

  final DashboardMedia media;
  final String url;
  final BoxFit fit;

  @override
  State<_PlayerArtwork> createState() => _PlayerArtworkState();
}

class _PlayerArtworkState extends State<_PlayerArtwork> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_PlayerArtwork old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url || old.media != widget.media) _load();
  }

  void _load() {
    final url = widget.url;
    unawaited(
      widget.media.artwork(url).then((bytes) {
        if (mounted && widget.url == url) setState(() => _bytes = bytes);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes == null) return const SizedBox.shrink();
    return Image.memory(
      bytes,
      fit: widget.fit,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
  }
}
