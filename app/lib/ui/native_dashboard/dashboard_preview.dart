import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/command_registry.dart';
import '../../managers/native_dashboards/dashboard_code.dart';
import '../../managers/native_dashboards/dashboard_fields.dart';
import '../../managers/native_dashboards/dashboard_yaml.dart';
import '../../managers/native_dashboards/dashboard_builder.dart'
    show createdOn, duplicateDashboard;
import '../../managers/native_dashboards/dashboard_conditions.dart';
import '../../managers/native_dashboards/dashboard_editing.dart';
import '../../managers/native_dashboards/dashboard_gradient.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/dashboard_share.dart';
import '../../managers/native_dashboards/plugin_cards.dart';
import '../build_failure.dart';
import '../theme.dart';
import 'dashboard_cards.dart';
import 'dashboard_editor.dart';
import 'dashboard_layout.dart' show dockRooms, measuredCardHeights;
import 'dashboard_skins.dart';
import 'dashboard_template.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'gradient_field.dart';
import 'home_template.dart';
import 'media_cover.dart';
import 'settings_schema.dart';
import 'skins_worn.dart';
import 'wood_material.dart' show woodBoards;

/// The tallest picture drawn, in logical pixels, so a long view cannot ask
/// for an image without end.
const _maxPreviewHeight = 6000.0;

/// The most views of a dashboard typed as code that are built before it
/// is saved.
const _maxCheckedViews = 32;

/// The sizes typed code is built at besides this kiosk's own, in logical
/// pixels: an Echo Show 5 and a phone held upright, the two layouts
/// furthest from a tablet's.
const _checkedSizes = [Size(787, 393), Size(390, 844)];

/// Sits in the kiosk screen, out of sight, and lends its context to
/// `dashboardPreview`: the remote admin's editor gets a view in edit mode
/// drawn offscreen, the same canvas the kiosk's own editor shows, with the
/// app's theme, language and fonts at the size it asks, and where every
/// card, slot, tab and grip landed. Nothing shows on the kiosk.
class DashboardPreviewHost extends StatefulWidget {
  const DashboardPreviewHost({
    super.key,
    required this.manager,
    required this.commands,
  });

  final NativeDashboardManager manager;
  final CommandRegistry commands;

  @override
  State<DashboardPreviewHost> createState() => _DashboardPreviewHostState();
}

/// The host on screen now, which the command draws with.
_DashboardPreviewHostState? _host;
bool _registered = false;

/// Renders run one at a time, and only the newest of those waiting runs.
Future<void>? _running;
int _asked = 0;

class _DashboardPreviewHostState extends State<DashboardPreviewHost> {
  _PreviewSession? _session;

