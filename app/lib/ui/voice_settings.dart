import 'dart:async';

import 'package:flutter/material.dart';

import '../app_container.dart';
import '../core/events.dart';
import '../l10n/messages.dart';
import '../managers/settings/definitions.dart' as defs;
import '../managers/voice/realtime/openai_realtime_backend.dart';
import '../managers/voice/voice_manager.dart';
import 'assist/assist_skins.dart';
import 'companion_settings.dart';
import 'kit.dart';
import 'theme.dart';

/// The top of the native Voice Satellite page: whether it runs, what Home
/// Assistant calls it, or what is missing before it can.
class VoiceStatusCard extends StatefulWidget {
  const VoiceStatusCard({
    super.key,
    required this.container,
    required this.rows,
  });

  final AppContainer container;

  /// The setting rows that follow the status in the same card (enable,
  /// mute, background listening).
  final List<Widget> rows;

  @override
  State<VoiceStatusCard> createState() => _VoiceStatusCardState();
}

class _VoiceStatusCardState extends State<VoiceStatusCard>
    with CompanionStatusReader {
  AppContainer get c => widget.container;
  StreamSubscription<Object?>? _wakeSub;
  StreamSubscription<Object?>? _statusSub;

  @override
  AppContainer get companionContainer => widget.container;

  @override
  void initState() {
    super.initState();
    startCompanionStatus();
    c.voice.homeAssistant.addListener(_changed);
    _wakeSub = c.bus.on<WakeWordStateChanged>().listen((_) => _changed());
    // A turn starting or ending: the kiosk announces it for the status rows.
    _statusSub = c.bus.on<RemoteStatusChanged>().listen((e) {
      if (e.topic == 'voice-status') _changed();
    });
  }

  @override
  void dispose() {
    stopCompanionStatus();
    c.voice.homeAssistant.removeListener(_changed);
    _wakeSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = c.settings;
    final scheme = Theme.of(context).colorScheme;
    final enabled = settings.get(defs.voiceEnabled);
    final ha = c.voice.homeAssistant.value;
    final esphome = settings.get(defs.esphomeEnabled);
    final muted = settings.get(defs.voiceMute);
    final listening = c.wakeWord.listening;
    final busy = c.voice.busy;
    // Neither in a turn nor listening: the wake word engine is down.
    final down = !busy && !listening;
    Widget statusWord(String text, Color color) => Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: color,
        fontWeight: FontWeight.w500,
      ),
    );
    // A companion screen: whether it shows the kiosk it is a companion of.
    if (enabled && settings.companionScreen) {
      final of = companionStatus['of'];
      final state = of is Map ? '${of['state']}' : '';
      return SettingsCard(
        children: [
          ...widget.rows.take(1),
          SettingsRow(
            title: Text(voiceText(context, 'Status')),
            subtitle: Text(
              of is Map
                  ? l10n(context).voiceCompanionShowsSessionsOf('${of['name']}')
                  : voiceText(
                      context,
                      'Companion screen. Waiting for an invitation.',
                    ),
            ),
            trailing: statusWord(
              of is Map
                  ? companionLinkText(context, state)
                  : voiceText(context, 'Not paired'),
              state == 'connected' ? scheme.primary : scheme.tertiary,
            ),
          ),
          ...widget.rows.skip(1),
        ],
      );
    }
    final rows = <Widget>[
      ...widget.rows.take(1),
      if (enabled) ...[
        SettingsRow(
          title: Text(voiceText(context, 'Status')),
          subtitle: Text(
            !esphome
                ? voiceText(context, 'The ESPHome server is off.')
                : !ha.subscribed
                ? voiceText(
                    context,
                    'This kiosk is not added to Home Assistant yet.',
                  )
                : muted
                ? voiceText(context, 'The microphone is muted.')
                : down
                ? voiceText(context, 'The wake word is not listening.')
                : voiceText(context, 'Listening for the wake word.'),
          ),
          trailing: statusWord(
            !esphome || !ha.subscribed
                ? voiceText(context, 'Not added')
                : muted
                ? voiceText(context, 'Muted')
                : busy
                ? voiceText(context, 'Busy')
                : listening
                ? voiceText(context, 'Listening')
                : voiceText(context, 'Not listening'),
            !esphome || !ha.subscribed || (!muted && down)
                ? scheme.tertiary
                : muted
                ? scheme.onSurfaceVariant
                : scheme.primary,
          ),
        ),
        SettingsRow(
          title: Text(voiceText(context, 'Home Assistant')),
          subtitle: Text(
            ha.satelliteEntity.isNotEmpty && ha.selectsMissing
                ? voiceText(context, _reloadHint)
                : ha.satelliteEntity.isNotEmpty
                ? ha.satelliteEntity
                : esphome
                ? voiceText(
                    context,
                    'Add this kiosk under Settings, Devices & services in '
                    'Home Assistant, where it shows up as discovered. If Home '
                    'Assistant had it before, it asks there for the new '
                    'Encryption key from the ESPHome page.',
                  )
                : voiceText(
                    context,
                    'Turn on the ESPHome server so Home Assistant can add '
                    'this kiosk as a satellite.',
                  ),
          ),
          trailing: esphome
              ? statusWord(
                  ha.satelliteEntity.isEmpty
                      ? voiceText(context, 'Not added')
                      : ha.selectsMissing
                      ? voiceText(context, 'Reload needed')
                      : voiceText(context, 'Added'),
                  ha.satelliteEntity.isNotEmpty && !ha.selectsMissing
                      ? scheme.primary
                      : scheme.tertiary,
                )
              : FilledButton(
                  onPressed: () async {
                    await settings.set(defs.esphomeEnabled, true);
                    _changed();
                  },
                  child: Text(voiceText(context, 'Turn on')),
                ),
        ),
      ],
      ...widget.rows.skip(1),
    ];
    return SettingsCard(children: rows);
  }
}

