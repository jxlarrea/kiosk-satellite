import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/managers/music_library/library_model.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Show lists and folders (issue #1766): a dialog of each source's lists
/// and Browse root, unticking one hides it from the library.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('unticking a list and a folder hides them', (tester) async {
    SharedPreferences.setMockInitialValues({
      'ks.sendspin.ma_url': 'ma.local:8095',
      'ks.sendspin.ma_token': 'token',
      'ks.library.hidden': '{"sonos": ["category:favorites"]}',
    });
    final container = AppContainer();
    await container.settings.init();
    container.musicLibrary.sourceFactory = (_) => _Source();
    tester.view.physicalSize = const Size(500, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SettingsScreen(container: container)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Media Player').first);
    await _settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Music Library').first);
    await _settle(tester);

    final row = find.text(libraryHidden.title);
    expect(row, findsOneWidget);
    // The value counts what is hidden, here another source's list.
    expect(find.text('Hidden: 1'), findsOneWidget);
    await tester.tap(find.text('Hidden: 1'));
    await _settle(tester);

    expect(find.text('Music Assistant'), findsWidgets);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Tracks'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Spotify Connect'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await _settle(tester);

    expect(
      container.settings.get(libraryHidden),
      '{"ma":["category:tracks","spotify_connect://"],'
      '"sonos":["category:favorites"]}',
    );
    expect(find.text('Hidden: 3'), findsOneWidget);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
}

class _Source extends LibrarySource {
  @override
  String get key => 'ma';

  @override
  bool get hasBrowse => true;

  @override
  List<LibraryCategory> get categories => const [
    LibraryCategory('albums', LibraryKind.album),
    LibraryCategory('tracks', LibraryKind.track),
  ];

  @override
  Future<LibraryPage> browseFolder(LibraryItem? folder) async =>
      const LibraryPage(
        items: [
          LibraryItem(
            id: 'spotify://',
            kind: LibraryKind.folder,
            title: 'Spotify',
          ),
          LibraryItem(
            id: 'spotify_connect://',
            kind: LibraryKind.folder,
            title: 'Spotify Connect',
          ),
        ],
      );

  @override
  Future<LibraryDetail> open(LibraryItem item) async =>
      LibraryDetail(item: item);

  @override
  Future<String?> play(
    LibraryItem item,
    PlayMode mode, {
    required String pick,
    LibraryItem? within,
  }) async => null;
}