  @override
  void initState() {
    super.initState();
    _host = this;
    if (!_registered) {
      _registered = true;
      _registerSettings();
      widget.commands.register(
        Command(
          name: 'dashboardPreview',
          description:
              'A native dashboard view in edit mode drawn offscreen as a PNG, '
              'with the place of every part, for the remote editor.',
          params: const {
            'id': 'the dashboard id',
            'view': 'optional: the view path',
            'width': 'optional: logical width, the kiosk own by default',
            'height': 'optional: logical height of the screen',
            'dark': 'optional: true or false for the app theme',
            'ratio': 'optional: pixels per logical pixel, 1 to 2',
            'yaml':
                'optional: code typed in the code editor, drawn in place of '
                'what is stored, with scope, at and child as dashboardCode '
                'takes them. Nothing is saved.',
          },
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            final ticket = ++_asked;
            while (_running != null) {
              await _running;
              // A newer request replaced this one while it waited.
              if (ticket != _asked) {
                return const CommandResult.fail('superseded');
              }
            }
            final done = Completer<void>();
            _running = done.future;
            try {
              return await host._render(p);
            } catch (e) {
              host._session?.dispose();
              host._session = null;
              return CommandResult.fail('$e');
            } finally {
              _running = null;
              done.complete();
            }
          },
        ),
      );
    }
  }

  /// The settings description of the part [p] names (`target` card,
  /// section, dock or view of the dashboard `id`, or `dashboard` for the
  /// dashboard itself), as the panels group it,
  /// with the document it was read from.
  ({List<SettingGroup> groups, Map<String, Object?> part, String title})?
  _describe(Map<String, Object?> p, NativeDashboard d) {
    final doc = d.toJson();
    int at(String key) => (p[key] as num?)?.toInt() ?? 0;
    final l = l10n(context);
    try {
      switch (p['target']) {
        case 'card':
          final a = p['at'] as Map;
          // The view the card is on, whose Text scale the card's own
          // starts from unless a card that holds it has one.
          final view = switch ((a['view'] as num).toInt()) {
            final int i when i >= 0 && i < d.views.length => d.views[i],
            _ => null,
          };
          final place = (
            view: (a['view'] as num).toInt(),
            section: (a['section'] as num).toInt(),
            card: (a['card'] as num).toInt(),
          );
          final picked = cardAt(doc, place);
          // A card inside it, by its place in each holder on the way.
          final path = childPath(p['child']);
          final card = cardInside(picked, path);
          if (card == null) throw RangeError('no such card inside');
          final holder = path.isEmpty
              ? null
              : cardInside(picked, path.sublist(0, path.length - 1))?['type'];
          // One badge of a Badges card, or one device of an Energy flow
          // card.
          if (p['badge'] case final num badge) {
            final row = rowSettings(
              context,
              card,
              badge.toInt(),
              views: d.views,
              manager: widget.manager,
            );
            if (row == null) throw RangeError('no such row of the card');
            return (groups: row.groups, part: card, title: row.title);
          }
          return (
            groups: cardSettings(
              context,
              card,
              h24: MediaQuery.alwaysUse24HourFormatOf(context),
              textScale:
                  heldTextScale(picked, path) ??
                  (widget.manager.textScaleOf(view) * 100).round(),
              iconScale: heldIconScale(picked, path) ?? 100,
              views: d.views,
              manager: widget.manager,
              holder: holder is String ? holder : null,
              hasHeading: swipeHasHeading(doc, place, path),
            ),
            part: card,
            title: cardTypeName(context, '${card['type'] ?? 'tile'}'),
          );
        case 'section':
          final view = d.views[at('view')];
          final raw = view.sections[at('section')].raw;
          final size = Size(
            (p['width'] as num?)?.toDouble() ??
                MediaQuery.sizeOf(context).width,
            (p['height'] as num?)?.toDouble() ??
                MediaQuery.sizeOf(context).height,
          );
          return (
            groups: sectionSettings(
              context,
              view,
              raw,
              cardGap: DashboardMetrics.of(
                screenClassOf(size),
              ).forView(d, view).cardGap.round(),
            ),
            part: raw,
            title: l.nativeDashboardsSectionSettings,
          );
        case 'dock':
          final raw = dockAt(doc, at('dock'));
          final size = Size(
            (p['width'] as num?)?.toDouble() ??
                MediaQuery.sizeOf(context).width,
            (p['height'] as num?)?.toDouble() ??
                MediaQuery.sizeOf(context).height,
          );
          final rooms = dockRooms(
            d.docks,
            at('dock'),
            size,
            screenClassOf(size),
            DashboardMetrics.of(screenClassOf(size)),
          );
          return (
            groups: dockSettings(
              context,
              raw,
              screenClassOf(size),
              edges: (side) => rooms.margin(side).round(),
              cardGap: rooms.cardGap.round(),
            ),
            part: raw,
            title: l.nativeDashboardsDock,
          );
        case 'view':
          final view = d.views[at('view')];
          final size = Size(
            (p['width'] as num?)?.toDouble() ??
                MediaQuery.sizeOf(context).width,
            (p['height'] as num?)?.toDouble() ??
                MediaQuery.sizeOf(context).height,
          );
          final m = DashboardMetrics.of(screenClassOf(size));
          return (
            groups: viewSettings(
              context,
              view,
              edges: (side) => m.edge(view, side).round(),
              cardGap: m.forView(d, null).cardGap.round(),
              sectionGap: m.forView(d, null).columnGap.round(),
              uiScale: (widget.manager.uiScale.value * 100).round(),
              textScale: (widget.manager.textScale.value * 100).round(),
              gradientDark: _gradientDark(p, d),
            ),
            part: view.raw,
            title: l.nativeDashboardsViewSettings,
          );
        // The whole dashboard: every row changes its document.
        case 'dashboard':
          final m = DashboardMetrics.of(
            screenClassOf(
              Size(
                (p['width'] as num?)?.toDouble() ??
                    MediaQuery.sizeOf(context).width,
                (p['height'] as num?)?.toDouble() ??
                    MediaQuery.sizeOf(context).height,
              ),
            ),
          );
          return (
            groups: dashboardSettings(
              context,
              d,
              cardGap: m.cardGap.round(),
              sectionGap: m.columnGap.round(),
              gradientDark: _gradientDark(p, d),
            ),
            part: doc,
            title: l.nativeDashboardsDashboardSettings,
          );
      }
    } on RangeError {
      return null;
    } on TypeError {
      return null;
    }
    return null;
  }

  /// Whether the ready-made gradients of [d] show in their dark look in the
  /// remote editor, which can ask for a theme the kiosk does not have on.
  bool _gradientDark(Map<String, Object?> p, NativeDashboard? d) =>
      gradientsDark(
        context,
        widget.manager.skinOf(d),
        dark: switch (p['dark']) {
          true || 'true' => true,
          false || 'false' => false,
          _ => null,
        },
      );

  /// What the browser's panels need besides the rows: the people and
  /// kiosks visibility conditions offer.
  Map<String, Object?> _extras() {
    final manager = widget.manager;
    return {
      'people': [
        for (final x in manager.people()) {'id': x.id, 'name': x.name},
      ],
      'users': [
        for (final x in manager.userList()) {'id': x.id, 'name': x.name},
      ],
      'roles': [
        for (final x in manager.roleList()) {'id': x.id, 'name': x.name},
      ],
      'kiosks': [
        for (final x in manager.kiosks()) {'id': x.id, 'name': x.name},
      ],
      'kioskId': manager.kioskId,
    };
  }

  Future<CommandResult> _dashboardSettings(Map<String, Object?> p) async {
    final d = widget.manager.dashboards.value['${p['id']}'];
    if (d == null || !mounted) {
      return const CommandResult.fail('no such dashboard');
    }
    final found = _describe(p, d);
    if (found == null) return const CommandResult.fail('no such part');
    return CommandResult.ok({
      'title': found.title,
      'rev': NativeDashboardManager.dashboardRev(d),
      'groups': [for (final g in found.groups) g.toJson()],
      ..._extras(),
    });
  }

  Future<CommandResult> _dashboardSetting(Map<String, Object?> p) async {
    final manager = widget.manager;
    final d = manager.dashboards.value['${p['id']}'];
    if (d == null || !mounted) {
      return const CommandResult.fail('no such dashboard');
    }
    final rev = NativeDashboardManager.dashboardRev(d);
    if (p['rev'] != null && p['rev'] != rev) {
      return CommandResult.fail('stale rev, now $rev');
    }
    final found = _describe(p, d);
    if (found == null) return const CommandResult.fail('no such part');
    final row = [
      for (final g in found.groups) ...g.rows,
    ].where((r) => r.id == p['row']).firstOrNull;
    if (row?.apply == null && row?.applyDoc == null) {
      return const CommandResult.fail('no such setting');
    }
    final doc = d.toJson();
    int at(String key) => (p[key] as num?)?.toInt() ?? 0;
    // A setting of the whole dashboard, as the order of the views.
    final whole = row!.applyDoc;
    // A number typed in the browser, held to the row's own bounds.
    final value = row.cleaned(p['value']);
    final part = whole == null ? row.apply!(value) : null;
    final next = whole != null
        ? whole(doc, value)
        : switch (p['target']) {
            'card' => () {
              final a = p['at'] as Map;
              final at = (
                view: (a['view'] as num).toInt(),
                section: (a['section'] as num).toInt(),
                card: (a['card'] as num).toInt(),
              );
              // A card inside goes back into its place in its holder.
              final path = childPath(p['child']);
              final whole = cardAt(doc, at);
              return replaceCard(
                doc,
                at,
                path.isEmpty ? part! : withCardInside(whole, path, part!),
              );
            }(),
            'section' => replaceSection(doc, at('view'), at('section'), part!),
            'dock' => replaceDock(doc, at('dock'), part!),
            _ => replaceView(doc, at('view'), part!),
          };
    try {
      final saved = await manager.put(next);
      // The same view after the views moved, found by its path.
      var asked = p;
      if (p['target'] == 'view' && at('view') < d.views.length) {
        final path = d.views[at('view')].path;
        final now = saved.views.indexWhere((v) => v.path == path);
        if (now >= 0) asked = {...p, 'view': now};
      }
      final again = mounted ? _describe(asked, saved) : null;
      final preview = switch (p['preview']) {
        final Map m => await widget.commands.execute('dashboardPreview', {
          ...m.cast<String, Object?>(),
          'id': saved.id,
        }),
        _ => null,
      };
      return CommandResult.ok({
        'rev': NativeDashboardManager.dashboardRev(saved),
        'doc': saved.toJson(),
        if (again != null) 'groups': [for (final g in again.groups) g.toJson()],
        if (preview != null && preview.ok) 'preview': preview.data,
        if (preview?.error == 'superseded') 'previewSuperseded': true,
      });
    } on FormatException catch (e) {
      return CommandResult.fail(e.message);
    }
  }

  /// A new dashboard called [title] from the template, filled with Home
  /// Assistant's entities for this kiosk's screen.
  Future<CommandResult> _fromTemplate(Map<String, Object?> p) async {
    final manager = widget.manager;
    final title = '${p['title'] ?? ''}'.trim();
    if (title.isEmpty) return const CommandResult.fail('name required');
    final l = l10n(context);
    final choice = dashboardTemplateChoices(
      context,
    ).where((t) => t.id == (p['template'] ?? 'tablet')).firstOrNull;
    if (choice == null) return const CommandResult.fail('no such template');
    final entities = await manager.templateEntities();
    if (!mounted) return const CommandResult.fail('the kiosk screen is not up');
    if (entities == null) return CommandResult.fail(l.dashboardPickerOffline);
    // The screen the template is made for, else this kiosk's.
    final screen =
        templateScreen(choice.template) ?? MediaQuery.sizeOf(context);
    final doc = fillDashboardTemplate(
      choice.template,
      title: title,
      path: manager.newPath(title),
      entities: entities,
      screen: screen,
    );
    try {
      final d = await manager.put(createdOn(doc, screen));
      // The skin the template is made for, while it is not the one worn.
      final skin = choice.skin;
      final offer =
          skin != null &&
          dashboardSkins[skin] != null &&
          manager.skinOf(d) != skin;
      return CommandResult.ok({
        'id': d.id,
        'path': d.path,
        if (offer) 'skin': skin,
        if (offer) 'skinName': dashboardSkins[skin]!.name,
      });
    } on FormatException catch (e) {
      return CommandResult.fail(e.message);
    }
  }

  /// The file Export as file writes for the dashboard `id`, with or
  /// without its entity IDs, and the name to save it under.
  Future<CommandResult> _export(Map<String, Object?> p) async {
    final manager = widget.manager;
    final d = manager.dashboards.value['${p['id'] ?? ''}'];
    if (d == null) return const CommandResult.fail('no such dashboard');
    final entityIds = p['entityIds'] == true;
    // What kind each entity is, from Home Assistant, so a home that picks
    // its own finds the same kinds. Without Home Assistant, the domain.
    final states = await manager.templateEntities();
    final info = await widget.commands.execute('getDeviceInfo', const {});
    final version = info.ok && info.data is Map
        ? '${(info.data as Map)['appVersion'] ?? ''}'
        : '';
    final file = exportDashboard(
      d.toJson(),
      entityIds: entityIds,
      appVersion: version,
      // The skin it is drawn in here. A skin of its own is in the
      // dashboard too, so an import wears it without asking.
      skin: manager.skinOf(d),
      kinds: {
        for (final e in states ?? const <TemplateEntity>[])
          e.id: (
            deviceClass: e.attributes['device_class'] is String
                ? e.attributes['device_class'] as String
                : null,
            numeric: double.tryParse(e.state) != null,
          ),
      },
    );
    manager.onActivity?.call('native_dashboard_exports');
    return CommandResult.ok({
      'file': file,
      'name': '${d.path}.ksdashboard.json',
    });
  }

  /// A new dashboard called `title` from a dashboard `file`: as it was,
  /// with `entityIds` and a file that has them, else filled with this
  /// home's entities as a template is. With `id`, the file replaces that
  /// dashboard instead: it keeps its ID, link, name and the size the
  /// editor opens at, so links to it, the start URL, view rotation and
  /// Compass still reach it.
  Future<CommandResult> _import(Map<String, Object?> p) async {
    final manager = widget.manager;
    final NativeDashboard? into;
    if (p['id'] case final Object id) {
      into = manager.dashboards.value['$id'];
      if (into == null) return const CommandResult.fail('no such dashboard');
    } else {
      into = null;
    }
    final title = into?.title ?? '${p['title'] ?? ''}'.trim();
    if (title.isEmpty) return const CommandResult.fail('name required');
    final DashboardFile file;
    try {
      file = readDashboardFile(p['file']);
    } on FormatException catch (e) {
      return CommandResult.fail(
        e.message == 'newer dashboard file' ? 'newer_file' : 'bad_file',
      );
    }
    final l = l10n(context);
    final screen = MediaQuery.sizeOf(context);
    final path = into?.path ?? manager.newPath(title);
    Map<String, Object?> doc;
    if (p['entityIds'] == true && file.entityIds) {
      doc = duplicateDashboard(file.dashboard, path: path, title: title);
    } else {
      final entities = await manager.templateEntities();
      if (!mounted) {
        return const CommandResult.fail('the kiosk screen is not up');
      }
      if (entities == null) return CommandResult.fail(l.dashboardPickerOffline);
      final template = templateOf(file);
      doc = {
        // The dashboard's own settings, which filling leaves out.
        for (final e in template.entries)
          if (!const {
            'slots',
            'views',
            'docks',
            'id',
            'path',
            'title',
          }.contains(e.key))
            e.key: e.value,
        ...fillDashboardTemplate(
          template,
          title: title,
          path: path,
          entities: entities,
          screen: screen,
        ),
      };
    }
    if (into != null) {
      final size = into.raw['created_size'];
      doc = {
        ...doc,
        'id': into.id,
        'path': into.path,
        'title': into.title,
        'created_size': ?size,
      };
    }
    try {
      final d = await manager.put(
        into?.raw['created_size'] == null ? createdOn(doc, screen) : doc,
      );
      manager.onActivity?.call('native_dashboard_imports');
      // The plugins its cards and skin need that this kiosk lacks.
      final here = {
        for (final c in dashboardPluginCards.all) ?pluginOf(c.type),
        for (final id in dashboardSkins.names.keys) ?pluginOf(id),
      };
      final missing = [
        for (final id in file.plugins)
          if (!here.contains(id)) id,
      ];
      final skin = file.skin;
      final offer =
          skin != null &&
          dashboardSkins[skin] != null &&
          manager.skinOf(d) != skin;
      return CommandResult.ok({
        'id': d.id,
        'path': d.path,
        if (missing.isNotEmpty) 'missingPlugins': missing,
        if (offer) 'skin': skin,
        if (offer) 'skinName': dashboardSkins[skin]!.name,
      });
    } on FormatException catch (e) {
      return CommandResult.fail(e.message);
    }
  }

  void _registerSettings() {
    Command code(
      String name,
      String description,
      Map<String, String> params,
      Future<CommandResult> Function(
        _DashboardPreviewHostState host,
        Map<String, Object?> p,
      )
      run,
    ) => Command(
      name: name,
      description: description,
      params: {
        'id': 'the dashboard id',
        'scope': 'dashboard, view or card',
        'view': 'for a view: its place in the dashboard',
        'at': 'for a card: {view, section, card}',
        'child': 'optional, for a card inside another: its place in each',
        ...params,
      },
      quiet: true,
      handler: (p) async {
        final host = _host;
        if (host == null || !host.mounted) {
          return const CommandResult.fail('the kiosk screen is not up');
        }
        return run(host, p);
      },
    );
    widget.commands
      ..register(
        code(
          'dashboardCode',
          'A native dashboard, one of its views or one of its cards as '
              'YAML, for the remote admin\'s code editor. Written from the '
              'stored document each time.',
          const {},
          (host, p) async => host._code(p),
        ),
      )
      ..register(
        code(
          'dashboardCodeCheck',
          'Checks YAML typed in the code editor and saves nothing: what '
              'stops a save (errors) and what is worth a word (warnings), '
              'each with its line.',
          const {'yaml': 'the code'},
          (host, p) => host._codeCheck(p),
        ),
      )
      ..register(
        code(
          'dashboardCodeSave',
          'Saves YAML typed in the code editor, once it passes the check '
              'and the kiosk has drawn it off screen. Refused when rev is '
              'not the stored one.',
          const {
            'yaml': 'the code',
            'rev': 'the revision the code was read at',
          },
          (host, p) => host._codeSave(p),
        ),
      )
      ..register(
        Command(
          name: 'dashboardExport',
          description:
              'A native dashboard as a file to share, with or without its '
              'entity IDs. Without them each entity is a slot another home '
              'fills.',
          params: const {
            'id': 'the dashboard id',
            'entityIds': 'true to keep the entity IDs',
          },
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            return host._export(p);
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardImport',
          description:
              'Create a native dashboard from a file Export as file wrote, or '
              'replace one with it: '
              'as it was with its entity IDs, or filled with this home\'s '
              'entities. Answers with the plugins it needs that are not '
              'installed and the skin it was made with when that is not the '
              'one worn.',
          params: const {
            'file': 'the file, as JSON',
            'title': 'the new dashboard name',
            'entityIds': 'true to use the entity IDs in the file',
            'id':
                'optional: the dashboard the file replaces, which keeps its '
                'ID, link and name',
          },
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            return host._import(p);
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardTemplates',
          description:
              'The templates Start from template offers: the built-in Home, '
              "then the enabled plugins', with names, descriptions, previews "
              'and the skins they are made for.',
          quiet: true,
          handler: (_) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            return CommandResult.ok([
              for (final t in dashboardTemplateChoices(host.context))
                {
                  'id': t.id,
                  'name': t.name,
                  'description': t.description,
                  if (t.preview case final bytes?)
                    'preview': base64Encode(bytes),
                  'skin': ?t.skin,
                  'plugin': ?t.plugin,
                },
            ]);
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardFromTemplate',
          description:
              'Create a native dashboard from a template, filled with Home '
              "Assistant's entities for this kiosk's screen. Answers with the "
              'skin the template is made for when it is not the one worn.',
          params: const {
            'title': 'its name',
            'template':
                'optional: the template id, tablet, small, extra-small or a '
                "plugin's, tablet by default",
          },
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            final r = await host._fromTemplate(p);
            if (r.ok) {
              host.widget.manager.onActivity?.call(
                'native_dashboard_from_template',
              );
            }
            return r;
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardSettings',
          description:
              'The settings of a native dashboard card, section, dock or '
              'view, or of the dashboard itself, as the panels group them, '
              'for the remote editor.',
          params: const {
            'id': 'the dashboard id',
            'target': 'card, section, dock, view or dashboard',
            'at': 'a card: {view, section, card}',
            'child':
                "optional: a card inside it, by its place in each holder on "
                'the way down, as a number or a list of numbers',
            'badge':
                "optional: one badge of a Badges card, by its place in the "
                "card's entities, or one device of an Energy flow card, by "
                "its place in the card's devices",
            'view': 'a section or view: the view index',
            'section': 'a section: its index',
            'dark':
                'optional: true or false for the theme the ready-made '
                'gradients show in, the one of the kiosk by default',
          },
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            return host._dashboardSettings(p);
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardOwnEntities',
          description:
              'The entity of each kiosk of the fleet that is to it what one '
              'kiosk\'s entity is to that one, such as the battery of every '
              'kiosk, by fleet id, for the remote editor. Empty for an '
              'entity that belongs to no kiosk.',
          params: const {'entity': 'the entity ID'},
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            return CommandResult.ok(
              await host.widget.manager.ownEntities('${p['entity'] ?? ''}'),
            );
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardGradient',
          description:
              'What a gradient background is, for the remote admin: the '
              'ready-made ones, and the shape and colors of the one named. '
              'Nothing is saved.',
          params: const {
            'gradient':
                'optional: a ready-made gradient by name or a CSS gradient, '
                '$defaultGradient by default',
            'dark':
                'optional: true or false for the theme the ready-made ones '
                'show in, the one of the kiosk by default',
            'id':
                'optional: the dashboard whose skin they show for, the skin '
                'under Settings by default',
          },
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            final manager = host.widget.manager;
            return CommandResult.ok(
              gradientInfo(
                gradientChoices(l10n(host.context)),
                switch (p['gradient']) {
                  final String g => cleanGradient(g),
                  _ => defaultGradient,
                },
                dark: host._gradientDark(
                  p,
                  manager.dashboards.value['${p['id']}'],
                ),
              ),
            );
          },
        ),
      )
      ..register(
        Command(
          name: 'dashboardSetting',
          description:
              'Set one setting of a native dashboard card, section, dock or '
              'view, or of the dashboard itself, by its row id, and save it.',
          params: const {
            'id': 'the dashboard id',
            'rev': 'the revision the change was made on',
            'target': 'card, section, dock, view or dashboard',
            'child':
                "optional: a card inside it, by its place in each holder on "
                'the way down, as a number or a list of numbers',
            'badge':
                "optional: one badge of a Badges card, by its place in the "
                "card's entities, or one device of an Energy flow card, by "
                "its place in the card's devices",
            'row': 'the setting row id',
            'value': 'its new value',
          },
          quiet: true,
          handler: (p) async {
            final host = _host;
            if (host == null || !host.mounted) {
              return const CommandResult.fail('the kiosk screen is not up');
            }
            if (p['id'] is String) {
              host.widget.manager.noteRemoteEdit(p['id'] as String);
            }
            return host._dashboardSetting(p);
          },
        ),
      );
  }

  @override
  void dispose() {
    _session?.dispose();
    _session = null;
    if (_host == this) _host = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The kiosk's own screen, which a dashboard made here records.
    widget.manager.screenSize = MediaQuery.sizeOf(context);
    return const SizedBox.shrink();
  }

  /// The code the editor opens with for the part [p] names.
  CommandResult _code(Map<String, Object?> p) {
    final d = widget.manager.dashboards.value['${p['id']}'];
    if (d == null) return const CommandResult.fail('no such dashboard');
    final target = CodeTarget.of(p);
    final yaml = target == null ? null : dashboardCodeOf(d.toJson(), target);
    if (yaml == null) return const CommandResult.fail('no such part');
    return CommandResult.ok({
      'yaml': yaml,
      'rev': NativeDashboardManager.dashboardRev(d),
    });
  }

  /// What is wrong with the code [p] carries, and what is worth a word.
  Future<CommandResult> _codeCheck(Map<String, Object?> p) async {
    final d = widget.manager.dashboards.value['${p['id']}'];
    if (d == null) return const CommandResult.fail('no such dashboard');
    final found = await _draft(p, d);
    final draft = found.draft;
    if (draft == null) return const CommandResult.fail('no such part');
    if (found.target != null && codePart(d.toJson(), found.target!) == null) {
      return const CommandResult.fail('no such part');
    }
    return CommandResult.ok({
      'rev': NativeDashboardManager.dashboardRev(d),
      'errors': [for (final i in draft.errors) i.toJson()],
      'warnings': [for (final i in draft.warnings) i.toJson()],
    });
  }

  /// Saves the code [p] carries: checked, then drawn off screen, and only
  /// then stored. Code a card cannot be built from never reaches the
  /// screen, on this kiosk or the others of its fleet.
  Future<CommandResult> _codeSave(Map<String, Object?> p) async {
    final manager = widget.manager;
    if (p['id'] is String) manager.noteRemoteEdit(p['id'] as String);
    final d = manager.dashboards.value['${p['id']}'];
    if (d == null) return const CommandResult.fail('no such dashboard');
    final rev = NativeDashboardManager.dashboardRev(d);
    if (p['rev'] != null && p['rev'] != rev) {
      return CommandResult.fail('stale rev, now $rev');
    }
    final found = await _draft(p, d);
    if (!mounted) return const CommandResult.fail('the kiosk screen is not up');
    // The dashboard may have been saved while the home's entities came.
    final latest = manager.dashboards.value['${p['id']}'];
    if (latest != d) {
      final now = latest == null
          ? null
          : NativeDashboardManager.dashboardRev(latest);
      return CommandResult.fail('stale rev, now $now');
    }
    final target = found.target;
    final draft = found.draft;
    if (target == null ||
        draft == null ||
        codePart(d.toJson(), target) == null) {
      return const CommandResult.fail('no such part');
    }
    CommandResult refused(List<CodeIssue> errors) => CommandResult.ok({
      'saved': false,
      'rev': rev,
      'errors': [for (final i in errors) i.toJson()],
      'warnings': [for (final i in draft.warnings) i.toJson()],
    });
    final doc = draft.doc;
    if (doc == null) return refused(draft.errors);
    final failures = await _alone(() => _drawn(d, doc, target));
    if (!mounted) return const CommandResult.fail('the kiosk screen is not up');
    if (failures.isNotEmpty) {
      return refused([
        for (final f in failures)
          CodeIssue(
            f['type'] == null ? 'drawFailed' : 'drawFailedCard',
            f['type'] == null
                ? 'The kiosk could not draw this: ${f['message']}'
                : 'The kiosk could not draw the ${f['type']} card: '
                      '${f['message']}',
            args: {'type': ?f['type'], 'detail': f['message'] ?? ''},
          ),
      ]);
    }
    try {
      final saved = await manager.put(doc);
      final json = saved.toJson();
      return CommandResult.ok({
        'saved': true,
        'rev': NativeDashboardManager.dashboardRev(saved),
        'doc': json,
        // The code as it reads now it is stored, which is what the editor
        // shows next.
        'yaml': dashboardCodeOf(json, target),
        if (target.scope == CodeScope.view && target.view < saved.views.length)
          'view': saved.views[target.view].path,
        'warnings': [for (final i in draft.warnings) i.toJson()],
      });
    } on FormatException catch (e) {
      return CommandResult.fail(e.message);
    }
  }

  /// Runs [work] once no picture is being drawn, and keeps the next
  /// picture waiting until it is done.
  Future<T> _alone<T>(Future<T> Function() work) async {
    while (_running != null) {
      await _running;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      return await work();
    } finally {
      _running = null;
      done.complete();
    }
  }

  /// Builds, lays out and paints [doc] off screen, each view the code for
  /// [target] touches, and answers with what failed. [d] is the dashboard
  /// as stored. It is drawn at this kiosk's size and at the sizes of a
  /// small panel and a phone, since a fleet's other kiosks lay the same
  /// dashboard out their own way.
  Future<List<Map<String, String>>> _drawn(
    NativeDashboard d,
    Map<String, Object?> doc,
    CodeTarget target,
  ) async {
    final failures = <Map<String, String>>[];
    if (!mounted) return failures;
    final next = NativeDashboard.fromJson(doc);
    final views = target.scope == CodeScope.dashboard
        ? next.views.take(_maxCheckedViews).toList()
        : [_viewOf(next, target, null)];
    final manager = widget.manager;
    final own = MediaQuery.sizeOf(context);
    // This kiosk's size at the UI scale of each view checked, its own or
    // the one of Settings.
    final sizes = <Size>{
      for (final ui in {for (final v in views) manager.uiScaleOf(v)})
        Size(own.width / ui, own.height / ui),
      ..._checkedSizes,
    };
    // What a frame reports besides a part that failed to build: a layout
    // or a paint that threw. Only while a frame of the check runs, so the
    // kiosk's own screen is never taken for it.
    var checking = false;
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      if (checking) {
        final failure = {
          'message': details.exceptionAsString().split('\n').first,
        };
        // A part that failed to build is told with its card.
        if (!failures.any((f) => f['message'] == failure['message'])) {
          failures.add(failure);
        }
      }
      report?.call(details);
    };
    try {
      await _watching(failures, () async {
        for (final size in sizes) {
          // A session of its own, so the editor's picture keeps what it
          // loaded.
          final session = _PreviewSession(
            key: 'check',
            skin: next.skin ?? manager.themeId.value,
            host: context,
            manager: manager,
            width: size.width,
            screen: size.height,
            ratio: 1,
            dark: Theme.of(context).brightness == Brightness.dark,
          );
          try {
            for (final view in views) {
              checking = true;
              try {
                session.check(doc, view.path);
              } finally {
                checking = false;
              }
              // Between views, so the kiosk's own screen keeps drawing.
              await Future<void>.delayed(Duration.zero);
              if (!mounted) return;
            }
          } finally {
            session.dispose(keepEntities: _session != null);
          }
        }
      });
    } catch (e) {
      failures.add({'message': '$e'.split('\n').first});
    } finally {
      FlutterError.onError = report;
    }
    // A failure with its card says more than the same one without.
    return [
      for (final f in failures)
        if (f['type'] != null ||
            !failures.any(
              (o) => o['type'] != null && o['message'] == f['message'],
            ))
          f,
    ];
  }

  Future<CommandResult> _render(Map<String, Object?> p) async {
    final manager = widget.manager;
    final d =
        manager.dashboards.value['${p['id']}'] ??
        manager.byPath('${p['path']}');
    if (d == null) return const CommandResult.fail('no such dashboard');
    return _draw(p, d);
  }

  /// Code typed for the part [p] names of the stored dashboard [d],
  /// checked, with the document it would save.
  Future<({CodeTarget? target, CodeDraft? draft})> _draft(
    Map<String, Object?> p,
    NativeDashboard d,
  ) async {
    final target = CodeTarget.of(p);
    final yaml = p['yaml'];
    if (target == null || yaml is! String) return (target: target, draft: null);
    // Every entity of the home, to say which typed one it does not have.
    final entities = await widget.manager.entityIds();
    return (
      target: target,
      draft: draftDashboardCode(
        d.toJson(),
        target,
        yaml,
        upToDate: upToDateDashboard,
        looseTypes: dashboardSkins.cardTypes,
        entities: entities,
      ),
    );
  }

  /// The view of [d] a draft for [target] shows: the view typed, the view
  /// of the card typed, or the one asked for.
  DashboardView _viewOf(NativeDashboard d, CodeTarget? target, Object? asked) {
    final index = switch (target?.scope) {
      CodeScope.view => target!.view,
      CodeScope.card when dockOfSection(target!.at!.section) == null =>
        target.at!.view,
      _ => null,
    };
    if (index != null && index >= 0 && index < d.views.length) {
      return d.views[index];
    }
    return d.view(asked is String ? asked : null);
  }

  /// The parts of a tree drawn off screen that failed to build, as
  /// [BuildFailure] hears of them while [draw] runs.
  Future<T> _watching<T>(
    List<Map<String, String>> failures,
    Future<T> Function() draw,
  ) async {
    void watch(BuildContext context, String message) {
      // Only what this host drew: the kiosk's own screen is not its.
      if (context.findAncestorWidgetOfExactType<_EditPicture>() == null) {
        return;
      }
      final card = context
          .findAncestorWidgetOfExactType<DashboardCardView>()
          ?.card;
      final failure = {'message': message, 'type': ?card?.type};
      if (!failures.any((f) => mapEquals(f, failure))) failures.add(failure);
    }

    BuildFailure.watchers.add(watch);
    try {
      return await draw();
    } finally {
      BuildFailure.watchers.remove(watch);
    }
  }

  /// Draws [stored], or the code [p] carries for it, and answers with the
  /// picture.
  Future<CommandResult> _draw(
    Map<String, Object?> p,
    NativeDashboard stored,
  ) async {
    final watch = Stopwatch()..start();
    final manager = widget.manager;
    var d = stored;
    CodeTarget? target;
    final drafted = p['yaml'] is String;
    if (drafted) {
      final found = await _draft(p, stored);
      if (!mounted) {
        return const CommandResult.fail('the kiosk screen is not up');
      }
      final doc = found.draft?.doc;
      if (doc == null) return const CommandResult.fail('the code has errors');
      target = found.target;
      d = NativeDashboard.fromJson(doc);
    }
    final view = _viewOf(d, target, p['view']);
    double size(String key, double fallback, double min, double max) =>
        switch (p[key]) {
          final num n => n.toDouble().clamp(min, max),
          _ => fallback,
        };
    // The kiosk's own screen unless another size is asked.
    final own = MediaQuery.sizeOf(context);
    // At the UI scale the dashboard lays out on a screen that many times
    // smaller and draws that many times larger: the picture keeps its
    // pixels and the browser its frame, told the scale. The view's own
    // scale stands in for the one of Settings.
    final ui = manager.uiScaleOf(view);
    final width = size('width', own.width, 240, 3840) / ui;
    final screen = size('height', own.height, 240, 2160) / ui;
    final ratio = size('ratio', 1, 1, 2) * ui;
    final base = Theme.of(context);
    final dark = switch (p['dark']) {
      final bool b => b,
      _ => base.brightness == Brightness.dark,
    };
    // The skin the picture is drawn in: the dashboard's own, as stored or
    // as typed, else the one of Settings.
    final skin = d.skin ?? manager.themeId.value;
    final key =
        '${d.id}|$width|$screen|$ratio|$dark|$skin|'
        '${dashboardSkins.version}|${manager.textScaleOf(view)}';
    var session = _session;
    final fresh = session == null || session.key != key;
    if (fresh) {
      session?.dispose();
      session = _session = _PreviewSession(
        key: key,
        skin: skin,
        host: context,
        manager: manager,
        width: width,
        screen: screen,
        ratio: ratio,
        dark: dark,
      );
    }
    session.used = DateTime.now();
    final entities = {...view.entityIds, ...d.dockEntityIds};
    // The view's entities live while it is drawn, as on the kiosk's screen.
    manager.previewEntities(entities);
    final failures = <Map<String, String>>[];
    final live = session;
    final report = await _watching(
      failures,
      // Code is drawn from nothing, so a card that fails says so each time.
      () => live.draw(
        d.toJson(),
        view.path,
        entities: entities,
        fresh: fresh,
        anew: drafted,
      ),
    );
    final drawn = watch.elapsedMilliseconds;
    // The picture's pixels within what the device's memory tier encodes
    // quickly: an Echo Show 5 took a second to encode a tall view at 2x.
    final budget = manager.smallDevice
        ? 1.3e6
        : (manager.memoryGiB ?? 0) < 2.5
        ? 2.5e6
        : 8e6;
    final (bytes, format) = await session.encode(
      math.min(ratio, math.sqrt(budget / (width * session.height))),
    );
    final encoded = watch.elapsedMilliseconds - drawn;
    Map<String, Object?> box(Rect r) => {
      'x': r.left,
      'y': r.top,
      'w': r.width,
      'h': r.height,
    };
    return CommandResult.ok({
      'image': base64Encode(bytes),
      'format': format,
      'width': width,
      'height': session.height,
      'ratio': ratio,
      'uiScale': ui,
      // The stored revision, also under a picture of code not saved yet.
      'rev': NativeDashboardManager.dashboardRev(stored),
      if (drafted) 'draft': true,
      'failures': failures,
      'view': view.path,
      'views': [
        for (final v in d.views) {'path': v.path, 'title': v.title},
      ],
      'cards': [
        for (final c in report.cards)
          {
            'type': c.type,
            'view': c.at.view,
            'section': c.at.section,
            'card': c.at.card,
            ...box(c.rect),
            if (c.hidden) 'hidden': true,
          },
      ],
      'addCard': [
        for (final s in report.addCard) {'section': s.section, ...box(s.rect)},
      ],
      'sections': [
        for (final s in report.sections)
          {'section': s.section, ...box(s.outline), 'tab': box(s.tab)},
      ],
      'addSection': [
        for (final s in report.addSection) {'column': s.column, ...box(s.rect)},
      ],
      'gaps': [
        for (final g in report.gaps) {'column': g.column, ...box(g.rect)},
      ],
      if (report.header case final r?) 'header': box(r),
      if (report.footer case final r?) 'footer': box(r),
      'docks': [
        for (final k in report.docks)
          {
            'dock': k.dock,
            'section': dockSection(k.dock),
            'vertical': k.vertical,
            ...box(k.rect),
            'settings': box(k.settings),
          },
      ],
      if (report.more case final r?) 'more': box(r),
      'folded': [
        for (final f in report.folded) {'dock': f.dock, 'edge': f.edge},
      ],
      'sectionColumns': report.sectionColumns,
      'columnCount': report.columnCount,
      'shares': report.shares,
      'usable': report.usable,
      'timing': {
        'draw': drawn,
        'encode': encoded,
        'readback': session.readbackMs,
        'pixelRatio': session.pixelRatio,
        'bytes': bytes.length,
        'fresh': fresh,
      },
    });
  }
}

