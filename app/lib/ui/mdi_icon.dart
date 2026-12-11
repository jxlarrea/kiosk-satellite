import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_parsing/path_parsing.dart';

import 'text_snapshot.dart';

/// Icons of the sets Home Assistant's frontend loads beside its own, such
/// as a brand icon pack ("phu:nanoleaf"). They are not bundled: a set is
/// files Home Assistant serves, so the app gives [MdiIcons] one of these
/// at start to read them through (see custom_icons.dart).
abstract interface class IconSets {
  /// The paths of [names], each on the 24 by 24 grid Material Design
  /// Icons use. Null for an icon its set does not have. A name left out
  /// could not be looked up this time and can be asked for again.
  Future<Map<String, String?>> paths(Set<String> names);

  /// Keeps [name] between runs, for an icon a screen draws. The ones a
  /// picker only shows are not kept.
  void keep(String name, String path);

  /// Every icon name of each set, by the set's prefix, as last listed.
  Future<Map<String, List<String>>> names();

  /// Lists the sets and their names again. True when they changed.
  Future<bool> refresh();

  /// Between these a picker is open and asks for many icons in a row.
  void hold();
  void release();

  /// Fires when icons that could not be looked up may be now: Home
  /// Assistant is back, or it loads other sets than before.
  Listenable get retry;
}

/// Material Design Icons by name, the way Home Assistant names them.
///
/// Home Assistant's own icons are MDI, so anything a user types into an
/// automation or an entity's icon field ("mdi:washing-machine") has to
/// resolve here or the app is guessing at lookalikes. The whole set is
/// bundled as path data under assets/mdi, one file per first letter (see
/// tool/generate_mdi.py); a shard is read when an icon from that letter
/// is first asked for and thrown away again, leaving only the handful of
/// resolved paths a kiosk actually draws.
///
/// Paths rather than an icon font on purpose: the font would be a second
/// megabyte-plus asset AND it would cost the app its icon tree shaking,
/// because looking an icon up by name means a non-const IconData, and
/// that turns the Material font from 25KB into the whole 1.6MB of it.
/// Paths are parsed once and painted directly, so an icon looked up before
/// draws in its first frame, at any size (a notification can ask to be
/// drawn four times over).
///
/// A name with another prefix ("phu:nanoleaf") is an icon of a set Home
/// Assistant's frontend loads. Those are asked from [sets] and come back
/// as a path on the same grid, so everything that draws an icon draws
/// them too.
abstract final class MdiIcons {
  /// Where icons of other sets come from. Null draws the fallback for
  /// them.
  static IconSets? get sets => _sets;
  static set sets(IconSets? value) {
    _sets?.retry.removeListener(_retrySets);
    _sets = value;
    value?.retry.addListener(_retrySets);
  }

  static IconSets? _sets;

  /// Counts up when icons of another set that had nothing to draw may
  /// have a path now, so an icon on screen asks again.
  static final setsRevision = ValueNotifier<int>(0);

  /// The icons of other sets a screen draws, which [sets] keeps between
  /// runs.
  static final _kept = <String>{};

  /// When an icon of another set could not be looked up, so a screen that
  /// rebuilds does not ask again right away.
  static final _missedAt = <String, DateTime>{};
  static const _askAgainAfter = Duration(seconds: 30);

  /// Whether [key], a normalized name, is an icon of another set.
  static bool isCustom(String key) => key.contains(':');

  /// [key] with its prefix, the way Home Assistant writes an icon.
  static String full(String key) => isCustom(key) ? key : 'mdi:$key';

  static final _mdiName = RegExp(r'^[a-z0-9][a-z0-9-]*$');

  /// A prefix and a name with no space or slash in it, so an address or
  /// a time of day is not taken for an icon.
  static final _customName = RegExp(r'^[A-Za-z][A-Za-z0-9_-]*:[^\s:/\\]+$');

  /// Where a shard is read from. Swapped in tests, which cannot wait on
  /// the asset channel from outside a pumping widget test.
  @visibleForTesting
  static Future<String> Function(String assetKey) readShard = (key) =>
      rootBundle.loadString(key, cache: false);

