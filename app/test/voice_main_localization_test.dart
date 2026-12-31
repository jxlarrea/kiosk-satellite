import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/app_locales.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings.dart';
import 'package:kiosk_satellite/l10n/generated/ui_strings_en.dart';
import 'package:kiosk_satellite/managers/settings/definitions.dart';
import 'package:kiosk_satellite/ui/settings_screen.dart';
import 'package:kiosk_satellite/ui/settings_search.dart';
import 'package:kiosk_satellite/ui/voice_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Spanish extends UiStringsEn {
  @override
  String get voiceMicMissing =>
      'Sin este permiso no se escucha la palabra de activación.';
}

class _Delegate extends LocalizationsDelegate<UiStrings> {
  const _Delegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<UiStrings> load(Locale locale) => SynchronousFuture(
    locale.languageCode == 'es' ? _Spanish() : UiStringsEn(),
  );
  @override
  bool shouldReload(_Delegate old) => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppContainer c;
  late ValueNotifier<Locale> language;
  setUp(() async {
    SharedPreferences.setMockInitialValues({'ks.wake_word.background': true});
    c = AppContainer();
    await c.settings.init();
    language = ValueNotifier(const Locale('es'));
  });
  tearDown(() async {
    language.dispose();
    await c.settings.dispose();
    await c.bus.dispose();
    await c.log.dispose();
  });
  Widget app(Widget child) => ValueListenableBuilder<Locale>(
    valueListenable: language,
    builder: (_, locale, _) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('es')],
      localizationsDelegates: const [_Delegate(), ...appLocalizationsDelegates],
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  testWidgets('return setting uses the shipped English and Spanish catalogs', (
    tester,
  ) async {
    for (final language in ['en', 'es']) {
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: UiStrings.supportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Scaffold(
            body: SettingTile(
              container: c,
              def: wakeWordReturnToBackground,
              onChanged: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          language == 'en'
              ? 'Return to the previous app'
              : 'Volver a la aplicación anterior',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          language == 'en'
              ? 'Return to the previous app or home screen after a voice interaction brings Kiosk Satellite forward and finishes.'
              : 'Vuelve a la aplicación anterior o a la pantalla de inicio cuando termine la interacción de voz que trajo Kiosk Satellite al primer plano.',
        ),
        findsOneWidget,
      );
    }
  });

  test(
    'translated search retains English aliases and Voice Satellite destinations',
    () {
      final entries = buildSettingsSearchIndex(
        [('Voice Satellite', 'Voice Satellite', 'Wake word')],
        voiceTextFor: (text) => text == 'Finished speaking detection'
            ? 'Detección del fin del habla'
            : text,
      );
      for (final query in [
        'Detección del fin del habla',
        'Finished speaking detection',
      ]) {
        final match = searchSettings(query, entries, ['Voice Satellite']).first;
        expect(match.title, 'Detección del fin del habla');
        expect(match.category, 'Voice Satellite');
        expect(match.subpage, 'Assistant');
        expect(match.anchorId, 'x:vs_pipelines');
      }
    },
  );
  testWidgets('the Stop word row shows the word of the picked engine', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: UiStrings.supportedLocales,
        localizationsDelegates: appLocalizationsDelegates,
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (_, setState) => Column(
                children: [
                  VoiceHaSelects(container: c, rows: voiceWakeWordRows),
                  TextButton(
                    onPressed: () => setState(() {}),
                    child: const Text('redraw'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stop word'), findsOneWidget);
    expect(find.text('Ok Stop'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Stop word')).dy,
      greaterThan(tester.getTopLeft(find.text('Wake word 2')).dy),
    );
    await c.settings.set(voiceWakeWordEngine, 'microwakeword');
    await tester.tap(find.text('redraw'));
    await tester.pumpAndSettle();
    expect(find.text('Ok Stop'), findsNothing);
    expect(find.text('Stop'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('permission guidance follows language at narrow width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(SystemPermissionsTile(container: c)));
    await tester.pumpAndSettle();
    expect(
      find.text('Sin este permiso no se escucha la palabra de activación.'),
      findsOneWidget,
    );
    language.value = const Locale('en');
    await tester.pumpAndSettle();
    expect(
      find.text('Without this nothing is listening for the wake word.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