/// One dashboard drawn offscreen at one size, kept between renders so the
/// pictures, icons, graphs and forecast its cards loaded stay, and each
/// edit draws in a frame or two. Let go after a minute and a half unused.
class _PreviewSession {
  _PreviewSession({
    required this.key,
    required this.skin,
    required BuildContext host,
    required this.manager,
    required this.width,
    required this.screen,
    required this.ratio,
    required bool dark,
  }) {
    _pipeline = PipelineOwner(onNeedVisualUpdate: () => _dirty = true);
    _build = BuildOwner(
      focusManager: FocusManager(),
      onBuildScheduled: () => _dirty = true,
    );
    height = screen;
    _renderView = RenderView(
      view: View.of(host),
      child: RenderPositionedBox(
        alignment: Alignment.topLeft,
        child: _boundary,
      ),
      configuration: _config(screen),
    );
    _pipeline.rootNode = _renderView;
    _renderView.prepareInitialFrame();
    final brightness = dark ? Brightness.dark : Brightness.light;
    final themed = Theme.of(host).brightness == brightness
        ? Theme.of(host)
        : buildTheme(brightness);
    final media = MediaQuery.of(host).copyWith(
      size: Size(width, screen),
      devicePixelRatio: ratio,
      padding: EdgeInsets.zero,
      viewPadding: EdgeInsets.zero,
      viewInsets: EdgeInsets.zero,
      platformBrightness: brightness,
      disableAnimations: true,
    );
    final tree = InheritedTheme.captureAll(
      host,
      Localizations.override(
        context: host,
        child: MediaQuery(
          data: media,
          child: Theme(
            data: themed,
            child: TickerMode(
              enabled: false,
              // The edit canvas holds what a drag lifts over the page, which
              // asks for an overlay above it as a screen has.
              child: ScrollConfiguration(
                behavior: const _PreviewScroll(),
                child: Overlay(initialEntries: [_page]),
              ),
            ),
          ),
        ),
      ),
    );
    _root = RenderObjectToWidgetAdapter<RenderBox>(
      container: _boundary,
      child: tree,
    ).attachToRenderTree(_build);
    _idle = Timer.periodic(const Duration(seconds: 30), (_) {
      if (DateTime.now().difference(used).inSeconds > 90) dispose();
    });
    skinsWorn.wear(skin);
  }

