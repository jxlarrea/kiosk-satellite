import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/core/event_bus.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart' as defs;
import 'package:kiosk_satellite/managers/settings/settings_manager.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_skins.dart';
import 'package:kiosk_satellite/ui/native_dashboard/dashboard_theme.dart';
import 'package:kiosk_satellite/ui/native_dashboard/skin_material.dart';
import 'package:shared_preferences/shared_preferences.dart';

DashboardSkin neon() => parseSkin(
  'Neon',
  {
    'font': 'Display',
    'radius': 22,
    'colors': {'card': '#101820', 'text': '#e8f7ff', 'primary': '#22d3ee'},
    'controls': {'roundness': .5, 'rim': 'rgba(34, 211, 238, .6)'},
    'material': {
      'shape': {'squircle': true},
      'fill': {
        'gradient': {
          'type': 'linear',
          'begin': 'top-left',
          'end': 'bottom-right',
          'colors': ['#1b2a3a', '#0d141c'],
        },
      },
      'border': {
        'width': 1.5,
        'gradient': {
          'colors': ['#22d3ee', '#a855f7'],
        },
      },
      'shadows': [
        {
          'color': '#22d3ee55',
          'blur': 18,
          'offset': [0, 0],
        },
        {'color': '#00000080', 'blur': 6, 'inset': true},
      ],
      'on': {
        'fill': '#0e3a46',
        'shadows': [
          {'color': '#22d3eeaa', 'blur': 24},
        ],
      },
      'pressed': {'opacity': .85},
      'unavailable': {'opacity': .5},
    },
    'background': {
      'gradient': {
        'colors': ['#05070d', '#0b1a2a'],
      },
      'glows': [
        {'at': 'top-right', 'radius': .5, 'color': '#a855f744'},
      ],
    },
    'light': {
      'textOnDark': true,
      'colors': {'muted': '#9fb4c8'},
    },
  },
  image: (name) => 'neon/$name',
  font: (name) => name == 'Display' ? 'skin-neon-Display' : null,
);

void main() {
  test('skin colors read as CSS writes them', () {
    expect(parseSkinColor('#22d3ee'), const Color(0xFF22D3EE));
    expect(parseSkinColor('#22d3ee80'), const Color(0x8022D3EE));
    expect(parseSkinColor('#fff'), const Color(0xFFFFFFFF));
    expect(parseSkinColor('rgba(34, 211, 238, .5)'), const Color(0x8022D3EE));
    expect(parseSkinColor('rgb(0,0,0)'), const Color(0xFF000000));
    expect(parseSkinColor('blue'), isNull);
    expect(parseSkinColor(12), isNull);
  });

  test('a skin file reads into a light and a dark look', () {
    final skin = neon();
    // The file's colors in both modes, with the light look's own over them.
    expect(skin.dark.colors['card'], const Color(0xFF101820));
    expect(skin.light.colors['card'], const Color(0xFF101820));
    expect(skin.light.colors['muted'], const Color(0xFF9FB4C8));
    expect(skin.dark.colors['muted'], isNull);
    expect(skin.light.dark, isTrue);
    expect(skin.dark.dark, isTrue);
    expect(skin.dark.fontFamily, 'skin-neon-Display');
    expect(skin.dark.radius, 22);
    final m = skin.dark.material!;
    expect(m.squircle, isTrue);
    expect(m.fill!.gradient, isA<LinearGradient>());
    expect(m.border!.width, 1.5);
    expect(m.shadows.where((s) => s.inset), hasLength(1));
    // On swaps its own layers in, and keeps the rest.
    final on = m.forState(on: true);
    expect(on.fill!.color, const Color(0xFF0E3A46));
    expect(on.shadows.single.blur, 24);
    expect(on.border, same(m.border));
    expect(m.forState(unavailable: true).opacity, .5);
    expect(m.reactsToPress, isTrue);
    expect(skin.dark.background!.glows, hasLength(1));
  });

  test('a plugin skin value names the plugin and the skin', () {
    expect(defs.isPluginDashboardSkin('plugin:neon-skins/neon'), isTrue);
    expect(defs.isPluginDashboardSkin('plugin:neon-skins'), isFalse);
    expect(defs.isPluginDashboardSkin('glass'), isFalse);
    expect(defs.isPluginDashboardSkin('plugin:Neon/x'), isFalse);
  });

  testWidgets('a dashboard wears a plugin skin, and the Default without it', (
    tester,
  ) async {
    dashboardSkins.replaceAll({'plugin:neon-skins/neon': neon()});
    addTearDown(() => dashboardSkins.replaceAll(const {}));
    late DashboardTheme skinned, missing, base;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.light),
        home: Builder(
          builder: (context) {
            skinned = DashboardTheme.of(context, id: 'plugin:neon-skins/neon');
            missing = DashboardTheme.of(context, id: 'plugin:gone/skin');
            base = DashboardTheme.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(skinned.card, const Color(0xFF101820));
    expect(skinned.primary, const Color(0xFF22D3EE));
    // What the skin leaves out is the Default's.
    expect(skinned.background, base.background);
    expect(skinned.dark, isTrue);
    expect(skinned.fontFamily, 'skin-neon-Display');
    expect(skinned.cardRadius, 22);
    expect(skinned.controls.roundness, .5);
    expect(skinned.controls.rim, const Color(0x9922D3EE));
    expect(skinned.skin?.material, isNotNull);
    // A card's own color becomes the material's fill.
    expect(
      skinned.onCard(const Color(0xFFFF0000)).ownFill,
      const Color(0xFFFF0000),
    );
    expect(missing.card, base.card);
    expect(missing.skin, isNull);
  });

  testWidgets('a skinned card follows its presses', (tester) async {
    final m = neon().dark.material!;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            height: 80,
            child: SkinCardShell(
              material: m,
              radius: 18,
              child: const Text('Card'),
            ),
          ),
        ),
      ),
    );
    double opacity() => tester.widgetList<Opacity>(find.byType(Opacity)).isEmpty
        ? 1
        : tester.widget<Opacity>(find.byType(Opacity)).opacity;
    expect(opacity(), 1);
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Card')),
    );
    await tester.pump();
    expect(opacity(), .85);
    await gesture.up();
    await tester.pump();
    expect(opacity(), 1);
    expect(tester.takeException(), isNull);
  });

  test('the Skin setting offers the skins plugins bring', () async {
    SharedPreferences.setMockInitialValues({});
    final log = Logger();
    final settings = SettingsManager(EventBus(), CommandRegistry(log), log);
    await settings.init();
    settings.pluginDashboardSkins = () => {'plugin:neon-skins/neon': 'Neon'};
    final def = defs.nativeDashboardsTheme;
    expect(settings.optionsFor(def), contains('plugin:neon-skins/neon'));
    expect(settings.optionLabel(def, 'plugin:neon-skins/neon'), 'Neon');
    await settings.setFromJson(def.key, 'plugin:neon-skins/neon');
    expect(settings.get(def), 'plugin:neon-skins/neon');
    // Kept while its plugin is gone, named as missing.
    settings.pluginDashboardSkins = () => const {};
    expect(settings.optionsFor(def), contains('plugin:neon-skins/neon'));
    expect(
      settings.optionLabel(def, 'plugin:neon-skins/neon'),
      'Unavailable plugin skin',
    );
  });
}