  /// Resolved name to path. Small: only what has actually been drawn.
  static final _resolved = <String, String?>{};

  /// In-flight lookups, so a stack of cards asking for the same icon at
  /// once reads the shard once.
  static final _pending = <String, Future<String?>>{};

  /// Whether [name] looks like an icon name this can resolve. Accepts the
  /// Home Assistant spelling with or without the prefix, and the name of
  /// an icon of another set.
  static bool looksLikeIcon(String name) {
    final trimmed = normalize(name);
    return trimmed.isNotEmpty &&
        (isCustom(trimmed) ? _customName : _mdiName).hasMatch(trimmed);
  }

  /// The bare icon name: "mdi:washing-machine" and "Washing-Machine" both
  /// become "washing-machine". "hass:" is Home Assistant's older spelling
  /// of the same set. An icon of another set stays as written, since
  /// those sets tell "LCI" from "lci" and Home Assistant looks a set up
  /// by its prefix as typed.
  static String normalize(String name) {
    final value = name.trim();
    final colon = value.indexOf(':');
    if (colon <= 0) return value.toLowerCase();
    final set = value.substring(0, colon).toLowerCase();
    return set == 'mdi' || set == 'hass'
        ? value.substring(colon + 1).toLowerCase()
        : value;
  }

  /// The SVG path for [name] on a 24 by 24 grid, or null when no such
  /// icon exists. Cached after the first call.
  static Future<String?> path(String name) {
    final key = normalize(name);
    if (_resolved.containsKey(key)) return Future.value(_drawn(key));
    // The braces matter: whenComplete waits on whatever its callback
    // returns, and Map.remove hands back the very future being awaited,
    // which is a future waiting on itself.
    return _pending[key] ??= _load(key).whenComplete(() {
      _pending.remove(key);
    });
  }

  /// Every icon name, renamed ones left out, sorted, for the icon picker.
  /// Only the names stay for the session: a few hundred kilobytes less
  /// than the paths.
  static Future<List<String>> names() =>
      _names ??= _readAll().then((all) => all.keys.toList()..sort());
  static Future<List<String>>? _names;

  /// The paths of several icons at once, one shard read per letter rather
  /// than per icon. Names without an icon are left out.
  static Future<Map<String, String>> paths(Iterable<String> names) async {
    final byLetter = <String, List<String>>{};
    final found = <String, String>{};
    final custom = <String>{};
    for (final name in names.map(normalize).toSet()) {
      final held = _all?[name] ?? _resolved[name];
      if (held != null) {
        found[name] = held;
      } else if (looksLikeIcon(name) && !_resolved.containsKey(name)) {
        if (isCustom(name)) {
          custom.add(name);
        } else {
          byLetter.putIfAbsent(_letter(name), () => []).add(name);
        }
      }
    }
    // Icons of other sets asked for in bulk are a picker's or a list's
    // and are not held here: a search of a large set would otherwise
    // leave megabytes of paths behind.
    if (custom.isNotEmpty) {
      try {
        final values = await _sets?.paths(custom);
        for (final MapEntry(key: name, value: path)
            in (values ?? const <String, String?>{}).entries) {
          if (path != null) found[name] = path;
        }
      } catch (_) {}
    }
    if (byLetter.isEmpty) return found;
    // The shards decode on a background isolate, which hands back only the
    // asked-for values: a search touches many letters, and decoding them
    // here stalled the kiosk while someone typed in the remote admin.
    final values = await _shardValues(byLetter);
    for (final MapEntry(key: name, :value) in values.entries) {
      // A renamed icon resolves on its own, under its new name's letter.
      final path = value != null && value.startsWith('@')
          ? await MdiIcons.path(name)
          : _remember(name, value);
      if (path != null) found[name] = path;
    }
    return found;
  }