  final String key;

  /// The skin its picture is drawn in, worn while the session lives so
  /// what the skin keeps in memory stays between pictures.
  final String skin;
  final NativeDashboardManager manager;
  final double width;
  final double screen;
  final double ratio;
  DateTime used = DateTime.now();

  /// The picture, as the one page of the session's overlay.
  late final _page = OverlayEntry(
    builder: (context) => ValueListenableBuilder<_Input?>(
      valueListenable: _input,
      builder: (context, input, _) => input == null
          ? const SizedBox.shrink()
          : _EditPicture(
              manager: manager,
              input: input,
              screen: Size(width, screen),
              onReport: (r) => _report = r,
            ),
    ),
  );

  final _boundary = RenderRepaintBoundary();
  late final PipelineOwner _pipeline;
  late final BuildOwner _build;
  late final RenderView _renderView;
  late final RenderObjectToWidgetElement<RenderBox> _root;
  final _input = ValueNotifier<_Input?>(null);
  EditCanvasReport? _report;
  bool _dirty = false;
  bool _disposed = false;
  late final Timer _idle;

  /// The height of the picture: the view's parts, at least a screen.
  double height = 0;
  String? _lastPath;
  List<String>? _asyncCards;
  Set<String> _entities = const {};

  ViewConfiguration _config(double h) => ViewConfiguration(
    logicalConstraints: BoxConstraints.tight(Size(width, h)),
    physicalConstraints: BoxConstraints.tight(Size(width, h) * ratio),
    devicePixelRatio: ratio,
  );

