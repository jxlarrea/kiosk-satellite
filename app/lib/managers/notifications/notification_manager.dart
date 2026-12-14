import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/command_registry.dart';
import '../../core/events.dart';
import '../../core/manager.dart';
import '../../core/markup.dart';
import '../../ui/mdi_icon.dart';
import '../settings/definitions.dart' as defs;
import '../settings/settings_manager.dart';
import 'notification_sounds.dart';

/// Fetches the bytes behind a notification's image URL, or throws with
/// the reason. The manager's default goes over HTTP; tests hand in a map.
typedef ImageFetcher =
    Future<Uint8List> Function(Uri url, Map<String, String> headers);

/// What a notification is about: picks its icon and the color behind it.
enum NotificationLevel { info, success, warning, error }

/// One notification, as the overlay draws it.
@immutable
class KioskNotification {
  KioskNotification({
    required this.id,
    required this.message,
    this.title,
    this.level = NotificationLevel.info,
    this.scale = 1,
    this.icon,
    this.image,
    List<MarkupBlock>? body,
    List<MarkupRun>? heading,
  }) : body = body ?? Markup.parse(message),
       heading = heading ?? (title == null ? null : Markup.inline(title));

  /// Rising per notification; the auto-dismiss timer carries the id it was
  /// started for, so a late timer never takes down another notification.
  /// It is also what a caller gets back (the command's result, the ESPHome
  /// action's response) and hands to dismissNotification later (issue
  /// #321).
  final int id;

  /// The words as they came in, markup and all, for the API and the log.
  final String message;
  final String? title;

  /// [message] read as Markdown (issue #439), parsed once here rather
  /// than on every frame of the card's slide-in. The overlay draws these.
  final List<MarkupBlock> body;

  /// [title] read the same way, inline markup only: a heading is one line.
  final List<MarkupRun>? heading;
  final NotificationLevel level;

  /// How much bigger than the ordinary card to draw this one, 1 to
  /// [NotificationManager.maxScale]. Everything grows with it - type,
  /// icon, padding, width - so a 3 is legible from across a room without
  /// taking the screen away from the dashboard the way a full-screen
  /// takeover would.
  final double scale;

  /// A Material Design Icon name to draw instead of the one the level
  /// picks ("washing-machine"), already stripped of the `mdi:` prefix, or
  /// null for the level's own icon.
  final String? icon;

  /// A picture under the text, already fetched: a doorbell snapshot, a
  /// camera frame. Null while there is none, or none yet: the card goes
  /// up with its words at once and the picture joins when it arrives.
  final Uint8List? image;

  /// The same notification with its picture.
  KioskNotification withImage(Uint8List bytes) => KioskNotification(
    id: id,
    message: message,
    title: title,
    level: level,
    scale: scale,
    icon: icon,
    image: bytes,
    body: body,
    heading: heading,
  );
}

/// Notifications pushed at the kiosk from outside: the ESPHome
/// `notification` action, the REST and JS APIs, all through one command.
///
/// A kiosk on a wall is a place to say something to whoever walks past -
/// the washing machine finished, the front door opened - which is not the
/// same job as the app's own toasts (see ui/toast.dart, the reply to
/// something the user just did here). These are read from across a room:
/// bigger type, at the top of the screen, over whatever is showing,
/// screensaver included, with a chime so an unwatched screen still gets
/// attention.
///
/// They stack: a second notification joins the first rather than
/// replacing it, newest on top, because two things happening in a house
/// at once is ordinary and the second one is not permission to forget the
/// first. Each carries its own countdown. Past [maxVisible] the oldest
/// makes way, so a stuck automation cannot paper over the screen.
/// Repeats are not collapsed: the same words twice are two notifications,
/// because a caller saying something again means it happened again.
///
/// The manager owns the text and the countdowns,
/// ui/notification_overlay.dart draws them.
class NotificationManager extends Manager {
  NotificationManager(
    super.bus,
    super.commands,
    super.log,
    this.settings, {
    Future<String?> Function(String name)? resolveSound,
    ImageFetcher? fetchImage,
  }) : _resolveSound = resolveSound ?? NotificationSounds.resolve,
       _fetchImage = fetchImage ?? _httpImage;

  /// For the chime's defaults: the sound picked in Settings and its volume,
  /// which a call falls back to when it names neither (issue #320).
  final SettingsManager settings;

  /// A sound's name to its file, or null when there is no such file. The
  /// sounds folder in production; the tests hand in a map.
  final Future<String?> Function(String name) _resolveSound;

  /// The bytes behind an image URL.
  final ImageFetcher _fetchImage;

  /// How long an image fetch may take before the card stays as it is. The
  /// words are already up; a picture that is this late is not coming.
  static const imageTimeout = Duration(seconds: 10);

