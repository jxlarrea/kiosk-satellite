import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/app_container.dart';
import 'package:kiosk_satellite/core/command_registry.dart';
import 'package:kiosk_satellite/managers/voice/custom_wake_models.dart';
import 'package:kiosk_satellite/managers/voice/wake_catalog.dart';
import 'package:kiosk_satellite/managers/wake_word/engine.dart';
import 'package:kiosk_satellite/ui/custom_wake_models.dart';
import 'package:kiosk_satellite/ui/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<Directory> createScratchDir(String prefix) async {
    final scratchRoot = Directory(
      '/mnt/dev/scratchpad-gemini/kiosk-satellite',
    );
    if (!await scratchRoot.exists()) {
      await scratchRoot.create(recursive: true);
    }
    final dir = await scratchRoot.createTemp(prefix);
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    return dir;
  }

  test(
    'CustomWakeModels validates, offers, syncs and deletes .kswake models',
    () async {
      final tmpDir = await createScratchDir('custom_kswake_store_test_');
      final customRoot = Directory('${tmpDir.path}/custom_wake_words');
      var changes = 0;
      final logs = <String>[];
      final store = CustomWakeModels(
        rootDir: customRoot,
        onChanged: () => changes++,
        log: logs.add,
        modelReader: (url) async {
          final name = Uri.parse(url).pathSegments.last;
          return File('assets/wake_words/ks_wake/$name').readAsBytes();
        },
      );
      addTearDown(store.dispose);
      await store.init();
      expect(store.models, isEmpty);

      // Unsupported extension is refused before staging.
      await expectLater(
        store.stage('notes.txt', Stream.value(const [1, 2, 3]), 3),
        throwsA(
          isA<WakeModelError>().having(
            (e) => e.code,
            'code',
            'voiceModelBadExtension',
          ),
        ),
      );

      // Valid encrypted KSWW0002 keyword pack with version suffix derives clean phrase.
      final validKeywordBytes = await File(
        'assets/wake_words/ks_wake/hey_luna.kswake',
      ).readAsBytes();
      await store.stage(
        'hey_friday_v3_q8.kswake',
        Stream.value(validKeywordBytes),
        validKeywordBytes.length,
      );
      final commit1 = await store.commit();
      expect(commit1['rejected'], isEmpty);
      expect(commit1['added'], [
        {'engine': 'ks_wake', 'id': 'hey_friday_v3_q8'},
      ]);
      expect(changes, 1);
      expect(store.models.length, 1);
      expect(store.models.single.engine, WakeWordEngineType.ksWake);
      expect(store.models.single.id, 'hey_friday_v3_q8');
      expect(store.models.single.phrase, 'Hey Friday');

      final offered = offeredWakeWords(
        WakeWordEngineType.ksWake,
        custom: store.models,
      );
      expect(offered.last.id, 'hey_friday_v3_q8');
      expect(offered.last.phrase, 'Hey Friday');
      expect(offered.last.manifestUrl, startsWith('file://'));

      // Shared backbone pack (modelKind == 1) must be rejected as not a wake word model.
      final backboneBytes = await File(
        'assets/wake_words/ks_wake/ks_wake_backbone_v3_q8.kswake',
      ).readAsBytes();
      await store.stage(
        'backbone_upload.kswake',
        Stream.value(backboneBytes),
        backboneBytes.length,
      );
      final commitBackbone = await store.commit();
      expect(commitBackbone['added'], isEmpty);
      expect(commitBackbone['rejected'], [
        {
          'file': 'backbone_upload.kswake',
          'reason': 'Not a KS-Wake wake word model.',
          'code': 'voiceModelNotKsWake',
        },
      ]);
      expect(store.models.map((m) => m.id).toList(), ['hey_friday_v3_q8']);

      // Tampered KSWW0002 payload fails inner CRC32 verification and is rejected.
      final tampered = Uint8List.fromList(validKeywordBytes);
      tampered[40] ^= 0xFF;
      await store.stage(
        'corrupt_pack.kswake',
        Stream.value(tampered),
        tampered.length,
      );
      final commitTampered = await store.commit();
      expect(commitTampered['added'], isEmpty);
      expect(
        (commitTampered['rejected'] as List).single['code'],
        'voiceModelNotKsWake',
      );

      // Overriding a bundled model id replaces its manifestUrl in offeredWakeWords.
      await store.stage(
        'ok_nabu.kswake',
        Stream.value(validKeywordBytes),
        validKeywordBytes.length,
      );
      final commitOverride = await store.commit();
      expect(commitOverride['added'], [
        {'engine': 'ks_wake', 'id': 'ok_nabu'},
      ]);
      final offeredWithOverride = offeredWakeWords(
        WakeWordEngineType.ksWake,
        custom: store.models,
      );
      final okNabuOffered = offeredWithOverride.singleWhere(
        (w) => w.id == 'ok_nabu',
      );
      expect(okNabuOffered.manifestUrl, startsWith('file://'));

      // Simulate an engine-materialized cache copy in ks_wake_models/ and verify
      // delete() removes both the custom file and its materialized cache file.
      final cacheDir = Directory('${tmpDir.path}/ks_wake_models');
      await cacheDir.create(recursive: true);
      final cachedCopy = File('${cacheDir.path}/hey_friday_v3_q8.kswake');
      await cachedCopy.writeAsBytes(validKeywordBytes);
      expect(await cachedCopy.exists(), isTrue);

      final manifestBefore = await store.manifest();
      expect(
        manifestBefore.keys,
        containsAll([
          'ks_wake/hey_friday_v3_q8.kswake',
          'ks_wake/ok_nabu.kswake',
        ]),
      );

      expect(await store.delete('ks_wake', 'hey_friday_v3_q8'), isTrue);
      expect(await store.delete('ks_wake', 'hey_friday_v3_q8'), isFalse);
      expect(await cachedCopy.exists(), isFalse);
      expect(store.models.map((m) => m.id).toList(), ['ok_nabu']);

      // Deleting the override restores the bundled asset URL in offeredWakeWords.
      expect(await store.delete('ks_wake', 'ok_nabu'), isTrue);
      expect(store.models, isEmpty);
      expect(
        offeredWakeWords(
          WakeWordEngineType.ksWake,
          custom: store.models,
        ).singleWhere((w) => w.id == 'ok_nabu').manifestUrl,
        'asset:///assets/wake_words/ks_wake/ok_nabu.kswake',
      );

      // Fleet follower receive/file/remove round-trip works for ks_wake.
      await store.receive(
        'ks_wake/hey_friday.kswake',
        Stream.value(validKeywordBytes),
        validKeywordBytes.length,
      );
      final received = await store.file('ks_wake/hey_friday.kswake');
      expect(received, isNotNull);
      expect(await received!.length(), validKeywordBytes.length);
      await store.remove('ks_wake/hey_friday.kswake');
      expect(await store.file('ks_wake/hey_friday.kswake'), isNull);
    },
  );

  for (final (screenName, size) in [
    ('tablet (1200x800)', const Size(1200, 800)),
    ('Echo Show 5 (787x393)', const Size(787, 393)),
  ]) {
    testWidgets(
      'CustomWakeModelsGroup displays KS-Wake models and deletes them from UI on $screenName',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});

        final c = AppContainer();
        await c.settings.init();
        addTearDown(c.settings.dispose);

        final listedModels = <Map<String, Object?>>[
          {
            'engine': 'ks_wake',
            'id': 'hey_friday_v3_q8',
            'wakeWord': 'Hey Friday',
            'files': [
              {'name': 'hey_friday_v3_q8.kswake', 'size': 158400},
            ],
          },
        ];
        final deletedCalls = <Map<String, Object?>>[];

        c.commands
          ..register(
            Command(
              name: 'customWakeModels',
              description: 'test list',
              quiet: true,
              handler: (_) async => CommandResult.ok({
                'models': List<Map<String, Object?>>.from(listedModels),
                'engine': 'ks_wake',
                'managed': false,
              }),
            ),
          )
          ..register(
            Command(
              name: 'deleteCustomWakeModel',
              description: 'test delete',
              handler: (p) async {
                deletedCalls.add(p);
                listedModels.removeWhere(
                  (m) => m['engine'] == p['engine'] && m['id'] == p['id'],
                );
                return const CommandResult.ok();
              },
            ),
          );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(
              body: SingleChildScrollView(
                child: CustomWakeModelsGroup(container: c),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hey Friday'), findsOneWidget);
        expect(find.text('KS-Wake\nhey_friday_v3_q8.kswake'), findsOneWidget);

        final deleteBtn = find.byIcon(Icons.delete_outline);
        expect(deleteBtn, findsOneWidget);
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        expect(find.text('Delete this model?'), findsOneWidget);
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(deletedCalls, [
          {'engine': 'ks_wake', 'id': 'hey_friday_v3_q8'},
        ]);
        expect(find.text('Hey Friday'), findsNothing);
        expect(find.text('No custom models yet.'), findsOneWidget);
      },
    );
  }
}
