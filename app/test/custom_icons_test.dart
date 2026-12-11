import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/core/logging.dart';
import 'package:kiosk_satellite/managers/home_assistant/custom_icons.dart';
import 'package:kiosk_satellite/ui/mdi_icon.dart';

/// Home Assistant as the icon sets see it: the dashboard resources it
/// lists and the files it serves.
class _Ha {
  /// A file's address to its text.
  final files = <String, String>{};

  /// The scripts among the dashboard resources.
  final scripts = <String>[];

  /// Files that answer with a server error.
  final failing = <String>{};
  bool down = false;
  int listed = 0;

  /// The files whose start was read, and the ones read whole.
  final heads = <String>[];
  final whole = <String>[];

  Future<Object?> resources() async {
    listed++;
    if (down) throw const SocketException('no route to host');
    return [
      for (final url in scripts) {'type': 'module', 'url': url},
      {'type': 'css', 'url': '/local/clear.css'},
      {'type': 'module', 'url': 'https://cdn.example/icons-elsewhere.js'},
    ];
  }

  Future<({int status, String text})> fetch(String url, {int? first}) async {
    if (down) throw const SocketException('no route to host');
    (first == null ? whole : heads).add(url);
    if (failing.contains(url)) return (status: 500, text: '');
    final text = files[url];
    if (text == null) return (status: 404, text: '');
    return first == null || text.length <= first
        ? (status: 200, text: text)
        : (status: 206, text: text.substring(0, first));
  }

  void script(String url, String text) {
    scripts.add(url);
    files[url] = text;
  }

  /// Adds a set as the builder of Custom brand icons writes it (its
  /// custom-icons-builder.cjs): the entry script at [url], and beside it
  /// one file for each of [chunks], icon name to `[x, y, w, h, path]`.
  void pack(String url, String prefix, List<Map<String, List<Object>>> chunks) {
    // Non-ASCII is escaped there, so the files read the same in any
    // charset.
    String ascii(Object value) => jsonEncode(value).replaceAllMapped(
      RegExp(r'[\u0080-￿]'),
      (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}',
    );
    final version = RegExp(r'v=(\w+)').firstMatch(url)?.group(1) ?? '0';
    final names = [
      for (var i = 0; i < chunks.length; i++) 'cbi-$i.js?v=$version$i',
    ];
    final manifest = {
      for (var i = 0; i < chunks.length; i++)
        for (final name in chunks[i].keys) name: i,
    };
    script(
      url,
      [
        'var CHUNKS = ${jsonEncode(names)};',
        '',
        '// Classic scripts expose their URL here, and chunks sit beside it.',
        'var BASE = (typeof document !== "undefined" && document.currentScript)',
        '  ? new URL("./", document.currentScript.src).href',
        '  : "./";',
        '',
        'var MANIFEST = ${ascii(manifest)};',
        '',
        'var chunkPromises = new Map();',
        '',
        'async function getIcon(name) {',
        '  var icons = await loadChunk(MANIFEST[name]);',
        '  var svgDef = icons[name];',
        '  return { path: svgDef[4], viewBox: svgDef.slice(0, 4).join(" ") }',
        '}',
        '',
        'window.customIconsets = window.customIconsets || {};',
        'window.customIconsets["$prefix"] = getIcon;',
        '',
        'window.customIcons = window.customIcons || {};',
        'window.customIcons["$prefix"] = { getIcon, getIconList };',
        '',
      ].join('\n'),
    );
    for (var i = 0; i < chunks.length; i++) {
      files['${Uri.parse(url).resolve(names[i])}'] = [
        'export default {\n',
        for (final MapEntry(key: name, value: shape) in chunks[i].entries)
          '  ${ascii(name)}:[${shape.take(4).join(',')},${ascii(shape[4])}],\n',
        '};\n',
      ].join();
    }
  }
}

const _square = 'M2 2H22V22H2Z';
const _folder = '/local/community/custom-brand-icons';
const _brand = '$_folder/custom-brand-icons.js?v=1';
const _first = '$_folder/cbi-0.js?v=10';
const _second = '$_folder/cbi-1.js?v=11';
const _mushroom = '/local/community/lovelace-mushroom/mushroom.js?v=5';