  /// The largest picture the card will take. A doorbell snapshot is a few
  /// hundred kilobytes; past this the bytes alone are a problem on the
  /// low-RAM tablets the app runs on.
  static const maxImageBytes = 8 * 1024 * 1024;

  /// How long a notification stays when the caller names no duration.
  /// Long by kiosk-toast standards on purpose: nobody is watching the
  /// screen when it arrives.
  static const defaultDuration = Duration(seconds: 30);

  /// Ceiling for an asked-for duration. Past this a notification is
  /// effectively pinned, which is what duration 0 is for; the cap only
  /// keeps a wild number from arithmetic-overflowing the timer.
  static const _maxDuration = Duration(hours: 6);

  /// The largest a caller may ask a notification to be drawn. Four is
  /// already a card read from the far side of a room, and about as much
  /// as a tablet screen holds; past it the notification simply outgrows
  /// the display.
  static const maxScale = 4.0;

  /// How many stay on screen at once. Four fills the top of a tablet
  /// without burying the dashboard behind it.
  static const maxVisible = 4;

  /// What is on screen now, newest first. The overlay watches this.
  final current = ValueNotifier<List<KioskNotification>>(const []);

  /// One countdown per notification, by id.
  final _timers = <int, Timer>{};
  int _nextId = 0;

  @override
  String get name => 'notifications';

  @override
  Future<void> init() async {
    // One announcement per change, however the stack changed: a new card,
    // a countdown ending, a tap, the cap pushing the oldest out. The
    // screensaver lifts its dimming while anything is up.
    current.addListener(
      () => bus.publish(NotificationsChanged(count: current.value.length)),
    );
    commands
      ..register(
        Command(
          name: 'showNotification',
          description:
              'Show a notification over whatever is on screen (the '
              'screensaver included) and chime',
          params: const {
            'message':
                'the text to show; Markdown bold, italic, code, lists, '
                'headings and line breaks are rendered',
            'title':
                'optional heading above the message; inline Markdown is '
                'rendered',
            'duration':
                'seconds on screen; 0 stays until dismissed, omitted or '
                'negative uses the default 30',
            'type': 'info (default), success, warning or error',
            'chime': 'play the notification chime (default true)',
            'scale':
                'how large to draw it, 1 (default) to 4, decimals allowed; '
                '0 or negative uses the default',
            'icon':
                'a Material Design Icon to draw instead of the one the '
                'type picks, named as Home Assistant names it '
                '(mdi:washing-machine); empty for the type icon',
            'chime_file':
                'the name of a file in the sounds folder to play instead of '
                'the one picked in Settings (bell.mp3); empty or not there '
                'plays the Settings one',
            'volume':
                'how loud the sound plays, 0 to 1, apart from the media '
                'and assistant volumes and, with Ignore master volume on, '
                'from the master volume too; 0, negative or omitted uses '
                'the Notification volume setting',
            'image':
                'a picture to show under the text: an http(s) URL, or a '
                'path on the Home Assistant server (/local/door.jpg, '
                '/api/camera_proxy/camera.doorbell) fetched with the '
                "kiosk's own Home Assistant token; empty for none",
          },
          handler: (p) async {
            final message = '${p['message'] ?? ''}'.trim();
            final title = '${p['title'] ?? ''}'.trim();
            if (message.isEmpty && title.isEmpty) {
              return const CommandResult.fail('message required');
            }
            final id = ++_nextId;
            final note = KioskNotification(
              id: id,
              // A title-only call still reads as a notification: the
              // single line it carries becomes the message.
              message: message.isEmpty ? title : message,
              title: message.isEmpty || title.isEmpty ? null : title,
              level: _level(p['type']),
              scale: _scale(p['scale']),
              icon: _icon(p['icon']),
            );
            final stack = [note, ...current.value];
            // Oldest out when the stack is full: the newest arrival is
            // the one someone is most likely still in the room for.
            for (final dropped in stack.skip(maxVisible)) {
              _timers.remove(dropped.id)?.cancel();
              _gone(dropped, 'replaced');
            }
            current.value = stack.take(maxVisible).toList(growable: false);
            final duration = _duration(p['duration']);
            if (duration > Duration.zero) {
              _timers[id] = Timer(
                duration,
                () => dismiss(id: id, reason: 'expired'),
              );
            }
            if (_flag(p['chime'], orElse: true)) {
              // Not awaited: a missing or busy audio path must never hold
              // up the thing the user actually sees.
              unawaited(_chime(p));
            }
            final image = '${p['image'] ?? ''}'.trim();
            // Same story: the card is up before the picture is fetched,
            // and joins it when it lands (issue #341).
            if (image.isNotEmpty) unawaited(_attachImage(id, image));
            log.info(
              name,
              'notification #$id ${note.scale == 1 ? '' : 'x${note.scale} '}'
              '${duration == Duration.zero ? '(until dismissed)' : '(${duration.inSeconds}s)'}'
              '${current.value.length > 1 ? ', ${current.value.length} on screen' : ''}',
            );
            return CommandResult.ok({'id': id});
          },
        ),
      )
      ..register(
        Command(
          name: 'listNotificationSounds',
          description:
              'The sound files in the sounds folder, by name, and where '
              'that folder is; what the Notification sound dropdown offers',
          handler: (p) async => CommandResult.ok({
            'directory': (await NotificationSounds.directory())?.path,
            'sounds': await NotificationSounds.list(),
          }),
        ),
      )
      ..register(
        Command(
          name: 'dismissNotification',
          description:
              'Take a notification off the screen, or all of them when no '
              'id is given',
          params: const {
            'id':
                'the id showNotification returned; omitted, empty or 0 '
                'clears the screen',
          },
          handler: (p) async {
            final value = p['id'];
            final id = value is num ? value.toInt() : int.tryParse('$value');
            // Ids start at 1; 0 is what the ESPHome action, which cannot
            // leave an argument out, sends for "all of them".
            dismiss(id: id != null && id > 0 ? id : null);
            return const CommandResult.ok();
          },
        ),
      );
  }

