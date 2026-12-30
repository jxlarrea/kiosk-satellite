import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../managers/native_dashboards/dashboard_model.dart';
import '../../managers/native_dashboards/entity_store.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';

/// How often a Statistic card asks Home Assistant again, as its own card
/// does.
const statisticRefresh = Duration(minutes: 5);

final _statDefaultFormats = <String?, NumberFormat>{};

/// The number a Statistic card shows for [value]: with the entity's
/// display precision ([digits]) when it has one, else with up to two
/// decimals.
String statisticNumber(double value, int? digits) {
  if (digits != null) return formatDecimal(value, digits);
  final key = Intl.defaultLocale;
  final fmt = _statDefaultFormats[key] ??= NumberFormat('#,##0.##');
  if (_statDefaultFormats.length > 16) {
    _statDefaultFormats
      ..clear()
      ..[key] = fmt;
  }
  return fmt.format(value);
}

/// Home Assistant's statistic card: one number from an entity's long term
/// statistics, its average, minimum, maximum or change (`stat_type`) over
/// a `period` such as today or last month, under the entity's name and
/// beside its icon. The number is asked for when the card comes up and
/// every five minutes after that.
class StatisticCard extends StatefulWidget {
  const StatisticCard({super.key, required this.card, required this.scope});

  final DashboardCard card;
  final CardScope scope;

  @override
  State<StatisticCard> createState() => _StatisticCardState();
}

class _StatisticCardState extends State<StatisticCard> {
  /// The answer on screen, null until Home Assistant gave one. Its value
  /// is null when Home Assistant keeps no such statistic for the entity.
  ({double? value})? _answer;

  /// What the answer on screen was asked with.
  String _asked = '';
  Timer? _timer;

  DashboardCard get _card => widget.card;

  Map<String, Object?> get _period => switch (_card.config['period']) {
    final Map p => p.cast<String, Object?>(),
    _ => statisticPeriodOf('today'),
  };

  /// What the card shows of its entity: its own `stat_type`, else what
  /// suits the entity's state class.
  String get _type => statisticTypeOf(
    _card.config['stat_type'],
    stateClass: switch (_card.entity) {
      final String id =>
        widget.scope.manager.entities[id]?.attributes['state_class'],
      _ => null,
    },
  );

  String get _question => '${_card.entity}|$_type|$_period';

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(StatisticCard old) {
    super.didUpdateWidget(old);
    if (_question != _asked) _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Shows what was last brought for this question and asks again.
  void _start() {
    _timer?.cancel();
    _asked = _question;
    final id = _card.entity;
    _answer = id == null
        ? null
        : widget.scope.manager.statisticNow(id, _type, _period);
    unawaited(_load());
    _timer = Timer.periodic(statisticRefresh, (_) => unawaited(_load()));
  }

  Future<void> _load() async {
    final id = _card.entity;
    if (id == null) return;
    final asked = _question;
    final got = await widget.scope.manager.statistic(id, _type, _period);
    // No answer keeps the number on screen.
    if (!mounted || asked != _question || got == null) return;
    setState(() => _answer = got);
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, m = scope.metrics, t = scope.theme;
    final id = _card.entity;
    return ValueListenableBuilder<EntityState?>(
      valueListenable: id == null
          ? ValueNotifier<EntityState?>(null)
          : scope.manager.entities.watch(id),
      builder: (context, s, _) {
        // The state class decides what a card with no `stat_type` shows,
        // and it comes with the entity's state.
        if (_question != _asked) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _question != _asked) setState(_start);
          });
        }
        final value = _answer?.value;
        final unit = switch (_card.config['unit']) {
          final String u when u.trim().isNotEmpty => u.trim(),
          _ => switch (s?.attributes['unit_of_measurement']) {
            final String u when u.isNotEmpty => u,
            _ => null,
          },
        };
        final number = value == null
            ? (_answer == null ? '' : '-')
            : statisticNumber(
                value,
                id == null ? null : scope.manager.precisions.value[id],
              );
        return CardShell(
          scope: scope,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: runCardAction(scope, tapAction(_card, id), id),
              onLongPress: runCardAction(scope, holdAction(_card, id), id),
              child: Padding(
                padding: EdgeInsets.all(m.pad),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _card.name ?? scope.nameOf(s) ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: scope.secondaryText,
                          ),
                          const SizedBox(height: 4),
                          // A number too long for the card is drawn
                          // smaller, so its unit is never cut off.
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: number,
                                    style: TextStyle(
                                      fontSize: m.title * 1.3,
                                      fontWeight: FontWeight.w500,
                                      color: t.text,
                                    ),
                                  ),
                                  if (unit != null && value != null)
                                    TextSpan(
                                      text: ' $unit',
                                      style: scope.secondaryText,
                                    ),
                                ],
                              ),
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FlashSlot(
                      spec: _card.ruled?.iconFlash,
                      preview: scope.preview,
                      child: MdiIcon(
                        name:
                            _card.icon ??
                            s?.icon ??
                            domainIcon(
                              s,
                              fallbackDomain: id?.split('.').first ?? 'sensor',
                            ),
                        size: 22,
                        color:
                            t.namedColor(_card.config['color']) ??
                            t.inactive ??
                            t.muted,
                        fallback: Icons.bar_chart,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
