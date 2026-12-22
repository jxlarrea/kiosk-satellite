import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/command_registry.dart';
import 'plugin_manager.dart';

@immutable
class PluginViewTab {
  const PluginViewTab({
    required this.id,
    required this.label,
    this.icon,
  });

  final String id;
  final String label;
  final String? icon;

  static PluginViewTab? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final label = raw['label'];
    if (id is! String || id.isEmpty || label is! String || label.isEmpty) {
      return null;
    }
    final icon = raw['icon'];
    return PluginViewTab(
      id: id,
      label: label,
      icon: icon is String && icon.isNotEmpty ? icon : null,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (icon != null) 'icon': icon,
  };
}

@immutable
class PluginViewAction {
  const PluginViewAction({
    required this.id,
    required this.label,
    this.icon,
    this.primary = false,
  });

  final String id;
  final String label;
  final String? icon;
  final bool primary;

  static PluginViewAction? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final label = raw['label'];
    if (id is! String || id.isEmpty || label is! String || label.isEmpty) {
      return null;
    }
    final icon = raw['icon'];
    return PluginViewAction(
      id: id,
      label: label,
      icon: icon is String && icon.isNotEmpty ? icon : null,
      primary: raw['primary'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    if (icon != null) 'icon': icon,
    'primary': primary,
  };
}

@immutable
class PluginViewSpec {
  const PluginViewSpec({
    required this.pluginId,
    required this.pluginName,
    required this.key,
    required this.title,
    this.icon,
    this.fullBleed = false,
    this.templatePath,
    this.quickControls = true,
    this.tabs = const [],
    this.actions = const [],
  });

  final String pluginId;
  final String pluginName;
  final String key;
  final String title;
  final String? icon;
  final bool fullBleed;
  final String? templatePath;
  final bool quickControls;
  final List<PluginViewTab> tabs;
  final List<PluginViewAction> actions;

  String get id => '$pluginId/$key';
  bool get isTemplate => templatePath != null;

  static PluginViewSpec? fromManifest(
    String pluginId,
    String pluginName,
    Object? raw,
  ) {
    if (raw is! Map) return null;
    final key = raw['key'];
    final title = raw['title'];
    if (key is! String || key.isEmpty || title is! String || title.isEmpty) {
      return null;
    }
    final icon = raw['icon'];
    final template = raw['template'];
    return PluginViewSpec(
      pluginId: pluginId,
      pluginName: pluginName,
      key: key,
      title: title,
      icon: icon is String && icon.isNotEmpty ? icon : null,
      fullBleed: raw['layout'] == 'full_bleed',
      templatePath: template is String && template.isNotEmpty ? template : null,
      quickControls: raw['quickControls'] != false,
      tabs: [
        for (final t in (raw['tabs'] as List? ?? const []))
          ?PluginViewTab.fromJson(t),
      ],
      actions: [
        for (final a in (raw['actions'] as List? ?? const []))
          ?PluginViewAction.fromJson(a),
      ],
    );
  }
}

@immutable
class PluginViewTemplate {
  const PluginViewTemplate({
    required this.id,
    required this.pluginId,
    required this.template,
    this.asset,
  });

  final String id;
  final String pluginId;
  final Map<String, Object?> template;
  final String Function(String name)? asset;
}

class PluginViewTemplateRegistry extends ChangeNotifier {
  final _byId = <String, PluginViewTemplate>{};

  PluginViewTemplate? operator [](String id) => _byId[id];

  void replaceAll(Map<String, PluginViewTemplate> next) {
    if (next.isEmpty && _byId.isEmpty) return;
    _byId
      ..clear()
      ..addAll(next);
    notifyListeners();
  }
}

/// Loaded JSON templates for declarative plugin views, keyed by `<pluginId>/<key>`.
final pluginViewTemplates = PluginViewTemplateRegistry();

class _NativeViewBinding {
  const _NativeViewBinding({
    required this.session,
    required this.generation,
  });

  final String session;
  final int generation;
}

class _ViewHistoryEntry {
  const _ViewHistoryEntry({
    required this.vars,
    required this.trail,
    required this.activeTab,
  });

  final Map<String, Object?> vars;
  final String trail;
  final String activeTab;
}

class PluginViewRuntimeState {
  PluginViewRuntimeState(PluginViewSpec spec)
    : activeTab = spec.tabs.isNotEmpty ? spec.tabs.first.id : '';

  String activeTab;
  String trail = '';
  bool nativeCanGoBack = false;
  List<PluginViewTab>? tabsOverride;
  List<PluginViewAction>? actionsOverride;
  Map<String, Object?> templateVars = const {};
  final List<_ViewHistoryEntry> _history = [];