  /// Takes one notification down, or the whole stack when [id] is null.
  /// An id that is no longer showing is a no-op: an expiring countdown
  /// must never take something else with it.
  ///
  /// [reason] is what Home Assistant hears about it: `tapped`, `expired`
  /// or `dismissed` (the dismissNotification command, from whichever
  /// caller).
  void dismiss({int? id, String reason = 'dismissed'}) {
    if (id == null) {
      for (final timer in _timers.values) {
        timer.cancel();
      }
      _timers.clear();
      final gone = current.value;
      current.value = const [];
      for (final note in gone) {
        _gone(note, reason);
      }
      return;
    }
    _timers.remove(id)?.cancel();
    final gone = current.value.where((shown) => shown.id == id).firstOrNull;
    if (gone == null) return;
    current.value = List.unmodifiable([
      for (final shown in current.value)
        if (shown.id != id) shown,
    ]);
    _gone(gone, reason);
  }

  /// Tells Home Assistant a card left the screen, as
  /// `esphome.kiosk_satellite_notification` (issue #1273). A tap leaves no
  /// other trace, so an automation that needs the card to stay up can
  /// send it again.
  void _gone(KioskNotification note, String reason) {
    bus.publish(
      HaEventRequested('kiosk_satellite_notification', {
        'event_type': reason,
        'notification_id': note.id,
        'title': note.title ?? '',
        'message': note.message,
        'type': note.level.name,
      }),
    );
  }

  @override
  Future<void> dispose() async {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    current.dispose();
  }

  Future<void> _chime(Map<String, Object?> p) async {
    await commands.execute('playChime', await chimeParams(p));
  }

  /// Fetches a card's picture and puts it on the card, if the card is
  /// still up by then. Anything that goes wrong is one line in the log
  /// and a card without a picture: the words were the point.
  Future<void> _attachImage(int id, String image) async {
    final url = imageUrl(image);
    if (url == null) {
      log.warn(name, 'notification #$id image "$image" is not a URL');
      return;
    }
    try {
      final bytes = await _fetchImage(
        url,
        imageHeaders(url),
      ).timeout(imageTimeout);
      if (bytes.isEmpty) throw StateError('empty response');
      if (bytes.length > maxImageBytes) {
        throw StateError('${bytes.length} bytes, over the $maxImageBytes cap');
      }
      final shown = current.value;
      final at = shown.indexWhere((note) => note.id == id);
      if (at < 0) return; // gone already: dismissed or pushed out
      final next = [...shown];
      next[at] = shown[at].withImage(bytes);
      current.value = List.unmodifiable(next);
      log.info(name, 'notification #$id image ${bytes.length ~/ 1024} KB');
    } catch (e) {
      log.warn(name, 'notification #$id image $url: $e');
    }
  }

  /// Where a notification's `image` points. A path (`/local/door.jpg`,
  /// `/api/camera_proxy/camera.doorbell`) is on the Home Assistant server
  /// the kiosk is set up against; anything else must be an http(s) URL.
  /// Null for something that is neither.
  Uri? imageUrl(String image) {
    final asked = image.trim();
    if (asked.startsWith('/')) {
      final base = settings.get(defs.haUrl).trim();
      if (base.isEmpty) return null;
      final root = base.endsWith('/')
          ? base.substring(0, base.length - 1)
          : base;
      return Uri.tryParse('$root$asked');
    }
    final url = Uri.tryParse(asked);
    if (url == null || (url.scheme != 'http' && url.scheme != 'https')) {
      return null;
    }
    return url;
  }

