import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_kiosks.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../entity_picker.dart';
import '../theme.dart';
import 'settings_schema.dart' show KioskEntities;

/// The kiosks listed under an Entity setting before Show more.
const kioskRowsShown = 6;

/// An Entity setting that can be one entity for every kiosk or, with Per
/// kiosk on, one for each: the field alone, or a row per kiosk with one
/// for the kiosks that pick nothing under them.
class KioskEntityField extends StatefulWidget {
  const KioskEntityField({
    super.key,
    required this.title,
    required this.manager,
    required this.value,
    required this.onChanged,
    required this.row,
    this.kiosks,
    this.domains = const [],
    this.placeholder,
    this.allowClear = false,
    this.pinned,
    this.entry = false,
  });

  final String title;
  final NativeDashboardManager manager;

  /// The one entity, or the one that stands for the picks.
  final String? value;

  /// What each kiosk picked, or null for a setting with no Per kiosk.
  final KioskEntities? kiosks;
  final List<String> domains;
  final String? placeholder;
  final bool allowClear;

  /// A choice besides the entities that the empty value stands for.
  final PickItem? pinned;

  /// For one entity of a card's list, which a kiosk with nothing picked
  /// leaves out in place of the card.
  final bool entry;

  /// Takes the entity, null for none, or a [KioskPick].
  final ValueChanged<Object?> onChanged;

  /// The setting's row around the switch beside its title and the field
  /// under it.
  final Widget Function(Widget? trailing, Widget child) row;

  @override
  State<KioskEntityField> createState() => _KioskEntityFieldState();
}

class _KioskEntityFieldState extends State<KioskEntityField> {
  bool _all = false;

  /// Turned on and looking for each kiosk's own entity in Home Assistant.
  bool _turning = false;

  PickSpec get _spec =>
      entitySpec(context, widget.manager.commands, domains: widget.domains);

  Future<PickOutcome?> _pick(
    String title, {
    String? selected,
    bool allowClear = false,
  }) => showItemPicker(
    context,
    title: title,
    spec: _spec,
    selected: selected,
    allowClear: allowClear,
    pinned: widget.pinned,
  );

