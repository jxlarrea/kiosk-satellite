import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_parsing/path_parsing.dart';

import '../../core/logging.dart';
import '../../ui/mdi_icon.dart';

/// Reads a file from Home Assistant by its address there
/// ("/local/community/x/x.js"): its text, or with [first] only that many
/// bytes of its start. Throws when Home Assistant cannot be reached.
typedef IconSetFetch =
    Future<({int status, String text})> Function(String url, {int? first});

/// An icon as its set holds it: the path and the box it is drawn in, as
/// an SVG viewBox. No box is the 24 by 24 one.
typedef IconShape = ({String path, String? viewBox});

/// One way an icon set's files are built.
abstract interface class IconSetFormat {
  /// How many bytes of a script's start [startsLike] needs.
  int get headBytes;

  /// Whether a script that starts with [head] may be built this way.
  bool startsLike(String head);

  /// The set in the script at [url] with [text], or null when it is not
  /// built this way after all.
  Future<IconSetIndex?> index(String url, String text);
}

/// What one icon set holds, read from its script.
abstract interface class IconSetIndex {
  /// The prefix its icons are written with ("phu").
  String get prefix;

  Iterable<String> get names;

  /// The shapes of [names], null for one the set does not have. A name
  /// left out could not be read this time.
  Future<Map<String, IconShape?>> icons(Set<String> names, IconSetFetch fetch);
}

/// The icon sets Home Assistant's frontend loads beside Material Design
/// Icons, such as Custom brand icons ("phu:nanoleaf").
///
/// Home Assistant's server knows nothing of these icons. A set is a script
/// among the dashboard resources that the frontend runs, and each set
/// builds its files its own way. The kiosk does not run it. It reads the
/// files the script is made of, over HTTP from Home Assistant, for the
/// builds listed in [formats]:
///
/// 1. `lovelace/resources` lists the scripts.
/// 2. A script with no verdict yet has its first bytes read, which tell
///    whether it is a set built a known way. The verdict, the prefix it
///    holds, is kept by the script's address, which carries its version,
///    so a script is looked at once. The scripts named after icons go
///    first and the reading stops once the sets asked for are found.
/// 3. The set's index says which of its files holds an icon, and that
///    file is read for the icons wanted. [onGrid] puts their paths on
///    the 24 by 24 grid.
///
/// Nothing is read until an icon is asked for that is not kept yet, so a
/// kiosk whose icons are all Material Design Icons, or all drawn before,
/// asks Home Assistant nothing. An icon a screen draws is kept in a file
/// between runs and draws in the first frame after a restart. A file is
/// decoded off the UI thread and only the icons wanted are held, so a set
/// of several megabytes never sits in memory.
///
/// A set built another way has nothing to draw until [formats] learns its
/// build.
class CustomIconSets implements IconSets {
  CustomIconSets({
    required String Function() origin,
    required this._listResources,
    required this._log,
    required IconSetFetch Function(String origin) open,
    this.formats = const [ChunkedIconSet()],
  }) : _originOf = origin,
       _openFetch = open;

  /// Reading from Home Assistant over HTTP, as a kiosk does.
  CustomIconSets.http({
    required String Function() origin,
    required Future<Object?> Function() listResources,
    required Logger log,
  }) : this(
         origin: origin,
         listResources: listResources,
         log: log,
         open: (origin) => _HttpFiles(origin).fetch,
       );

  static const _name = 'icons';

  final String Function() _originOf;
  final Future<Object?> Function() _listResources;
  final Logger _log;
  final IconSetFetch Function(String origin) _openFetch;

  /// The builds of icon sets that can be read.
  final List<IconSetFormat> formats;

  /// The most icons kept between runs: a kiosk draws a few dozen.
  static const _keepLimit = 600;

  /// The most names taken from one set. The names stay in memory once
  /// read, and a picker cannot use more.
  static const _namesLimit = 10000;

  /// How long a set's index stays after the last look, for the next icon
  /// of a screen that is still being drawn.
  @visibleForTesting
  Duration idle = const Duration(seconds: 20);

  /// How long nothing is asked after Home Assistant could not be reached.
  @visibleForTesting
  Duration cooldown = const Duration(seconds: 30);

  // ---- what is kept between runs ---------------------------------------

  File? _file;
  File? _namesFile;

  /// The Home Assistant everything kept came from.
  String _origin = '';

