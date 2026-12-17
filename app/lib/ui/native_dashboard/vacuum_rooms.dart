import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'vacuum_card.dart';
import 'wood_material.dart';

/// The rooms of the vacuum [entity] in a dialog over the dashboard, as
/// Home Assistant's more info offers them: tap the rooms to clean, in the
/// order to clean them, then Start cleaning, which calls
/// `vacuum.clean_area` with them. The rooms are the areas mapped to the
/// vacuum in its settings in Home Assistant. Cancel, a tap outside the
/// dialog and back leave it and start nothing.
Future<void> showVacuumRooms(
  BuildContext context,
  CardScope scope,
  String entity,
) {
  final theme = dashboardMaterialTheme(Theme.of(context), scope.theme);
  return showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    // A lighter scrim on glass, so its colors still show.
    barrierColor: scope.theme.glass
        ? const Color(0x4D000000)
        : const Color(0x8A000000),
    transitionDuration: const Duration(milliseconds: 150),
    pageBuilder: (route, _, _) => Theme(
      data: theme,
      child: _RoomsDialog(scope: scope, entity: entity),
    ),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

class _RoomsDialog extends StatefulWidget {
  const _RoomsDialog({required this.scope, required this.entity});

  final CardScope scope;
  final String entity;

  @override
  State<_RoomsDialog> createState() => _RoomsDialogState();
}

class _RoomsDialogState extends State<_RoomsDialog> {
  late final Future<List<VacuumRoom>?> _rooms = widget.scope.manager
      .vacuumRooms(widget.entity);

  /// The rooms picked, in the order they were picked.
  final _picked = <String>[];

  void _toggle(String id) {
    widget.scope.feedback(TouchFeedback.tap);
    setState(() {
      if (!_picked.remove(id)) _picked.add(id);
    });
  }

  void _start() {
    callVacuum(widget.scope, widget.entity, 'clean_area', {
      'cleaning_area_id': [..._picked],
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope;
    final t = scope.theme;
    final size = MediaQuery.sizeOf(context);
    // The dialog is a card of the theme, as the more info dialog is.
    final panelColor = t.dialog ?? t.card;
    final radius = BorderRadius.circular(
      t.sketch
          ? 6
          : t.wood
          ? 20
          : 28,
    );
    Widget panel = Material(
      // On glass the pane under it carries the color and the rim. On wood
      // the panel under it is the surface.
      color: t.glass || t.wood ? Colors.transparent : panelColor,
      shape: RoundedRectangleBorder(borderRadius: radius),
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: t.text,
        shadows: t.textShadows,
        fontFamily: t.fontFamily,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height - 32),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 20),
          child: FutureBuilder<List<VacuumRoom>?>(
            future: _rooms,
            builder: (context, rooms) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l.nativeDashboardsVacuumCleanRooms,
                  style: TextStyle(
                    fontSize: scope.metrics.title,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                const SizedBox(height: 16),
                ..._body(context, rooms),
                const SizedBox(height: 20),
                // Start cleaning goes under Cancel where the dialog is too
                // narrow for both, as on a phone.
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: t.text,
                        textStyle: scope.titleText,
                        minimumSize: const Size(88, 48),
                      ),
                      onPressed: scope.tapped(
                        () => Navigator.of(context).pop(),
                      ),
                      child: Text(l.commonCancel),
                    ),
                    FilledButton(
                      key: const ValueKey('vacuum-rooms-start'),
                      style: FilledButton.styleFrom(
                        backgroundColor: t.primary,
                        foregroundColor: t.primary.computeLuminance() > .5
                            ? Colors.black
                            : Colors.white,
                        textStyle: scope.titleText,
                        minimumSize: const Size(96, 48),
                      ),
                      onPressed: _picked.isEmpty ? null : scope.tapped(_start),
                      child: Text(
                        _picked.isEmpty
                            ? l.nativeDashboardsVacuumStartCleaning
                            : '${l.nativeDashboardsVacuumStartCleaning} '
                                  '(${_picked.length})',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (t.glass) {
      panel = GlassBody(
        radius: radius,
        tint: panelColor,
        fallback: BoxDecoration(
          color: panelColor,
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
        ),
        child: panel,
      );
    }
    // Notebook draws its frame by hand, like its cards.
    if (t.sketch) {
      panel = CustomPaint(
        foregroundPainter: SketchBoxPainter(color: t.cardBorder, width: 1.8),
        child: panel,
      );
    }
    // On Wood it is a panel of the cards' wood.
    if (t.wood) {
      panel = WoodBody(
        dark: !t.daylight,
        radius: radius,
        raised: 2,
        child: panel,
      );
    }
    return Center(
      child: SizedBox(width: math.min(460.0, size.width - 32), child: panel),
    );
  }

  /// The rooms to pick from, or a line in their place while they load, when
  /// the vacuum has none or when Home Assistant cannot be asked.
  List<Widget> _body(
    BuildContext context,
    AsyncSnapshot<List<VacuumRoom>?> rooms,
  ) {
    final l = l10n(context);
    final scope = widget.scope;
    final t = scope.theme;
    if (rooms.connectionState != ConnectionState.done) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: SizedBox.square(
              dimension: 28,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: t.primary,
              ),
            ),
          ),
        ),
      ];
    }
    final list = rooms.data;
    if (list == null || list.isEmpty) {
      return [
        Text(
          list == null
              ? l.nativeDashboardsHaUnreachable
              : l.nativeDashboardsVacuumNoRooms,
          style: scope.secondaryText.copyWith(fontSize: scope.metrics.name),
        ),
      ];
    }
    final color = t.domainColor(scope.manager.entities[widget.entity]);
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final room in list)
            _RoomChip(
              key: ValueKey('vacuum-room-${room.id}'),
              scope: scope,
              room: room,
              // Its place in the order, from 1, or 0 for a room not picked.
              order: _picked.indexOf(room.id) + 1,
              color: color,
              onTap: () => _toggle(room.id),
            ),
        ],
      ),
      const SizedBox(height: 14),
      Text(l.nativeDashboardsVacuumRoomsOrder, style: scope.secondaryText),
    ];
  }
}

/// A room to pick: its icon and its name, filled in the vacuum's color
/// with its place in the order once picked.
class _RoomChip extends StatelessWidget {
  const _RoomChip({
    super.key,
    required this.scope,
    required this.room,
    required this.order,
    required this.color,
    required this.onTap,
  });

  final CardScope scope;
  final VacuumRoom room;
  final int order;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = scope.theme, ctl = t.controls;
    final on = order > 0;
    const size = Size(120, 44);
    final ink = on ? ctl.onIcon(color) : t.text;
    return Semantics(
      button: true,
      selected: on,
      label: room.name,
      value: on ? '$order' : null,
      child: Material(
        color: ctl.fillFor(on, color),
        shape: ctl.shape(size, on: on, accent: color),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: size.height,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 22,
                  child: on
                      ? Text(
                          '$order',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: scope.metrics.name,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        )
                      : MdiIcon(
                          name: room.icon ?? 'mdi:texture-box',
                          size: 20,
                          color: ctl.mutedIcon,
                          fallback: Icons.crop_square,
                        ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    room.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: scope.metrics.name,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      color: ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
