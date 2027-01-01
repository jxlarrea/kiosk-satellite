import 'package:flutter/foundation.dart';

/// A speaker of the group the kiosk's player plays in, with its own volume
/// from 0 to 100, or null where it takes none.
typedef GroupSpeaker = ({
  String id,
  String name,
  int? volume,
  bool available,
  bool thisDevice,
});

/// The kiosk's own player as a native dashboard's Mini media player card
/// sees it: what plays, its controls and volume, and the way into the
/// Music Library. The container gives it the Sendspin player's, which
/// follows whatever the Now Playing surfaces follow.
abstract class DashboardMedia {
  /// What plays, as the floating player shows it: `title`, `artist`,
  /// `album`, `artworkUrl`, `playing`, `durationMs`, `positionMs` and
  /// `receivedAt` (epoch ms of the last update), `supportedCommands` and
  /// `groupOthers`, how many other speakers play with it.
  /// Null when nothing does.
  ValueListenable<Map<String, Object?>?> get nowPlaying;

  /// The player's name, such as the speaker it plays on, or empty.
  String get playerName;

  /// Whether the player takes a volume, and its level from 0 to 100.
  bool get volumeAvailable;
  int? get volumeLevel;

  /// Whether the player is muted, and mutes or unmutes it, as the speaker
  /// button beside the Now Playing view's volume does.
  bool get muted;
  Future<void> toggleMute();

  /// Mutes or unmutes it, whatever it last reported.
  Future<void> setMuted(bool muted);

  /// Whether [volumeLevel], [setVolume] and the mute act on a whole group
  /// of speakers whose own volumes [readSpeakers] can tell.
  bool get grouped;

  /// The speakers of that group, the one that leads it first, or null when
  /// they could not be read.
  Future<List<GroupSpeaker>?> readSpeakers();

  /// Sets the volume of one speaker of the group, by its `id`.
  Future<void> setSpeakerVolume(String id, int percent);

  /// previous, play, pause or next.
  Future<void> control(String command);
  Future<void> setVolume(int percent);

  /// The artwork at [url], fetched as the floating player fetches it.
  Future<Uint8List?> artwork(String url);

  /// Whether the Music Library can open: set up and allowed on this kiosk.
  bool get libraryAvailable;

  /// Opens the full-screen Now Playing view, as a tap on the floating
  /// player does.
  Future<void> showNowPlaying();

  /// The player's queue as the Now Playing view's panel lists it: `id`,
  /// `title`, `artist`, `artworkUrl`, `durationMs`, `current` and
  /// `played`, what has played included. Empty for a player with no
  /// queue, and kept fetched only between [holdQueue] and
  /// [releaseQueue].
  ValueListenable<List<Map<String, Object?>>> get queue;

  /// How many items follow the playing one.
  ValueListenable<int> get queueUpNext;
  void holdQueue(Object holder);
  void releaseQueue(Object holder);

  /// Whether the player has a queue to list.
  bool get queueAvailable;

  /// The queue as it is now, fetched once when nothing holds it.
  Future<({List<Map<String, Object?>> items, int upNext})> readQueue();

  /// Plays the queue's item [id], as a tap on a row of the panel does.
  /// False when the player did not take it.
  Future<bool> playQueueItem(String id);
}
