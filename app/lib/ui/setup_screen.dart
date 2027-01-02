import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:kiosk_satellite/core/lifecycle.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../core/permissions.dart';
import '../l10n/messages.dart';
import '../managers/service/service_manager.dart'
    show
        batteryAdbHint,
        deviceAdminAdbHint,
        overlayAdbHint,
        writeSettingsAdbHint;
import '../managers/settings/definitions.dart' as defs;
import '../managers/users/user_model.dart';
import '../managers/wake_word/system_permissions.dart';
import 'dashboard_view_picker.dart' show DashboardCatalog, DashboardPicker;
import 'ha_client_cert_dialogs.dart';
import 'import_options_dialog.dart';
import 'kiosk_screen.dart';
import 'kit.dart'
    show EdgeFade, LabeledField, NoticeBanner, NoticeKind, SectionHeading;
import 'profile_switcher.dart' show UserAvatar;
import 'theme.dart';
import 'toast.dart';
import 'token_qr_scanner.dart';

typedef _HaPersonChoice = ({
  String entity,
  String name,
  String color,
  bool picture,
  bool maMatched,
  bool isTokenOwner,
  bool isHaAdmin,
});

/// First-run onboarding: a six-step wizard, Home Assistant-oriented from
/// the first screen, in the app's One UI split layout with the step list on a
/// left rail and the current step's work on the right, matching Settings.
///
///   1. Welcome: language, device name, remote administration and backup
///      restore.
///   2. Connect: Home Assistant base URL and long-lived access token.
///   3. Users: optional Home Assistant person import and default kiosk profile.
///   4. Dashboard: default center view for Compass navigation.
///   5. Voice Satellite: native Voice Satellite and recommended kiosk defaults.
///   6. Permissions: Android grants needed by the chosen setup.
///
/// The same flow exists in the remote admin. If the remote wizard finishes
/// first, this screen sees the start URL land and enters the kiosk.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key, required this.container});

  final AppContainer container;

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  AppContainer get c => widget.container;

  List<(IconData, String, String)> get _steps => [
    (
      Icons.waving_hand_outlined,
      l10n(context).setupWelcome,
      l10n(context).setupRemoteHeading,
    ),
    (
      Icons.link_outlined,
      l10n(context).setupConnect,
      l10n(context).setupConnectSummary,
    ),
    (
      Icons.people_outline,
      l10n(context).setupUsers,
      l10n(context).setupUsersSummary,
    ),
    (
      Icons.dashboard_outlined,
      l10n(context).setupDashboard,
      l10n(context).setupDashboardSummary,
    ),
    (
      Icons.graphic_eq_outlined,
      'Voice Satellite',
      l10n(context).setupRecommendedSummary,
    ),
    (
      Icons.verified_user_outlined,
      l10n(context).setupPermissions,
      l10n(context).setupPermissionsSummary,
    ),
  ];

  int _step = 0;
  bool _busy = false;
  bool _changingLanguage = false;
  String? _error;
  String? _errorHint;

  void _fail(String error, String hint) => setState(() {
    _error = error;
    _errorHint = hint;
  });

  /// Translates connection check verdicts into actionable messages.
  void _connectFail(String error) {
    final strings = l10n(context);
    if (error == 'client certificate required') {
      _forceShowClientCert = true;
      _fail(strings.setupClientCertRequired, strings.setupClientCertRequiredHelp);
    } else if (error == 'client certificate expired') {
      _forceShowClientCert = true;
      _fail(strings.setupClientCertExpired, strings.setupClientCertExpiredHelp);
    } else if (error == 'client certificate rejected') {
      _forceShowClientCert = true;
      _fail(strings.setupClientCertRejected, strings.setupClientCertRejectedHelp);
    } else if (error.contains('invalid token')) {
      _fail(
        strings.setupInvalidToken,
        strings.setupInvalidTokenHelp,
      );
    } else if (error.startsWith('unreachable')) {
      _fail(strings.setupUnreachable, strings.setupUnreachableHelp);
    } else if (error.startsWith('HTTP')) {
      _fail(
        strings.setupUnexpectedResponse(error),
        strings.setupUnexpectedResponseHelp,
      );
    } else {
      _fail(strings.setupCannotConnect, error);
    }
  }

  // Step 1: device name and remote administration.
  final _deviceName = TextEditingController();
  bool _remoteWanted = true;
  final _remotePassword = TextEditingController();
  String? _deviceIp;

  // Step 2: Home Assistant connection.
  final _haUrl = TextEditingController();
  final _haToken = TextEditingController();
  bool _forceShowClientCert = false;

  /// Camera permission, then the QR scanner to populate the token field.
  Future<void> _scanToken() async {
    final outcome = await requestOsPermission(Permission.camera);
    if (!mounted) return;
    if (outcome != PermissionOutcome.granted) {
      showToast(
        context,
        title: l10n(context).setupCameraPermission,
        message: outcome == PermissionOutcome.blocked
            ? l10n(context).setupCameraBlocked
            : l10n(context).setupCameraAllow,
        kind: ToastKind.warning,
      );
      return;
    }
    final motion = widget.container.motion;
    await motion.holdForScanner();
    if (!mounted) {
      motion.releaseScanner();
      return;
    }
    final settings = widget.container.settings;
    String? scanned;
    try {
      scanned = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => TokenQrScanner(
            screenLight: settings.get(defs.cameraScanScreenLight),
            onScreenLight: (on) => settings.set(defs.cameraScanScreenLight, on),
            lightScreen: widget.container.screen.holdScanLight,
          ),
        ),
      );
    } finally {
      motion.releaseScanner();
    }
    final token = scanned;
    if (token != null && token.isNotEmpty && mounted) {
      setState(() => _haToken.text = token);
    }
  }

  // Step 3: optional Home Assistant person import and default profile.
  bool _personsLoading = false;
  List<_HaPersonChoice> _haPersons = const [];
  final Map<String, String> _selectedPersons = {};
  String _defaultProfile = defaultAdminUserId;

  bool get _usersStepNeedsAdminChoice =>
      _selectedPersons.isNotEmpty &&
      !_selectedPersons.values.contains(adminRoleId);

  Set<String> _preferredAdminEntities(List<_HaPersonChoice> list) {
    final tokenOwners = <String>{
      for (final p in list)
        if (p.isTokenOwner) p.entity,
    };
    if (tokenOwners.isNotEmpty) return tokenOwners;
    final haAdmins = <String>{
      for (final p in list)
        if (p.isHaAdmin) p.entity,
    };
    if (haAdmins.isNotEmpty) return haAdmins;
    if (list.length == 1) return {list.first.entity};
    return const <String>{};
  }

  void _syncWizardDefaultProfile() {
    if (_defaultProfile == guestUserId) return;
    if (_selectedPersons.isEmpty) {
      _defaultProfile = defaultAdminUserId;
      return;
    }
    if (_selectedPersons.containsKey(_defaultProfile)) return;
    final tokenAdmin = _haPersons
        .where(
          (p) =>
              p.isTokenOwner && _selectedPersons[p.entity] == adminRoleId,
        )
        .firstOrNull
        ?.entity;
    final firstAdmin = _selectedPersons.entries
        .where((e) => e.value == adminRoleId)
        .firstOrNull
        ?.key;
    _defaultProfile = tokenAdmin ?? firstAdmin ?? _selectedPersons.keys.first;
  }

  Future<void> _loadHaPersons() async {
    setState(() => _personsLoading = true);
    final res = await c.commands.execute('usersHaPersons', const {});
    if (!mounted) return;
    final raw = res.ok && res.data is Map ? (res.data as Map)['persons'] : null;
    final parsed = <_HaPersonChoice>[
      if (raw is List)
        for (final (idx, item) in raw.indexed)
          if (item is Map && '${item['entity'] ?? ''}'.trim().isNotEmpty)
            (
              entity: '${item['entity']}'.trim(),
              name: '${item['name'] ?? item['entity']}'.trim(),
              color: normalizeUserColor(
                item['color'] is String ? item['color'] as String : null,
                index: idx,
              ),
              picture: item['picture'] == true,
              maMatched: item['maMatched'] == true,
              isTokenOwner: item['isTokenOwner'] == true,
              isHaAdmin: item['isHaAdmin'] == true,
            ),
    ];
    setState(() {
      _personsLoading = false;
      _haPersons = parsed;
      final validEntities = {for (final p in parsed) p.entity};
      _selectedPersons.removeWhere((k, _) => !validEntities.contains(k));
      _syncWizardDefaultProfile();
    });
  }

  void _togglePerson(String entity) {
    setState(() {
      if (_selectedPersons.containsKey(entity)) {
        _selectedPersons.remove(entity);
        _syncWizardDefaultProfile();
      } else {
        final preferred = _preferredAdminEntities(_haPersons);
        final role = preferred.contains(entity)
            ? adminRoleId
            : householdRoleId;
        final hadAdmin = _selectedPersons.values.contains(adminRoleId);
        _selectedPersons[entity] = role;
        if (role == adminRoleId &&
            (!hadAdmin || _defaultProfile == defaultAdminUserId)) {
          _defaultProfile = entity;
        } else {
          _syncWizardDefaultProfile();
        }
      }
    });
  }

  void _togglePersonRole(String entity) {
    final current = _selectedPersons[entity];
    if (current == null) return;
    final next = current == adminRoleId ? householdRoleId : adminRoleId;
    setState(() {
      _selectedPersons[entity] = next;
      if (next == adminRoleId &&
          _defaultProfile != guestUserId &&
          _selectedPersons[_defaultProfile] != adminRoleId) {
        _defaultProfile = entity;
      }
    });
  }

  void _toggleSelectAllPersons() {
    setState(() {
      final allSelected =
          _haPersons.isNotEmpty &&
          _haPersons.every((p) => _selectedPersons.containsKey(p.entity));
      if (allSelected) {
        _selectedPersons.clear();
        _defaultProfile = defaultAdminUserId;
      } else {
        final preferred = _preferredAdminEntities(_haPersons);
        for (final p in _haPersons) {
          _selectedPersons.putIfAbsent(
            p.entity,
            () => preferred.contains(p.entity) ? adminRoleId : householdRoleId,
          );
        }
        if (_defaultProfile != guestUserId) {
          _defaultProfile = defaultAdminUserId;
          _syncWizardDefaultProfile();
        }
      }
    });
  }

  // Step 4: default center dashboard view.
  String? _dashboardPath;

  // Step 5: native Voice Satellite and recommended kiosk settings.
  bool _voiceOn = true;
  bool _voiceLoaded = false;
  bool _customizeRecommended = false;

  List<String> _pipelines = const [];
  String? _preferredPipeline;
  String _pipeline = 'preferred';
  late String _engine = c.settings.get(defs.voiceWakeWordEngine);
  List<(String, String)> _wakeWords = const [];
  String _wakeWord = 'ok_nabu';

  Future<void> _loadVoiceStep() async {
    final pipelines = await c.commands.execute('voicePipelines', const {});
    if (!mounted) return;
    final data = pipelines.data;
    setState(() {
      _voiceLoaded = true;
      if (pipelines.ok && data is Map) {
        _pipelines = [for (final p in (data['pipelines'] as List)) '$p'];
        _preferredPipeline = data['preferred'] as String?;
      }
    });
    await _loadWakeWords();
  }

  Future<void> _loadWakeWords() async {
    final result = await c.commands.execute('voiceWakeWordChoices', {
      'engine': _engine,
    });
    if (!mounted) return;
    final words = [
      for (final w in (result.data as List? ?? const []))
        if (w is Map) ('${w['id']}', '${w['phrase']}'),
    ];
    setState(() {
      _wakeWords = words;
      if (words.isNotEmpty && !words.any((w) => w.$1 == _wakeWord)) {
        _wakeWord = words.first.$1;
      }
    });
  }

  static const _optionalRecommended = <(String, String)>[
    ('kiosk.start_on_boot', 'Start on boot'),
    ('screen.keep_on', 'Keep screen on'),
    ('wake_word.background', 'Keep listening in the background'),
    ('browser.auto_reload_on_error', 'Auto-reload on error'),
    ('web.autoplay', 'Autoplay audio and video'),
    ('browser.disable_suspend', 'Keep connected in the background'),
    ('browser.freeze_on_screensaver', 'Pause dashboard during screensaver'),
    (
      'browser.pause_dashboard_cameras',
      'Pause HA dashboard camera streams during screensaver',
    ),
    ('browser.ws_filter', 'Filter dashboard updates'),
    ('browser.allow_mixed_content', 'Allow mixed content'),
    ('browser.ignore_ssl_errors', 'Ignore SSL errors'),
  ];

  late final Map<String, bool> _recommended = {
    for (final (key, _) in _optionalRecommended) key: true,
  };

  List<(String, String)> get _activeRecommendedEntries => [
    for (final entry in _optionalRecommended)
      if (_voiceOn || entry.$1 != 'wake_word.background') entry,
  ];

  int get _enabledRecommendedCount =>
      _activeRecommendedEntries.where((e) => _recommended[e.$1] == true).length;

  bool get _allRecommended =>
      _enabledRecommendedCount == _activeRecommendedEntries.length;

  StreamSubscription<SettingChanged>? _sub;
  StreamSubscription<CamerasChanged>? _camerasSub;
  bool _hasCamera = false;

  @override
  void initState() {
    super.initState();
    _remotePassword.text = c.settings.get(defs.remotePassword);
    final configuredName = c.settings.get(defs.deviceName).trim();
    _deviceName.text = configuredName.isNotEmpty
        ? configuredName
        : c.device.model;
    c.device.ipAddress().then((ip) {
      if (mounted) setState(() => _deviceIp = ip);
    });
    c.deviceCamera.cameraPresent().then((present) {
      if (mounted) setState(() => _hasCamera = present);
    });
    _camerasSub = c.bus.on<CamerasChanged>().listen((e) {
      if (mounted) setState(() => _hasCamera = e.facings.isNotEmpty);
    });
    _sub = c.bus.on<SettingChanged>().listen((e) {
      if (e.key == defs.uiLanguage.key && mounted) setState(() {});
      if (e.key == defs.startUrl.key &&
          e.value is String &&
          (e.value as String).isNotEmpty) {
        _enterKiosk();
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _camerasSub?.cancel();
    _deviceName.dispose();
    _remotePassword.dispose();
    _haUrl.dispose();
    _haToken.dispose();
    super.dispose();
  }

  void _enterKiosk() {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => KioskScreen(container: c, showMenuHint: true),
      ),
    );
  }

  bool get _vsStepActive => _voiceOn;

  /// Restore a full backup from the welcome step and skip setup.
  Future<void> _importBackup() async {
    setState(() {
      _error = null;
      _errorHint = null;
    });
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      withData: true,
    );
    if (!mounted) return;
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    Object? config;
    try {
      config = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      _fail(l10n(context).setupNotBackup, l10n(context).setupInvalidBackupHelp);
      return;
    }
    if (!mounted) return;
    final options = await showImportOptionsDialog(
      context,
      backupDeviceName: config is Map
          ? '${(config['settings'] as Map?)?['device.name'] ?? ''}'
          : null,
      dashboards: backupDashboardCount(config),
    );
    if (options == null) return;
    setState(() => _busy = true);
    final result = await c.commands.execute('importConfig', {
      'config': config,
      'adoptIdentity': options.adoptIdentity,
      'importLocalStorage': options.importLocalStorage,
      'importDashboards': options.importDashboards,
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.ok) {
      _fail(
        l10n(context).deviceImportFailed,
        result.error == null
            ? l10n(context).setupImportFailedHelp
            : setupImportError(context, result.error!),
      );
      return;
    }
    if ((result.data as Map?)?['pendingSetup'] == true) return;
    if (c.settings.get(defs.startUrl).isEmpty) {
      _fail(
        l10n(context).setupBackupNoDashboard,
        l10n(context).setupBackupNoDashboardHelp,
      );
    }
  }

  // ── Step transitions ───────────────────────────────────────────────────

  Future<void> _next() async {
    final strings = l10n(context);
    setState(() {
      _error = null;
      _errorHint = null;
    });
    switch (_step) {
      case 0:
        _deviceName.text = _deviceName.text.trim();
        await c.settings.set(defs.deviceName, _deviceName.text);
        if (_remoteWanted) {
          final password = _remotePassword.text;
          if (password.length < 4) {
            _fail(strings.setupPasswordShort, strings.setupPasswordMinimum);
            return;
          }
          await c.settings.set(defs.remotePassword, password);
          await c.settings.set(defs.remoteEnabled, true);
        } else {
          await c.settings.set(defs.remoteEnabled, false);
          await c.settings.set(defs.remotePassword, '');
        }
        setState(() => _step = 1);
      case 1:
        final urlError = defs.validateBaseUrl(_haUrl.text);
        if (_haUrl.text.trim().isEmpty || urlError != null) {
          _fail(
            urlError == null
                ? strings.setupEnterBaseUrl
                : strings.setupInvalidBaseUrl,
            localizeBaseUrlError(strings, urlError) ?? strings.setupBaseUrlHelp,
          );
          return;
        }
        if (_haToken.text.trim().isEmpty) {
          _fail(strings.setupEnterToken, strings.setupEnterTokenHelp);
          return;
        }
        setState(() => _busy = true);
        await c.settings.set(defs.haUrl, _haUrl.text.trim());
        await c.settings.set(defs.haToken, _haToken.text.trim());
        final error = await c.homeAssistant.validateConnection();
        if (!mounted) return;
        if (error != null) {
          setState(() => _busy = false);
          _connectFail(error);
          return;
        }
        final validatedUri = Uri.tryParse(_haUrl.text.trim());
        if (validatedUri != null &&
            validatedUri.scheme == 'http' &&
            validatedUri.host != 'localhost' &&
            validatedUri.host != '127.0.0.1') {
          await c.settings.set(defs.secureProxy, true);
        }
        final dashboardsFuture = DashboardCatalog.load(c);
        await _loadHaPersons();
        final dashboards = await dashboardsFuture;
        final first = dashboards?.firstOrNull;
        if (!mounted) return;
        setState(() {
          _busy = false;
          _dashboardPath ??= first?.pathOf(first.views.firstOrNull);
          _step = 2;
        });
      case 2:
        if (_usersStepNeedsAdminChoice) return;
        setState(() => _busy = true);
        await c.commands.execute('usersImportHaPersons', {
          'replaceSetup': true,
          'entities': _selectedPersons.keys.toList(),
          'roles': Map<String, String>.from(_selectedPersons),
          'defaultProfile': _defaultProfile,
        });
        if (!mounted) return;
        setState(() {
          _busy = false;
          _step = 3;
        });
      case 3:
        if (_dashboardPath == null) {
          _fail(
            l10n(context).setupSelectDashboard,
            l10n(context).setupSelectDashboardHelp,
          );
          return;
        }
        setState(() => _step = 4);
        if (!_voiceLoaded) unawaited(_loadVoiceStep());
      case 4:
        setState(() => _step = 5);
      case 5:
        setState(() => _busy = true);
        if (_voiceOn) {
          await c.settings.set(defs.esphomeEnabled, true);
          await c.settings.set(defs.voiceWakeWordEngine, _engine);
          await c.settings.set(defs.voiceWakeWords, jsonEncode([_wakeWord]));
          final phrase = [
            for (final (id, phrase) in _wakeWords)
              if (id == _wakeWord) phrase,
          ].firstOrNull;
          await c.settings.set(
            defs.voicePendingSelects,
            jsonEncode({'pipeline': _pipeline, 'wake_word': ?phrase}),
          );
          await c.settings.set(defs.voiceEnabled, true);
        }
        for (final entry in _recommended.entries) {
          if (!_voiceOn && entry.key == 'wake_word.background') continue;
          await c.settings.setFromJson(entry.key, entry.value);
        }
        await c.commands.execute('requestOsPermissions', {
          'which': [
            if (_voiceOn) 'microphone',
            'batteryOptimizations',
            'notifications',
            if (c.settings.get(defs.autoReloadOnError) ||
                _recommended['kiosk.start_on_boot']!)
              'overlay',
            'writeSettings',
            'deviceAdmin',
          ],
        });
        final path = _dashboardPath!;
        if (path.startsWith('ks://dashboard/')) {
          final nativeTarget = path
              .substring('ks://dashboard/'.length)
              .replaceAll(RegExp(r'^/+|/+$'), '')
              .trim();
          if (nativeTarget.isNotEmpty) {
            await c.settings.set(
              defs.navCompassLayout,
              jsonEncode({
                'center': {'kind': 'native_dashboard', 'path': nativeTarget},
                'left': [
                  {'kind': 'menu'},
                ],
              }),
            );
          }
          await c.settings.set(defs.startUrl, path);
        } else {
          await c.settings.set(
            defs.startUrl,
            '${c.homeAssistant.baseUrl}/$path',
          );
        }
        _enterKiosk();
    }
  }

  void _back() => setState(() {
    _error = null;
    _errorHint = null;
    _step = _step - 1;
  });

  // ── UI ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 720;
    final compactHeight = size.height <= 430;
    return Scaffold(
      body: SafeArea(
        child: wide
            ? _splitView(context, compactHeight: compactHeight)
            : _stacked(context),
      ),
    );
  }

  Widget _splitView(BuildContext context, {required bool compactHeight}) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final railWidth = (width * 0.36).clamp(280.0, 410.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: railWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: compactHeight
                    ? const EdgeInsets.fromLTRB(20, 12, 16, 4)
                    : const EdgeInsets.fromLTRB(28, 24, 20, 8),
                child: Row(
                  children: [
                    SvgPicture.asset(
                      'assets/branding/mark.svg',
                      width: compactHeight ? 30 : 40,
                      height: compactHeight ? 30 : 40,
                    ),
                    SizedBox(width: compactHeight ? 10 : 14),
                    Expanded(
                      child: Text(
                        l10n(context).setupTitle,
                        style:
                            (compactHeight
                                    ? theme.textTheme.titleMedium
                                    : theme.textTheme.headlineSmall)
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  height: 1.15,
                                ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: EdgeFade(
                  child: ListView(
                    padding: compactHeight
                        ? const EdgeInsets.fromLTRB(10, 6, 10, 10)
                        : const EdgeInsets.fromLTRB(12, 16, 12, 20),
                    children: [
                      for (final (i, (icon, title, subtitle)) in _steps.indexed)
                        _railStep(
                          context,
                          i,
                          icon,
                          title,
                          subtitle,
                          compact: compactHeight,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: EdgeFade(
                  key: ValueKey(_step),
                  child: ListView(
                    padding: compactHeight
                        ? const EdgeInsets.fromLTRB(8, 14, 20, 8)
                        : const EdgeInsets.fromLTRB(8, 28, 28, 12),
                    children: _pane(theme, compactHeight: compactHeight),
                  ),
                ),
              ),
              _footer(
                theme,
                compactHeight
                    ? const EdgeInsets.fromLTRB(8, 8, 20, 10)
                    : const EdgeInsets.fromLTRB(8, 16, 28, 20),
                compact: compactHeight,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stacked(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Column(
            children: [
              SvgPicture.asset(
                'assets/branding/mark.svg',
                width: 44,
                height: 44,
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _steps.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _step ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i <= _step
                            ? theme.colorScheme.primary
                            : theme.colorScheme.outlineVariant,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: EdgeFade(
            key: ValueKey(_step),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              children: _pane(theme, compactHeight: false),
            ),
          ),
        ),
        _footer(
          theme,
          const EdgeInsets.fromLTRB(20, 14, 20, 16),
          compact: false,
        ),
      ],
    );
  }

  Widget _railStep(
    BuildContext context,
    int index,
    IconData icon,
    String title,
    String subtitle, {
    required bool compact,
  }) {
    final theme = Theme.of(context);
    final current = index == _step;
    final done = index < _step;
    final reachable = current || done;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 1 : 2),
      child: Material(
        color: current
            ? theme.colorScheme.surfaceContainerHighest
            : Colors.transparent,
        borderRadius: BorderRadius.circular(compact ? 16 : 22),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 16,
            vertical: compact ? 7 : 13,
          ),
          child: Row(
            children: [
              _StepDisc(
                number: index + 1,
                done: done,
                current: current,
                compact: compact,
              ),
              SizedBox(width: compact ? 12 : 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style:
                          (compact
                                  ? theme.textTheme.bodyMedium
                                  : theme.textTheme.titleMedium)
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: reachable
                                    ? null
                                    : theme.colorScheme.onSurfaceVariant,
                              ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Right pane per step ──────────────────────────────────────────────────

  List<Widget> _pane(ThemeData theme, {required bool compactHeight}) {
    Widget heading(String text) => Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 0, compactHeight ? 3 : 6),
      child: Text(
        text,
        style:
            (compactHeight
                    ? theme.textTheme.titleLarge
                    : theme.textTheme.headlineSmall)
                ?.copyWith(
                  fontFamily: Ks.displayFont,
                  fontWeight: FontWeight.w600,
                ),
      ),
    );
    Widget lead(String text) => Padding(
      padding: EdgeInsets.fromLTRB(4, 0, 8, compactHeight ? 12 : 20),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
    );
    Widget hint(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
    List<Widget> withError(List<Widget> children) => [
      ...children,
      if (_error != null) _ErrorCard(title: _error!, hint: _errorHint),
    ];

    switch (_step) {
      case 0:
        return withError([
          heading(l10n(context).setupWelcome),
          lead(l10n(context).setupWelcomeLead),
          _Card([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: LabeledField(
                label: l10n(context).settingUiLanguageTitle,
                helper: l10n(context).settingUiLanguageDescription,
                child: DropdownButtonFormField<String>(
                  key: ValueKey((
                    c.settings.get(defs.uiLanguage),
                    _changingLanguage,
                  )),
                  initialValue: c.settings.get(defs.uiLanguage),
                  isExpanded: true,
                  items: [
                    for (final language in defs.uiLanguage.options!)
                      DropdownMenuItem(
                        value: language,
                        child: Text(
                          defs.uiLanguage.optionLabels?[language] ?? language,
                        ),
                      ),
                  ],
                  onChanged: _busy || _changingLanguage
                      ? null
                      : (value) async {
                          if (value == null) return;
                          setState(() => _changingLanguage = true);
                          try {
                            await c.settings.set(defs.uiLanguage, value);
                          } catch (_) {
                            if (mounted) {
                              showToast(
                                context,
                                title: l10n(context).commonSaveFailed,
                                kind: ToastKind.error,
                              );
                            }
                          } finally {
                            if (mounted) {
                              setState(() => _changingLanguage = false);
                            }
                          }
                        },
                ),
              ),
            ),
          ]),
          _Card([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: LabeledField(
                label: l10n(context).setupDeviceName,
                helper: l10n(context).setupDeviceNameHelp,
                child: TextField(
                  controller: _deviceName,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(),
                ),
              ),
            ),
          ]),
          SectionHeading(l10n(context).setupRemoteHeading),
          _Card([
            SwitchListTile(
              title: Text(l10n(context).setupEnableRemote),
              subtitle: Text(l10n(context).setupEnableRemoteHelp),
              value: _remoteWanted,
              onChanged: (v) => setState(() => _remoteWanted = v),
            ),
            if (_remoteWanted)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: LabeledField(
                  label: l10n(context).setupRemotePassword,
                  child: TextField(
                    controller: _remotePassword,
                    obscureText: true,
                    decoration: const InputDecoration(),
                  ),
                ),
              ),
            ListTile(
              leading: Icon(
                Icons.info_outline,
                color: theme.colorScheme.tertiary,
              ),
              title: Text(
                l10n(context).setupRemoteAddress(
                  'http://${_deviceIp ?? '<device-ip>'}:2324',
                ),
                style: theme.listTileTheme.titleTextStyle?.copyWith(
                  color: theme.colorScheme.tertiary,
                  fontSize: 15,
                ),
              ),
            ),
          ]),
          SectionHeading(l10n(context).setupRestoreHeading),
          _Card([
            ListTile(
              leading: const Icon(Icons.settings_backup_restore_outlined),
              title: Text(l10n(context).setupRestore),
              subtitle: Text(l10n(context).setupRestoreHelp),
              trailing: TextButton(
                onPressed: _busy ? null : _importBackup,
                child: Text(l10n(context).commonImport),
              ),
            ),
          ]),
        ]);
      case 1:
        return withError([
          heading(l10n(context).setupConnectHeading),
          lead(l10n(context).setupConnectLead),
          _Card([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: LabeledField(
                label: l10n(context).setupBaseUrl,
                child: TextField(
                  controller: _haUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'https://homeassistant.local:8123',
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: LabeledField(
                label: l10n(context).setupToken,
                helper: l10n(context).setupTokenHelp,
                child: TextField(
                  controller: _haToken,
                  obscureText: true,
                  decoration: InputDecoration(
                    suffixIcon: !_hasCamera
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.qr_code_scanner),
                            tooltip: l10n(context).setupScanQr,
                            onPressed: _busy ? null : _scanToken,
                          ),
                  ),
                ),
              ),
            ),
            if (_forceShowClientCert ||
                c.settings.clientTls.configured ||
                _haUrl.text.trim().toLowerCase().startsWith('https://')) ...[
              const Divider(height: 1, indent: 16, endIndent: 16),
              HaClientCertTile(
                container: c,
                isSetup: true,
                urlOverride: _haUrl.text,
                onChanged: () => setState(() {}),
              ),
            ],
          ]),
        ]);
      case 2:
        final strings = l10n(context);
        final allSelected =
            _haPersons.isNotEmpty &&
            _haPersons.every((p) => _selectedPersons.containsKey(p.entity));
        return withError([
          heading(strings.setupUsersHeading),
          lead(strings.setupUsersLead),
          if (_personsLoading)
            const _Card([
              Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ])
          else if (_haPersons.isEmpty)
            _Card([
              ListTile(
                leading: const Icon(Icons.people_outline),
                title: Text(strings.setupUsersNone),
              ),
            ])
          else ...[
            Row(
              children: [
                Expanded(child: SectionHeading(strings.setupUsersHaPeople)),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextButton(
                    onPressed: _busy ? null : _toggleSelectAllPersons,
                    child: Text(
                      allSelected
                          ? strings.commonClearAll
                          : strings.commonSelectAll,
                    ),
                  ),
                ),
              ],
            ),
            _Card([
              for (final (idx, person) in _haPersons.indexed) ...[
                if (idx > 0)
                  const Divider(height: 1, indent: 16, endIndent: 16),
                Builder(
                  builder: (ctx) {
                    final roleId = _selectedPersons[person.entity];
                    final checked = roleId != null;
                    final isAdmin = roleId == adminRoleId;
                    final previewUser = KioskUser(
                      id: person.entity,
                      name: person.name,
                      roleId: roleId ?? householdRoleId,
                      color: person.color,
                      personEntity: person.entity,
                    );
                    final pic = person.picture
                        ? c.users.pictureRequest(person.entity)
                        : null;
                    final subtitle = checked && person.maMatched
                        ? '${person.entity} · Music Assistant'
                        : person.entity;
                    return ListTile(
                      onTap: _busy ? null : () => _togglePerson(person.entity),
                      leading: UserAvatar(
                        user: previewUser,
                        picture: pic,
                        size: 38,
                      ),
                      title: Text(person.name),
                      subtitle: Text(subtitle),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (checked) ...[
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: isAdmin
                                  ? theme.colorScheme.secondaryContainer
                                  : theme.colorScheme.surfaceContainerHighest,
                              side: BorderSide(
                                color: isAdmin
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outlineVariant,
                              ),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    isAdmin
                                        ? strings.usersRoleAdmin
                                        : strings.usersRoleHousehold,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isAdmin
                                          ? theme
                                                .colorScheme
                                                .onSecondaryContainer
                                          : theme.colorScheme.onSurface,
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.arrow_drop_down,
                                    size: 16,
                                    color: isAdmin
                                        ? theme.colorScheme.onSecondaryContainer
                                        : theme.colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                              onPressed: _busy
                                  ? null
                                  : () => _togglePersonRole(person.entity),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Switch(
                            value: checked,
                            onChanged: _busy
                                ? null
                                : (_) => _togglePerson(person.entity),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ]),
            if (_selectedPersons.isEmpty)
              hint(strings.setupUsersSkipHint)
            else ...[
              if (_usersStepNeedsAdminChoice)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: NoticeBanner(
                    text: strings.usersImportChooseAdmin,
                    kind: NoticeKind.warning,
                  ),
                ),
              SectionHeading(strings.setupUsersDefaultHeading),
              _Card([
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: LabeledField(
                    label: strings.usersDefaultOnKiosk,
                    helper: strings.setupUsersDefaultHelp,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey((
                        _defaultProfile,
                        _selectedPersons.keys.join(','),
                        _selectedPersons.values.join(','),
                      )),
                      initialValue:
                          _defaultProfile == guestUserId ||
                              _selectedPersons.containsKey(_defaultProfile)
                          ? _defaultProfile
                          : _selectedPersons.keys.first,
                      isExpanded: true,
                      items: [
                        for (final entry in _selectedPersons.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(
                              '${_haPersons.where((p) => p.entity == entry.key).firstOrNull?.name ?? entry.key} '
                              '(${entry.value == adminRoleId ? strings.usersRoleAdmin : strings.usersRoleHousehold})',
                            ),
                          ),
                        DropdownMenuItem(
                          value: guestUserId,
                          child: Text(strings.setupUsersGuestOption),
                        ),
                      ],
                      onChanged: _busy
                          ? null
                          : (v) {
                              if (v != null) {
                                setState(() => _defaultProfile = v);
                              }
                            },
                    ),
                  ),
                ),
              ]),
            ],
          ],
        ]);
      case 3:
        final screenHeight = MediaQuery.sizeOf(context).height;
        final pickerHeight = (screenHeight - (compactHeight ? 185.0 : 250.0))
            .clamp(185.0, 460.0);
        return withError([
          heading(l10n(context).setupChooseDashboard),
          lead(l10n(context).setupDashboardHelp),
          _Card([
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SizedBox(
                height: pickerHeight,
                child: DashboardPicker(
                  container: c,
                  native: true,
                  selected: {?_dashboardPath},
                  onPick: (path) => setState(() => _dashboardPath = path),
                ),
              ),
            ),
          ]),
          hint(l10n(context).setupDashboardCompassHint),
        ]);
      case 4:
        final activeRec = _activeRecommendedEntries;
        final enabledCount = _enabledRecommendedCount;
        final voiceFields = [
          LabeledField(
            label: setupText(context, 'Assistant'),
            helper: compactHeight
                ? null
                : setupText(
                    context,
                    'The Assist pipeline that answers the wake word.',
                  ),
            child: DropdownButtonFormField<String>(
              initialValue: _pipeline,
              isExpanded: true,
              items: [
                DropdownMenuItem(
                  value: 'preferred',
                  child: Text(
                    _preferredPipeline == null
                        ? setupText(context, 'Preferred')
                        : '${setupText(context, 'Preferred')} '
                              '($_preferredPipeline)',
                  ),
                ),
                for (final name in _pipelines)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: (v) => setState(() => _pipeline = v ?? _pipeline),
            ),
          ),
          LabeledField(
            label: defs.voiceWakeWordEngine.localizedTitle(context),
            helper: compactHeight
                ? null
                : defs.voiceWakeWordEngine.localizedDescription(context),
            child: DropdownButtonFormField<String>(
              initialValue: _engine,
              isExpanded: true,
              items: [
                for (final engine in c.settings.optionsFor(
                  defs.voiceWakeWordEngine,
                ))
                  DropdownMenuItem(
                    value: engine,
                    child: Text(
                      defs.voiceWakeWordEngine.optionLabels?[engine] ?? engine,
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v == null || v == _engine) return;
                setState(() => _engine = v);
                unawaited(_loadWakeWords());
              },
            ),
          ),
          LabeledField(
            label: setupText(context, 'Wake word'),
            helper: compactHeight
                ? null
                : setupText(context, 'The word that starts a voice command.'),
            child: DropdownButtonFormField<String>(
              key: ValueKey(_engine),
              initialValue: _wakeWords.any((w) => w.$1 == _wakeWord)
                  ? _wakeWord
                  : null,
              isExpanded: true,
              items: [
                for (final (id, phrase) in _wakeWords)
                  DropdownMenuItem(value: id, child: Text(phrase)),
              ],
              onChanged: (v) => setState(() => _wakeWord = v ?? _wakeWord),
            ),
          ),
        ];

        return withError([
          heading('Voice Satellite'),
          lead(
            setupText(
              context,
              'Turn this kiosk into a voice assistant for Home Assistant. '
              'Everything can be changed later.',
            ),
          ),
          _Card([
            SwitchListTile(
              title: Text(defs.voiceEnabled.localizedTitle(context)),
              subtitle: Text(defs.voiceEnabled.localizedDescription(context)),
              value: _voiceOn,
              onChanged: (v) => setState(() => _voiceOn = v),
            ),
          ]),
          if (_voiceOn)
            _Card([
              if (!_voiceLoaded)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (compactHeight)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final (i, field) in voiceFields.indexed) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(child: field),
                      ],
                    ],
                  ),
                )
              else
                for (final field in voiceFields)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: field,
                  ),
            ]),
          if (_voiceOn)
            hint(
              setupText(
                context,
                'After setup, add this kiosk in Home Assistant under '
                'Settings, Devices & services, where it shows up as '
                'discovered. If Home Assistant had it before, it asks there '
                'for the new Encryption key from the ESPHome page.',
              ),
            ),
          SectionHeading(l10n(context).setupKioskDefaultsHeading),
          _Card([
            SwitchListTile(
              title: Text(l10n(context).setupApplyRecommended),
              subtitle: Text(l10n(context).setupRecommendedWall),
              value: _allRecommended,
              onChanged: (v) => setState(() {
                for (final (key, _) in activeRec) {
                  _recommended[key] = v;
                }
              }),
            ),
            const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              onTap: () => setState(
                () => _customizeRecommended = !_customizeRecommended,
              ),
              title: Text(
                l10n(context).setupCustomizeRecommended(
                  '$enabledCount',
                  '${activeRec.length}',
                ),
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
              trailing: Icon(
                _customizeRecommended ? Icons.expand_less : Icons.expand_more,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (_customizeRecommended)
              for (final (key, label) in activeRec) ...[
                const Divider(height: 1, indent: 16, endIndent: 16),
                SwitchListTile(
                  title: Text(setupText(context, label)),
                  value: _recommended[key]!,
                  onChanged: (v) => setState(() => _recommended[key] = v),
                ),
              ],
          ]),
        ]);
      case 5:
        final background =
            _vsStepActive && _recommended['wake_word.background']!;
        final bootStart = _recommended['kiosk.start_on_boot']!;
        final showOverlay = bootStart || c.settings.get(defs.autoReloadOnError);
        return withError([
          heading(l10n(context).setupPermissions),
          lead(l10n(context).setupPermissionLead),
          _PermissionsStepCard(
            container: c,
            voiceOn: _voiceOn,
            backgroundListening: background,
            bootStart: bootStart,
            showOverlay: showOverlay,
          ),
        ]);
    }
    return const [];
  }

  Widget _footer(ThemeData theme, EdgeInsets padding, {required bool compact}) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final narrow = screenWidth < 520;
    final buttonPadding = compact
        ? const EdgeInsets.symmetric(horizontal: 22, vertical: 10)
        : EdgeInsets.symmetric(horizontal: narrow ? 20 : 32, vertical: 16);
    final strings = l10n(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (!narrow)
            Flexible(
              child: Text(
                strings.setupStepProgress('${_step + 1}', '${_steps.length}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const Spacer(),
          if (_step > 0) ...[
            FilledButton.tonal(
              onPressed: _busy || _changingLanguage ? null : _back,
              style: FilledButton.styleFrom(padding: buttonPadding),
              child: Text(strings.commonBack),
            ),
            const SizedBox(width: 12),
          ],
          FilledButton(
            onPressed:
                _busy ||
                    _changingLanguage ||
                    (_step == 2 && _usersStepNeedsAdminChoice)
                ? null
                : _next,
            style: FilledButton.styleFrom(padding: buttonPadding),
            child: Text(
              _busy
                  ? strings.commonWorking
                  : switch (_step) {
                      1 => strings.setupValidateContinue,
                      2 =>
                        _selectedPersons.isEmpty
                            ? strings.commonSkip
                            : strings.commonNext,
                      5 => strings.commonFinish,
                      _ => strings.commonNext,
                    },
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.title, this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) => hint == null
      ? NoticeBanner(text: title, kind: NoticeKind.error)
      : NoticeBanner(title: title, text: hint!, kind: NoticeKind.error);
}

class _StepDisc extends StatelessWidget {
  const _StepDisc({
    required this.number,
    required this.done,
    required this.current,
    this.compact = false,
  });

  final int number;
  final bool done;
  final bool current;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = done || current;
    final size = compact ? 26.0 : 34.0;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: active ? scheme.primary : scheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: done
          ? Icon(
              Icons.check,
              size: compact ? 15 : 18,
              color: scheme.onPrimary,
            )
          : Text(
              '$number',
              style: TextStyle(
                fontSize: compact ? 12 : null,
                fontWeight: FontWeight.w700,
                color: current ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

/// Consolidated Android permissions step with live OS grant states, ADB hints
/// for screens the ROM omits and individual Grant buttons.
class _PermissionsStepCard extends StatefulWidget {
  const _PermissionsStepCard({
    required this.container,
    required this.voiceOn,
    required this.backgroundListening,
    required this.bootStart,
    required this.showOverlay,
  });

  final AppContainer container;
  final bool voiceOn;
  final bool backgroundListening;
  final bool bootStart;
  final bool showOverlay;

  @override
  State<_PermissionsStepCard> createState() => _PermissionsStepCardState();
}

class _PermissionsStepCardState extends State<_PermissionsStepCard>
    with WidgetsBindingObserver {
  SystemPermissions? _perms;
  final _returned = ReturnWatch();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_returned.returned(state)) _refresh();
  }

  Future<void> _refresh() async {
    SystemPermissions? perms;
    try {
      perms = await SystemPermissions.read();
    } catch (_) {}
    if (!mounted) return;
    setState(() => _perms = perms);
  }

  Future<void> _grant(String which) async {
    await widget.container.commands.execute('requestOsPermissions', {
      'which': [which],
    });
    await _refresh();
  }

  Widget _permissionRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool? granted,
    required String grantKey,
    String? adbHint,
  }) {
    final theme = Theme.of(context);
    final strings = l10n(context);
    final ok = granted == true;
    final shownSubtitle = !ok && adbHint != null ? adbHint : subtitle;
    return ListTile(
      leading: Icon(
        ok ? Icons.check_circle_outline : icon,
        color: ok ? theme.colorScheme.primary : null,
      ),
      title: Text(title),
      subtitle: Text(shownSubtitle),
      trailing: ok
          ? Text(
              strings.deviceGranted,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            )
          : adbHint != null
          ? null
          : TextButton(
              onPressed: () => _grant(grantKey),
              child: Text(strings.commonGrant),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = l10n(context);
    final perms = _perms;
    final rows = <Widget>[
      if (widget.voiceOn)
        _permissionRow(
          icon: Icons.mic_none,
          title: strings.deviceMicrophone,
          subtitle: strings.setupMicrophoneHelp,
          granted: perms?.microphone,
          grantKey: 'microphone',
        ),
      _permissionRow(
        icon: Icons.notifications_none,
        title: strings.deviceNotifications,
        subtitle: widget.backgroundListening
            ? strings.setupNotificationListening
            : strings.deviceNotificationsHeld,
        granted: perms?.notification,
        grantKey: 'notifications',
      ),
      _permissionRow(
        icon: Icons.battery_saver,
        title: strings.deviceBattery,
        subtitle: strings.setupBatteryService,
        granted: perms?.batteryUnrestricted,
        grantKey: 'batteryOptimizations',
        adbHint: perms?.batteryRequestable == false
            ? setupText(context, batteryAdbHint)
            : null,
      ),
      if (widget.showOverlay)
        _permissionRow(
          icon: Icons.layers_outlined,
          title: strings.deviceOverlay,
          subtitle: widget.bootStart
              ? strings.setupOverlayBoot
              : strings.setupOverlayCrash,
          granted: perms?.displayOverOtherApps,
          grantKey: 'overlay',
          adbHint: perms?.overlayRequestable == false
              ? setupText(context, overlayAdbHint)
              : null,
        ),
      _permissionRow(
        icon: Icons.brightness_6_outlined,
        title: strings.deviceScreenBrightness,
        subtitle: strings.setupBrightnessHelp,
        granted: perms?.writeSettings,
        grantKey: 'writeSettings',
        adbHint: perms?.writeSettingsRequestable == false
            ? setupText(context, writeSettingsAdbHint)
            : null,
      ),
      _permissionRow(
        icon: Icons.power_settings_new_outlined,
        title: strings.setupScreenControl,
        subtitle: strings.setupScreenControlHelp,
        granted: perms?.deviceAdmin,
        grantKey: 'deviceAdmin',
        adbHint: perms?.deviceAdminRequestable == false
            ? setupText(context, deviceAdminAdbHint)
            : null,
      ),
    ];
    return _Card([
      for (final (idx, row) in rows.indexed) ...[
        if (idx > 0) const Divider(height: 1, indent: 16, endIndent: 16),
        row,
      ],
    ]);
  }
}

class _Card extends StatelessWidget {
  const _Card(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: children),
    ),
  );
}