  bool get canGoBack => nativeCanGoBack || _history.isNotEmpty;

  List<PluginViewTab> effectiveTabs(PluginViewSpec spec) =>
      tabsOverride ?? spec.tabs;

  List<PluginViewAction> effectiveActions(PluginViewSpec spec) =>
      actionsOverride ?? spec.actions;

  void resetTransient(PluginViewSpec spec) {
    trail = '';
    nativeCanGoBack = false;
    tabsOverride = null;
    actionsOverride = null;
    _history.clear();
    final validTabs = effectiveTabs(spec);
    if (validTabs.isEmpty) {
      activeTab = '';
    } else if (!validTabs.any((t) => t.id == activeTab)) {
      activeTab = validTabs.first.id;
    }
  }
}

/// Tracks installed plugin views, which one is open on screen, its header state
/// and sub-step back navigation for both native Android views and template views.
class PluginViewsManager extends ChangeNotifier {
  PluginViewsManager(this.plugins, this.commands) {
    plugins.views = this;
    plugins.installed.addListener(_onPluginsChanged);
    plugins.enabled.addListener(_onPluginsChanged);
    pluginViewTemplates.addListener(_onTemplatesChanged);
    _rebuildCatalog();
  }

  final PluginManager plugins;
  final CommandRegistry commands;

  /// Currently open plugin view (`<pluginId>/<viewKey>`), or null when closed.
  final activeViewId = ValueNotifier<String?>(null);

  /// Positional path arguments from the last `ks://view` or `openPluginView` call.
  final activeArgs = ValueNotifier<List<String>>(const []);

  /// True while Compass rests on a `plugin_view` slot.
  final compassView = ValueNotifier<bool>(false);

  /// The `<pluginId>/<viewKey>` occupying the active Compass slot, or null.
  final compassViewId = ValueNotifier<String?>(null);

  /// Bumps on catalog, availability, header, tab or template state updates.
  final revision = ValueNotifier<int>(0);

  /// Called before opening a view from a command so the display wakes and the screensaver stops.
  Future<void> Function()? onWakeForOpen;

  /// Called when a native view invokes `KsViewContext.close()`.
  VoidCallback? onRequestClose;

  /// Whether the active user's Compass layout holds a view, for
  /// getPluginViews. Set by the container.
  bool Function(String id)? inCompass;

  List<PluginViewSpec> _all = const [];
  final Map<String, Map<String, _NativeViewBinding>> _native = {};
  final Map<String, PluginViewRuntimeState> _states = {};
  bool _disposed = false;

  /// Every view declared by installed plugins.
  List<PluginViewSpec> get all => _all;

  /// Views whose owning plugin is enabled while master Enable Plugins is on.
  List<PluginViewSpec> get enabledViews => [
    if (plugins.enabled.value)
      for (final spec in _all)
        if (_isPluginEnabled(spec.pluginId)) spec,
  ];

  /// True when the view currently on screen is the active Compass slot's view.
  bool get showingCompassView =>
      activeViewId.value != null && activeViewId.value == compassViewId.value;

  /// True when an active native Android plugin view is currently open on screen.
  bool get hasActiveNativeView {
    final id = activeViewId.value;
    if (id == null) return false;
    final spec = byId(id);
    return spec != null && !spec.isTemplate;
  }

  /// True when the active plugin view currently offers an internal back step.
  bool get activeCanGoBack {
    final id = activeViewId.value;
    if (id == null) return false;
    final spec = byId(id);
    if (spec == null) return false;
    return stateOf(spec).canGoBack;
  }

  PluginViewSpec? byId(String id) {
    for (final spec in _all) {
      if (spec.id == id) return spec;
    }
    return null;
  }

  /// Disambiguated label for pickers when two plugins declare views with the same title.
  String pickerLabel(PluginViewSpec spec) {
    final clash = _all.any(
      (other) => other.id != spec.id && other.title == spec.title,
    );
    return clash ? '${spec.title} (${spec.pluginName})' : spec.title;
  }

  Map<String, Object?>? pluginRecord(String pluginId) {
    for (final p in plugins.installed.value) {
      if (p['id'] == pluginId) return p;
    }
    return null;
  }

  bool _isPluginEnabled(String pluginId) =>
      pluginRecord(pluginId)?['enabled'] == true;

  bool _isPluginRunning(String pluginId) =>
      pluginRecord(pluginId)?['running'] == true;

  ({String session, int generation})? nativeBinding(
    String pluginId,
    String key,
  ) {
    final entry = _native[pluginId]?[key];
    if (entry == null) return null;
    return (session: entry.session, generation: entry.generation);
  }

