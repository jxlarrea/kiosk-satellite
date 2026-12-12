import 'dart:convert';

import 'package:flutter/foundation.dart';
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
import 'package:kiosk_satellite/ui/native_dashboard/skins_worn.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A PNG of one pixel.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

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

  test('each plugin skin worn gets room for its baked shadows', () {
    // Two dashboards in two skins must not push each other's shadows out
    // of one budget and bake them again each time one shows (#1883).
    final worn = SkinsWorn();
    addTearDown(() => SkinMaterialPainter.skins = 1);
    worn.wear('wood');
    expect(SkinMaterialPainter.skins, 1);
    worn.wear('plugin:neon-skins/neon');
    expect(SkinMaterialPainter.skins, 1);
    // The same skin on a second screen is still one skin.
    worn.wear('plugin:neon-skins/neon');
    expect(SkinMaterialPainter.skins, 1);
    worn.wear('plugin:neon-skins/dusk');
    expect(SkinMaterialPainter.skins, 2);
    worn
      ..wear('plugin:a/a')
      ..wear('plugin:b/b');
    expect(SkinMaterialPainter.skins, maxSkinsBudgeted);
    worn
      ..shed('plugin:a/a')
      ..shed('plugin:b/b')
      ..shed('plugin:neon-skins/dusk');
    expect(SkinMaterialPainter.skins, 1);
    worn.shed('plugin:neon-skins/neon');
    expect(worn.ids, {'wood', 'plugin:neon-skins/neon'});
    worn
      ..shed('plugin:neon-skins/neon')
      ..shed('wood');
    expect(worn.ids, isEmpty);
    expect(SkinMaterialPainter.skins, 1);
  });

  testWidgets('a skin no longer worn lets go of its baked shadows alone', (
    tester,
  ) async {
    addTearDown(SkinMaterialPainter.forgetBakes);
    final material = neon().light.material!;
    Widget card(String skin) => SizedBox(
      width: 200,
      height: 120,
      child: SkinCardShell(
        skin: skin,
        material: material,
        radius: 16,
        child: const SizedBox.expand(),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [card('plugin:neon-skins/neon'), card('plugin:b/b')],
        ),
      ),
    );
    expect(SkinMaterialPainter.bakedSkins, {
      'plugin:neon-skins/neon',
      'plugin:b/b',
    });
    SkinMaterialPainter.forgetBakesExcept({'plugin:b/b', 'wood'});
    expect(SkinMaterialPainter.bakedSkins, {'plugin:b/b'});
    SkinMaterialPainter.forgetBakesExcept(const {});
    expect(SkinMaterialPainter.bakedSkins, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a skin no longer worn lets go of its decoded images alone', (
    tester,
  ) async {
    // Two skins of one plugin with an image each, one they share and a
    // plugin card's image, which every skin draws.
    final files = <String, List<int>>{
      'neon.json': utf8.encode(
        jsonEncode({
          'background': {'image': 'neon.png'},
          'material': {
            'fill': {'image': 'shared.png'},
          },
        }),
      ),
      'dusk.json': utf8.encode(
        jsonEncode({
          'background': {'image': 'dusk.png'},
          'material': {
            'fill': {'image': 'shared.png'},
          },
        }),
      ),
      'card.json': utf8.encode(
        jsonEncode({'type': 'image', 'src': 'asset:card.png'}),
      ),
      for (final name in ['neon.png', 'dusk.png', 'shared.png', 'card.png'])
        name: _png,
    };
    await tester.runAsync(
      () => loadPluginSkins(
        [
          {
            'id': 'two-skins',
            'sha256': 'abc',
            'dashboard': {
              'cards': [
                {'key': 'badge', 'name': 'Badge', 'template': 'card.json'},
              ],
              'skins': [
                {'key': 'neon', 'name': 'Neon', 'skin': 'neon.json'},
                {'key': 'dusk', 'name': 'Dusk', 'skin': 'dusk.json'},
              ],
            },
          },
        ],
        (plugin, name) async => switch (files[name]) {
          final List<int> bytes => Uint8List.fromList(bytes),
          _ => null,
        },
      ),
    );
    addTearDown(() async {
      forgetSkinImages();
      await loadPluginSkins(const [], (_, _) async => null);
    });
    expect(dashboardSkins.names.keys, {
      'plugin:two-skins/neon',
      'plugin:two-skins/dusk',
    });
    String key(String name) => 'two-skins/$name@abc';
    final all = {
      for (final name in ['neon.png', 'dusk.png', 'shared.png', 'card.png'])
        key(name),
    };
    // Each decodes the first time it is drawn.
    Future<void> decodeAll() => tester.runAsync(() async {
      for (var i = 0; i < 50 && !setEquals(decodedSkinImages, all); i++) {
        all.forEach(skinImage);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await decodeAll();
    expect(decodedSkinImages, all);
    // Dusk is worn no more: its own image goes, and the one it shares
    // with Neon and the card's stay.
    forgetSkinImagesExcept({'plugin:two-skins/neon', 'wood'});
    expect(decodedSkinImages, {
      key('neon.png'),
      key('shared.png'),
      key('card.png'),
    });
    // No skin worn: only what plugin cards show is kept.
    forgetSkinImagesExcept(const {});
    expect(decodedSkinImages, {key('card.png')});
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