  void _layout() {
    _dirty = false;
    _build.buildScope(_root);
    _build.finalizeTree();
    _pipeline.flushLayout();
  }

  void _paint() {
    _pipeline
      ..flushCompositingBits()
      ..flushPaint();
  }

  void _frame() {
    _layout();
    _paint();
  }

  /// Lays out the tree, settles any auto-height cards and resizes the
  /// surface only when the view's height changed, then paints once.
  void _pump() {
    _layout();
    if (measuredCardHeights.flushPending()) {
      _layout();
    }
    final report = _report;
    if (report != null) {
      final next = math.min(math.max(report.height, screen), _maxPreviewHeight);
      if ((next - height).abs() > 0.01) {
        height = next;
        _renderView.configuration = _config(height);
        _layout();
        if (measuredCardHeights.flushPending()) {
          _layout();
        }
      }
    }
    _paint();
    // Cards finish on the app's next frame what they start once they are
    // laid out, such as a plugin's renderer or following an entity. This
    // tree draws outside of it and a still screen draws none.
    SchedulerBinding.instance.scheduleForcedFrame();
  }

  /// With the screen off the app draws no frames, and what changes under a
  /// [LayoutBuilder] waits for one: asked for while the picture still loads.
  void _frameWhileOff() {
    final scheduler = SchedulerBinding.instance;
    if (!scheduler.framesEnabled) scheduler.scheduleForcedFrame();
  }