  /// The kiosk's Home Assistant token rides along to its own server, which
  /// is what lets `/api/camera_proxy/...` answer; nowhere else.
  Map<String, String> imageHeaders(Uri url) {
    final ha = Uri.tryParse(settings.get(defs.haUrl).trim());
    final token = settings.get(defs.haToken).trim();
    if (ha == null || token.isEmpty) return const {};
    if (url.host != ha.host || url.port != ha.port) return const {};
    return {'Authorization': 'Bearer $token'};
  }

  static Future<Uint8List> _httpImage(
    Uri url,
    Map<String, String> headers,
  ) async {
    final response = await http.get(url, headers: headers);
    if (response.statusCode != 200) {
      throw StateError('HTTP ${response.statusCode}');
    }
    return response.bodyBytes;
  }

  /// What the chime plays and how loud, from the call first and the
  /// Notification settings second. Both name a file in the sounds folder;
  /// the call's goes first and the Settings pick is its fallback, so a
  /// name that is not there still chimes with the sound the user chose
  /// rather than in silence, and SoundManager adds the bundled chime as
  /// the last resort. A name with no file behind it is logged: a caller
  /// who named a sound and heard the default deserves to know why.
  Future<Map<String, Object?>> chimeParams(Map<String, Object?> p) async {
    final asked = '${p['chime_file'] ?? ''}'.trim();
    final picked = settings.get(notificationsChimeFile).trim();
    final askedPath = asked.isEmpty ? null : await _resolveSound(asked);
    if (asked.isNotEmpty && askedPath == null) {
      log.warn(
        name,
        'sound "$asked" is not in ${NotificationSounds.displayPath}, '
        'falling back',
      );
    }
    final pickedPath = picked.isEmpty ? null : await _resolveSound(picked);
    if (picked.isNotEmpty && pickedPath == null) {
      log.warn(
        name,
        'the Notification sound "$picked" is not in '
        '${NotificationSounds.displayPath}, playing the built-in chime',
      );
    }
    return {
      'source': askedPath ?? pickedPath ?? '',
      if (askedPath != null && pickedPath != null) 'fallback': pickedPath,
      'volume': _volume(p['volume']),
      // On the alarm stream the master volume does not reach the sound
      // (issue #1929), so the volume above is all of its loudness.
      if (settings.get(notificationsAlarmStream)) 'alarmStream': true,
    };
  }

  /// The chime's volume, 0..1. As with the scale, the ESPHome action
  /// cannot leave a number out, so 0 and anything under it mean "the
  /// setting"; a silent chime is what `chime: false` is for.
  double _volume(Object? value) {
    final asked = value is num ? value.toDouble() : double.tryParse('$value');
    if (asked == null || asked <= 0) {
      return settings.get(notificationsVolume).toDouble().clamp(0, 1);
    }
    return asked.clamp(0, 1).toDouble();
  }

  /// The icon name to draw, or null for the level's own. A name that is
  /// not an icon at all is dropped here rather than drawn as a blank
  /// circle.
  String? _icon(Object? value) {
    if (value == null) return null;
    final name = MdiIcons.normalize('$value');
    return MdiIcons.looksLikeIcon(name) ? name : null;
  }

  /// The size multiplier, clamped to something drawable. As with the
  /// duration, the ESPHome action cannot leave a number out, so anything
  /// at or below zero means "the ordinary size".
  double _scale(Object? value) {
    final asked = value is num ? value.toDouble() : double.tryParse('$value');
    if (asked == null || asked <= 0) return 1;
    return asked.clamp(1, maxScale).toDouble();
  }

  /// Seconds to a duration, with the two sentinels the ESPHome action
  /// needs: its arguments are all required, so "leave it at the default"
  /// has to be sayable in an int (negative), and so does "keep it up"
  /// (zero).
  Duration _duration(Object? value) {
    final seconds = value is num ? value.toInt() : int.tryParse('$value');
    if (seconds == null || seconds < 0) return defaultDuration;
    if (seconds == 0) return Duration.zero;
    final asked = Duration(seconds: seconds);
    return asked > _maxDuration ? _maxDuration : asked;
  }

  NotificationLevel _level(Object? value) => switch ('$value'.toLowerCase()) {
    'success' || 'ok' => NotificationLevel.success,
    'warning' || 'warn' => NotificationLevel.warning,
    'error' || 'alert' => NotificationLevel.error,
    _ => NotificationLevel.info,
  };

  /// Tolerant of the string booleans REST callers send.
  bool _flag(Object? value, {required bool orElse}) => switch (value) {
    bool v => v,
    num v => v != 0,
    'true' || 'True' || 'on' || '1' => true,
    'false' || 'False' || 'off' || '0' => false,
    _ => orElse,
  };
}