  /// Icon names containing every word of [query], best matches first: the
  /// name itself, then names starting with it. Material Design Icons come
  /// bare and icons of other sets with their prefix, and [paths] takes
  /// both. [set] keeps the search to one set, "mdi" or another's prefix.
  static Future<List<String>> search(
    String query, {
    int limit = 60,
    String? set,
  }) async {
    // A query typed with a prefix ("phu:nano") looks in that set.
    var typed = query.trim().toLowerCase();
    var only = set?.trim().toLowerCase();
    final colon = typed.indexOf(':');
    if (colon > 0) {
      only ??= typed.substring(0, colon);
      typed = typed.substring(colon + 1);
    }
    if (only == 'hass') only = 'mdi';
    final words = typed.split(RegExp(r'[\s_:-]+'))
      ..removeWhere((w) => w.isEmpty);
    final other = only == null || only != 'mdi'
        ? await _sets?.names() ?? const <String, List<String>>{}
        : const <String, List<String>>{};
    // Each candidate with the lowercase name the words are looked for in.
    final all = <(String, String)>[
      if (only == null || only == 'mdi')
        for (final name in await names()) (name, name),
      for (final MapEntry(key: prefix, value: list) in other.entries)
        if (only == null || only == prefix.toLowerCase())
          for (final name in list)
            ('$prefix:$name', name.toLowerCase().replaceAll('_', '-')),
    ];
    if (words.isEmpty) return [for (final (key, _) in all.take(limit)) key];
    final joined = words.join('-');
    int rank(String name) => name == joined
        ? 0
        : name.startsWith(joined)
        ? 1
        : 2;
    final matches = [
      for (final entry in all)
        if (words.every(entry.$2.contains)) entry,
    ]..sort((a, b) => rank(a.$2).compareTo(rank(b.$2)));
    return [for (final (key, _) in matches.take(limit)) key];
  }

  /// Keeps every path in memory while an icon picker is open, so scrolling
  /// through thousands of icons never reads a shard per row. [release]
  /// drops them again.
  static Future<void> hold() async {
    _holds++;
    _sets?.hold();
    final all = await _readAll();
    if (_holds > 0) _all = all;
  }

  static void release() {
    if (_holds == 0) return;
    _holds--;
    _sets?.release();
    if (_holds > 0) return;
    _all = null;
    // The icons of other sets the picker showed go too. The ones a
    // screen draws stay.
    _resolved.removeWhere((key, path) {
      if (!isCustom(key) || _kept.contains(key)) return false;
      if (path != null) _parsed.remove(path);
      return true;
    });
  }

  static int _holds = 0;
  static Map<String, String>? _all;

  /// Forgets everything read, for tests that swap [readShard].
  @visibleForTesting
  static void forget() {
    _names = null;
    _all = null;
    _reading = null;
    _holds = 0;
    _resolved.clear();
    _pending.clear();
    _asked = null;
    _saving?.cancel();
    _saving = null;
    _store = null;
    sets = null;
    _kept.clear();
    _missedAt.clear();
    _askedSets = null;
  }

  /// Takes the icons of other sets kept from earlier runs, so they draw
  /// in the first frame like the ones in [restore].
  static void adopt(Map<String, String> icons) {
    for (final MapEntry(:key, :value) in icons.entries) {
      _resolved.putIfAbsent(key, () => value);
      _kept.add(key);
    }
  }

  /// What is known of [key], which a screen is about to draw. An icon of
  /// another set is kept between runs from here on, unless a picker is
  /// open and may be all that shows it.
  static String? _drawn(String key) {
    final path = _resolved[key];
    if (path != null && isCustom(key) && _holds == 0 && _kept.add(key)) {
      _sets?.keep(key, path);
    }
    return path;
  }

  /// Home Assistant is back or loads other sets: the icons that had
  /// nothing to draw are asked for again.
  static void _retrySets() {
    _missedAt.clear();
    _resolved.removeWhere((key, path) => isCustom(key) && path == null);
    setsRevision.value++;
  }

  /// The icons of other sets asked for since the last look, each waiting
  /// for its path.
  static Map<String, Completer<String?>>? _askedSets;