  /// Whether [id] can currently be opened or swiped to.
  bool isAvailable(String id) {
    if (!plugins.initialized) return true;
    if (!plugins.enabled.value) return false;
    final spec = byId(id);
    if (spec == null || !_isPluginEnabled(spec.pluginId)) return false;
    if (spec.isTemplate) return true;
    return _isPluginRunning(spec.pluginId) &&
        nativeBinding(spec.pluginId, spec.key) != null;
  }

  /// True once plugin initialization has completed and [id] is still missing or disabled.
  bool isDefinitelyUnavailable(String id) =>
      plugins.initialized && !isAvailable(id);

  PluginViewRuntimeState stateOf(PluginViewSpec spec) =>
      _states.putIfAbsent(spec.id, () => PluginViewRuntimeState(spec));

  void setNativeViews(
    String pluginId,
    String session,
    List<Object?> entries,
  ) {
    if (entries.isEmpty || session.isEmpty) {
      if (_native.remove(pluginId) != null) _touch();
      return;
    }
    final map = <String, _NativeViewBinding>{};
    for (final item in entries) {
      if (item is! Map) continue;
      final key = item['key'];
      final gen = item['generation'];
      final itemSession = item['session'] is String
          ? item['session'] as String
          : session;
      if (key is String && gen is num && itemSession.isNotEmpty) {
        map[key] = _NativeViewBinding(
          session: itemSession,
          generation: gen.toInt(),
        );
      }
    }
    if (map.isEmpty) {
      if (_native.remove(pluginId) != null) _touch();
    } else {
      _native[pluginId] = map;
      _touch();
    }
  }

  void clearPluginSession(String pluginId) {
    final removed = _native.remove(pluginId) != null;
    for (final spec in _all) {
      if (spec.pluginId == pluginId) {
        _states[spec.id]?.resetTransient(spec);
      }
    }
    final active = activeViewId.value;
    if (active != null && active.startsWith('$pluginId/') && !isAvailable(active)) {
      hideView();
    } else if (removed) {
      _touch();
    }
  }

  void onNativeHeader(Map<Object?, Object?> payload) {
    final pluginId = payload['id'];
    final session = payload['session'];
    final key = payload['key'];
    final generation = payload['generation'];
    final header = payload['header'];
    if (pluginId is! String ||
        session is! String ||
        key is! String ||
        generation is! num ||
        header is! Map) {
      return;
    }
    final current = nativeBinding(pluginId, key);
    if (current == null ||
        current.session != session ||
        current.generation != generation.toInt()) {
      return;
    }
    final id = '$pluginId/$key';
    final spec = byId(id);
    if (spec == null) return;
    final st = stateOf(spec);
    st.trail = '${header['trail'] ?? ''}'.trim();
    st.nativeCanGoBack = header['canGoBack'] == true;
    if (header.containsKey('tabs')) {
      final rawTabs = header['tabs'];
      st.tabsOverride = rawTabs is List
          ? [for (final t in rawTabs) ?PluginViewTab.fromJson(t)]
          : null;
    } else {
      st.tabsOverride = null;
    }
    if (header.containsKey('actions')) {
      final rawActions = header['actions'];
      st.actionsOverride = rawActions is List
          ? [for (final a in rawActions) ?PluginViewAction.fromJson(a)]
          : null;
    } else {
      st.actionsOverride = null;
    }
    final tabs = st.effectiveTabs(spec);
    if (header['activeTab'] is String) {
      st.activeTab = header['activeTab'] as String;
    } else if (tabs.isEmpty) {
      st.activeTab = '';
    } else if (!tabs.any((t) => t.id == st.activeTab)) {
      st.activeTab = tabs.first.id;
    }
    _touch();
  }

  void onNativeClose(Map<Object?, Object?> payload) {
    final pluginId = payload['id'];
    final session = payload['session'];
    final key = payload['key'];
    final generation = payload['generation'];
    if (pluginId is! String ||
        session is! String ||
        key is! String ||
        generation is! num) {
      return;
    }
    final current = nativeBinding(pluginId, key);
    if (current == null ||
        current.session != session ||
        current.generation != generation.toInt()) {
      return;
    }
    if (activeViewId.value == '$pluginId/$key') {
      if (onRequestClose != null) {
        onRequestClose!();
      } else {
        hideView();
      }
    }
  }