  Future<void> _drainMicrotasks() async {
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(Duration.zero);
      if (!_dirty && !measuredCardHeights.flushPending()) break;
      _pump();
    }
  }

  bool _assetsBusy() =>
      PaintingBinding.instance.imageCache.pendingImageCount > 0 ||
      playerArtworkPending > 0 ||
      woodBoards.busy ||
      glassMaterialBusy;

  /// Draws [doc]'s view [path], sized to its parts, and gives what loads
  /// later a moment: until nothing changed for a while, longer for a fresh
  /// session whose pictures are not loaded yet.
  Future<EditCanvasReport> draw(
    Map<String, Object?> doc,
    String path, {
    Set<String> entities = const {},
    required bool fresh,
    bool anew = false,
  }) async {
    if (_disposed) throw StateError('session closed');
    if (anew) clear();
    _input.value = _Input(doc, path);
    _pump();
    final report = _report;
    if (report == null) throw StateError('nothing drawn');
    await _drainMicrotasks();
    final nextAsync = _asyncCardList(doc, path, skin);
    final asyncChanged =
        _lastPath != path ||
        _asyncCards == null ||
        !listEquals(_asyncCards, nextAsync);
    final missingEntity =
        manager.socket.connected.value &&
        entities
            .difference(_entities)
            .any((id) => manager.entities[id] == null);
    _lastPath = path;
    _asyncCards = nextAsync;
    _entities = entities;
    final wait = fresh || anew;
    if (wait || asyncChanged || missingEntity) {
      final quiet = wait ? 350 : 70;
      final cap = wait ? 1500 : 500;
      final step = wait ? 25 : 15;
      final start = DateTime.now();
      var last = start;
      while (true) {
        await Future<void>.delayed(Duration(milliseconds: step));
        _frameWhileOff();
        final now = DateTime.now();
        if (_dirty || measuredCardHeights.flushPending()) {
          _pump();
          last = now;
        }
        if ((!_assetsBusy() && now.difference(last).inMilliseconds >= quiet) ||
            now.difference(start).inMilliseconds >= cap) {
          break;
        }
      }
    } else if (_assetsBusy()) {
      final start = DateTime.now();
      while (_assetsBusy() &&
          DateTime.now().difference(start).inMilliseconds < 500) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
        _frameWhileOff();
        if (_dirty || measuredCardHeights.flushPending()) _pump();
      }
      await _drainMicrotasks();
    }
    return _report ?? report;
  }

  /// Takes down what was drawn, so the next draw builds every card again.
  void clear() {
    if (_disposed || _input.value == null) return;
    _input.value = null;
    _report = null;
    _lastPath = null;
    _asyncCards = null;
    _entities = const {};
    _frame();
  }

  /// Builds, lays out and paints [doc]'s view [path] once, from nothing,
  /// with no picture taken: enough to learn whether every part of it draws.
  void check(Map<String, Object?> doc, String path) {
    if (_disposed) throw StateError('session closed');
    clear();
    _input.value = _Input(doc, path);
    _pump();
  }

  /// The picture as JPEG from Android's encoder, or PNG where that is not
  /// at hand, and which of the two it is.
  Future<(List<int>, String)> encode([double? pixels]) async {
    final watch = Stopwatch()..start();
    pixelRatio = math.max(1.0, pixels ?? ratio);
    final image = await _boundary.toImage(pixelRatio: pixelRatio);
    try {
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      readbackMs = watch.elapsedMilliseconds;
      if (raw != null) {
        try {
          final jpeg = await _image.invokeMethod<Uint8List>('encodeJpeg', {
            'rgba': raw.buffer.asUint8List(),
            'width': image.width,
            'height': image.height,
            'quality': 85,
          });
          if (jpeg != null) return (jpeg, 'jpeg');
        } on MissingPluginException {
          // Not on Android: PNG below.
        } on PlatformException {
          // PNG below.
        }
      }
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return (bytes!.buffer.asUint8List(), 'png');
    } finally {
      image.dispose();
    }
  }

  /// How long the last [encode] took to read the picture's pixels.
  int readbackMs = 0;

  /// The pixels per logical pixel of the last [encode].
  double pixelRatio = 1;

  static const _image = MethodChannel('kiosk_satellite/image');

  /// [keepEntities] leaves the entities another session's picture reads.
  void dispose({bool keepEntities = false}) {
    if (_disposed) return;
    _disposed = true;
    _idle.cancel();
    skinsWorn.shed(skin);
    if (!keepEntities) manager.previewEntities(const {});
    // Unmounts the cards, so their subscriptions and timers end.
    _input.value = null;
    try {
      _frame();
      // The page leaves its overlay before it is let go.
      _page.remove();
      _frame();
    } catch (_) {}
    _input.dispose();
    _page.dispose();
  }
}