  /// The path of [key], an icon of another set. Every icon asked for in
  /// the same turn, a whole dashboard's when it is first drawn, goes to
  /// [sets] in one question.
  static Future<String?> _fromSets(String key) {
    final missed = _missedAt[key];
    if (_sets == null ||
        (missed != null &&
            DateTime.now().difference(missed) < _askAgainAfter)) {
      return Future.value(null);
    }
    var asked = _askedSets;
    if (asked == null) {
      final batch = asked = _askedSets = {};
      scheduleMicrotask(() {
        _askedSets = null;
        unawaited(_readSets(batch));
      });
    }
    return (asked[key] ??= Completer<String?>()).future;
  }

  static Future<void> _readSets(Map<String, Completer<String?>> batch) async {
    var values = const <String, String?>{};
    try {
      values = await _sets?.paths(batch.keys.toSet()) ?? values;
    } catch (_) {}
    for (final MapEntry(:key, value: done) in batch.entries) {
      // A set that has no such icon answers null, and that is kept for
      // the run. No answer is a look that failed, asked again later.
      if (values.containsKey(key)) {
        _resolved[key] = values[key];
        _missedAt.remove(key);
      } else {
        _missedAt[key] = DateTime.now();
      }
      done.complete(_drawn(key));
    }
  }

  /// One scan at a time: the names and a hold opened together share it.
  static Future<Map<String, String>> _readAll() {
    if (_all != null) return Future.value(_all!);
    return _reading ??= _scan().whenComplete(() {
      _reading = null;
    });
  }

  static Future<Map<String, String>>? _reading;

  /// Reads every shard here, where the asset bundle lives, and decodes
  /// them on a background isolate: three megabytes of JSON on the UI
  /// thread stalled even a fast tablet for a beat.
  static Future<Map<String, String>> _scan() async {
    final raw = <String>[];
    for (final letter in [
      for (var c = 0x61; c <= 0x7a; c++) String.fromCharCode(c),
      '_',
    ]) {
      try {
        raw.add(await readShard('assets/mdi/$letter.json'));
      } catch (_) {}
    }
    return Isolate.run(() {
      final all = <String, String>{};
      for (final text in raw) {
        try {
          final shard = jsonDecode(text) as Map<String, dynamic>;
          for (final entry in shard.entries) {
            final value = entry.value;
            if (value is String && !value.startsWith('@')) {
              all[entry.key] = value;
            }
          }
        } catch (_) {}
      }
      return all;
    });
  }

  static String _letter(String key) =>
      key.codeUnitAt(0) >= 0x61 && key.codeUnitAt(0) <= 0x7a ? key[0] : '_';

  static Future<String?> _load(String key, {bool followAlias = true}) async {
    if (!looksLikeIcon(key)) return _remember(key, null);
    if (isCustom(key)) return _fromSets(key);
    final held = _all?[key];
    if (held != null) return held;
    final value = await _fromShard(key);
    if (value == null) return _remember(key, null);
    // Renamed icons point at their current name rather than carrying a
    // second copy of the path, and the target can be under any letter.
    if (value.startsWith('@')) {
      if (!followAlias) return _remember(key, null);
      final target = await _load(value.substring(1), followAlias: false);
      return _remember(key, target);
    }
    return _remember(key, value);
  }

  /// The icons asked for since the last read, by letter, each waiting for
  /// what its shard holds under its name.
  static Map<String, Map<String, Completer<String?>>>? _asked;

  /// What the shard of [key]'s letter holds under [key]: a path, an alias
  /// (`@name`) or nothing. Every icon asked for in the same turn, a whole
  /// dashboard's when it is first drawn, shares one read per letter and one
  /// decode off the UI thread, where each icon used to read and decode its
  /// letter's shard by itself, on the UI thread.
  static Future<String?> _fromShard(String key) {
    var asked = _asked;
    if (asked == null) {
      final batch = asked = _asked = {};
      scheduleMicrotask(() {
        _asked = null;
        unawaited(_read(batch));
      });
    }
    final waiting = asked.putIfAbsent(_letter(key), () => {});
    return (waiting[key] ??= Completer<String?>()).future;
  }