  /// Opens [id] on screen. If the first argument matches a declared tab ID, selects that tab.
  bool showView(String id, {List<String> args = const []}) {
    if (plugins.initialized && !isAvailable(id)) return false;
    final spec = byId(id);
    if (spec != null) {
      final st = stateOf(spec)..resetTransient(spec);
      if (args.isNotEmpty) {
        final tabs = st.effectiveTabs(spec);
        if (tabs.any((t) => t.id == args.first)) {
          st.activeTab = args.first;
        }
      }
    }
    final cleanArgs = List<String>.unmodifiable(args);
    final wasOpen = activeViewId.value == id;
    activeArgs.value = cleanArgs;
    activeViewId.value = id;
    if (wasOpen && spec != null) {
      if (!spec.isTemplate) {
        final binding = nativeBinding(spec.pluginId, spec.key);
        if (binding != null) {
          unawaited(
            plugins.updateNativeViewContext({
              'id': spec.pluginId,
              'session': binding.session,
              'key': spec.key,
              'generation': binding.generation,
              'reshow': true,
              'args': cleanArgs,
              'activeTab': stateOf(spec).activeTab,
              'tabChanged': args.isNotEmpty,
            }),
          );
        }
      } else if (_isPluginRunning(spec.pluginId) &&
          pluginRecord(spec.pluginId)?['dataOnly'] != true) {
        unawaited(
          plugins.sendViewEvent(spec.pluginId, 'view.shown', {
            'view': spec.key,
            'args': cleanArgs,
          }),
        );
      }
    } else if (spec != null &&
        spec.isTemplate &&
        _isPluginRunning(spec.pluginId) &&
        pluginRecord(spec.pluginId)?['dataOnly'] != true) {
      unawaited(
        plugins.sendViewEvent(spec.pluginId, 'view.shown', {
          'view': spec.key,
          'args': cleanArgs,
        }),
      );
    }
    _touch();
    return true;
  }

  void hideView() {
    final prev = activeViewId.value;
    if (prev == null) return;
    final spec = byId(prev);
    if (spec != null) {
      _states[spec.id]?.resetTransient(spec);
      if (spec.isTemplate &&
          _isPluginRunning(spec.pluginId) &&
          pluginRecord(spec.pluginId)?['dataOnly'] != true) {
        unawaited(
          plugins.sendViewEvent(spec.pluginId, 'view.hidden', {
            'view': spec.key,
          }),
        );
      }
    }
    activeViewId.value = null;
    activeArgs.value = const [];
    _touch();
  }

  void selectTab(String viewId, String tabId) {
    final spec = byId(viewId);
    if (spec == null) return;
    final st = stateOf(spec);
    if (st.activeTab == tabId) return;
    st.activeTab = tabId;
    _touch();
    if (!spec.isTemplate) {
      final binding = nativeBinding(spec.pluginId, spec.key);
      if (binding != null) {
        unawaited(
          plugins.updateNativeViewContext({
            'id': spec.pluginId,
            'session': binding.session,
            'key': spec.key,
            'generation': binding.generation,
            'activeTab': tabId,
            'tabChanged': true,
          }),
        );
      }
    } else if (_isPluginRunning(spec.pluginId) &&
        pluginRecord(spec.pluginId)?['dataOnly'] != true) {
      unawaited(
        plugins.sendViewEvent(spec.pluginId, 'view.tab', {
          'view': spec.key,
          'tab': tabId,
        }),
      );
    }
  }

  void applyTemplateState(
    String viewId, {
    Map<String, Object?>? vars,
    bool merge = true,
    String? trail,
    bool pushBack = false,
  }) {
    final spec = byId(viewId);
    if (spec == null) return;
    final st = stateOf(spec);
    if (pushBack) {
      st._history.add(
        _ViewHistoryEntry(
          vars: Map<String, Object?>.unmodifiable(st.templateVars),
          trail: st.trail,
          activeTab: st.activeTab,
        ),
      );
    }
    if (vars != null) {
      st.templateVars = Map<String, Object?>.unmodifiable(
        merge ? {...st.templateVars, ...vars} : {...vars},
      );
    } else if (!merge) {
      st.templateVars = const {};
    }
    if (trail != null) {
      st.trail = trail.trim();
    }
    _touch();
  }

  Future<bool> handleBack() async {
    final id = activeViewId.value;
    if (id == null) return false;
    final spec = byId(id);
    if (spec == null) return false;
    final st = stateOf(spec);
    if (st._history.isNotEmpty) {
      final prev = st._history.removeLast();
      st.templateVars = prev.vars;
      st.trail = prev.trail;
      st.activeTab = prev.activeTab;
      _touch();
      return true;
    }
    if (!spec.isTemplate && st.nativeCanGoBack) {
      final binding = nativeBinding(spec.pluginId, spec.key);
      if (binding != null) {
        return await plugins.triggerNativeViewBack({
          'id': spec.pluginId,
          'session': binding.session,
          'key': spec.key,
          'generation': binding.generation,
        });
      }
    }
    return false;
  }

