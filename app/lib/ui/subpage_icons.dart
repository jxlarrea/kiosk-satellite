import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../managers/home_assistant/custom_pages.dart' show customPagesIcon;
import '../managers/settings/definitions.dart' show subpageHints;
import 'mdi_icon.dart';

/// The glyph each second-level settings page wears: on its entry row, where
/// it sits ahead of the name, and again in the page's own title. Keyed by
/// [subpageHints]' names; the remote admin draws the same glyphs from its
/// icons module, so a page reads alike on both surfaces.
///
/// A Material [IconData], the path of an SVG asset for a page named
/// after a product with a mark of its own (the shape the category rail
/// uses) or an MDI name ("mdi:...") for a page whose glyph the dashboard
/// pickers draw too. Bare outlined glyphs, no disc: the rail already spends the
/// colored discs on the first level, and a second level that repeated them
/// would flatten the hierarchy.
const Map<String, Object> subpageIcons = {
  'Localization Credits': Icons.translate_outlined,
  // Native Dashboards: the skin, sizes, haptics and tap sounds.
  'Native Dashboards/User Interface': Icons.tune_outlined,
  // Home Assistant.
  'User Interface': Icons.dashboard_customize_outlined,
  'Theme': Icons.palette_outlined,
  'Custom Pages': customPagesIcon,
  // Web Browsing.
  'URL Filter': Icons.public_off_outlined,
  'Dashboard View Rotation': Icons.autorenew,
  'Return to home dashboard view': Icons.home_outlined,
  'Hold mode': Icons.push_pin_outlined,
  'Optimizations': Icons.speed_outlined,
  // Voice Satellite.
  'Chimes': Icons.music_note_outlined,
  'Wake Word': Icons.hearing_outlined,
  'Appearance': Icons.brush_outlined,
  'Assistant': Icons.forum_outlined,
  'Realtime': Icons.graphic_eq_rounded,
  'Voice Match': Icons.record_voice_over_outlined,
  'Conversation': Icons.chat_bubble_outline,
  'Companion screens': Icons.connected_tv_outlined,
  'Wake word diagnostics': Icons.troubleshoot_outlined,
  // Screen & Audio.
  'Microphone settings': Icons.mic_none_outlined,
  'Equalizer': Icons.equalizer_outlined,
  'Adaptive brightness': Icons.brightness_auto_outlined,
  'Adaptive volume': Icons.volume_up_outlined,
  // Screensaver.
  'Weather Mood screensaver': Icons.cloud_outlined,
  'Celestial screensaver': Icons.auto_awesome_outlined,
  'Clock screensaver': Icons.schedule_outlined,
  'Home Assistant Media screensaver': Icons.play_circle_outline,
  'Local Media screensaver': Icons.folder_outlined,
  'Photo Gallery screensaver': Icons.photo_library_outlined,
  'Image URL screensaver': Icons.link_outlined,
  // The one page named after a product: it wears the Immich mark, drawn
  // in the glyph color like the product marks in the rail.
  'Immich Media screensaver': 'assets/svg/immich.svg',
  'Camera Streams screensaver': Icons.videocam_outlined,
  'Widgets': Icons.widgets_outlined,
  'At a Glance': Icons.visibility_outlined,
  'RTSP & ONVIF Streaming': Icons.videocam_outlined,
  'Motion Detection': Icons.directions_walk,
  'Motion Sensor': Icons.directions_walk,
  'Person Sensor': Icons.sensor_occupied_outlined,
  'Vision Match': Icons.visibility_outlined,
  'Fleet Management': Icons.hub_outlined,
  'Face Detection': Icons.face_outlined,
  'Proximity Detection': Icons.sensors,
  'Person Detection': Icons.sensor_occupied_outlined,
  'Scheduled Screensavers': Icons.calendar_today_outlined,
  // Media Player. Music Assistant is the one page named after a product
  // here; it wears the mark the category rail used to.
  'Sendspin Player': 'assets/svg/sendspin.svg',
  'Music Assistant': 'assets/svg/music-assistant.svg',
  'Sonos': Icons.speaker_outlined,
  // The audio mark, which Material does not draw.
  'AirPlay': 'assets/svg/airplay.svg',
  'Floating Player': Icons.picture_in_picture_alt_outlined,
  'Now Playing': Icons.fullscreen,
  'Visualizer': Icons.graphic_eq,
  'Lyrics': Icons.lyrics_outlined,
  'Music Library': Icons.library_music_outlined,
  // ESPHome.
  'Notifications': Icons.notifications_outlined,
  'Announcements': Icons.campaign_outlined,
  'Bluetooth Proxy': Icons.bluetooth,
  'iBeacon': Icons.bluetooth_searching,
  'GPS Sensor': Icons.location_on_outlined,
  'Advanced settings': Icons.tune_outlined,
  // Timers.
  'Full screen view': Icons.fullscreen,
  'Pills': Icons.picture_in_picture_alt_outlined,
  'Shared timers': Icons.share_outlined,
  'When a timer ends': Icons.notifications_active_outlined,
  // Device.
  'Kiosk Satellite Service': Icons.bolt_outlined,
  'Remote Administration': Icons.computer_outlined,
  'Battery Saver Mode': Icons.battery_saver_outlined,
  'TLS and mTLS': Icons.lock_outline,
  'Updates': Icons.update_outlined,
  'Shizuku': Icons.admin_panel_settings_outlined,
  'Optional update helper': Icons.system_update_outlined,
  'Kiosk Satellite Analytics': Icons.insights_outlined,
};

/// The names in [subpageHints] the device never draws: read-only reports
/// the remote admin shows about the tablet. They have glyphs on that side
/// only, and the coverage test skips them here.
const Set<String> remoteOnlySubpages = {
  'Hardware',
  'Home Assistant',
  'WebView',
};

/// The glyph for [subpage], or a neutral one for a page the map has not met,
/// so a new page still draws a row rather than throwing.
Object subpageIcon(String subpage) =>
    subpageIcons[subpage] ??
    runtimeSubpageIcons[subpage] ??
    Icons.article_outlined;

/// Pages made at runtime (a fleet profile, named by its owner) register
/// their glyph here so the page title and the entry row wear the same one.
final Map<String, Object> runtimeSubpageIcons = {};

/// [subpageIcon] drawn: an [Icon] for Material glyphs, and for an SVG mark
/// a picture in the ambient icon color, so it takes the same ink as the
/// glyph beside it wherever it sits (a ListTile's leading slot, an app bar,
/// the wide pane's title row).
class SubpageGlyph extends StatelessWidget {
  const SubpageGlyph(this.subpage, {super.key, this.size});

  final String subpage;

  /// Defaults to the ambient icon size, like [Icon].
  final double? size;

  @override
  Widget build(BuildContext context) {
    final icon = subpageIcon(subpage);
    if (icon is IconData) return Icon(icon, size: size);
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    final color = theme.color ?? Theme.of(context).colorScheme.onSurface;
    if (icon is String && icon.startsWith('mdi:')) {
      return MdiIcon(
        name: icon,
        size: side,
        color: color,
        fallback: Icons.article_outlined,
      );
    }
    return SvgPicture.asset(
      icon as String,
      width: side,
      height: side,
      colorFilter: ColorFilter.mode(
        theme.color ?? Theme.of(context).colorScheme.onSurface,
        BlendMode.srcIn,
      ),
    );
  }
}
