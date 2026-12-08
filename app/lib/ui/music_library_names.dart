/// The names the Music Library gives its sources and lists, shared with
/// Settings' Show lists and folders.
library;

import '../l10n/generated/ui_strings.dart';
import '../managers/plugins/plugin_players.dart';

String librarySourceName(UiStrings s, String key) => switch (key) {
  'ha' => s.librarySourceHa,
  'sonos' => s.librarySourceSonos,
  'ma' => s.librarySourceMa,
  // A plugin player's, by the name the Player pick shows.
  _ => PluginPlayers.published.value[key]?.name ?? key,
};

String libraryCategoryName(UiStrings s, String key) => switch (key) {
  'artists' => s.libraryArtists,
  'albums' => s.libraryAlbums,
  'tracks' => s.libraryTracks,
  'genres' => s.libraryGenres,
  'playlists' => s.libraryPlaylists,
  'radios' || 'radio' => s.libraryRadio,
  'podcasts' => s.libraryPodcasts,
  'audiobooks' => s.libraryAudiobooks,
  'favorites' => s.libraryFavorites,
  'sonos_playlists' => s.librarySonosPlaylists,
  'recent' => s.libraryRecentlyPlayed,
  'added' => s.libraryRecentlyAdded,
  'more' => s.libraryMoreResults,
  _ => key,
};
