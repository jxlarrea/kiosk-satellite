import 'package:flutter/material.dart';

import '../../l10n/messages.dart';
import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// The entities of a list of rows, each a plain id or `{entity: …}`.
List<String> rowEntities(Object? rows) => [
  for (final row in listOf(rows))
    if (row is String && row.isNotEmpty)
      row
    else if (row case {'entity': final String id} when id.isNotEmpty)
      id,
];

/// The color of the dot in front of a card's readings: a temperature's on
/// the skin's scale from cold blue to hot red, or the state color of any
/// other entity, grey while it is off.
Color? readingDotColor(DashboardTheme t, EntityState? s) {
  if (s == null || s.unavailable) return null;
  final unit = '${s.attributes['unit_of_measurement'] ?? ''}';
  final value = double.tryParse(s.state);
  if (value != null && unit.startsWith('°')) {
    return t.temperature(unit.contains('F') ? (value - 32) * 5 / 9 : value);
  }
  return entityIsActive(s) || !entityTurnsOnAndOff(s)
      ? t.domainColor(s)
      : t.inactive ?? t.muted;
}

/// Readings in one line, such as `27.4 °C · 46 %`, with a dot in front
/// that [dot]'s state colors: what a Tile card can show under its name and
/// a Heading card at its end. A row's own `name` goes before its reading.
/// With [count] it is how many of the entities are on instead.
class EntityReadings extends StatelessWidget {
  const EntityReadings({
    super.key,
    required this.scope,
    required this.rows,
    required this.style,
    this.dot,
    this.count = false,
  });

  final CardScope scope;

  /// The rows of the list, plain ids or `{entity: …}`.
  final Object? rows;
  final String? dot;
  final bool count;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final store = scope.manager.entities;
    final ids = rowEntities(rows);
    return ListenableBuilder(
      listenable: Listenable.merge([
        for (final id in {...ids, ?dot}) store.watch(id),
      ]),
      builder: (context, _) {
        final l = l10n(context);
        final color = dot == null
            ? null
            : readingDotColor(scope.theme, store[dot!]);
        final String text;
        if (count) {
          final on = ids.where((id) => entityIsActive(store[id])).length;
          text = ids.isEmpty
              ? ''
              : on == 0
              ? l.nativeDashboardsAllOff
              : l.nativeDashboardsCountOn('$on', '${ids.length}');
        } else {
          text = [
            for (final row in listOf(rows))
              if (row is String ? row : (row is Map ? row['entity'] : null)
                  case final String id when store[id] != null)
                [
                  if (row case {
                    'name': final String name,
                  } when name.trim().isNotEmpty)
                    name.trim(),
                  stateText(scope, store[id]),
                ].join(' '),
          ].where((part) => part.isNotEmpty).join(' · ');
        }
        final words = Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: style,
        );
        if (color == null) return words;
        final size = (style.fontSize ?? 12) * .64;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            SizedBox(width: size * .75),
            Flexible(child: words),
          ],
        );
      },
    );
  }
}