  void registerCommands({bool Function()? isLockedDown}) {
    commands.register(
      Command(
        name: 'getPluginViews',
        description: 'List full-screen views declared by installed plugins.',
        quiet: true,
        params: const {},
        handler: (_) async => CommandResult.ok([
          for (final spec in _all)
            {
              'id': spec.id,
              'pluginId': spec.pluginId,
              'pluginName': spec.pluginName,
              'key': spec.key,
              'title': spec.title,
              'label': pickerLabel(spec),
              if (spec.icon != null) 'icon': spec.icon,
              'layout': spec.fullBleed ? 'full_bleed' : 'standard',
              'isTemplate': spec.isTemplate,
              'quickControls': spec.quickControls,
              'enabled': plugins.enabled.value && _isPluginEnabled(spec.pluginId),
              'available': isAvailable(spec.id),
              'inCompass': inCompass?.call(spec.id) ?? false,
            },
        ]),
      ),
    );
    commands.register(
      Command(
        name: 'openPluginView',
        description: 'Open a full-screen plugin view by `<pluginId>/<viewKey>`.',
        params: const {
          'id': 'Plugin view identifier (`<pluginId>/<viewKey>`)',
          'mode': 'Optional: show (default), hide or toggle',
          'args': 'Optional list of string path arguments',
        },
        handler: (p) async {
          if (isLockedDown?.call() ?? false) {
            return const CommandResult.fail('Lockdown Mode is active');
          }
          final mode = '${p['mode'] ?? 'show'}';
          final id = '${p['id'] ?? ''}'.trim();
          if (mode == 'hide') {
            if (id.isEmpty || activeViewId.value == id) hideView();
            return const CommandResult.ok();
          }
          if (id.isEmpty) {
            return const CommandResult.fail('Missing plugin view ID');
          }
          if (mode == 'toggle' && activeViewId.value == id) {
            if (onRequestClose != null) {
              onRequestClose!();
            } else {
              hideView();
            }
            return const CommandResult.ok();
          }
          if (!isAvailable(id)) {
            return const CommandResult.fail('Plugin view is not available');
          }
          await onWakeForOpen?.call();
          final rawArgs = p['args'];
          final args = rawArgs is List
              ? [
                  for (final item in rawArgs.take(8))
                    if (item != null && '$item'.isNotEmpty) '$item',
                ]
              : const <String>[];
          showView(id, args: args);
          return CommandResult.ok({'id': id});
        },
      ),
    );
    commands.register(
      Command(
        name: 'hidePluginView',
        description: 'Close the active full-screen plugin view.',
        params: const {},
        handler: (_) async {
          if (onRequestClose != null && activeViewId.value != null) {
            onRequestClose!();
          } else {
            hideView();
          }
          return const CommandResult.ok();
        },
      ),
    );
  }

  void _onPluginsChanged() {
    _rebuildCatalog();
  }

  void _onTemplatesChanged() {
    _touch();
  }

  void _rebuildCatalog() {
    final next = <PluginViewSpec>[];
    final validPluginIds = <String>{};
    for (final plugin in plugins.installed.value) {
      final pluginId = plugin['id'];
      if (pluginId is! String || pluginId.isEmpty) continue;
      validPluginIds.add(pluginId);
      final pluginName = plugin['name'] is String && (plugin['name'] as String).isNotEmpty
          ? plugin['name'] as String
          : pluginId;
      final views = plugin['views'];
      if (views is List) {
        for (final entry in views) {
          final spec = PluginViewSpec.fromManifest(pluginId, pluginName, entry);
          if (spec != null) next.add(spec);
        }
      }
    }
    _native.removeWhere((pluginId, _) => !validPluginIds.contains(pluginId));
    final validViewIds = {for (final s in next) s.id};
    _states.removeWhere((id, _) => !validViewIds.contains(id));
    _all = List.unmodifiable(next);

    final active = activeViewId.value;
    if (active != null && isDefinitelyUnavailable(active)) {
      activeViewId.value = null;
      activeArgs.value = const [];
    }
    _touch();
  }

  void _touch() {
    if (_disposed) return;
    revision.value++;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (plugins.views == this) plugins.views = null;
    plugins.installed.removeListener(_onPluginsChanged);
    plugins.enabled.removeListener(_onPluginsChanged);
    pluginViewTemplates.removeListener(_onTemplatesChanged);
    activeViewId.dispose();
    activeArgs.dispose();
    compassView.dispose();
    compassViewId.dispose();
    revision.dispose();
    super.dispose();
  }
}
