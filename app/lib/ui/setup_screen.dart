import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:permission_handler/permission_handler.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../l10n/messages.dart';
import '../core/permissions.dart';
import '../managers/service/service_manager.dart'
    show batteryAdbHint, overlayAdbHint;
import '../managers/settings/definitions.dart' as defs;
import '../managers/wake_word/background_listening.dart';
import '../managers/wake_word/system_permissions.dart';
import 'dashboard_view_picker.dart' show DashboardCatalog, DashboardPicker;
import 'import_options_dialog.dart';
import 'kiosk_screen.dart';
import 'kit.dart' show LabeledField, NoticeBanner, NoticeKind, SectionHeading;
import 'theme.dart';
import 'toast.dart';
import 'voice_settings.dart' show showVoiceMigrationWizard;
import 'token_qr_scanner.dart';
import 'package:kiosk_satellite/core/lifecycle.dart';

/// First-run onboarding: a five-step wizard, Home Assistant-oriented from
/// the first screen, in the app's One UI split layout — the step list on a
/// left rail, the current step's work on the right, exactly like Settings.
///
///   1. Welcome — the device name, seeded with the model, and the offer to
///      enable the remote admin, where typing a long-lived token is a paste
///      instead of a chore.
///   2. Connect — base URL + token; Next *is* the validation.
///   3. Dashboard — pick which one the kiosk shows.
///   4. Voice Satellite — turn on the native voice satellite (and the
///      ESPHome server it joins Home Assistant through), plus the
///      recommended kiosk settings.
///   5. Permissions — request what the chosen setup actually needs.
///
/// The same flow exists in the remote admin (an unconfigured device serves
/// it passwordless, minting the password as its own first step); if the
/// remote wizard finishes first, this screen sees the start URL land and
/// walks itself into the kiosk.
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

  /// The connection check's terse verdicts, translated into something a
  /// person standing at a wall tablet can act on.
  void _connectFail(String error) {
    if (error.contains('invalid token')) {
      _fail(
        l10n(context).setupInvalidToken,
        l10n(context).setupInvalidTokenHelp,
      );
    } else if (error.startsWith('unreachable')) {
      _fail(l10n(context).setupUnreachable, l10n(context).setupUnreachableHelp);
    } else if (error.startsWith('HTTP')) {
      _fail(
        l10n(context).setupUnexpectedResponse(error),
        l10n(context).setupUnexpectedResponseHelp,
      );
    } else {
      _fail(l10n(context).setupCannotConnect, error);
    }
  }

  // Step 1 — the device name. Seeded with the model so the kiosk carries a
  // friendly name from its first minute: the ESPHome node name is taken
  // from the device name at the server's first start, and a name typed here
  // lands before that, so Home Assistant sees ks-kitchen-tablet rather
  // than a generated kiosk-satellite-<id>.
  final _deviceName = TextEditingController();

  // Step 1 — remote admin. On by default: the remote admin is where the
  // token gets pasted and where the kiosk is managed afterwards.
  bool _remoteWanted = true;
  final _remotePassword = TextEditingController();
  String? _deviceIp;

  // Step 2 — connection.
  final _haUrl = TextEditingController();
  final _haToken = TextEditingController();

  /// Camera permission, then the scanner; a decoded QR fills the token
  /// field. Asked lazily at the tap, like every other grant in the app.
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
    // The scanner opens the camera itself, so no other session may hold it.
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

  // Step 3 — dashboards. The kiosk lands on a single view: the navigation
  // path picked in the inline dashboard picker, defaulting to the first
  // dashboard's first view.
  String? _dashboardPath;

  // Step 4 — Voice Satellite. The kiosk is its own satellite: the switch
  // turns it on with the ESPHome server Home Assistant adds it through.
  // Each recommended setting is its own choice; the master switch just
  // sets them all.
  bool _voiceOn = true;

  /// Whether Home Assistant runs the Voice Satellite integration, null
  /// until checked: with it the step offers the migration.
  bool? _vsInstalled;
  bool _migrated = false;

  /// The basics of a new satellite, set once Home Assistant adds the kiosk
  /// ('preferred' is Home Assistant's own preferred pipeline).
  List<String> _pipelines = const [];
  String? _preferredPipeline;
  String _pipeline = 'preferred';
  late String _engine = c.settings.get(defs.voiceWakeWordEngine);
  List<(String, String)> _wakeWords = const [];
  String _wakeWord = 'ok_nabu';

  Future<void> _loadVoiceStep() async {
    final detected = await c.commands.execute(
      'haDetectVoiceSatellite',
      const {},
    );
    final pipelines = await c.commands.execute('voicePipelines', const {});
    if (!mounted) return;
    final data = pipelines.data;
    setState(() {
      _vsInstalled = detected.ok && detected.data == true;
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

  Future<void> _migrate() async {
    final migrated = await showVoiceMigrationWizard(
      context,
      c,
      onboarding: true,
    );
    if (mounted && migrated) setState(() => _migrated = true);
  }

  static const _optionalRecommended = <(String, String)>[
    ('browser.auto_reload_on_error', 'Auto-reload on error'),
    ('browser.pull_to_refresh', 'Pull to refresh'),
    (
      'browser.pull_to_refresh_clear_cache',
      'Clear cache when pulling to refresh',
    ),
    ('browser.allow_mixed_content', 'Allow mixed content'),
    ('browser.ignore_ssl_errors', 'Ignore SSL errors'),
    ('web.autoplay', 'Autoplay audio and video'),
    ('kiosk.start_on_boot', 'Start on boot'),
    ('screen.keep_on', 'Keep screen on'),
    ('wake_word.background', 'Keep listening in the background'),
    ('remote.enabled', 'Remote management'),
    ('browser.disable_suspend', 'Keep connected in the background'),
    ('browser.freeze_on_screensaver', 'Pause dashboard during screensaver'),
    (
      'browser.pause_dashboard_cameras',
      'Pause HA dashboard camera streams during screensaver',
    ),
    ('browser.ws_filter', 'Filter dashboard updates'),
  ];
  late final Map<String, bool> _recommended = {
    for (final (key, _) in _optionalRecommended) key: true,
  };
  bool get _allRecommended => _recommended.values.every((v) => v);

  StreamSubscription<SettingChanged>? _sub;

  /// Whether the device can scan the token QR code Home Assistant shows
  /// next to a new token; gates the scan button on the token field.
  bool _hasCamera = false;

  @override
  void initState() {
    super.initState();
    // A password already set (the remote wizard's first step, or an
    // earlier pass through this page) is the field's starting value, so
    // Next keeps it rather than refusing an empty box.
    _remotePassword.text = c.settings.get(defs.remotePassword);
    // A name already set (the remote wizard, or an earlier pass) stands;
    // otherwise the model, which is what the device would call itself
    // anyway, offered as a starting point rather than an empty box.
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
    // The remote wizard may configure this device while this screen is up;
    // the moment a start URL exists, onboarding is done wherever it happened.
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

  /// Whether the kiosk listens for a wake word once set up, which the
  /// permissions step asks for.
  bool get _vsStepActive => _voiceOn;

  /// Restore a full backup from the welcome step. A backup from a configured
  /// device carries the start URL, and applying it fires this screen's
  /// SettingChanged listener, which enters the kiosk: the import IS the
  /// setup. Settings are applied verbatim, remote password included (the
  /// person holding the backup knows its password) — except device identity
  /// and the page data, which the options dialog decides: cloning a second
  /// tablet must not inherit the original's identity or satellite
  /// (issue #25), while replacing a dead tablet should.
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
    // The clone-vs-replace question (issue #25): a backup applied verbatim
    // to a second live device makes the two contend for one device name
    // and one Voice Satellite entity.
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
    // pendingSetup: the permission prompts are running and the start URL
    // applies after them; the SettingChanged listener enters the kiosk the
    // moment it lands, so this screen just stays put until then.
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
        // Stored as typed, the model included: an explicit name is what
        // the ESPHome node name is built from, and
        // an empty box falls back to the model on its own.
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
          // The toggle is authoritative each time Next is pressed: coming
          // back and switching it off must undo an earlier on — otherwise
          // the password quietly survives and the switch lies.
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
        // Plain-http Home Assistant: browsers withhold the microphone and
        // the rest of the https-only surface from insecure origins, which
        // would silently cripple Voice Satellite. The loopback proxy makes
        // the page a secure context, so onboarding turns it on up front.
        final validatedUri = Uri.tryParse(_haUrl.text.trim());
        if (validatedUri != null &&
            validatedUri.scheme == 'http' &&
            validatedUri.host != 'localhost' &&
            validatedUri.host != '127.0.0.1') {
          await c.settings.set(defs.secureProxy, true);
        }
        final dashboards = await DashboardCatalog.load(c);
        final first = dashboards?.firstOrNull;
        if (!mounted) return;
        setState(() {
          _busy = false;
          _dashboardPath ??= first?.pathOf(first.views.firstOrNull);
          _step = 2;
        });
      case 2:
        if (_dashboardPath == null) {
          _fail(
            l10n(context).setupSelectDashboard,
            l10n(context).setupSelectDashboardHelp,
          );
          return;
        }
        setState(() => _step = 3);
        if (_vsInstalled == null) unawaited(_loadVoiceStep());
      case 3:
        setState(() => _step = 4);
      case 4:
        setState(() => _busy = true);
        if (_voiceOn) {
          await c.settings.set(defs.esphomeEnabled, true);
          if (!_migrated) {
            // The wake word goes to Home Assistant with the kiosk's first
            // configuration, the Assistant once its selects are there.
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
          }
          await c.settings.set(defs.voiceEnabled, true);
        } else if (_migrated) {
          // Migrated, then switched off again: the migration turned it on.
          await c.settings.set(defs.voiceEnabled, false);
        }
        for (final entry in _recommended.entries) {
          // Background listening means nothing without the voice satellite.
          if (!_voiceOn && entry.key == 'wake_word.background') continue;
          await c.settings.setFromJson(entry.key, entry.value);
        }
        await c.commands.execute('requestOsPermissions', {
          'which': [
            'microphone',
            // Every kiosk needs this one, voice or not: the app holds the
            // Home Assistant and ESPHome connections open while the screen is
            // off, and Doze is what stops them (issue #156). It used to
            // ride background listening, so a setup without Voice
            // Satellite was never asked and had no way to find it later.
            'batteryOptimizations',
            // The service's notification is the one Android shows for
            // the exemption; without the grant the service still runs,
            // it just cannot say so.
            'notifications',
            // Auto-reload on error (default on) needs it to bring the app
            // back after a crash; start-on-boot needs it for the boot launch.
            if (c.settings.get(defs.autoReloadOnError) ||
                _recommended['kiosk.start_on_boot']!)
              'overlay',
            // Real brightness writes; a settings screen like the admin one.
            'writeSettings',
            // Last: the admin activation screen is a full Activity and
            // would bury the permission dialogs (the handler orders it
            // last regardless).
            'deviceAdmin',
          ],
        });
        // Last: setting the start URL is what flips the app to configured.
        await c.settings.set(
          defs.startUrl,
          '${c.homeAssistant.baseUrl}/$_dashboardPath',
        );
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
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return Scaffold(
      body: SafeArea(child: wide ? _splitView(context) : _stacked(context)),
    );
  }

  Widget _splitView(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final railWidth = (width * 0.4).clamp(320.0, 430.0);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: railWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 24, 20, 8),
                child: Row(
                  children: [
                    // The mark, as vectors, same as the drawer header. Its
                    // teal keyline is what keeps it readable on both themes.
                    SvgPicture.asset(
                      'assets/branding/mark.svg',
                      width: 40,
                      height: 40,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        l10n(context).setupTitle,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
                  children: [
                    for (final (i, (icon, title, subtitle)) in _steps.indexed)
                      _railStep(context, i, icon, title, subtitle),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  key: ValueKey(_step),
                  padding: const EdgeInsets.fromLTRB(8, 28, 28, 12),
                  children: _pane(theme),
                ),
              ),
              _footer(theme, const EdgeInsets.fromLTRB(8, 20, 28, 20)),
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
              // Compact progress dots on narrow screens; the rail is too wide.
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
          child: ListView(
            key: ValueKey(_step),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            children: _pane(theme),
          ),
        ),
        _footer(theme, const EdgeInsets.fromLTRB(20, 16, 20, 16)),
      ],
    );
  }

  /// One rail row: a numbered (or checked) disc, the step title and a
  /// one-line description, with the current step on a rounded highlight —
  /// the same shape Settings uses for its category rail.
  Widget _railStep(
    BuildContext context,
    int index,
    IconData icon,
    String title,
    String subtitle,
  ) {
    final theme = Theme.of(context);
    final current = index == _step;
    final done = index < _step;
    final reachable = current || done;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: current
            ? theme.colorScheme.surfaceContainerHighest
            : Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _StepDisc(number: index + 1, done: done, current: current),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: reachable
                            ? null
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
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
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Right pane per step ──────────────────────────────────────────────────

  List<Widget> _pane(ThemeData theme) {
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 0, 6),
      child: Text(
        text,
        style: theme.textTheme.headlineSmall?.copyWith(
          fontFamily: Ks.displayFont,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    Widget lead(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 8, 20),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.4,
        ),
      ),
    );
    // A quiet pointer under the card it belongs to: an info glyph and a
    // muted line, for the things a person should know before pressing on.
    Widget hint(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 16),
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
    // The step's content, with the error (if any) directly under the card
    // it belongs to — where the eye already is, not anchored to the screen
    // edge.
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
          // No group heading: the field's own label says all there is.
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
            // A full row rather than a footnote, in the palette's ochre —
            // the notice color — because the address is the one thing
            // worth walking away with from this step.
            ListTile(
              leading: Icon(
                Icons.info_outline,
                color: theme.colorScheme.tertiary,
              ),
              title: Text(
                l10n(context).setupRemoteAddress(
                  'http://${_deviceIp ?? '<device-ip>'}:2324',
                ),
                // The tile-title style recolored and a step smaller: the
                // ochre already carries the emphasis, so full title size
                // on a near-full-width line reads louder than intended.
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
          // The service the whole kiosk rides on, introduced where the
          // kiosk is born rather than discovered later as a notification.
          SectionHeading(l10n(context).setupServicePermissions),
          _ServiceSetupCard(container: c),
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
                child: TextField(
                  controller: _haToken,
                  obscureText: true,
                  decoration: InputDecoration(
                    // Home Assistant shows a QR code next to a freshly created
                    // token; scanning it beats typing 180 characters on a wall
                    // tablet. Device wizard only: the remote wizard runs in a
                    // browser where pasting is the easy path.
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
          ]),
        ]);
      case 2:
        return withError([
          heading(l10n(context).setupChooseDashboard),
          lead(l10n(context).setupDashboardHelp),
          _Card([
            // The whole picker inline, searchable, the step's one task.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SizedBox(
                height: 460,
                child: DashboardPicker(
                  container: c,
                  selected: {?_dashboardPath},
                  onPick: (path) => setState(() => _dashboardPath = path),
                ),
              ),
            ),
          ]),
        ]);
      case 3:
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
          if (_voiceOn && _vsInstalled == true)
            _Card([
              ListTile(
                title: Text(
                  setupText(
                    context,
                    _migrated
                        ? 'Migrated from the Voice Satellite integration'
                        : 'Voice Satellite integration found',
                  ),
                ),
                subtitle: Text(
                  setupText(
                    context,
                    _migrated
                        ? 'This kiosk takes over its satellite\'s settings.'
                        : 'Voice Satellite now runs inside Kiosk Satellite. '
                              'Migrate to keep the wake words, assistant and '
                              'look of one of the integration\'s satellites '
                              'instead of starting fresh.',
                  ),
                ),
                trailing: _migrated
                    ? null
                    : FilledButton.tonal(
                        onPressed: _busy ? null : _migrate,
                        child: Text(setupText(context, 'Migrate')),
                      ),
              ),
            ]),
          if (_voiceOn && !_migrated)
            _Card([
              if (_vsInstalled == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                for (final field in [
                  LabeledField(
                    label: setupText(context, 'Assistant'),
                    helper: setupText(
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
                      onChanged: (v) =>
                          setState(() => _pipeline = v ?? _pipeline),
                    ),
                  ),
                  LabeledField(
                    label: defs.voiceWakeWordEngine.localizedTitle(context),
                    helper: defs.voiceWakeWordEngine.localizedDescription(
                      context,
                    ),
                    child: DropdownButtonFormField<String>(
                      initialValue: _engine,
                      isExpanded: true,
                      items: [
                        // Amazon's engine only where an Echo image's
                        // service answered (PryonCatalog hides it elsewhere).
                        for (final engine in c.settings.optionsFor(
                          defs.voiceWakeWordEngine,
                        ))
                          DropdownMenuItem(
                            value: engine,
                            child: Text(
                              defs.voiceWakeWordEngine.optionLabels?[engine] ??
                                  engine,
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
                    helper: setupText(
                      context,
                      'The word that starts a voice command.',
                    ),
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
                      onChanged: (v) =>
                          setState(() => _wakeWord = v ?? _wakeWord),
                    ),
                  ),
                ])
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
          _Card([
            SwitchListTile(
              title: Text(l10n(context).setupApplyRecommended),
              subtitle: Text(
                setupText(
                  context,
                  'The settings that suit a kiosk on the wall.',
                ),
              ),
              value: _allRecommended,
              onChanged: (v) => setState(() {
                for (final key in _recommended.keys) {
                  _recommended[key] = v;
                }
              }),
            ),
          ]),
          _Card([
            for (final (key, label) in _optionalRecommended)
              if (_voiceOn || key != 'wake_word.background')
                SwitchListTile(
                  title: Text(setupText(context, label)),
                  value: _recommended[key]!,
                  onChanged: (v) => setState(() => _recommended[key] = v),
                ),
          ]),
        ]);
      case 4:
        final background =
            _vsStepActive && _recommended['wake_word.background']!;
        final bootStart = _recommended['kiosk.start_on_boot']!;
        return withError([
          heading(l10n(context).setupPermissions),
          lead(l10n(context).setupPermissionLead),
          _Card([
            ListTile(
              leading: Icon(Icons.mic_none),
              title: Text(l10n(context).deviceMicrophone),
              subtitle: Text(l10n(context).setupMicrophoneHelp),
            ),
            // The Kiosk Satellite Service's two, on every install: its
            // notification, and the exemption that keeps it running.
            ListTile(
              leading: const Icon(Icons.notifications_none),
              title: Text(l10n(context).deviceNotifications),
              subtitle: Text(
                background
                    ? l10n(context).setupNotificationListening
                    : l10n(context).deviceNotificationsHeld,
              ),
            ),
            ListTile(
              leading: Icon(Icons.battery_saver),
              title: Text(l10n(context).deviceBattery),
              subtitle: Text(l10n(context).setupBatteryService),
            ),
            if (bootStart || c.settings.get(defs.autoReloadOnError))
              ListTile(
                leading: const Icon(Icons.layers_outlined),
                title: Text(l10n(context).deviceOverlay),
                subtitle: Text(
                  bootStart
                      ? l10n(context).setupOverlayBoot
                      : l10n(context).setupOverlayCrash,
                ),
              ),
            ListTile(
              leading: Icon(Icons.brightness_6_outlined),
              title: Text(l10n(context).deviceScreenBrightness),
              subtitle: Text(l10n(context).setupBrightnessHelp),
            ),
            ListTile(
              leading: Icon(Icons.power_settings_new_outlined),
              title: Text(l10n(context).setupScreenControl),
              subtitle: Text(l10n(context).setupScreenControlHelp),
            ),
          ]),
        ]);
    }
    return const [];
  }

  Widget _footer(ThemeData theme, EdgeInsets padding) {
    const buttonPadding = EdgeInsets.symmetric(horizontal: 32, vertical: 16);
    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (_step > 0) ...[
            // Beside Next and dressed like it — the pair reads as one
            // control group, tonal vs filled carrying the hierarchy.
            FilledButton.tonal(
              onPressed: _busy || _changingLanguage ? null : _back,
              style: FilledButton.styleFrom(padding: buttonPadding),
              child: Text(l10n(context).commonBack),
            ),
            const SizedBox(width: 12),
          ],
          FilledButton(
            onPressed: _busy || _changingLanguage ? null : _next,
            style: FilledButton.styleFrom(padding: buttonPadding),
            child: Text(
              _busy
                  ? l10n(context).commonWorking
                  : switch (_step) {
                      1 => l10n(context).setupValidateContinue,
                      4 => l10n(context).commonFinish,
                      _ => l10n(context).commonNext,
                    },
            ),
          ),
        ],
      ),
    );
  }
}