  /// A script's address to the prefixes of the sets in it. Empty for a
  /// script that is no icon set, or none built a known way.
  final _scripts = <String, List<String>>{};

  /// A prefix to the script the kept icons and names of its set came
  /// from. A set whose script changed is read again.
  final _from = <String, String>{};

  /// The icons screens draw, by full name.
  final _icons = <String, String>{};

  /// Each set's icon names with the script they were listed from, read
  /// from their file when first needed.
  Map<String, ({String url, List<String> names})>? _names;

  Timer? _saving;

  /// Reads what earlier runs kept from [directory] and hands the icons
  /// to [MdiIcons], so they draw in the first frame. Answers how many.
  Future<int> restore(Directory directory) async {
    _file = File('${directory.path}/icon_sets.json');
    _namesFile = File('${directory.path}/icon_set_names.json');
    try {
      final file = _file!;
      if (!await file.exists()) return 0;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map || raw['version'] != 1) return 0;
      _origin = '${raw['origin'] ?? ''}';
      for (final MapEntry(:key, :value) in _map(raw['scripts']).entries) {
        if (value is List) _scripts[key] = [for (final set in value) '$set'];
      }
      for (final MapEntry(:key, :value) in _map(raw['from']).entries) {
        if (value is String) _from[key] = value;
      }
      for (final MapEntry(:key, :value) in _map(raw['icons']).entries) {
        if (value is String) _icons[key] = value;
      }
    } catch (_) {
      // Unreadable: the icons are looked up again and the file rewritten.
    }
    MdiIcons.adopt(_icons);
    return _icons.length;
  }

  static Map<String, Object?> _map(Object? value) => value is Map
      ? {
          for (final MapEntry(:key, :value) in value.entries)
            if (key is String) key: value,
        }
      : const {};

  void _saveSoon() {
    if (_file == null || _saving != null) return;
    _saving = Timer(const Duration(seconds: 3), () => unawaited(save()));
  }

  /// Writes what is kept now and not a moment after the last change.
  @visibleForTesting
  Future<void> save() async {
    _saving?.cancel();
    _saving = null;
    try {
      await _file?.writeAsString(
        jsonEncode({
          'version': 1,
          'origin': _origin,
          'scripts': _scripts,
          'from': _from,
          'icons': _icons,
        }),
      );
    } catch (_) {
      // Not kept this time: looked up again after a restart.
    }
  }

  Future<Map<String, ({String url, List<String> names})>> _readNames() async {
    final held = _names;
    if (held != null) return held;
    final names = <String, ({String url, List<String> names})>{};
    try {
      final file = _namesFile;
      if (file != null && await file.exists()) {
        final raw = jsonDecode(await file.readAsString());
        if (raw is Map && raw['origin'] == _origin) {
          for (final MapEntry(:key, :value) in _map(raw['sets']).entries) {
            if (value is Map && value['names'] is List) {
              names[key] = (
                url: '${value['url']}',
                names: [for (final name in value['names'] as List) '$name'],
              );
            }
          }
        }
      }
    } catch (_) {}
    return _names ??= names;
  }

  Future<void> _saveNames() async {
    final names = _names;
    if (names == null) return;
    try {
      await _namesFile?.writeAsString(
        jsonEncode({
          'origin': _origin,
          'sets': {
            for (final MapEntry(:key, :value) in names.entries)
              key: {'url': value.url, 'names': value.names},
          },
        }),
      );
    } catch (_) {}
  }

  // ---- IconSets --------------------------------------------------------

  @override
  Listenable get retry => _retry;
  final _retry = ValueNotifier<int>(0);

  int _holds = 0;

  @override
  void hold() {
    _holds++;
    _idleTimer?.cancel();
  }

  @override
  void release() {
    if (_holds > 0) _holds--;
    if (_holds == 0) _closeSoon();
  }

  @override
  void keep(String name, String path) {
    if (_icons[name] == path) return;
    if (!_icons.containsKey(name) && _icons.length >= _keepLimit) return;
    _icons[name] = path;
    _saveSoon();
  }

  @override
  Future<Map<String, List<String>>> names() async => {
    for (final MapEntry(:key, :value) in (await _readNames()).entries)
      key: value.names,
  };

  @override
  Future<bool> refresh() => _queued(() async {
    String signature() => [
      for (final MapEntry(:key, :value) in (_names ?? const {}).entries)
        '$key ${value.url} ${value.names.length}',
    ].join('\n');
    await _readNames();
    final before = signature();
    // A picker asks for this, so a cooldown does not hold it back.
    _failedAt = null;
    await _look(lists: true);
    return signature() != before;
  });

  @override
  Future<Map<String, String?>> paths(Set<String> names) => _queued(() async {
    final out = <String, String?>{};
    final ask = <String>{};
    for (final name in names) {
      final kept = _icons[name];
      if (kept != null) {
        out[name] = kept;
      } else {
        ask.add(name);
      }
    }
    if (ask.isEmpty) return out;
    final looked = await _look(icons: ask);
    if (looked == null) {
      _retryLater();
      return out;
    }
    // An icon left out waits for a file that could not be read.
    if (ask.every(looked.containsKey)) {
      _failures = 0;
    } else {
      _retryLater();
    }
    return out..addAll(looked);
  });

  /// Home Assistant answers again: the icons a failed look left without
  /// a path are asked for once more.
  void homeAssistantBack() {
    if (_failedAt == null && _retryTimer == null) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    _failedAt = null;
    _failures = 0;
    _retry.value++;
  }

  /// Ends the timers and lets go of what is open. What is kept stays for
  /// [restore].
  Future<void> dispose() async {
    _idleTimer?.cancel();
    _retryTimer?.cancel();
    _setsTimer?.cancel();
    await save();
    _close();
  }

  // ---- looking icons up ------------------------------------------------

  /// One look at a time.
  Future<T> _queued<T>(Future<T> Function() work) {
    final done = _last.then((_) => work());
    _last = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  Future<void> _last = Future.value();

  DateTime? _failedAt;
  int _failures = 0;
  Timer? _retryTimer;
  Timer? _setsTimer;

  /// The screens whose icons a failed look left out are told to ask again,
  /// later each time, and not at all after a few tries in a row: a kiosk
  /// that cannot reach Home Assistant has more pressing trouble than an
  /// icon.
  void _retryLater() {
    if (_retryTimer != null || _failures >= 6) return;
    _failures++;
    _retryTimer = Timer(cooldown * (1 << (_failures - 1)), () {
      _retryTimer = null;
      _failedAt = null;
      _retry.value++;
    });
  }

  /// The scripts among Home Assistant's dashboard resources that it
  /// serves itself. A script from another address is left alone: the
  /// kiosk asks Home Assistant and nobody else.
  Future<List<String>?> _listScripts(
    String origin, {
    bool again = false,
  }) async {
    final held = _listed;
    if (!again &&
        held != null &&
        DateTime.now().difference(held.at) < listedFor) {
      return held.scripts;
    }
    final scripts = await _askScripts(origin);
    _listed = scripts == null ? null : (at: DateTime.now(), scripts: scripts);
    return scripts;
  }

  /// The last list, which serves the looks of the next moments: a screen
  /// asks for its icons in a few turns, and a picker with every letter
  /// typed.
  ({DateTime at, List<String> scripts})? _listed;
  @visibleForTesting
  Duration listedFor = const Duration(seconds: 15);

  Future<List<String>?> _askScripts(String origin) async {
    final Object? listed;
    try {
      listed = await _listResources();
    } catch (e) {
      _log.debug(_name, 'the dashboard resources could not be listed: $e');
      return null;
    }
    if (listed is! List) return null;
    return [
      for (final resource in listed.whereType<Map>())
        if ((resource['type'] == 'module' || resource['type'] == 'js') &&
            resource['url'] is String)
          if ('${resource['url']}'.trim() case final url
              when (url.startsWith('/') && !url.startsWith('//')) ||
                  url.startsWith('$origin/'))
            url,
    ];
  }

  /// Looks at the scripts with no verdict until the sets of [icons] are
  /// found, or at all of them with [lists], then reads the icons and,
  /// with [lists], the names of every set not listed since its script
  /// changed. Answers the path of each icon, null for one no set has,
  /// with the icons that could not be read left out. Null when Home
  /// Assistant could not be reached at all.
  Future<Map<String, String?>?> _look({
    Set<String> icons = const {},
    bool lists = false,
  }) async {
    final origin = _originOf();
    if (origin.isEmpty) return null;
    final failed = _failedAt;
    if (failed != null && DateTime.now().difference(failed) < cooldown) {
      return null;
    }
    if (origin != _origin) {
      // Another Home Assistant: nothing kept is its.
      _close();
      _listed = null;
      _origin = origin;
      _scripts.clear();
      _from.clear();
      _icons.clear();
      _names = {};
      _saveSoon();
      unawaited(_saveNames());
    }
    final scripts = await _listScripts(origin, again: lists);
    if (scripts == null) {
      _failedAt = DateTime.now();
      return null;
    }
    final names = await _readNames();
    var changed = false;
    if (_scripts.keys.any((url) => !scripts.contains(url))) {
      _scripts.removeWhere((url, _) => !scripts.contains(url));
      _open.removeWhere((url, _) => !scripts.contains(url));
      changed = true;
    }
    final setsBefore = {for (final list in _scripts.values) ...list};
    _idleTimer?.cancel();
    final fetch = _fetch ??= _openFetch(origin);
    // The scripts with no verdict yet, the ones named after icons first:
    // an icon set mostly says what it is in its address, and the look
    // stops once the sets it asks for have turned up.
    final unknown = [
      for (final url in scripts)
        if (!_scripts.containsKey(url)) url,
    ];
    final left = [
      ...unknown.where(_namedForIcons),
      ...unknown.where((url) => !_namedForIcons(url)),
    ];
    final asked = {for (final name in icons) _setOf(name)};
    // A script that could not be read may hold the set an icon is asked
    // from, so nothing is said about that icon yet.
    var unread = false;
    while (left.isNotEmpty &&
        (lists || asked.any((set) => _urlOf(set) == null))) {
      final url = left.removeAt(0);
      try {
        final sets = await _verdict(url, fetch);
        if (sets.isNotEmpty) {
          _log.info(_name, '$url is the icon set ${sets.join(', ')}');
        }
        _scripts[url] = sets;
        changed = true;
      } catch (e) {
        unread = true;
        _log.debug(_name, '$url could not be read: $e');
      }
    }
    // Whether every script has its verdict: only then is a set that no
    // script holds known to be missing.
    final complete = left.isEmpty && !unread;
    final out = <String, String?>{};
    for (final set in asked) {
      final url = _urlOf(set);
      if (url == null) continue;
      final wanted = {
        for (final name in icons)
          if (_setOf(name) == set) name.substring(set.length + 1),
      };
      try {
        final index = await _index(url, fetch);
        final shapes = await index.icons(wanted, fetch);
        for (final MapEntry(key: name, value: shape) in shapes.entries) {
          out['$set:$name'] = shape == null
              ? null
              : onGrid(shape.path, viewBox: shape.viewBox);
        }
      } catch (e) {
        _log.debug(_name, 'the icons of $set could not be read: $e');
      }
    }
    if (lists) {
      var listed = false;
      for (final MapEntry(key: url, value: sets) in _scripts.entries) {
        for (final set in sets) {
          if (names[set]?.url == url) continue;
          try {
            final index = await _index(url, fetch);
            names[set] = (
              url: url,
              names: index.names
                  .where((name) => !_notAName.hasMatch(name))
                  .take(_namesLimit)
                  .toList(),
            );
            listed = true;
          } catch (e) {
            _log.debug(_name, 'the icons of $set could not be listed: $e');
          }
        }
      }
      if (listed) unawaited(_saveNames());
    }
    if (_holds == 0) _closeSoon();
    // With every script looked at and none of them holding a set, its
    // icons have nothing to draw.
    for (final name in icons) {
      if (complete && !out.containsKey(name) && _urlOf(_setOf(name)) == null) {
        out[name] = null;
      }
    }
    // Names of a set that is gone, and icons kept from a script that has
    // changed since: both are dropped and read again when asked for. Not
    // while a script has no verdict, which may be the one they came from.
    final sets = {for (final list in _scripts.values) ...list};
    if (complete) {
      if (names.keys.any((set) => _urlOf(set) == null)) {
        names.removeWhere((set, _) => _urlOf(set) == null);
        unawaited(_saveNames());
      }
      for (final set in {..._from.keys, ...sets}) {
        final url = _urlOf(set);
        if (_from[set] == url) continue;
        if (_from.containsKey(set)) {
          _icons.removeWhere((name, _) => _setOf(name) == set);
        }
        if (url == null) {
          _from.remove(set);
        } else {
          _from[set] = url;
        }
        changed = true;
      }
    }
    if (changed) _saveSoon();
    if (!setEquals(setsBefore, sets)) {
      // Another set may hold the icons that had nothing to draw. Said
      // once this look's own answers are in.
      _setsTimer ??= Timer(Duration.zero, () {
        _setsTimer = null;
        _retry.value++;
      });
    }
    return out;
  }

  static String _setOf(String name) => name.substring(0, name.indexOf(':'));

  static bool _namedForIcons(String url) => url.toLowerCase().contains('icon');

  /// What an icon's name cannot hold, the same rule [MdiIcons] has for
  /// telling an icon from other text.
  static final _notAName = RegExp(r'[\s:/\\]|^$');

  /// The script that holds [set], when one of them does.
  String? _urlOf(String set) {
    for (final MapEntry(key: url, value: sets) in _scripts.entries) {
      if (sets.contains(set)) return url;
    }
    return null;
  }

  // ---- the scripts -----------------------------------------------------

  /// How Home Assistant's files are read while a look is on.
  IconSetFetch? _fetch;

  /// The sets read in the last moments, by their script. An index is a
  /// set's names and where each icon is, not the icons.
  final _open = <String, IconSetIndex>{};
  Timer? _idleTimer;

  void _closeSoon() {
    _idleTimer?.cancel();
    _idleTimer = Timer(idle, () {
      if (_holds == 0) unawaited(_queued(() async => _close()));
    });
  }

  void _close() {
    _idleTimer?.cancel();
    _open.clear();
    _fetch = null;
  }

  /// The most of a script that is read: an index is tens of kilobytes,
  /// and megabytes are a card or a set built another way.
  static const _scriptLimit = 2 * 1024 * 1024;

  /// The prefixes of the sets in the script at [url]: none for a script
  /// that is gone or is no set built a known way. Only its start is read
  /// to tell, and all of it when the start looks like a set. Throws when
  /// it could not be read.
  Future<List<String>> _verdict(String url, IconSetFetch fetch) async {
    final most = formats.fold(
      0,
      (most, f) => most > f.headBytes ? most : f.headBytes,
    );
    final head = await fetch(url, first: most);
    if (head.status == 404 || head.status == 410) return const [];
    if (head.status != 200 && head.status != 206) {
      throw HttpException('HTTP ${head.status}');
    }
    if (!formats.any((format) => format.startsLike(head.text))) {
      return const [];
    }
    final index = await _read(url, fetch);
    if (index == null) return const [];
    _open[url] = index;
    return [index.prefix];
  }

  Future<IconSetIndex?> _read(String url, IconSetFetch fetch) async {
    final whole = await fetch(url);
    if (whole.status != 200) throw HttpException('HTTP ${whole.status}');
    if (whole.text.length > _scriptLimit) return null;
    for (final format in formats) {
      if (!format.startsLike(whole.text)) continue;
      final index = await format.index(url, whole.text);
      if (index != null) return index;
    }
    return null;
  }

  /// The set in the script at [url], which a verdict said is one.
  Future<IconSetIndex> _index(String url, IconSetFetch fetch) async =>
      _open[url] ??=
          await _read(url, fetch) ??
          (throw const FormatException('no longer an icon set'));

  // ---- paths -----------------------------------------------------------

  /// The longest path taken. The largest brand icons are a few tens of
  /// kilobytes, and anything far past that is not an icon.
  static const _pathLimit = 200 * 1024;

  /// [path] on the 24 by 24 grid Material Design Icons are drawn on, with
  /// [secondary], the second tone of a two tone icon, in the same path.
  /// An icon drawn in another box is scaled to fit and centered. Null
  /// when the path does not parse, so nothing unreadable is ever kept or
  /// handed to a painter.
  @visibleForTesting
  static String? onGrid(String path, {String? secondary, String? viewBox}) {
    if (path.length + (secondary?.length ?? 0) > _pathLimit) return null;
    final box = [
      for (final part in (viewBox ?? '').trim().split(RegExp(r'[\s,]+')))
        ?double.tryParse(part),
    ];
    final boxed =
        box.length == 4 && box[2] > 0 && box[3] > 0 && box.every(_finite);
    final x = boxed ? box[0] : 0.0;
    final y = boxed ? box[1] : 0.0;
    final width = boxed ? box[2] : 24.0;
    final height = boxed ? box[3] : 24.0;
    final asIs =
        secondary == null && x == 0 && y == 0 && width == 24 && height == 24;
    final longer = width > height ? width : height;
    final scale = 24 / longer;
    final writer = _GridWriter(
      scale: scale,
      dx: (24 - width * scale) / 2 - x * scale,
      dy: (24 - height * scale) / 2 - y * scale,
      keep: !asIs,
    );
    try {
      writeSvgPathDataToPath(path, writer);
      if (secondary != null) writeSvgPathDataToPath(secondary, writer);
    } catch (_) {
      return null;
    }
    if (writer.empty) return null;
    return asIs ? path : writer.toString();
  }

  static bool _finite(double value) => value.isFinite;
}

