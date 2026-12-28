import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The Immich screensaver's Shared albums picker on the device (issue #2183):
/// shown only when Media source is All media, offers All shared albums plus
/// only the albums marked shared and fits short panels like Echo Show 5.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppContainer container;
  late List<Map<String, Object?>> serverAlbums;

  Future<void> boot({
    String album = '[]',
    String sharedAlbums = '[]',
  }) async {
    SharedPreferences.setMockInitialValues({
      'ks.ha.url': 'http://ha.local:8123',
      'ks.ha.token': 'token',
      'ks.screensaver.mode': 'immich',
      'ks.screensaver.immich_url': 'http://immich.local:2283',
      'ks.screensaver.immich_api_key': 'key',
      'ks.screensaver.immich_validated': true,
      'ks.screensaver.immich_album': album,
      'ks.screensaver.immich_shared_albums': sharedAlbums,
    });
    container = AppContainer();
    await container.settings.init();
    container.homeAssistant.connectionOk.value = true;
    serverAlbums = [
      {'id': 'own-1', 'name': 'Personal', 'count': 40},
      {'id': 'sh-1', 'name': 'Family', 'count': 12, 'shared': true},
      {'id': 'sh-2', 'name': 'Vacation', 'count': 25, 'shared': true},
    ];
    container.commands.register(
      Command(
        name: 'immichAlbums',
        description: 'Fake Immich albums for UI test',
        handler: (_) async => CommandResult.ok(serverAlbums),
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> openImmich(
    WidgetTester tester, {
    Size size = const Size(600, 4000),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await settle(tester);
    final railScroll = find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Screensaver'),
      120,
      scrollable: railScroll,
    );
    await settle(tester);
    await tester.tap(find.text('Screensaver').first);
    await settle(tester);
    final pageScroll = find.descendant(
      of: find.byType(ListView).last,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Immich Media screensaver'),
      120,
      scrollable: pageScroll,
    );
    await settle(tester);
    await tester.tap(find.text('Immich Media screensaver'));
    await settle(tester);
  }

  testWidgets('Shared albums shows under All media and hides when an album '
      'is picked', (tester) async {
    await boot();
    await openImmich(tester);

    expect(find.text(screensaverImmichSharedAlbums.title), findsOneWidget);
    expect(find.text('No shared albums.'), findsOneWidget);

    await container.settings.set(
      screensaverImmichAlbum,
      jsonEncode([
        {'id': 'own-1', 'name': 'Personal'},
      ]),
    );
    await settle(tester);
    expect(find.text(screensaverImmichSharedAlbums.title), findsNothing);
  });

  testWidgets('picker lists only shared albums and saves individual picks '
      'or All shared albums', (tester) async {
    await boot();
    await openImmich(tester);

    await tester.tap(find.text(screensaverImmichSharedAlbums.title));
    await settle(tester);

    expect(find.text('All shared albums'), findsOneWidget);
    expect(find.text('Family'), findsOneWidget);
    expect(find.text('Vacation'), findsOneWidget);
    expect(find.text('Personal'), findsNothing);

    await tester.tap(find.text('Family'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(
      jsonDecode(container.settings.get(screensaverImmichSharedAlbums)),
      [
        {'id': 'sh-1', 'name': 'Family'},
      ],
    );
    expect(find.text('Family'), findsOneWidget);

    await tester.tap(find.text(screensaverImmichSharedAlbums.title));
    await settle(tester);
    await tester.tap(find.widgetWithText(SwitchListTile, 'All shared albums'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(
      container.settings.get(screensaverImmichSharedAlbums),
      immichSharedAlbumsAll,
    );
    expect(find.text('All shared albums.'), findsOneWidget);
  });

  testWidgets('picker works with no shared albums yet and fits an Echo Show '
      '5 landscape screen (787x393)', (tester) async {
    await boot();
    serverAlbums = [
      {'id': 'own-1', 'name': 'Personal', 'count': 40},
    ];
    await openImmich(tester, size: const Size(787, 393));

    await tester.scrollUntilVisible(
      find.text(screensaverImmichSharedAlbums.title),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await settle(tester);
    await tester.tap(find.text(screensaverImmichSharedAlbums.title));
    await settle(tester);

    expect(find.text('No shared albums yet.'), findsOneWidget);
    await tester.tap(find.widgetWithText(SwitchListTile, 'All shared albums'));
    await settle(tester);
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(
      container.settings.get(screensaverImmichSharedAlbums),
      immichSharedAlbumsAll,
    );
  });

  testWidgets('picker scrolls cleanly with many shared albums on Echo Show '
      '5 (787x393) and narrow portrait phone (360x640)', (tester) async {
    for (final size in [const Size(787, 393), const Size(360, 640)]) {
      await boot();
      serverAlbums = [
        for (var i = 1; i <= 10; i++)
          {'id': 'sh-$i', 'name': 'Shared Album $i', 'count': i, 'shared': true},
      ];
      await openImmich(tester, size: size);
      await tester.scrollUntilVisible(
        find.text(screensaverImmichSharedAlbums.title),
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await settle(tester);
      await tester.tap(find.text(screensaverImmichSharedAlbums.title));
      await settle(tester);

      expect(find.text('All shared albums'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      expect(
        tester.getRect(find.text('Save')).bottom,
        lessThanOrEqualTo(size.height),
      );
      await tester.tap(find.text('Cancel'));
      await settle(tester);
    }
  });
}
