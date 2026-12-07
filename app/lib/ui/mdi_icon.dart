import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_parsing/path_parsing.dart';

import 'text_snapshot.dart';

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
abstract final class MdiIcons {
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
  /// Home Assistant spelling with or without the prefix.
  static bool looksLikeIcon(String name) {
    final trimmed = normalize(name);
    return trimmed.isNotEmpty &&
        RegExp(r'^[a-z0-9][a-z0-9-]*$').hasMatch(trimmed);
  }

  /// The bare icon name: "mdi:washing-machine" and "Washing-Machine" both
  /// become "washing-machine".
  static String normalize(String name) {
    var value = name.trim().toLowerCase();
    if (value.startsWith('mdi:')) value = value.substring(4);
    return value;
  }

  /// The SVG path for [name] on a 24 by 24 grid, or null when no such
  /// icon exists. Cached after the first call.
  static Future<String?> path(String name) {
    final key = normalize(name);
    if (_resolved.containsKey(key)) return Future.value(_resolved[key]);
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
    for (final name in names.map(normalize).toSet()) {
      final held = _all?[name] ?? _resolved[name];
      if (held != null) {
        found[name] = held;
      } else if (looksLikeIcon(name) && !_resolved.containsKey(name)) {
        byLetter.putIfAbsent(_letter(name), () => []).add(name);
      }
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
  /// name itself, then names starting with it.
  static Future<List<String>> search(String query, {int limit = 60}) async {
    final words = normalize(query).split(RegExp(r'[\s-]+'))
      ..removeWhere((w) => w.isEmpty);
    final all = await names();
    if (words.isEmpty) return all.take(limit).toList();
    final joined = words.join('-');
    int rank(String name) => name == joined
        ? 0
        : name.startsWith(joined)
        ? 1
        : 2;
    final matches = [
      for (final name in all)
        if (words.every(name.contains)) name,
    ]..sort((a, b) => rank(a).compareTo(rank(b)));
    return matches.take(limit).toList();
  }

  /// Keeps every path in memory while an icon picker is open, so scrolling
  /// through thousands of icons never reads a shard per row. [release]
  /// drops them again.
  static Future<void> hold() async {
    _holds++;
    final all = await _readAll();
    if (_holds > 0) _all = all;
  }

  static void release() {
    if (_holds > 0) _holds--;
    if (_holds == 0) _all = null;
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
      icons[key] = value;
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
    return _resolved.containsKey(key) ? (path: _resolved[key]) : null;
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
    _resolve();
  }

  @override
  void didUpdateWidget(MdiIcon old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) {
      _looked = false;
      _resolve();
    }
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