List<Map<String, List<Object>>> _phu() => [
  {
    'nanoleaf': [0, 0, 24, 24, _square],
    'LCI': [0, 0, 512, 512, 'M0 0H512V512H0Z'],
  },
  {
    'hue_go': [0, 0, 24, 24, _square],
    'Hydro-Québec': [0, 0, 24, 24, _square],
    'broken': [0, 0, 24, 24, 'not a path at all'],
  },
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late _Ha ha;
  late CustomIconSets sets;

  CustomIconSets make({String origin = 'http://ha.local:8123'}) =>
      CustomIconSets(
          origin: () => origin,
          listResources: ha.resources,
          log: Logger(),
          open: (_) => ha.fetch,
        )
        ..idle = Duration.zero
        ..cooldown = Duration.zero
        ..listedFor = Duration.zero;

  Future<Map<String, Object?>> kept() async =>
      (jsonDecode(await File('${dir.path}/icon_sets.json').readAsString())
              as Map)
          .cast<String, Object?>();

  void addCards(int count) {
    for (var i = 0; i < count; i++) {
      ha.script('/local/card-$i.js', 'class Card$i extends HTMLElement {}');
    }
  }

  setUp(() async {
    MdiIcons.forget();
    MdiIcons.readShard = (key) => File(key).readAsString();
    dir = await Directory.systemTemp.createTemp('icon-sets');
    ha = _Ha()
      ..script(_mushroom, 'customElements.define("mushroom-card", class {})')
      ..pack(_brand, 'phu', _phu());
    sets = make();
    await sets.restore(dir);
    MdiIcons.sets = sets;
  });

  tearDown(() async {
    await sets.dispose();
    MdiIcons.forget();
    await dir.delete(recursive: true);
  });

  test('an icon of a set Home Assistant loads resolves by its name', () async {
    expect(MdiIcons.looksLikeIcon('phu:nanoleaf'), isTrue);
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    // The script named after icons was looked at first and is the set
    // asked for, so the dashboard's cards were not touched. The icon
    // cost the entry script and the one file that holds it.
    expect(ha.heads, [_brand]);
    expect(ha.whole, [_brand, _first]);

    // The next icon looks at no script: the set's is known.
    expect(await MdiIcons.path('phu:hue_go'), _square);
    expect(ha.heads, [_brand]);
    // And an icon looked up before is not read at all.
    final read = ha.whole.length;
    expect(await MdiIcons.path(' phu:nanoleaf '), _square);
    expect(MdiIcons.known('phu:nanoleaf')?.path, _square);
    expect(ha.whole, hasLength(read));
  });

  test('a set tells its names apart by their case', () async {
    // Home Assistant looks a set up by its prefix as typed, so it stays.
    expect(MdiIcons.normalize(' Phu:LCI '), 'Phu:LCI');
    expect(await MdiIcons.path('PHU:LCI'), isNull);
    expect(MdiIcons.normalize('MDI:Washing-Machine'), 'washing-machine');
    // "hass:" is Home Assistant's older name for its own set.
    expect(MdiIcons.normalize('hass:home'), 'home');
    expect(await MdiIcons.path('phu:lci'), isNull);
    // Drawn in a 512 box, scaled to the 24 by 24 grid everything draws on.
    expect(await MdiIcons.path('phu:LCI'), 'M0 0L24 0L24 24L0 24Z');
    // A name the set's files write escaped.
    expect(await MdiIcons.path('phu:Hydro-Québec'), _square);
  });

  test('text that is not an icon is not taken for one', () {
    for (final text in [
      'http://ha.local/x.png',
      '12:30',
      'phu:',
      ':x',
      'a b:c',
    ]) {
      expect(MdiIcons.looksLikeIcon(text), isFalse, reason: text);
    }
    expect(MdiIcons.looksLikeIcon('phu:Hydro-Québec'), isTrue);
    expect(MdiIcons.looksLikeIcon('fas:face-smile'), isTrue);
  });

  test('an icon no set has draws nothing and is not asked for twice', () async {
    // The first look finds the set, and what had nothing to draw before
    // that is asked for once more.
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await MdiIcons.path('phu:no-such-brand'), isNull);
    expect(await MdiIcons.path('phu:broken'), isNull);
    expect(await MdiIcons.path('fas:face-smile'), isNull);
    final listed = ha.listed;
    final read = ha.heads.length + ha.whole.length;
    expect(await MdiIcons.path('phu:no-such-brand'), isNull);
    expect(await MdiIcons.path('phu:broken'), isNull);
    expect(await MdiIcons.path('fas:face-smile'), isNull);
    expect(MdiIcons.known('fas:face-smile'), isNotNull);
    expect(ha.listed, listed);
    expect(ha.heads.length + ha.whole.length, read);
  });

  test('icons asked for together read each file once', () async {
    final paths = await Future.wait([
      MdiIcons.path('phu:nanoleaf'),
      MdiIcons.path('phu:LCI'),
      MdiIcons.path('phu:hue_go'),
      MdiIcons.path('phu:Hydro-Québec'),
      MdiIcons.path('mdi:garage'),
    ]);
    expect(paths, everyElement(isNotNull));
    expect(ha.listed, 1);
    expect(ha.whole, [_brand, _first, _second]);
  });

  test('the set stays open for a picker and is let go after', () async {
    await MdiIcons.hold();
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(await MdiIcons.path('phu:hue_go'), _square);
    // The entry script was read once for both.
    expect(ha.whole, [_brand, _first, _second]);
    MdiIcons.release();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // Nothing of the set is held now: the next icon reads the entry again.
    expect(await MdiIcons.path('phu:LCI'), isNotNull);
    expect(ha.whole, [_brand, _first, _second, _brand, _first]);
  });

  test('scripts are looked at until the set asked for turns up', () async {
    addCards(20);
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    expect(ha.heads, [_brand]);

    // A set under another name is found by looking on, and of a card
    // only the start is ever read.
    ha.pack('/local/brands/pack.js?v=3', 'bx', [
      {
        'acme': [0, 0, 24, 24, _square],
      },
    ]);
    expect(await MdiIcons.path('bx:acme'), _square);
    expect(ha.heads, hasLength(23));
    expect(ha.heads.toSet(), hasLength(23));
    expect(ha.whole.where((url) => url.contains('card')), isEmpty);
    expect(ha.whole, isNot(contains(_mushroom)));
  });

  test('listing the sets looks at every script once', () async {
    addCards(20);
    expect(await sets.refresh(), isTrue);
    expect(ha.heads, hasLength(22));
    expect((await sets.names())['phu'], hasLength(5));
    // Names come from the entry script: no file of icons was read.
    expect(ha.whole, [_brand]);
    // Nothing is looked at a second time, and a resource from another
    // address is not asked for at all.
    expect(await sets.refresh(), isFalse);
    expect(ha.heads, hasLength(22));
    expect(ha.heads.join(' '), isNot(contains('elsewhere')));
  });

  test('a set is only known to be missing once every script is looked '
      'at', () async {
    addCards(20);
    expect(await MdiIcons.path('fas:face-smile'), isNull);
    expect(ha.heads, hasLength(22));
    expect(MdiIcons.known('fas:face-smile'), isNotNull);
  });

  test('a script that is gone has its verdict and one unread has '
      'not', () async {
    ha.scripts.add('/local/removed.js');
    await sets.refresh();
    await sets.refresh();
    expect(ha.heads.where((url) => url == '/local/removed.js'), hasLength(1));

    // A script that cannot be read may hold the set asked for, so its
    // icon is left open and the script is read again a moment later.
    const later = '/local/brands/pack.js?v=3';
    ha.pack(later, 'bx', [
      {
        'acme': [0, 0, 24, 24, _square],
      },
    ]);
    ha.failing.add(later);
    expect(await MdiIcons.path('bx:acme'), isNull);
    expect(MdiIcons.known('bx:acme')?.path, isNull);
    await sets.save();
    expect((await kept())['scripts'], isNot(contains(later)));
    ha.failing.clear();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(MdiIcons.known('bx:acme'), isNull);
    expect(await MdiIcons.path('bx:acme'), _square);
  });

  test('a file that cannot be read leaves only its icons out', () async {
    ha.failing.add(_second);
    final found = await Future.wait([
      MdiIcons.path('phu:nanoleaf'),
      MdiIcons.path('phu:hue_go'),
    ]);
    expect(found, [_square, null]);
    // Not an answer: it is asked for again by itself and draws then.
    ha.failing.clear();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(MdiIcons.known('phu:hue_go'), isNull);
    expect(await MdiIcons.path('phu:hue_go'), _square);
  });

  test('a script that only starts like a set is no set', () async {
    const odd = '/local/odd-icons.js?v=1';
    ha.script(odd, 'var CHUNKS = ["a.js"];\nconsole.log(CHUNKS);\n');
    // The set's older build: one script with every icon in it.
    const old = '/local/old-icons/custom-brand-icons.js?v=0';
    ha.script(old, 'var icons = {\n  "nanoleaf":[0,0,24,24,"$_square"],\n};\n');
    await sets.refresh();
    expect((await sets.names()).keys, ['phu']);
    await sets.save();
    final scripts = (await kept())['scripts'] as Map;
    expect(scripts[odd], isEmpty);
    expect(scripts[old], isEmpty);
    // The old build was told apart by its start alone.
    expect(ha.whole, isNot(contains(old)));
  });

  test('a large set is read the same', () async {
    // Past the size that is decoded off the UI thread.
    ha.pack('/local/big-icons/big.js?v=7', 'big', [
      for (var chunk = 0; chunk < 4; chunk++)
        {
          for (var i = 0; i < 600; i++)
            'brand-$chunk-$i': [0, 0, 24, 24, 'M$i ${chunk}H22V22H2Z'],
        },
    ]);
    expect(await MdiIcons.path('big:brand-3-599'), 'M599 3H22V22H2Z');
    await sets.refresh();
    expect((await sets.names())['big'], hasLength(2400));
  });

  test('an icon a screen draws is kept between runs', () async {
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    await sets.save();

    // The next run: Home Assistant is not asked for anything.
    await sets.dispose();
    MdiIcons.forget();
    ha = _Ha()..down = true;
    sets = make();
    expect(await sets.restore(dir), 1);
    MdiIcons.sets = sets;
    expect(MdiIcons.known('phu:nanoleaf')?.path, _square);
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    expect(ha.listed, 0);
  });

  test('the icons a picker shows are not kept', () async {
    await MdiIcons.hold();
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    expect(await MdiIcons.path('phu:hue_go'), _square);
    MdiIcons.release();
    expect(MdiIcons.known('phu:hue_go'), isNull);

    // The one picked is drawn by a screen afterwards, and that keeps it.
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    await sets.save();
    expect(((await kept())['icons'] as Map).keys, ['phu:nanoleaf']);
  });

  test('icons asked for in bulk are answered and not held', () async {
    final found = await MdiIcons.paths(['phu:nanoleaf', 'mdi:garage', 'phu:x']);
    expect(found.keys, unorderedEquals(['phu:nanoleaf', 'garage']));
    expect(MdiIcons.known('phu:nanoleaf'), isNull);
  });

  test('a set that was updated is read again', () async {
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    await sets.refresh();
    expect((await sets.names())['phu'], contains('nanoleaf'));

    const next = '$_folder/custom-brand-icons.js?v=2';
    ha.scripts.remove(_brand);
    ha.pack(next, 'phu', [
      {
        'nanoleaf': [0, 0, 24, 24, 'M1 1H23V23H1Z'],
        'new-brand': [0, 0, 24, 24, _square],
      },
    ]);
    expect(await sets.refresh(), isTrue);
    expect((await sets.names())['phu'], ['nanoleaf', 'new-brand']);
    await sets.save();
    // The icon kept from the old script is dropped, so the next run reads
    // it from the new one.
    final file = await kept();
    expect(file['icons'], isEmpty);
    expect(file['from'], {'phu': next});
    expect((file['scripts'] as Map).keys, isNot(contains(_brand)));
  });

  test('the names of every set are searched with the ones bundled', () async {
    expect(await sets.names(), isEmpty);
    expect(await sets.refresh(), isTrue);
    expect(await sets.refresh(), isFalse);

    expect(await MdiIcons.search('nanoleaf'), ['phu:nanoleaf']);
    expect(await MdiIcons.search('hue go'), contains('phu:hue_go'));
    expect(await MdiIcons.search('lci'), contains('phu:LCI'));
    expect(await MdiIcons.search('phu:nano'), ['phu:nanoleaf']);
    expect(await MdiIcons.search('nanoleaf', set: 'mdi'), isEmpty);
    expect(await MdiIcons.search('', set: 'phu'), hasLength(5));
    // Nothing typed lists the bundled icons first, as before.
    final first = await MdiIcons.search('');
    expect(first, hasLength(60));
    expect(first, everyElement(isNot(contains(':'))));

    // The names are there after a restart without asking again.
    await sets.dispose();
    ha = _Ha()..down = true;
    sets = make();
    await sets.restore(dir);
    expect((await sets.names())['phu'], hasLength(5));
  });

  test('another Home Assistant starts from nothing', () async {
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
    await sets.refresh();
    await sets.save();
    await sets.dispose();
    MdiIcons.forget();
    ha = _Ha();
    sets = make(origin: 'http://other.local:8123');
    await sets.restore(dir);
    MdiIcons.sets = sets;
    await sets.refresh();
    expect(await sets.names(), isEmpty);
    await sets.save();
    final file = await kept();
    expect(file['icons'], isEmpty);
    expect(file['origin'], 'http://other.local:8123');
  });

  test('a look that fails is not an answer', () async {
    ha.down = true;
    expect(await MdiIcons.path('phu:nanoleaf'), isNull);
    // Nothing to draw for now.
    expect(MdiIcons.known('phu:nanoleaf')?.path, isNull);
    var retries = 0;
    sets.retry.addListener(() => retries++);
    ha.down = false;
    sets.homeAssistantBack();
    expect(retries, 1);
    expect(MdiIcons.known('phu:nanoleaf'), isNull);
    expect(await MdiIcons.path('phu:nanoleaf'), _square);
  });

  // The files are read outside the test's clock, so a look needs both to
  // move on.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pump();
  }

  testWidgets('an icon draws once Home Assistant is back', (tester) async {
    ha.down = true;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MdiIcon(
            name: 'phu:nanoleaf',
            size: 40,
            color: Colors.white,
            fallback: Icons.info_outline,
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.byIcon(Icons.info_outline), findsOneWidget);

    ha.down = false;
    sets.homeAssistantBack();
    await settle(tester);
    expect(find.byIcon(Icons.info_outline), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MdiIcon),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    await tester.runAsync(sets.dispose);
  });

  group('onGrid', () {
    test('a path on the 24 grid is kept as it is', () {
      expect(CustomIconSets.onGrid(_square, viewBox: '0 0 24 24'), _square);
      expect(CustomIconSets.onGrid(_square), _square);
      expect(CustomIconSets.onGrid(_square, viewBox: 'nonsense'), _square);
    });

    test('another box is scaled to fit and centered', () {
      // Twice as wide as tall: full width, half the height, in the middle.
      expect(
        CustomIconSets.onGrid('M0 0H640V320H0Z', viewBox: '0 0 640 320'),
        'M0 6L24 6L24 18L0 18Z',
      );
      // A box that does not start at zero.
      expect(
        CustomIconSets.onGrid('M-12 -12H12V12H-12Z', viewBox: '-12,-12,24,24'),
        'M0 0L24 0L24 24L0 24Z',
      );
    });

    test('the second tone of a two tone icon is part of the path', () {
      expect(
        CustomIconSets.onGrid(
          'M0 0h12v12h-12z',
          secondary: 'm12 12h12v12h-12z',
          viewBox: '0 0 24 24',
        ),
        'M0 0L12 0L12 12L0 12ZM12 12L24 12L24 24L12 24Z',
      );
    });

    test('what does not parse or draws nothing is not a path', () {
      expect(CustomIconSets.onGrid('not a path at all'), isNull);
      expect(CustomIconSets.onGrid(''), isNull);
      expect(CustomIconSets.onGrid('M2 2'), isNull);
      expect(CustomIconSets.onGrid('M0 0${'L1 1' * 60000}'), isNull);
    });
  });
}