  static Future<void> _read(
    Map<String, Map<String, Completer<String?>>> batch,
  ) async {
    var values = const <String, String?>{};
    try {
      values = await _shardValues({
        for (final MapEntry(key: letter, value: names) in batch.entries)
          letter: names.keys.toList(),
      });
    } catch (_) {}
    for (final names in batch.values) {
      for (final MapEntry(key: name, value: done) in names.entries) {
        done.complete(values[name]);
      }
    }
  }

  /// What the shards hold under the names in [byLetter], read once per
  /// letter. The read is uncached because a shard is up to half a megabyte
  /// of JSON and this is the only look at it. Shards of any size decode on
  /// a background isolate, which hands back only the asked-for values.
  static Future<Map<String, String?>> _shardValues(
    Map<String, List<String>> byLetter,
  ) async {
    final raw = <String, String>{};
    await Future.wait([
      for (final letter in byLetter.keys)
        () async {
          try {
            raw[letter] = await readShard('assets/mdi/$letter.json');
          } catch (_) {}
        }(),
    ]);
    Map<String, String?> decode() {
      final out = <String, String?>{};
      for (final MapEntry(key: letter, value: names) in byLetter.entries) {
        final text = raw[letter];
        Map<String, dynamic>? shard;
        try {
          shard = text == null
              ? null
              : jsonDecode(text) as Map<String, dynamic>;
        } catch (_) {}
        for (final name in names) {
          out[name] = shard?[name] as String?;
        }
      }
      return out;
    }

    // A few kilobytes decode faster here than an isolate starts.
    final size = raw.values.fold(0, (sum, text) => sum + text.length);
    return size < _inlineDecodeLimit ? decode() : Isolate.run(decode);
  }

  static const _inlineDecodeLimit = 16 * 1024;

  static String? _remember(String key, String? path) {
    if (!_resolved.containsKey(key) || _resolved[key] != path) {
      _resolved[key] = path;
      _saveSoon();
    }
    return path;
  }

  /// Where the icons looked up are kept between runs and the icon set
  /// they were read from ([restore]).
  static File? _store;
  static String _stamp = '';
  static Timer? _saving;

  /// The most icons kept between runs: a kiosk draws a few dozen.
  static const _storeLimit = 600;

  /// Reads the icons looked up in earlier runs from [file], so a dashboard
  /// draws its icons in the first frame after a restart with no shard to
  /// read. The ones looked up from here on are kept in it. [stamp] names
  /// the icon set the paths come from, the bundled one's version unless
  /// given: a file written from another set is left unread, since its
  /// icons may have changed. Answers how many icons were read.
  static Future<int> restore(File file, {String? stamp}) async {
    var kept = 0;
    try {
      final from =
          stamp ?? (await rootBundle.loadString('assets/mdi/VERSION')).trim();
      _stamp = from;
      _store = file;
      if (!await file.exists()) return 0;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! Map || raw['stamp'] != from || raw['icons'] is! Map) return 0;
      for (final MapEntry(:key, :value) in (raw['icons'] as Map).entries) {
        if (key is String && (value == null || value is String)) {
          _resolved.putIfAbsent(key, () => value as String?);
          kept++;
        }
      }
    } catch (_) {
      // Unreadable: the icons are looked up again and the file rewritten.
    }
    return kept;
  }

  static void _saveSoon() {
    if (_store == null || _saving != null) return;
    _saving = Timer(const Duration(seconds: 3), () => unawaited(save()));
  }

  /// Writes the icons looked up to the file [restore] was given, now
  /// rather than a moment after the last one was looked up.
  @visibleForTesting
  static Future<void> save() async {
    _saving?.cancel();
    _saving = null;
    final file = _store;
    if (file == null) return;
    final icons = <String, String?>{};
    for (final MapEntry(:key, :value) in _resolved.entries) {
      if (icons.length >= _storeLimit) break;
      // Icons of other sets are kept by [sets], with where they came from.
      if (!isCustom(key)) icons[key] = value;
    }
    try {
      await file.writeAsString(jsonEncode({'stamp': _stamp, 'icons': icons}));
    } catch (_) {
      // Not kept this time: the icons are looked up again after a restart.
    }
  }

  /// Whether [name] was looked up already, and its path then (null for
  /// no such icon), so an icon drawn again draws in its first frame.
  static ({String? path})? known(String name) {
    final key = normalize(name);
    if (_resolved.containsKey(key)) return (path: _drawn(key));
    // A look that just failed counts as nothing to draw for now, or a
    // painter that asks on every frame would ask without end.
    final missed = _missedAt[key];
    return missed != null && DateTime.now().difference(missed) < _askAgainAfter
        ? (path: null)
        : null;
  }

  /// [path] as a path to draw on the 24 by 24 grid, parsed once.
  static ui.Path parsed(String path) => _parsed[path] ??= () {
    final out = _PathWriter();
    writeSvgPathDataToPath(path, out);
    return out.path;
  }();
  static final _parsed = <String, ui.Path>{};
}

