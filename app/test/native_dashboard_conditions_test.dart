import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_conditions.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';
import 'package:kiosk_satellite/managers/native_dashboards/entity_store.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_layout.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';

void main() {
  final store = EntityStore()
    ..applyCompressed({
      'a': {
        'cover.garage': {'s': 'open', 'a': <String, Object?>{}},
        'sensor.outside': {'s': '31.5', 'a': <String, Object?>{}},
        'sensor.limit': {'s': '30', 'a': <String, Object?>{}},
      },
    });

  VisibilityInputs inputs({
    double width = 1280,
    DateTime? now,
    Set<String> people = const {},
    DateTime? lastNearby,
    Set<String> states = const {},
  }) => VisibilityInputs(
    state: (id) => store[id],
    width: width,
    // A Wednesday at 07:30.
    now: now ?? DateTime(2026, 12, 2, 7, 30),
    peopleAtKiosk: people,
    lastNearby: lastNearby,
    kioskId: 'hall',
    kioskStates: states,
  );

  bool met(Map<String, Object?> c, [VisibilityInputs? i]) =>
      visibilityMet([c], i ?? inputs());

  test('state and numeric state read Home Assistant states', () {
    expect(
      met({'condition': 'state', 'entity': 'cover.garage', 'state': 'open'}),
      isTrue,
    );
    expect(
      met({
        'condition': 'state',
        'entity': 'cover.garage',
        'state_not': 'open',
      }),
      isFalse,
    );
    expect(
      met({
        'condition': 'state',
        'entity': 'cover.garage',
        'state': ['closed', 'open'],
      }),
      isTrue,
    );
    expect(
      met({
        'condition': 'numeric_state',
        'entity': 'sensor.outside',
        'above': 30,
      }),
      isTrue,
    );
    expect(
      met({
        'condition': 'numeric_state',
        'entity': 'sensor.outside',
        'below': 30,
      }),
      isFalse,
    );
    // A bound may be another entity, as in Home Assistant.
    expect(
      met({
        'condition': 'numeric_state',
        'entity': 'sensor.outside',
        'above': 'sensor.limit',
      }),
      isTrue,
    );
    // An unknown entity is not a number.
    expect(
      met({'condition': 'numeric_state', 'entity': 'sensor.gone', 'above': 1}),
      isFalse,
    );
  });

  test('screen reads the breakpoints Home Assistant writes', () {
    final tablet = {
      'condition': 'screen',
      'media_query': mediaQueryOf({'tablet', 'desktop'}),
    };
    expect(met(tablet, inputs(width: 900)), isTrue);
    expect(met(tablet, inputs(width: 1100)), isTrue);
    expect(met(tablet, inputs(width: 1280)), isFalse);
    expect(met(tablet, inputs(width: 400)), isFalse);
    expect(screenBreakpointsOf(tablet['media_query']), {'tablet', 'desktop'});
  });

  test('time takes its days and a span past midnight', () {
    expect(
      met({'condition': 'time', 'after': '06:00:00', 'before': '09:30:00'}),
      isTrue,
    );
    expect(
      met({
        'condition': 'time',
        'after': '06:00',
        'weekday': ['sat', 'sun'],
      }),
      isFalse,
    );
    final night = {'condition': 'time', 'after': '22:00', 'before': '06:00'};
    expect(met(night), isFalse);
    expect(met(night, inputs(now: DateTime(2026, 12, 2, 23, 10))), isTrue);
    expect(met(night, inputs(now: DateTime(2026, 12, 3, 5, 59))), isTrue);
  });

  test('the kiosk conditions read what the kiosk knows', () {
    final ana = {
      'condition': 'person_at_kiosk',
      'people': ['ana'],
    };
    expect(met(ana), isFalse);
    expect(met(ana, inputs(people: {'ana', 'ben'})), isTrue);
    // No one picked: anyone Face Recognition knows.
    expect(
      met({'condition': 'person_at_kiosk'}, inputs(people: {'ben'})),
      isTrue,
    );
    final nearby = {'condition': 'someone_nearby', 'minutes': 5};
    final now = DateTime(2026, 12, 2, 7, 30);
    expect(met(nearby), isFalse);
    expect(
      met(nearby, inputs(lastNearby: now.subtract(const Duration(minutes: 3)))),
      isTrue,
    );
    expect(
      met(nearby, inputs(lastNearby: now.subtract(const Duration(minutes: 6)))),
      isFalse,
    );
    expect(
      met({
        'condition': 'this_kiosk',
        'kiosks': ['hall'],
      }),
      isTrue,
    );
    expect(
      met({
        'condition': 'this_kiosk',
        'kiosks': ['kitchen'],
      }),
      isFalse,
    );
    final ringing = {
      'condition': 'kiosk_state',
      'state': ['alarm_ringing'],
    };
    expect(met(ringing), isFalse);
    expect(met(ringing, inputs(states: {'alarm_ringing'})), isTrue);
  });

  test('and, or and unknown conditions', () {
    final either = {
      'condition': 'or',
      'conditions': [
        {'condition': 'state', 'entity': 'cover.garage', 'state': 'closed'},
        {'condition': 'numeric_state', 'entity': 'sensor.outside', 'above': 30},
      ],
    };
    expect(met(either), isTrue);
    expect(
      met({
        'condition': 'and',
        'conditions': [
          either,
          {'condition': 'state', 'entity': 'cover.garage', 'state': 'closed'},
        ],
      }),
      isFalse,
    );
    // Home Assistant's user condition means nothing on a kiosk: it shows.
    expect(
      met({
        'condition': 'user',
        'users': ['x'],
      }),
      isTrue,
    );
    expect(conditionEntities([either]), {'cover.garage', 'sensor.outside'});
    expect(conditionTypes([either]), {'or', 'state', 'numeric_state'});
  });

  test('hidden cards and sections take no room', () {
    final view = DashboardView.fromJson({
      'path': 'home',
      'sections': [
        {
          'cards': [
            {'type': 'tile', 'entity': 'cover.garage'},
            {
              'type': 'tile',
              'entity': 'sensor.outside',
              'visibility': [
                {
                  'condition': 'state',
                  'entity': 'cover.garage',
                  'state': 'closed',
                },
              ],
            },
          ],
        },
        {
          'visibility': [
            {'condition': 'screen', 'media_query': '(max-width: 767px)'},
          ],
          'cards': [
            {'type': 'tile', 'entity': 'cover.garage'},
          ],
        },
      ],
    }, 0);
    final m = DashboardMetrics.of(ScreenClass.regular);
    final i = inputs();
    final shown = layoutView(view, 1280, m, shows: (v) => visibilityMet(v, i));
    expect(shown.cards.length, 1);
    expect(shown.sections.length, 1);
    // Edit mode passes no test and keeps every part.
    expect(layoutView(view, 1280, m).cards.length, 3);
    expect(view.entityIds, contains('cover.garage'));
  });
}