/// What a session draws: a dashboard document and the path of its view.
class _Input {
  const _Input(this.doc, this.path);
  final Map<String, Object?> doc;
  final String path;
}

/// The scrolling of a picture's views, which load their images right away.
/// Flutter holds an image back while its view scrolls fast, and to tell how
/// fast that is it asks for a screen, which a picture has none of.
class _PreviewScroll extends ScrollBehavior {
  const _PreviewScroll();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      super.getScrollPhysics(context).applyTo(const _PreviewPhysics());
}

class _PreviewPhysics extends ScrollPhysics {
  const _PreviewPhysics({super.parent});

  @override
  _PreviewPhysics applyTo(ScrollPhysics? ancestor) =>
      _PreviewPhysics(parent: buildParent(ancestor));

  @override
  bool recommendDeferredLoading(
    double velocity,
    ScrollMetrics metrics,
    BuildContext context,
  ) => false;
}

/// Cards on [path] and the docks that ask Home Assistant for history,
/// statistics, forecasts, rendered templates or artwork after they mount.
List<String> _asyncCardList(
  Map<String, Object?> doc,
  String path,
  String skin,
) {
  const asyncTypes = {
    'mini-graph',
    'statistic',
    'clock-weather',
    'markdown',
    'template',
    'mini-media-player',
  };
  final skinCards = isPluginDashboardSkin(skin)
      ? dashboardSkins[skin]?.of(dark: false).cards.keys.toSet() ?? const {}
      : const <String>{};
  final out = <String>[];
  void visit(Object? raw) {
    if (raw is! Map) return;
    final type = '${raw['type'] ?? 'tile'}';
    if (asyncTypes.contains(type) ||
        isPluginCardType(type) ||
        skinCards.contains(type)) {
      out.add(jsonEncode(raw));
    }
    if (raw['cards'] case final List nested) {
      for (final c in nested) {
        visit(c);
      }
    }
  }

  if (doc['docks'] case final List docks) {
    for (final d in docks) {
      if (d case {'cards': final List cards}) {
        for (final c in cards) {
          visit(c);
        }
      }
    }
  }
  if (doc['views'] case final List views) {
    Map? picked;
    for (final v in views) {
      if (v is Map && (picked == null || v['path'] == path)) {
        picked = v;
        if (v['path'] == path) break;
      }
    }
    if (picked != null) {
      for (final band in [
        picked['header'],
        ...?picked['sections'] as List?,
        picked['footer'],
      ]) {
        if (band case {'cards': final List cards}) {
          for (final c in cards) {
            visit(c);
          }
        }
      }
    }
  }
  return out;
}