/// Writes parsed path data back as a path on the 24 by 24 grid, or only
/// checks that it parses when [keep] is off.
class _GridWriter extends PathProxy {
  _GridWriter({
    required this.scale,
    required this.dx,
    required this.dy,
    required this.keep,
  });

  final double scale;
  final double dx;
  final double dy;
  final bool keep;
  final _out = StringBuffer();
  bool empty = true;

  String _x(double x) => _number(x * scale + dx);
  String _y(double y) => _number(y * scale + dy);

  /// Three decimals, a thousandth of a 24 unit grid, with no zeros left
  /// trailing.
  static String _number(double value) {
    if (!value.isFinite) throw const FormatException('not a number');
    var text = value.toStringAsFixed(3);
    if (text.contains('.')) {
      text = text.replaceFirst(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text == '-0' ? '0' : text;
  }

  @override
  void moveTo(double x, double y) {
    if (keep) _out.write('M${_x(x)} ${_y(y)}');
  }

  @override
  void lineTo(double x, double y) {
    empty = false;
    if (keep) _out.write('L${_x(x)} ${_y(y)}');
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    empty = false;
    if (keep) {
      _out.write(
        'C${_x(x1)} ${_y(y1)} ${_x(x2)} ${_y(y2)} ${_x(x3)} ${_y(y3)}',
      );
    }
  }

  @override
  void close() {
    if (keep) _out.write('Z');
  }

  @override
  String toString() => _out.toString();
}

/// Decodes on a background isolate what is large enough to stall a frame.
/// A few kilobytes decode faster here than an isolate starts.
Future<T> _offThread<T>(int size, T Function() work) async =>
    size < 16 * 1024 ? work() : Isolate.run(work);

/// The build Custom brand icons has used since its 2026.11 releases: an
/// entry script that names every icon with the number of the file that
/// holds it, and those files beside it, a hundred and some kilobytes each,
/// with one icon to a line.
///
///     var CHUNKS = ["cbi-0.js?v=f23f6ad3","cbi-1.js?v=762fe1d8"];
///     var MANIFEST = {"02tv":0,"10-play":0,"mustang":1};
///     window.customIcons["phu"] = { getIcon, getIconList };
///
///     export default {
///       "mustang":[0,0,24,24,"M11.471 14.187c-.066.125.054.082..."],
///     };
///
/// So one icon costs the entry, tens of kilobytes, and one file. The
/// set's older build, a single script of several megabytes, does not
/// start this way and is not read.
class ChunkedIconSet implements IconSetFormat {
  const ChunkedIconSet();

  static const _chunks = 'var CHUNKS = ';
  static const _manifest = 'var MANIFEST = ';

  @override
  int get headBytes => 64;

  @override
  bool startsLike(String head) => head.trimLeft().startsWith('$_chunks[');

  @override
  Future<IconSetIndex?> index(String url, String text) async {
    final read = await _offThread(text.length, () => _read(text));
    return read == null
        ? null
        : _ChunkedIndex(url, read.prefix, read.chunks, read.manifest);
  }

  static ({String prefix, List<String> chunks, Map<String, int> manifest})?
  _read(String text) {
    try {
      List<String>? chunks;
      Map<String, int>? manifest;
      for (final raw in const LineSplitter().convert(text)) {
        final line = raw.trim();
        if (chunks == null && line.startsWith(_chunks)) {
          chunks = [
            for (final file in jsonDecode(_value(line, _chunks)) as List)
              file as String,
          ];
        } else if (manifest == null && line.startsWith(_manifest)) {
          manifest = {
            for (final MapEntry(:key, :value)
                in (jsonDecode(_value(line, _manifest)) as Map).entries)
              key as String: value as int,
          };
        }
      }
      final prefix = RegExp(
        r'''window\.customIcons\[\s*["']([^"']+)["']\s*\]\s*=''',
      ).firstMatch(text)?.group(1);
      if (chunks == null || manifest == null || prefix == null) return null;
      return (prefix: prefix, chunks: chunks, manifest: manifest);
    } catch (_) {
      return null;
    }
  }

  /// What a `var x = value;` line assigns, as written.
  static String _value(String line, String start) {
    final value = line.substring(start.length).trimRight();
    return value.endsWith(';') ? value.substring(0, value.length - 1) : value;
  }
}

class _ChunkedIndex implements IconSetIndex {
  _ChunkedIndex(this.url, this.prefix, this.chunks, this.manifest);

  final String url;
  @override
  final String prefix;
  final List<String> chunks;
  final Map<String, int> manifest;

  @override
  Iterable<String> get names => manifest.keys;

  @override
  Future<Map<String, IconShape?>> icons(
    Set<String> names,
    IconSetFetch fetch,
  ) async {
    final out = <String, IconShape?>{};
    final byFile = <int, Set<String>>{};
    for (final name in names) {
      final at = manifest[name];
      if (at == null || at < 0 || at >= chunks.length) {
        out[name] = null;
      } else {
        byFile.putIfAbsent(at, () => {}).add(name);
      }
    }
    // One file after the other, each let go once its icons are taken: a
    // search can ask for icons from most of the set's files, and all of
    // them at once would be the whole set in memory.
    for (final MapEntry(key: at, value: wanted) in byFile.entries) {
      try {
        // The files sit beside the entry script.
        final file = await fetch('${Uri.parse(url).resolve(chunks[at])}');
        if (file.status != 200) continue;
        final text = file.text;
        out.addAll(await _offThread(text.length, () => _shapes(text, wanted)));
      } catch (_) {
        // Left out: asked for again later.
      }
    }
    return out;
  }

  /// The icons among [wanted] in a file's [text]. Each line is a JSON
  /// member, `"name":[x,y,width,height,"path"],`, so only the lines
  /// wanted are decoded.
  static Map<String, IconShape?> _shapes(String text, Set<String> wanted) {
    final out = <String, IconShape?>{};
    for (final raw in const LineSplitter().convert(text)) {
      var line = raw.trim();
      final end = line.indexOf('":[');
      if (!line.startsWith('"') || end < 0) continue;
      if (line.endsWith(',')) line = line.substring(0, line.length - 1);
      try {
        final name = jsonDecode(line.substring(0, end + 1)) as String;
        if (!wanted.contains(name)) continue;
        final shape = jsonDecode(line.substring(end + 2));
        if (shape is List && shape.length == 5 && shape[4] is String) {
          out[name] = (
            path: shape[4] as String,
            viewBox: shape.take(4).join(' '),
          );
        }
      } catch (_) {
        // Not an icon's line.
      }
    }
    return out;
  }
}

/// Home Assistant's files over HTTP. The scripts and what sits beside
/// them are served without a login, as the frontend loads them before
/// there is one.
class _HttpFiles {
  _HttpFiles(this.origin);

  final String origin;

  /// Kept for the files of one look, which mostly come from one folder.
  /// It lets go of its connections by itself a moment after the last.
  final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 5);

  static const _timeout = Duration(seconds: 20);

  /// The most taken of one file. A set's largest file is a few hundred
  /// kilobytes.
  static const _limit = 4 * 1024 * 1024;

  Future<({int status, String text})> fetch(String url, {int? first}) async {
    final request = await _client.getUrl(Uri.parse('$origin/').resolve(url));
    if (first != null) {
      // Only the start, and as it is on disk, so the range counts the
      // script's own bytes. A server that sends all of it anyway is
      // hung up on once the start is in.
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${first - 1}');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    }
    final response = await request.close().timeout(_timeout);
    final status = response.statusCode;
    if (status != HttpStatus.ok && status != HttpStatus.partialContent) {
      await response.drain<void>().timeout(_timeout).catchError((_) {});
      return (status: status, text: '');
    }
    final most = first ?? _limit;
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.timeout(_timeout)) {
      bytes.add(part);
      if (bytes.length >= most) break;
    }
    final all = bytes.takeBytes();
    if (first == null && all.length >= most) {
      throw const HttpException('too large to be an icon set');
    }
    return (
      status: status,
      text: utf8.decode(
        all.length > most ? Uint8List.sublistView(all, 0, most) : all,
        allowMalformed: true,
      ),
    );
  }
}
