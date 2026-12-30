import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_container.dart';
import '../../l10n/messages.dart';
import '../../managers/settings/definitions.dart' as defs;
import '../kit.dart';
import 'visualizer_picture.dart';

/// The visualizer's name in the kiosk's language. A plugin's has the title
/// the plugin gave it.
String visualizerName(
  BuildContext context,
  AppContainer container,
  String style,
) => defs.isPluginVisualizer(style)
    ? container.plugins.visualizerOptions[style] ??
          mediaText(context, 'Unavailable plugin visualizer')
    : defs.sendspinVisualizerStyle.localizedOption(
        context,
        style,
        defs.sendspinVisualizerStyle.optionLabels?[style] ?? style,
      );

/// The Visualizer row in Media Player: the picked one's name in the box the
/// page's dropdowns have. It opens the picker, as a tap anywhere on the row
/// does.
class VisualizerRow extends StatelessWidget {
  const VisualizerRow({
    super.key,
    required this.container,
    required this.onChanged,
  });

  final AppContainer container;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    const def = defs.sendspinVisualizerStyle;
    final scheme = Theme.of(context).colorScheme;
    final tight = tightPane(context);
    final name = Text(
      visualizerName(context, container, container.settings.get(def)),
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
        final picked = await showVisualizerPicker(context, container);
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

/// The waveform button on Now Playing. A tap turns the visualizer on and
/// off, holding it picks another.
class VisualizerButton extends StatelessWidget {
  const VisualizerButton({super.key, required this.container});

  final AppContainer container;

  Future<void> _pick(BuildContext context) async {
    final picked = await showVisualizerPicker(context, container, live: true);
    if (picked == null) return;
    await container.settings.set(defs.sendspinVisualizerStyle, picked);
    // Whoever picks one wants to see it.
    await container.settings.set(defs.sendspinVisualizer, true);
  }

  @override
  Widget build(BuildContext context) {
    final on = container.settings.get(defs.sendspinVisualizer);
    return Semantics(
      toggled: on,
      child: Material(
        color: on ? Colors.white24 : Colors.black45,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          focusColor: Colors.white24,
          onTap: () => unawaited(container.visualizer.toggle()),
          onLongPress: () => unawaited(_pick(context)),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              Icons.graphic_eq,
              color: Colors.white,
              size: 24,
              semanticLabel: defs.sendspinVisualizerStyle.localizedTitle(
                context,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Every visualizer as a picture, the current one ringed. Those plugins
/// publish follow the built-in ones. Opened over Now Playing ([live]) it
/// closes with the view.
Future<String?> showVisualizerPicker(
  BuildContext context,
  AppContainer container, {
  bool live = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _VisualizerPicker(container: container, live: live),
);

class _VisualizerPicker extends StatefulWidget {
  const _VisualizerPicker({required this.container, required this.live});

  final AppContainer container;
  final bool live;

  @override
  State<_VisualizerPicker> createState() => _VisualizerPickerState();
}

class _VisualizerPickerState extends State<_VisualizerPicker> {
  AppContainer get c => widget.container;

  @override
  void initState() {
    super.initState();
    if (!widget.live) return;
    c.screensaver.activeView.addListener(_viewChanged);
    c.sendspin.fullscreenActive.addListener(_viewChanged);
  }

  @override
  void dispose() {
    c.screensaver.activeView.removeListener(_viewChanged);
    c.sendspin.fullscreenActive.removeListener(_viewChanged);
    super.dispose();
  }

  void _viewChanged() {
    if (mounted &&
        (c.screensaver.activeView.value == null ||
            !c.sendspin.fullscreenActive.value)) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 640;
    final current = c.settings.get(defs.sendspinVisualizerStyle);
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(defs.sendspinVisualizerStyle.localizedTitle(context)),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      content: SizedBox(
        width: wide ? 560 : 320,
        child: ValueListenableBuilder(
          valueListenable: c.plugins.visualizers,
          builder: (context, _, _) => GridView.count(
            shrinkWrap: true,
            crossAxisCount: wide ? 3 : 2,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 1.25,
            children: [
              for (final style in [
                ...defs.sendspinVisualizerStyle.options!,
                ...c.plugins.visualizerOptions.keys,
              ])
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.of(context).pop(style),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              width: style == current ? 3 : 1,
                              color: style == current
                                  ? scheme.primary
                                  : Theme.of(context).dividerColor,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: defs.isPluginVisualizer(style)
                                ? _PluginPicture(container: c, style: style)
                                : RepaintBoundary(
                                    child: CustomPaint(
                                      painter: VisualizerPicture(style),
                                      size: Size.infinite,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      Text(
                        visualizerName(context, c, style),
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
      ),
    );
  }
}

/// The picture a plugin ships for its visualizer, or the plugin mark for
/// one that ships none.
class _PluginPicture extends StatelessWidget {
  const _PluginPicture({required this.container, required this.style});

  final AppContainer container;
  final String style;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: container.plugins.visualizerThumbnail(style),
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