/// A view in edit mode as the kiosk's editor draws it, over the theme's
/// background, without the edit bar.
class _EditPicture extends StatefulWidget {
  const _EditPicture({
    required this.manager,
    required this.input,
    required this.screen,
    required this.onReport,
  });

  final NativeDashboardManager manager;
  final _Input input;
  final Size screen;
  final void Function(EditCanvasReport) onReport;

  @override
  State<_EditPicture> createState() => _EditPictureState();
}

class _EditPictureState extends State<_EditPicture> {
  final _viewPath = ValueNotifier<String?>(null);

  @override
  void dispose() {
    _viewPath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final manager = widget.manager;
    final screen = widget.screen;
    final editor = DashboardEditor(widget.input.doc);
    // In the skin of the dashboard drawn, its own or the one of Settings.
    final theme = DashboardTheme.of(
      context,
      id: editor.dashboard.skin ?? manager.themeId.value,
    );
    final view = editor.dashboard.view(widget.input.path);
    _viewPath.value = view.path;
    final m0 = DashboardMetrics.of(
      screenClassOf(screen),
    ).withTextScale(manager.textScaleOf(view));
    final m = m0.forTheme(theme);
    final scope = CardScope(
      manager,
      theme,
      m,
      preview: true,
    ).on(editor.dashboard, _viewPath);
    final inputs = manager.visibilityInputs(screen.width);
    final inset = theme.pageInset(screen.width);
    return Theme(
      data: dashboardMaterialTheme(
        theme.glass ? buildTheme(Brightness.dark) : Theme.of(context),
        theme,
      ),
      // Glass cards look through pictures of the backdrop, as on screen.
      child: GlassScene(
        enabled: theme.glass,
        child: Stack(
          fit: StackFit.expand,
          children: [
            GlassSource(
              child: DashboardBackdrop.of(
                theme: theme,
                dashboard: editor.dashboard,
                view: view,
                settings: manager.background.value,
                fetch: manager.backgroundFetch.value,
                image: manager.haImage,
              ),
            ),
            Material(
              color: Colors.transparent,
              textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: theme.text,
                shadows: theme.textShadows,
                fontFamily: theme.fontFamily,
              ),
              child: Padding(
                padding: EdgeInsets.only(left: inset),
                child: ListenableBuilder(
                  listenable: Listenable.merge([
                    manager.words,
                    manager.precisions,
                  ]),
                  builder: (context, _) => DashboardEditCanvas(
                    editor: editor,
                    manager: manager,
                    view: view,
                    viewPath: _viewPath,
                    scope: scope,
                    shows: (v) => visibilityMet(v, inputs),
                    onReport: (r) => widget.onReport(
                      inset == 0 ? r : r.shifted(Offset(inset, 0)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The `child` of a settings command as a path of places: a number for
/// a card of a stack, a list for one deeper down, such as a card in a
/// stack on a tab. Empty for the card itself.
List<int> childPath(Object? child) => switch (child) {
  final num i => [i.toInt()],
  final List list => [for (final x in list) (x as num).toInt()],
  _ => const [],
};