  Future<void> _turn(bool on) async {
    final picks = widget.kiosks?.picks;
    if (!on) {
      widget.onChanged(
        KioskPick(
          null,
          sharedEntity(
            picks ?? const {},
            widget.kiosks?.others,
            widget.manager.shownKiosk,
          ),
        ),
      );
      return;
    }
    final value = widget.value ?? '';
    var own = const <String, String>{};
    if (value.isNotEmpty) {
      setState(() => _turning = true);
      // An entity of one kiosk, such as its battery, is each kiosk's own.
      own = await widget.manager
          .ownEntities(value)
          .timeout(const Duration(seconds: 5), onTimeout: () => const {});
      if (!mounted) return;
      setState(() => _turning = false);
    }
    widget.onChanged(
      own.isEmpty
          ? KioskPick(const {}, value.isEmpty ? null : value)
          : KioskPick(own, null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final kiosks = widget.manager.kiosks();
    final own = widget.kiosks;
    final picks = own?.picks;
    final offered = own != null && (kiosks.length > 1 || picks != null);
    final toggle = offered
        ? PerKioskButton(
            value: picks != null || _turning,
            onChanged: _turning ? null : (on) => unawaited(_turn(on)),
          )
        : null;
    if (picks == null) {
      return widget.row(
        toggle,
        PickFieldBox(
          spec: _spec,
          value: widget.value ?? '',
          placeholder: widget.placeholder ?? l.entityPickerChoose,
          empty: widget.pinned,
          onTap: () async {
            final picked = await _pick(
              widget.title,
              selected: widget.value,
              allowClear: widget.allowClear,
            );
            if (picked == null || !mounted) return;
            final id = picked.id ?? '';
            widget.onChanged(id.isEmpty ? null : id);
          },
        ),
      );
    }

    final others = own!.others;
    // The kiosks with an entity of their own lead once some are folded.
    final sorted = kiosks.length <= kioskRowsShown
        ? kiosks
        : [
            for (final k in kiosks)
              if (picks.containsKey(k.id)) k,
            for (final k in kiosks)
              if (!picks.containsKey(k.id)) k,
          ];
    final shown = _all ? sorted : sorted.take(kioskRowsShown).toList();
    final more = sorted.length - shown.length;
    final empty = others == null && widget.pinned == null;
    return widget.row(
      toggle,
      ListenableBuilder(
        listenable: PickCatalog.of(_spec.key),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            for (final k in shown)
              _KioskRow(
                key: ValueKey(k.id),
                label: k.name.isEmpty ? l.voiceThisKiosk : k.name,
                value: picks[k.id],
                pinned: widget.pinned,
                spec: _spec,
                icon: Icons.tablet,
                unset: empty
                    ? l.screensaverOverlayNotSet
                    : l.nativeDashboardsSameAsOtherKiosks,
                onTap: () async {
                  final picked = await _pick(
                    k.name.isEmpty ? l.voiceThisKiosk : k.name,
                    selected: picks[k.id],
                    allowClear: picks.containsKey(k.id),
                  );
                  if (picked == null || !mounted) return;
                  final next = {...picks};
                  if (picked.id case final id?) {
                    next[k.id] = id;
                  } else {
                    next.remove(k.id);
                  }
                  widget.onChanged(KioskPick(next, others));
                },
              ),
            if (more > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _all = true),
                  child: Text(l.nativeDashboardsShowMoreKiosks('$more')),
                ),
              ),
            _KioskRow(
              label: l.nativeDashboardsOtherKiosks,
              value: others ?? (widget.pinned == null ? null : ''),
              pinned: widget.pinned,
              spec: _spec,
              icon: Icons.devices,
              unset: l.screensaverOverlayNotSet,
              onTap: () async {
                final picked = await _pick(
                  l.nativeDashboardsOtherKiosks,
                  selected: others,
                  allowClear: others != null && widget.pinned == null,
                );
                if (picked == null || !mounted) return;
                final id = picked.id ?? '';
                widget.onChanged(KioskPick(picks, id.isEmpty ? null : id));
              },
            ),
            if (empty && (widget.entry || own.hides))
              Padding(
                padding: const EdgeInsets.only(left: 2, top: 4),
                child: Text(
                  widget.entry
                      ? l.nativeDashboardsKioskEntityHidden
                      : l.nativeDashboardsKioskCardHidden,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The Per kiosk switch beside an Entity setting's title: a chip that is
/// lit while it is on.
class PerKioskButton extends StatelessWidget {
  const PerKioskButton({super.key, required this.value, this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = value ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      toggled: value,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        // A chip 34 tall in a target a finger hits.
        child: SizedBox(
          height: 44,
          child: Center(
            widthFactor: 1,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: value ? scheme.secondaryContainer : null,
                borderRadius: BorderRadius.circular(17),
                border: Border.all(
                  color: value
                      ? scheme.secondaryContainer
                      : scheme.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.devices, size: 18, color: color),
                  const SizedBox(width: 8),
                  Text(
                    l10n(context).nativeDashboardsPerKiosk,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One kiosk under Per kiosk: its name over the entity it shows, or over
/// what it shows with none of its own.
class _KioskRow extends StatelessWidget {
  const _KioskRow({
    super.key,
    required this.label,
    required this.value,
    required this.pinned,
    required this.spec,
    required this.icon,
    required this.unset,
    required this.onTap,
  });

  final String label;

  /// The entity, empty for [pinned] and null for none.
  final String? value;
  final PickItem? pinned;
  final PickSpec spec;
  final IconData icon;
  final String unset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final id = value;
    final list = PickCatalog.of(spec.key).value;
    final item = id == null
        ? null
        : id.isEmpty
        ? pinned
        : list?.find(id);
    final gone = id != null && id.isNotEmpty && list != null && item == null;
    final radius = BorderRadius.circular(Ks.radiusControl);
    final soft = scheme.onSurfaceVariant;
    return Material(
      color: id == null ? Colors.transparent : scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: gone ? scheme.error : scheme.outlineVariant),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
            child: LayoutBuilder(
              builder: (context, box) {
                // A phone's dialog has room for the name alone.
                final state = box.maxWidth >= 280 && item != null
                    ? pickState(context, item)
                    : null;
                return Row(
                  children: [
                    if (id == null)
                      Icon(icon, size: 22, color: soft)
                    else if (gone)
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 22,
                        color: scheme.error,
                      )
                    else
                      PickIcon(
                        icon: item?.icon,
                        size: 22,
                        color: scheme.primary,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: soft),
                          ),
                          Text(
                            id == null ? unset : item?.name ?? id,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: id == null ? null : FontWeight.w500,
                              color: id == null ? soft : scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (state != null && state.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 96),
                        child: Text(
                          state,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: soft),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, size: 22, color: soft),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