/// Home Assistant added the satellite but not its selects, and the kiosk's
/// token could not reload the entry.
const _reloadHint =
    'Home Assistant has not loaded the Assistant and Wake word selects. '
    "Reload this kiosk's ESPHome entry under Settings, Devices & services. "
    'Restarting Home Assistant also works.';

/// One of Home Assistant's selects on the kiosk's device (the Assistant
/// and Wake word pickers), as a dropdown row that writes it live. The
/// Assistant selects also offer the validated realtime provider.
class VoiceHaSelects extends StatefulWidget {
  const VoiceHaSelects({
    super.key,
    required this.container,
    required this.rows,
  });

  final AppContainer container;

  /// (key, title, description) per row, keys as voiceHaSelects answers.
  final List<(String, String, String)> rows;

  @override
  State<VoiceHaSelects> createState() => _VoiceHaSelectsState();
}

class _VoiceHaSelectsState extends State<VoiceHaSelects> {
  Map<String, Object?>? _data;
  Timer? _poll;
  StreamSubscription<RemoteStatusChanged>? _optionsSub;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    // Home Assistant has new choices, a custom model added or deleted.
    _optionsSub = widget.container.bus.on<RemoteStatusChanged>().listen((e) {
      if (e.topic == 'voice-selects' && mounted) unawaited(_load());
    });
    // Home Assistant, a voice command or the remote admin can change them.
    _poll = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && ModalRoute.of(context)?.isCurrent != false) {
        unawaited(_load());
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _optionsSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final result = await widget.container.commands.execute(
      'voiceHaSelects',
      const {},
    );
    if (!mounted) return;
    setState(
      () => _data = result.ok && result.data is Map
          ? (result.data as Map).cast<String, Object?>()
          : const {},
    );
  }

  String _label(String key, String option) {
    if (option == 'preferred') return voiceText(context, 'Preferred');
    if (option == 'no_wake_word') return voiceText(context, 'None');
    if (key == 'vad_sensitivity') return voiceVadOption(context, option);
    return option;
  }

  /// The realtime choice as voiceHaSelects reports it.
  Map<String, Object?> get _realtime =>
      (_data?['realtime'] as Map?)?.cast<String, Object?>() ?? const {};

  Future<void> _set(String key, String option) async {
    final realtime = _realtime;
    final provider = [
      for (final o in (realtime['options'] as List? ?? const []))
        if (o is Map && o['value'] == option) option,
    ].firstOrNull;
    setState(() {
      if (realtime.containsKey(key)) {
        _data = {
          ...?_data,
          'realtime': {...realtime, key: provider},
        };
      }
      if (provider == null) {
        final entity = (_data?[key] as Map?)?.cast<String, Object?>();
        if (entity != null) entity['state'] = option;
      }
    });
    await widget.container.commands.execute('voiceSelectOption', {
      'key': key,
      'option': option,
    });
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (key, title, description) in widget.rows)
          _row(context, key, title, description, data[key]),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    String key,
    String title,
    String description,
    Object? raw,
  ) {
    if (key == 'stop_word') {
      final phrase = widget.container.voice.stopWordPhrase;
      if (phrase.isEmpty) return const SizedBox.shrink();
      return SettingsRow(
        title: Text(voiceText(context, title)),
        subtitle: Text(voiceText(context, description)),
        trailing: Text(phrase, style: Theme.of(context).textTheme.bodyMedium),
      );
    }
    final entity = raw is Map ? raw.cast<String, Object?>() : null;
    final options = [
      for (final o in (entity?['options'] as List? ?? const [])) '$o',
    ];
    // Another engine's wake words, which Home Assistant learns as it
    // reconnects to the kiosk.
    if (entity != null &&
        _data?['wakeWordsPending'] == true &&
        (key == 'wake_word' || key == 'wake_word_2')) {
      return DropdownRow<String>(
        title: voiceText(context, title),
        description: voiceText(context, description),
        value: null,
        options: [for (final o in options) (o, _label(key, o))],
        onChanged: null,
        loading: true,
      );
    }
    if (entity == null || entity['available'] != true || options.isEmpty) {
      return SettingsRow(
        title: Text(voiceText(context, title)),
        subtitle: Text(voiceText(context, description)),
        trailing: Text(
          voiceText(
            context,
            widget.container.voice.homeAssistant.value.selectsMissing
                ? 'Reload needed'
                : 'Not available',
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    final state = '${entity['state'] ?? ''}';
    // An Assistant select also offers every realtime provider whose
    // connection is validated.
    final realtime = _realtime;
    final offers = realtime.containsKey(key)
        ? [
            for (final o in (realtime['options'] as List? ?? const []))
              if (o is Map) ('${o['value']}', '${o['provider']}'),
          ]
        : const <(String, String)>[];
    final picked = realtime[key];
    final current = picked is String && offers.any((o) => o.$1 == picked)
        ? picked
        : state;
    return DropdownRow<String>(
      title: voiceText(context, title),
      description: voiceText(context, description),
      value: options.contains(current) || offers.any((o) => o.$1 == current)
          ? current
          : null,
      options: [
        for (final o in options) (o, _label(key, o)),
        for (final (value, provider) in offers)
          (value, l10n(context).voiceRealtimeOption(provider)),
      ],
      onChanged: (v) {
        if (v != null && v != current) unawaited(_set(key, v));
      },
    );
  }
}

/// A realtime provider's row in the Providers group: its status under its
/// name and Configure, which opens its settings. Mirrored on the remote
/// (realtimeProviderRow in vs_native.js).
class RealtimeProviderRow extends StatelessWidget {
  const RealtimeProviderRow({
    super.key,
    required this.container,
    required this.provider,
    required this.onChanged,
  });

  final AppContainer container;
  final RealtimeProvider provider;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: container.voice.realtimeStatusRevision,
    builder: (context, _, _) {
      final status = container.voice.realtimeStatus(provider);
      final messages = l10n(context);
      return SettingsRow(
        title: Text(VoiceManager.providerName(provider)),
        subtitle: Text(switch (status.status) {
          RealtimeStatus.unconfigured => voiceText(context, 'Not configured'),
          RealtimeStatus.unvalidated => voiceText(context, 'Not validated'),
          RealtimeStatus.validated => voiceText(
            context,
            'Connection validated',
          ),
          RealtimeStatus.failed when status.tools =>
            messages.voiceRealtimeToolsUnavailable(
              voiceText(context, status.error),
            ),
          RealtimeStatus.failed => messages.voiceRealtimeConnectFailed(
            status.error,
          ),
        }),
        trailing: OutlinedButton(
          onPressed: () async {
            final saved = await showRealtimeProviderDialog(
              context,
              container,
              provider,
            );
            if (saved) onChanged();
          },
          child: Text(voiceText(context, 'Configure')),
        ),
      );
    },
  );
}

/// A provider's settings in a dialog. Save & Validate connects with them
/// first: a connection the provider takes saves them and closes, a refused
/// one shows why and keeps the dialog and the stored settings as they
/// were. Clear puts the provider back to Not configured. Answers true when
/// it saved or cleared.
Future<bool> showRealtimeProviderDialog(
  BuildContext context,
  AppContainer container,
  RealtimeProvider provider,
) async {
  final settings = container.settings;
  // OpenAI's and Gemini's lists end with Reasoning effort, which xAI has
  // no say in. xAI's and Gemini's switches follow.
  final [keyDef, modelDef, voiceDef, endpointDef, ...more] =
      defs.realtimeProviderSettings[provider.id]!;
  final reasoningDef = more.firstOrNull;
  final switchDefs = defs.realtimeProviderSwitches[provider.id] ?? const [];
  final switches = {for (final def in switchDefs) def: settings.get(def)};
  // A switch's name in voiceRealtimeSave: its key after the provider's.
  String param(defs.SettingDef<bool> def) =>
      def.key.substring('voice.realtime_${provider.id}_'.length);
  final apiKey = TextEditingController(text: settings.get(keyDef));
  final endpoint = TextEditingController(text: settings.get(endpointDef));
  var model = settings.get(modelDef);
  var voice = settings.get(voiceDef);
  var reasoning = reasoningDef == null ? '' : settings.get(reasoningDef);
  var saving = false;
  String? error;
  // Clear shows once there is something to clear.
  final configured =
      container.voice.realtimeStatus(provider).status !=
      RealtimeStatus.unconfigured;

  // Vercel's voices are those of the model's provider, so they follow the
  // model picked here.
  final gateway = provider == RealtimeProvider.vercel;
  List<String> choices(defs.SettingDef<String> def) =>
      gateway && def == voiceDef
      ? ['', ...VoiceManager.realtimeVoices(provider, model)]
      : settings.optionsFor(def);

  Widget picker(
    BuildContext ctx,
    defs.SettingDef<String> def,
    String value,
    ValueChanged<String> onChanged,
  ) {
    final options = [...choices(def), if (!choices(def).contains(value)) value];
    String label(String option) => def.localizedOption(
      ctx,
      option,
      settings.optionLabel(def, option) ?? option,
    );
    return LabeledField(
      label: def.localizedTitle(ctx),
      helper: def.localizedDescription(ctx),
      child: DropdownButtonFormField<String>(
        // A new list (Vercel's voices for another provider's model) starts
        // the field over: it keeps the value it started with otherwise.
        key: ValueKey('${def.key} ${options.join(',')}'),
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(),
        items: [
          for (final option in options)
            DropdownMenuItem(value: option, child: Text(label(option))),
        ],
        onChanged: saving ? null : (v) => onChanged(v ?? ''),
      ),
    );
  }

  final route = DialogRoute<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final scheme = Theme.of(ctx).colorScheme;
        Future<void> save() async {
          setDialogState(() {
            saving = true;
            error = null;
          });
          final result = await container.commands.execute('voiceRealtimeSave', {
            'provider': provider.id,
            'apiKey': apiKey.text,
            'endpoint': endpoint.text,
            'model': model,
            'voice': voice,
            'reasoning': reasoning,
            for (final MapEntry(:key, :value) in switches.entries)
              param(key): value,
          });
          if (!ctx.mounted) return;
          final data = result.data is Map
              ? (result.data as Map).cast<String, Object?>()
              : const <String, Object?>{};
          if (result.ok && data['connected'] == true) {
            Navigator.pop(ctx, true);
            return;
          }
          setDialogState(() {
            saving = false;
            error = l10n(ctx).voiceRealtimeConnectFailed(
              '${data['error'] ?? result.error ?? ''}',
            );
          });
        }

        Future<void> clear() async {
          setDialogState(() => saving = true);
          await container.commands.execute('voiceRealtimeClear', {
            'provider': provider.id,
          });
          if (ctx.mounted) Navigator.pop(ctx, true);
        }

        return AlertDialog(
          title: Text(VoiceManager.providerName(provider)),
          content: SizedBox(
            width: 480,
            child: EdgeFade(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 16,
                  children: [
                    LabeledField(
                      label: keyDef.localizedTitle(ctx),
                      helper: keyDef.localizedDescription(ctx),
                      child: TextField(
                        controller: apiKey,
                        enabled: !saving,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(),
                      ),
                    ),
                    picker(
                      ctx,
                      modelDef,
                      model,
                      (v) => setDialogState(() {
                        // Another provider's model: the voice picked was
                        // the last one's.
                        final voices = VoiceManager.realtimeVoices(provider, v);
                        if (gateway && !voices.contains(voice)) voice = '';
                        model = v;
                      }),
                    ),
                    picker(
                      ctx,
                      voiceDef,
                      voice,
                      (v) => setDialogState(() => voice = v),
                    ),
                    if (reasoningDef != null)
                      picker(
                        ctx,
                        reasoningDef,
                        reasoning,
                        (v) => setDialogState(() => reasoning = v),
                      ),
                    for (final def in switchDefs)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(def.localizedTitle(ctx)),
                        subtitle: Text(def.localizedDescription(ctx)),
                        value: switches[def]!,
                        onChanged: saving
                            ? null
                            : (v) => setDialogState(() => switches[def] = v),
                      ),
                    LabeledField(
                      label: endpointDef.localizedTitle(ctx),
                      helper: endpointDef.localizedDescription(ctx),
                      child: TextField(
                        controller: endpoint,
                        enabled: !saving,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: InputDecoration(
                          hintText: endpointDef.localizedPlaceholder(ctx),
                        ),
                      ),
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: Theme.of(
                          ctx,
                        ).textTheme.bodyMedium?.copyWith(color: scheme.error),
                      ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            if (configured) ...[
              TextButton(
                style: TextButton.styleFrom(foregroundColor: scheme.error),
                onPressed: saving ? null : clear,
                child: Text(voiceText(ctx, 'Clear')),
              ),
              const SizedBox(width: 24),
            ],
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: Text(voiceText(ctx, 'Cancel')),
            ),
            FilledButton(
              onPressed: saving ? null : save,
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  : Text(voiceText(ctx, 'Save & Validate')),
            ),
          ],
        );
      },
    ),
  );
  final saved = await Navigator.of(context, rootNavigator: true).push(route);
  await route.completed;
  apiKey.dispose();
  endpoint.dispose();
  return saved ?? false;
}