/// Writes parsed SVG path data into a [ui.Path].
class _PathWriter extends PathProxy {
  final path = ui.Path();

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);

  @override
  void lineTo(double x, double y) => path.lineTo(x, y);

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => path.cubicTo(x1, y1, x2, y2, x3, y3);

  @override
  void close() => path.close();
}

/// Paints an icon's path, scaled from the 24 by 24 grid to the box.
class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.path, this.color);

  final ui.Path path;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.path != path || old.color != color;
}

/// Draws a Material Design Icon by name, falling back to [fallback] while
/// the path is being read and when the name is not an icon at all.
class MdiIcon extends StatefulWidget {
  const MdiIcon({
    required this.name,
    required this.size,
    required this.color,
    required this.fallback,
    this.shadows = const [],
    super.key,
  });

  final String name;
  final double size;
  final Color color;

  /// Drawn as blurred copies under the glyph, since an SVG has no shadow of
  /// its own.
  final List<Shadow> shadows;

  /// What to draw instead: an unknown name must still leave something in
  /// the circle, and the kind icon is the honest answer.
  final IconData fallback;

  @override
  State<MdiIcon> createState() => _MdiIconState();
}

class _MdiIconState extends State<MdiIcon> {
  String? _path;
  bool _looked = false;

  @override
  void initState() {
    super.initState();
    MdiIcons.setsRevision.addListener(_askAgain);
    _resolve();
  }

  @override
  void dispose() {
    MdiIcons.setsRevision.removeListener(_askAgain);
    super.dispose();
  }

  @override
  void didUpdateWidget(MdiIcon old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) {
      _looked = false;
      _resolve();
    }
  }

  /// An icon of another set that had nothing to draw, because Home
  /// Assistant was not there yet, is looked up again once it may be.
  void _askAgain() {
    if (_path != null || !MdiIcons.isCustom(MdiIcons.normalize(widget.name))) {
      return;
    }
    _looked = false;
    _resolve();
    if (_looked && mounted) setState(() {});
  }

  void _resolve() {
    // An icon looked up before draws at once, with no fallback first.
    if (MdiIcons.known(widget.name) case final known?) {
      _path = known.path;
      _looked = true;
      return;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    final name = widget.name;
    final path = await MdiIcons.path(name);
    if (!mounted || widget.name != name) return;
    setState(() {
      _path = path;
      _looked = true;
    });
    // A snapshot around the icon (the shadowed At a Glance chips) would
    // otherwise keep the fallback it captured, since a child repainting
    // does not retake it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) TextSnapshot.refresh(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final path = _path;
    if (!_looked || path == null) {
      return Icon(
        widget.fallback,
        size: widget.size,
        color: widget.color,
        shadows: widget.shadows,
      );
    }
    final drawn = MdiIcons.parsed(path);
    Widget glyph(Color color) => CustomPaint(
      size: Size.square(widget.size),
      painter: _GlyphPainter(drawn, color),
    );
    if (widget.shadows.isEmpty) return glyph(widget.color);
    return Stack(
      children: [
        for (final shadow in widget.shadows)
          Transform.translate(
            offset: shadow.offset,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: shadow.blurSigma,
                sigmaY: shadow.blurSigma,
              ),
              child: glyph(shadow.color),
            ),
          ),
        glyph(widget.color),
      ],
    );
  }
}
