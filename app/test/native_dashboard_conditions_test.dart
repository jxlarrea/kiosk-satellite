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
    Set<String> states = const {},
  }) => VisibilityInputs(
    state: (id) => store[id],
    width: width,
    // A Wednesday at 07:30.
    now: now ?? DateTime(2026, 12, 2, 7, 30),
    peopleAtKiosk: people,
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
    // Any one of several picked is enough.
    final anyTimer = {
      'condition': 'kiosk_state',
      'state': ['timer_running', 'timer_paused', 'timer_ringing'],
    };
    expect(met(anyTimer), isFalse);
    for (final state in ['timer_running', 'timer_paused', 'timer_ringing']) {
      expect(met(anyTimer, inputs(states: {state})), isTrue);
    }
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

  group('color rules', () {
    final states = EntityStore()
      ..applyCompressed({
        'a': {
          'binary_sensor.window': {'s': 'off', 'a': <String, Object?>{}},
          'binary_sensor.door': {'s': 'on', 'a': <String, Object?>{}},
          'sensor.room': {'s': '26.5', 'a': <String, Object?>{}},
          'alarm_control_panel.home': {
            's': 'triggered',
            'a': <String, Object?>{},
          },
        },
      });
    final i = VisibilityInputs(
      state: (id) => states[id],
      width: 1280,
      now: DateTime(2026, 12, 2, 7, 30),
    );
    // The window of the issue: green closed, amber open, red out of reach.
    final window = colorRulesOf([
      {
        'conditions': [
          {'condition': 'state', 'state': 'off'},
        ],
        'background_color': 'green',
      },
      {
        'conditions': [
          {'condition': 'state', 'state': 'on'},
        ],
        'background_color': 'amber',
      },
      {
        'conditions': [
          {'condition': 'state', 'state': 'unavailable'},
        ],
        'color': 'red',
        'background_color': '#7f1d1d',
      },
    ]);

    test('a condition that names no entity is about the card\'s own', () {
      expect(ruledColors(window, 'binary_sensor.window', i), (
        color: null,
        background: 'green',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      expect(ruledColors(window, 'binary_sensor.door', i), (
        color: null,
        background: 'amber',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      // An entity Home Assistant has not given meets none of them.
      expect(ruledColors(window, 'binary_sensor.gone', i), unruled);
      // Nor does a card with no entity of its own.
      expect(ruledColors(window, null, i), unruled);
      // Visibility conditions name theirs, and one that does not is met as
      // before.
      expect(
        visibilityMet([
          {'condition': 'state', 'state': 'on'},
        ], i),
        isTrue,
      );
    });

    test('each color comes from the first rule that is met and gives it', () {
      final rules = colorRulesOf([
        {
          'conditions': [
            {'condition': 'numeric_state', 'above': 30},
          ],
          'color': 'red',
          'background_color': 'red',
        },
        {
          'conditions': [
            {'condition': 'numeric_state', 'above': 25},
          ],
          'color': 'amber',
        },
        {
          // Another entity, named.
          'conditions': [
            {
              'condition': 'state',
              'entity': 'alarm_control_panel.home',
              'state': 'triggered',
            },
          ],
          'color': 'purple',
          'background_color': 'purple',
        },
        // No conditions: what is left when nothing before it gave one.
        {'color': 'blue', 'background_color': 'blue'},
      ]);
      // 26.5: the icon from the second rule, the background from the third,
      // as the second gives none.
      expect(ruledColors(rules, 'sensor.room', i), (
        color: 'amber',
        background: 'purple',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      // A state that is no number meets neither, and the alarm gives both.
      expect(ruledColors(rules, 'binary_sensor.window', i), (
        color: 'purple',
        background: 'purple',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      expect(ruledColors(rules.sublist(3), 'sensor.room', i), (
        color: 'blue',
        background: 'blue',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      expect(ruledColors(const [], 'sensor.room', i), unruled);
    });

    test('the icon comes from the first rule that is met and gives one', () {
      final rules = colorRulesOf([
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'amber',
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'icon': 'mdi:window-open',
          'color': 'red',
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'off'},
          ],
          'icon': ' mdi:window-closed ',
        },
        // An icon of no text gives none.
        {'icon': ' ', 'background_color': 'blue'},
        {'icon': 'mdi:help'},
      ]);
      // Open: the color of the first rule, the icon of the second, which
      // is the first to give one.
      expect(ruledColors(rules, 'binary_sensor.door', i), (
        color: 'amber',
        background: 'blue',
        icon: 'mdi:window-open',
        iconFlash: null,
        backgroundFlash: null,
      ));
      expect(ruledColors(rules, 'binary_sensor.window', i), (
        color: null,
        background: 'blue',
        icon: 'mdi:window-closed',
        iconFlash: null,
        backgroundFlash: null,
      ));
      // What is left when no rule before it gave an icon.
      expect(ruledColors(rules, 'binary_sensor.gone', i).icon, 'mdi:help');
      expect(ruledColors(rules.sublist(0, 1), 'binary_sensor.door', i), (
        color: 'amber',
        background: null,
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));

      // A card wears the icon in place of its own, and one of rows keeps
      // its own: the rules are for its rows.
      final tile = DashboardCard.fromJson({
        'type': 'tile',
        'entity': 'binary_sensor.door',
        'icon': 'mdi:door',
        'color_rules': rules,
      }, 'c');
      final worn = tile.withRuled(ruledColors(rules, tile.entity, i));
      expect(worn.icon, 'mdi:window-open');
      expect(worn.config['color'], 'amber');
      expect(tile.withRuled(unruled).icon, 'mdi:door');
      final glance = DashboardCard.fromJson({
        'type': 'glance',
        'icon': 'mdi:door',
        'entities': ['binary_sensor.door'],
        'color_rules': rules,
      }, 'g');
      expect(
        glance.withRuled(ruledColors(rules, 'binary_sensor.door', i)).icon,
        'mdi:door',
      );
    });

    test('the entities they read are subscribed and watched', () {
      final card = DashboardCard.fromJson({
        'type': 'tile',
        'entity': 'binary_sensor.window',
        'color_rules': [
          ...window,
          {
            'conditions': [
              {
                'condition': 'or',
                'conditions': [
                  {
                    'condition': 'state',
                    'entity': 'alarm_control_panel.home',
                    'state': 'triggered',
                  },
                  {'condition': 'numeric_state', 'above': 'sensor.room'},
                ],
              },
            ],
            'color': 'purple',
          },
        ],
      }, 'c');
      expect(card.colorRules, hasLength(4));
      expect(card.rulesColorRows, isFalse);
      expect(card.entityIds, {
        'binary_sensor.window',
        'alarm_control_panel.home',
        'sensor.room',
      });
      // What to watch names the card's own entity for the conditions that
      // name none.
      expect(
        conditionEntities(
          card.colorRules.last['conditions'],
          subject: 'binary_sensor.window',
        ),
        {'alarm_control_panel.home', 'binary_sensor.window', 'sensor.room'},
      );
      expect(conditionEntities(card.colorRules.last['conditions']), {
        'alarm_control_panel.home',
        'sensor.room',
      });
    });

    test('a card wears what its rules give and keeps the rest', () {
      final card = DashboardCard.fromJson({
        'type': 'tile',
        'entity': 'binary_sensor.window',
        'color': 'blue',
        'background_color': 'white',
        'color_rules': window,
      }, 'c');
      expect(card.ruled, isNull);
      expect(card.holdsColor, isFalse);
      final closed = card.withRuled(
        ruledColors(card.colorRules, card.entity, i),
      );
      expect(closed.id, 'c');
      expect(closed.config['background_color'], 'green');
      // No rule gave an icon color: the card's own, shown as before.
      expect(closed.config['color'], 'blue');
      expect(closed.holdsColor, isFalse);
      final gone = card.withRuled((
        color: 'red',
        background: '#7f1d1d',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      expect(gone.config['color'], 'red');
      expect(gone.holdsColor, isTrue);
      expect(gone.baseBackground, 'white');
      // A card of rows keeps its own colors: its rules are for its rows.
      final badges = DashboardCard.fromJson({
        'type': 'badges',
        'background_color': 'white',
        'entities': ['binary_sensor.window', 'binary_sensor.door'],
        'color_rules': window,
      }, 'b');
      expect(badges.rulesColorRows, isTrue);
      final worn = badges.withRuled((
        color: 'red',
        background: 'red',
        icon: null,
        iconFlash: null,
        backgroundFlash: null,
      ));
      expect(worn.config['background_color'], 'white');
      expect(worn.config.containsKey('color'), isFalse);
      expect(worn.holdsColor, isFalse);
      expect(worn.ruled, isNotNull);
    });

    test('a state condition added without a state starts at the one its '
        'entity has', () {
      expect(
        withStartStates(
          [
            {'condition': 'state'},
            {'condition': 'state', 'entity': 'binary_sensor.door'},
            {'condition': 'state', 'state_not': ''},
            {'condition': 'state', 'state': 'on'},
            {'condition': 'numeric_state'},
            {
              'condition': 'and',
              'conditions': [
                {'condition': 'state'},
              ],
            },
            {'condition': 'state', 'entity': 'binary_sensor.gone'},
          ],
          'binary_sensor.window',
          (id) => states[id],
        ),
        [
          {'condition': 'state', 'state': 'off'},
          {'condition': 'state', 'entity': 'binary_sensor.door', 'state': 'on'},
          {'condition': 'state', 'state_not': ''},
          {'condition': 'state', 'state': 'on'},
          {'condition': 'numeric_state'},
          {
            'condition': 'and',
            'conditions': [
              {'condition': 'state', 'state': 'off'},
            ],
          },
          {'condition': 'state', 'entity': 'binary_sensor.gone'},
        ],
      );
    });

    test('flash attaches per visual slot and clamps custom periods', () {
      // Presets and custom millisecond clamping.
      expect(flashPeriodMsOf(null), 1000);
      expect(flashPeriodMsOf('normal'), 1000);
      expect(flashPeriodMsOf('slow'), 2000);
      expect(flashPeriodMsOf('fast'), 500);
      expect(flashPeriodMsOf(750), 750);
      expect(flashPeriodMsOf(120), 400);
      expect(flashPeriodMsOf(25000), 10000);

      // Background rule flashes background only, even when it also sets an
      // alert icon.
      final bgRule = colorRulesOf([
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'icon': 'mdi:alert',
          'background_color': 'red',
          'flash': 'pulse',
          'flash_speed': 'slow',
        },
      ]);
      expect(ruledColors(bgRule, 'binary_sensor.door', i), (
        color: null,
        background: 'red',
        icon: 'mdi:alert',
        iconFlash: null,
        backgroundFlash: (style: FlashStyle.pulse, periodMs: 2000),
      ));

      // Two-rule composition: blinking white icon over a steady red card, and
      // a steady rule earlier never picks up a later rule's flash.
      final composed = colorRulesOf([
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'white',
          'flash': 'blink',
          'flash_speed': 'fast',
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'color': 'amber',
          'background_color': 'red',
        },
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'background_color': 'orange',
          'flash': 'pulse',
        },
      ]);
      expect(ruledColors(composed, 'binary_sensor.door', i), (
        color: 'white',
        background: 'red',
        icon: null,
        iconFlash: (style: FlashStyle.blink, periodMs: 500),
        backgroundFlash: null,
      ));

      // Bare flash rule (no override color or icon) flashes the icon when the
      // card draws one and the background otherwise.
      final bare = colorRulesOf([
        {
          'conditions': [
            {'condition': 'state', 'state': 'on'},
          ],
          'flash': 'blink',
          'flash_speed': 750,
        },
      ]);
      expect(
        ruledColors(bare, 'binary_sensor.door', i, hasIcon: true).iconFlash,
        (style: FlashStyle.blink, periodMs: 750),
      );
      expect(
        ruledColors(
          bare,
          'binary_sensor.door',
          i,
          hasIcon: true,
        ).backgroundFlash,
        isNull,
      );
      expect(
        ruledColors(
          bare,
          'binary_sensor.door',
          i,
          hasIcon: false,
        ).backgroundFlash,
        (style: FlashStyle.blink, periodMs: 750),
      );
    });
  });
}