/// A skin's name in the kiosk's language.
String skinName(BuildContext context, AssistSkin skin) =>
    defs.voiceSkin.localizedOption(context, skin.id, skin.name);

/// The Skin setting's [value] by name: a built-in skin's, or the plugin's
/// whose voice skin it is.
String voiceSkinName(
  BuildContext context,
  AppContainer container,
  String value,
) => defs.isPluginVoiceSkin(value)
    ? container.plugins.voiceSkinOptions[value] ??
          voiceText(context, 'Unavailable plugin skin')
    : skinName(context, assistSkinById(value));

/// A Skin row, Skin or Assistant 2 skin: the current skin's name in the
/// box the page's dropdowns have, so it reads as a choice. It opens the
/// picker, as a tap anywhere on the row does.
class VoiceSkinRow extends StatelessWidget {
  const VoiceSkinRow({
    super.key,
    required this.container,
    required this.onChanged,
    this.def = defs.voiceSkin,
  });

  final AppContainer container;
  final VoidCallback onChanged;
  final defs.SettingDef<String> def;

  @override
  Widget build(BuildContext context) {
    final skin = container.settings.get(def);
    final scheme = Theme.of(context).colorScheme;
    final tight = tightPane(context);
    final name = Text(
      voiceSkinName(context, container, skin),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(color: scheme.onSurface),
    );
    return SettingsRow(
      stack: true,
      title: Text(def.localizedTitle(context)),
      subtitle: Text(def.localizedDescription(context)),
      onTap: () async {
        final picked = await showVoiceSkinPicker(context, container, def: def);
        if (picked != null) {
          await container.settings.set(def, picked);
          onChanged();
        }
      },
      // The row takes the tap, so a remote control stops here only once.
      trailing: ControlBox(
        child: Row(
          mainAxisSize: tight ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (tight)
              Expanded(child: name)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: name,
              ),
            Icon(Icons.arrow_drop_down, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// A skin in miniature: a screenshot of its overlay answering, taken on a
/// tablet with the text at 150% and no dashboard showing through. Light
/// where the skin has a light palette.
class VoiceSkinThumbnail extends StatelessWidget {
  const VoiceSkinThumbnail({super.key, required this.skin});

  final AssistSkin skin;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/voice_skins/${skin.id}.webp',
    fit: BoxFit.cover,
    filterQuality: FilterQuality.medium,
  );
}

/// A plugin's voice skin: the picture the plugin ships, or the plugin mark
/// for one that ships none.
class _PluginSkinThumbnail extends StatelessWidget {
  const _PluginSkinThumbnail({required this.container, required this.id});

  final AppContainer container;

  /// The plugin's id.
  final String id;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: container.plugins.voiceSkinThumbnail(id),
    builder: (context, snapshot) => snapshot.data != null
        ? Image.memory(
            snapshot.data!,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, _, _) => _mark(context),
          )
        : _mark(context),
  );

  Widget _mark(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          Icons.extension_outlined,
          size: 40,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Every skin as a thumbnail, the current one of [def] ringed. Installed
/// plugins that offer a voice skin follow the built-in ones.
Future<String?> showVoiceSkinPicker(
  BuildContext context,
  AppContainer container, {
  defs.SettingDef<String> def = defs.voiceSkin,
}) {
  final current = container.settings.get(def);
  return showDialog<String>(
    context: context,
    builder: (context) {
      final wide = MediaQuery.sizeOf(context).width >= 640;
      final skins = <(String, String, Widget)>[
        for (final skin in assistSkins)
          (skin.id, skinName(context, skin), VoiceSkinThumbnail(skin: skin)),
        for (final MapEntry(:key, :value)
            in container.plugins.voiceSkinOptions.entries)
          (
            key,
            value,
            _PluginSkinThumbnail(
              container: container,
              id: key.substring('plugin:'.length),
            ),
          ),
      ];
      return AlertDialog(
        title: Text(def.localizedTitle(context)),
        contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        content: SizedBox(
          width: wide ? 560 : 320,
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: wide ? 3 : 2,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 1.25,
            children: [
              for (final (id, name, thumbnail) in skins)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(context).pop(id),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              width: id == current ? 3 : 1,
                              color: id == current
                                  ? Theme.of(context).colorScheme.primary
                                  : Theme.of(context).dividerColor,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: thumbnail,
                          ),
                        ),
                      ),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// The Background row: a slider whose far left reads Skin default.
class VoiceBackgroundRow extends StatelessWidget {
  const VoiceBackgroundRow({
    super.key,
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final value = container.settings
        .get(defs.voiceBackgroundOpacity)
        .toDouble();
    final label = value < 0
        ? voiceText(context, 'Skin default')
        : '${value.round()}%';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Ks.inset, 12, Ks.inset, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      voiceText(context, 'Background'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      voiceText(
                        context,
                        'How much of the dashboard shows through.',
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(label),
            ],
          ),
          Slider(
            min: -5,
            max: 100,
            divisions: 21,
            value: value < 0 ? -5 : value,
            onChanged: (v) async {
              await container.settings.set(
                defs.voiceBackgroundOpacity,
                v < 0 ? -1 : v.roundToDouble(),
              );
              onChanged();
            },
          ),
        ],
      ),
    );
  }
}

/// The Preview row: the overlay over the screen for five seconds.
class VoicePreviewRow extends StatelessWidget {
  const VoicePreviewRow({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) => SettingsRow(
    title: Text(voiceText(context, 'Preview')),
    subtitle: Text(
      voiceText(context, 'Show the overlay on this screen for five seconds.'),
    ),
    trailing: OutlinedButton(
      onPressed: () {
        Navigator.of(context).popUntil((route) => route.isFirst);
        unawaited(container.commands.execute('voicePreview', const {}));
      },
      child: Text(voiceText(context, 'Preview')),
    ),
  );
}

/// The page's rows that pick the pipelines: Home Assistant's selects.
const voicePipelineRows = [
  ('pipeline', 'Assistant 1', 'Answers wake word 1.'),
  ('pipeline_2', 'Assistant 2', 'Answers wake word 2.'),
  (
    'vad_sensitivity',
    'Finished speaking detection',
    'How long a pause ends a voice command.',
  ),
];

/// The page's rows that pick the wake words, Home Assistant's selects, and
/// the stop word under them, which only shows the engine's own.
const voiceWakeWordRows = [
  ('wake_word', 'Wake word 1', 'The word that starts a voice command.'),
  (
    'wake_word_2',
    'Wake word 2',
    'A second wake word, answered by Assistant 2.',
  ),
  (
    'stop_word',
    'Stop word',
    'Say it on its own, without the wake word, to cut off an '
        'answer, a timer alert or an announcement. Needs '
        'Stop word interruption on.',
  ),
];