/// A problem, said usefully: what went wrong in bold, what to do about it
/// underneath — on the error container tint, same rounded mask as the rest
/// of the wizard, sitting right under the card it refers to.
class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.title, this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) => hint == null
      ? NoticeBanner(text: title, kind: NoticeKind.error)
      : NoticeBanner(title: title, text: hint!, kind: NoticeKind.error);
}

/// The step's numbered badge: a filled disc with the number, a check once
/// the step is done; muted before it is reached. Mirrors the color-disc language of the settings rail.
class _StepDisc extends StatelessWidget {
  const _StepDisc({
    required this.number,
    required this.done,
    required this.current,
  });

  final int number;
  final bool done;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = done || current;
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: active ? scheme.primary : scheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: done
          ? Icon(Icons.check, size: 18, color: scheme.onPrimary)
          : Text(
              '$number',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: current ? scheme.onPrimary : scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

/// The Kiosk Satellite Service on the Welcome page: what it is, and the
/// three grants that let it survive the screen being off, each with its
/// Grant button. None is required for the service to run, so none blocks
/// the wizard; the Permissions page at the end asks for them again, which
/// is harmless once given.
class _ServiceSetupCard extends StatefulWidget {
  const _ServiceSetupCard({required this.container});

  final AppContainer container;

  @override
  State<_ServiceSetupCard> createState() => _ServiceSetupCardState();
}

class _ServiceSetupCardState extends State<_ServiceSetupCard>
    with WidgetsBindingObserver {
  SystemPermissions? _perms;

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

  final _returned = ReturnWatch();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The grants are given on OS screens that report nothing back.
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

  /// A grant in the Permissions Manager's three states. [adbHint] is the
  /// fourth: the device has no screen for it, so the hint (an adb command)
  /// stands in for the button.
  Widget _row({
    required bool? granted,
    required bool needed,
    required IconData missingIcon,
    required String title,
    required String held,
    required String missing,
    required String idle,
    required Future<void> Function() onGrant,
    String? adbHint,
  }) {
    final theme = Theme.of(context);
    final ok = granted == true;
    final muted = theme.colorScheme.onSurfaceVariant;
    return ListTile(
      leading: Icon(
        ok ? Icons.check_circle_outline : missingIcon,
        color: ok
            ? null
            : needed && adbHint == null
            ? theme.colorScheme.error
            : muted,
      ),
      title: Text(setupText(context, title)),
      subtitle: Text(
        setupText(context, ok ? held : adbHint ?? (needed ? missing : idle)),
        style: ok || (needed && adbHint == null)
            ? null
            : TextStyle(color: muted),
      ),
      trailing: ok || adbHint != null
          ? null
          : TextButton(
              onPressed: () async {
                await onGrant();
                await _refresh();
              },
              child: Text(l10n(context).commonGrant),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.container;
    final perms = _perms;
    final needed = c.service.neededGrants();
    return _Card([
      ListTile(
        leading: Icon(Icons.security_outlined),
        title: Text(l10n(context).deviceServicePage),
        subtitle: Text(l10n(context).setupServiceHelp),
      ),
      _row(
        granted: perms?.batteryUnrestricted,
        needed: needed['batteryUnrestricted'] == true,
        missingIcon: Icons.battery_alert_outlined,
        title: 'Unrestricted battery',
        held:
            'Allows the process to run in the background without being '
            'paused or killed.',
        missing:
            'Android may pause the app when the screen is off, dropping '
            'the Home Assistant connection with it.',
        idle: '',
        onGrant: BackgroundListening.requestBatteryUnrestricted,
        adbHint: perms?.batteryRequestable == false ? batteryAdbHint : null,
      ),
      _row(
        granted: perms?.displayOverOtherApps,
        needed: needed['displayOverOtherApps'] == true,
        adbHint: perms?.overlayRequestable == false ? overlayAdbHint : null,
        missingIcon: Icons.open_in_new_off_outlined,
        title: 'Display over other apps',
        held: 'Kiosk Satellite can bring itself back in the foreground.',
        missing:
            'Without this the service cannot relaunch the kiosk after a '
            'crash.',
        idle: 'Needed to relaunch the kiosk after a crash.',
        onGrant: () => requestOsPermission(Permission.systemAlertWindow),
      ),
      _row(
        granted: perms?.notification,
        needed: needed['notification'] == true,
        missingIcon: Icons.notifications_off_outlined,
        title: 'Notifications',
        held:
            "Allows the Kiosk Satellite Service's ongoing notification, "
            'which says what it is keeping alive.',
        missing:
            "Needed to show the Kiosk Satellite Service's ongoing notification.",
        idle: '',
        onGrant: () => ensureOsPermission(Permission.notification),
      ),
    ]);
  }
}

/// The One UI section mask, matching the settings cards.
class _Card extends StatelessWidget {
  const _Card(this.children);

  final List<Widget> children;

  // Shape and margin come from the card theme; no dividers, because wizard
  // cards hold forms rather than setting rows.
  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: children),
    ),
  );
}
