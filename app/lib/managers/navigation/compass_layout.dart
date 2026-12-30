/// The Compass navigation layout: views laid out in a cross around a
/// center view, swiped between. Stored in nav.compass_layout as
///
/// ```json
/// {
///   "center": {"kind": "dashboard", "path": ""},
///   "up": [{"kind": "calendar"}],
///   "right": [{"kind": "music_library"}, {"kind": "now_playing"}],
///   "down": [{"kind": "camera", "id": "front"}],
///   "left": [{"kind": "menu"}]
/// }
/// ```
///
/// Each side holds up to [compassSideLimit] views. A layout holds as many
/// dashboard views as it has room for, each path once, and every other
/// kind of view once: one camera view, one Menu. An empty value is the
/// default layout: Home Assistant in the center and the Menu on its left.
library;

import 'dart:convert';

/// The most views one side holds.
const compassSideLimit = 2;

/// The kinds of view a layout can hold, in the order the add dialog lists
/// them.
const compassViewKinds = [
  'dashboard',
  'native_dashboard',
  'menu',
  'music_library',
  'calendar',
  'todo',
  'alarms',
  'timers',
  'now_playing',
  'camera',
  'app_launcher',
  'intercom',
  'plugin_view',
];

/// One of the four sides, or the center.
enum CompassArm { center, up, right, down, left }

/// Where the finger sends the content: [right] shows the view to the right,
/// which a finger moving left brings in.
enum CompassMove { up, right, down, left }

/// One view of the layout. [path] is the navigation path of a dashboard
/// view ("dashboard/view", or "" for the dashboard the kiosk starts on) or
/// the path of a native dashboard, [id] the camera view of a camera.
class CompassView {
  const CompassView(this.kind, {this.path = '', this.id = ''});

  static const menu = CompassView('menu');
  static const home = CompassView('dashboard');

  final String kind;
  final String path;
  final String id;

  bool get isMenu => kind == 'menu';
  bool get isDashboard => kind == 'dashboard';

  /// A native dashboard, drawn by the app with no WebView: light enough
  /// that a layout holds as many as it has room for.
  bool get isNative => kind == 'native_dashboard';

  /// The native dashboard's own path (`office` for both `office` and
  /// `office/kitchen`), empty for any other kind.
  String get nativeDashboard {
    if (!isNative) return '';
    final slash = path.indexOf('/');
    return slash < 0 ? path : path.substring(0, slash);
  }

  /// The view segment of a native dashboard (`kitchen` for `office/kitchen`),
  /// or null when the dashboard opens on its start view.
  String? get nativeView {
    if (!isNative) return null;
    final slash = path.indexOf('/');
    if (slash < 0) return null;
    final view = path.substring(slash + 1);
    return view.isEmpty ? null : view;
  }

  /// A full-screen plugin view (`<pluginId>/<viewKey>`). Like native
  /// dashboards, a layout can hold several distinct plugin views.
  bool get isPluginView => kind == 'plugin_view';

  /// What makes two views the same view. A dashboard view is its path:
  /// they all show in the one WebView, so a layout holds several, and so
  /// does a native dashboard or plugin view. Every other kind goes in once,
  /// so the kind alone tells them apart.
  String get key => isDashboard || isNative
      ? '$kind:$path'
      : isPluginView
      ? '$kind:$id'
      : kind;

  static CompassView? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = json['kind'];
    if (kind is! String || !compassViewKinds.contains(kind)) return null;
    final path = json['path'];
    final id = json['id'];
    if (kind == 'camera' && (id is! String || id.isEmpty)) return null;
    if (kind == 'plugin_view' &&
        (id is! String || id.trim().isEmpty || !id.contains('/'))) {
      return null;
    }
    if (kind == 'native_dashboard' &&
        (path is! String || path.trim().isEmpty)) {
      return null;
    }
    return CompassView(
      kind,
      path:
          (kind == 'dashboard' || kind == 'native_dashboard') && path is String
          ? path.trim()
          : '',
      id: (kind == 'camera' || kind == 'plugin_view') && id is String
          ? id.trim()
          : '',
    );
  }

  Map<String, Object?> toJson() => {
    'kind': kind,
    if (kind == 'dashboard' || kind == 'native_dashboard') 'path': path,
    if (kind == 'camera' || kind == 'plugin_view') 'id': id,
  };

  @override
  bool operator ==(Object other) => other is CompassView && other.key == key;

  @override
  int get hashCode => key.hashCode;

  @override
  String toString() => key;
}

/// A place in the layout: the center, or the [index]th view out from it on
/// a side.
class CompassSlot {
  const CompassSlot(this.arm, [this.index = 0]);

  static const center = CompassSlot(CompassArm.center);

  final CompassArm arm;
  final int index;

  bool get isCenter => arm == CompassArm.center;

  /// The slot on the grid the position map draws: the center at (0, 0),
  /// x growing to the right and y growing down.
  ({int x, int y}) get grid => switch (arm) {
    CompassArm.center => (x: 0, y: 0),
    CompassArm.up => (x: 0, y: -(index + 1)),
    CompassArm.down => (x: 0, y: index + 1),
    CompassArm.right => (x: index + 1, y: 0),
    CompassArm.left => (x: -(index + 1), y: 0),
  };

  @override
  bool operator ==(Object other) =>
      other is CompassSlot && other.arm == arm && other.index == index;

  @override
  int get hashCode => Object.hash(arm, index);

  @override
  String toString() => isCenter ? 'center' : '${arm.name}[$index]';
}

const _sides = [
  CompassArm.up,
  CompassArm.right,
  CompassArm.down,
  CompassArm.left,
];

class CompassLayout {
  const CompassLayout({
    this.center = CompassView.home,
    this.up = const [],
    this.right = const [],
    this.down = const [],
    this.left = const [CompassView.menu],
  });

  final CompassView center;
  final List<CompassView> up;
  final List<CompassView> right;
  final List<CompassView> down;
  final List<CompassView> left;

  /// Anything unreadable is the default layout, which an empty value also
  /// is. A side past [compassSideLimit] keeps its first views. A kind
  /// placed twice, or the same dashboard view twice, keeps its first
  /// place, center first, then up, right, down and left.
  factory CompassLayout.decode(String raw) {
    if (raw.trim().isEmpty) return const CompassLayout();
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return const CompassLayout();
      final seen = <String>{};
      final center = CompassView.fromJson(map['center']) ?? CompassView.home;
      seen.add(center.key);
      List<CompassView> side(Object? list) {
        final out = <CompassView>[];
        if (list is! List) return out;
        for (final item in list) {
          final view = CompassView.fromJson(item);
          if (view == null || !seen.add(view.key)) continue;
          if (out.length < compassSideLimit) out.add(view);
        }
        return out;
      }

      return CompassLayout(
        center: center,
        up: side(map['up']),
        right: side(map['right']),
        down: side(map['down']),
        left: side(map['left']),
      );
    } catch (_) {
      return const CompassLayout();
    }
  }

  String encode() => jsonEncode({
    'center': center.toJson(),
    'up': [for (final v in up) v.toJson()],
    'right': [for (final v in right) v.toJson()],
    'down': [for (final v in down) v.toJson()],
    'left': [for (final v in left) v.toJson()],
  });

  /// The views along [arm] out from the center, the center's one view for
  /// the center.
  List<CompassView> side(CompassArm arm) => switch (arm) {
    CompassArm.center => [center],
    CompassArm.up => up,
    CompassArm.right => right,
    CompassArm.down => down,
    CompassArm.left => left,
  };

  /// The view at [slot], or null for a slot past the end of its side.
  CompassView? viewAt(CompassSlot slot) {
    if (slot.isCenter) return center;
    final views = side(slot.arm);
    return slot.index >= 0 && slot.index < views.length
        ? views[slot.index]
        : null;
  }

  /// Where [view] sits, or null when the layout does not hold it.
  CompassSlot? slotOf(CompassView view) {
    if (view.key == center.key) return CompassSlot.center;
    for (final arm in _sides) {
      final at = side(arm).indexWhere((v) => v.key == view.key);
      if (at >= 0) return CompassSlot(arm, at);
    }
    return null;
  }

  /// Every slot that holds a view, the center first.
  List<CompassSlot> get slots => [
    CompassSlot.center,
    for (final arm in _sides)
      for (var i = 0; i < side(arm).length; i++) CompassSlot(arm, i),
  ];

  /// Whether [view] is placed somewhere: that dashboard view, or for any
  /// other kind a view of that kind, so the add dialog leaves it out.
  bool holds(CompassView view) =>
      center.key == view.key ||
      [...up, ...right, ...down, ...left].any((v) => v.key == view.key);

  /// The layout with the start dashboard's view ([CompassView.home]) as
  /// the native dashboard at [path], for a kiosk whose start URL is a
  /// `ks://dashboard` link: that dashboard is drawn by the app, not loaded
  /// in the dashboard page. A view of the same dashboard placed elsewhere
  /// too goes, as a layout holds each view once.
  CompassLayout withNativeHome(String? path) {
    if (path == null || path.isEmpty || !holds(CompassView.home)) return this;
    final native = CompassView('native_dashboard', path: path);
    CompassView swap(CompassView view) =>
        view == CompassView.home ? native : view;
    final middle = swap(center);
    final seen = {middle.key};
    List<CompassView> side(List<CompassView> views) => [
      for (final view in views.map(swap))
        if (seen.add(view.key)) view,
    ];
    return CompassLayout(
      center: middle,
      up: side(up),
      right: side(right),
      down: side(down),
      left: side(left),
    );
  }

  /// Applies an active user's personal dashboard override to the layout:
  /// when the user picked a personal Native Dashboard ([nativePath]) or a
  /// personal WebView dashboard ([hasPersonalWebDashboard]), ensures the
  /// layout holds that view (placing it in the center when not already on a
  /// slot, even if the kiosk's default Compass center is another explicit
  /// native dashboard).
  CompassLayout withPersonalDashboard({
    required String? nativePath,
    required bool hasPersonalObjectOverride,
  }) {
    if (!hasPersonalObjectOverride) return withNativeHome(nativePath);
    if (nativePath != null && nativePath.isNotEmpty) {
      final personal = CompassView('native_dashboard', path: nativePath);
      if (holds(personal)) return this;
      final seen = {personal.key};
      List<CompassView> side(List<CompassView> views) => [
        for (final view in views)
          if (seen.add(view.key)) view,
      ];
      return CompassLayout(
        center: personal,
        up: side(up),
        right: side(right),
        down: side(down),
        left: side(left),
      );
    }
    // Personal dashboard is a Home Assistant Lovelace view or Custom Page.
    if (holds(CompassView.home)) return this;
    if (center.isDashboard) return this;
    final seen = {CompassView.home.key};
    List<CompassView> side(List<CompassView> views) => [
      for (final view in views)
        if (seen.add(view.key)) view,
    ];
    return CompassLayout(
      center: CompassView.home,
      up: side(up),
      right: side(right),
      down: side(down),
      left: side(left),
    );
  }

  /// Filters side arm views using [allow], collapsing remaining views inward
  /// toward the center so disallowed views leave no empty slots or extra
  /// swipe distance.
  CompassLayout whereSidesAllowed(bool Function(CompassView view) allow) {
    if ([...up, ...right, ...down, ...left].every(allow)) return this;
    return CompassLayout(
      center: center,
      up: [
        for (final v in up)
          if (allow(v)) v,
      ],
      right: [
        for (final v in right)
          if (allow(v)) v,
      ],
      down: [
        for (final v in down)
          if (allow(v)) v,
      ],
      left: [
        for (final v in left)
          if (allow(v)) v,
      ],
    );
  }

  /// The layout without the native dashboards that are not among [paths],
  /// the paths of the ones the kiosk has: such a view has nothing to draw
  /// (issue #1785). One in the center gives way to the dashboard the kiosk
  /// starts on and one on a side goes. Unchanged, the same object, when
  /// every native dashboard placed is there.
  CompassLayout withNativesAmong(Set<String> paths) {
    bool gone(CompassView view) =>
        view.isNative && !paths.contains(view.nativeDashboard);
    if (!slots.any((slot) => gone(viewAt(slot)!))) return this;
    final middle = gone(center) ? CompassView.home : center;
    // The start dashboard placed on a side too goes, as a layout holds
    // each view once.
    List<CompassView> side(List<CompassView> views) => [
      for (final view in views)
        if (!gone(view) && view != middle) view,
    ];
    return CompassLayout(
      center: middle,
      up: side(up),
      right: side(right),
      down: side(down),
      left: side(left),
    );
  }

  /// Every dashboard view placed, the center first.
  List<CompassView> get dashboards => [
    for (final slot in slots)
      if (viewAt(slot) case final view? when view.isDashboard) view,
  ];

  /// The layout with a Menu somewhere, for a kiosk that would otherwise
  /// have no way back into Settings: at the end of the first side with
  /// room, left first. With every side full the left side's last view
  /// gives way to it.
  CompassLayout withMenu() {
    if (holds(CompassView.menu)) return this;
    for (final arm in const [
      CompassArm.left,
      CompassArm.right,
      CompassArm.up,
      CompassArm.down,
    ]) {
      final views = side(arm);
      if (views.length < compassSideLimit) {
        return withSide(arm, [...views, CompassView.menu]);
      }
    }
    return withSide(CompassArm.left, [left.first, CompassView.menu]);
  }

  /// The slot [move] leads to from [from], skipping views [available]
  /// says cannot show right now, or null when nothing lies that way. Out
  /// along a side the next view out, back toward the center the next view
  /// in, and from the center the first view of that side. A move across a
  /// side (up while on the right) leads nowhere.
  ///
  /// With [loop] a move past the last view of a side goes on to the
  /// outermost view of the opposite side. It takes views on both sides:
  /// the end of a row with nothing opposite stays the end, so the center
  /// never leads around.
  CompassSlot? step(
    CompassSlot from,
    CompassMove move, {
    bool loop = false,
    bool Function(CompassView view)? available,
  }) {
    bool ok(CompassSlot slot) {
      final view = viewAt(slot);
      return view != null && (available?.call(view) ?? true);
    }

    final outArm = switch (move) {
      CompassMove.up => CompassArm.up,
      CompassMove.right => CompassArm.right,
      CompassMove.down => CompassArm.down,
      CompassMove.left => CompassArm.left,
    };
    final backArm = switch (move) {
      CompassMove.up => CompassArm.down,
      CompassMove.right => CompassArm.left,
      CompassMove.down => CompassArm.up,
      CompassMove.left => CompassArm.right,
    };
    if (from.isCenter || from.arm == outArm) {
      final start = from.isCenter ? 0 : from.index + 1;
      final views = side(outArm);
      for (var i = start; i < views.length; i++) {
        final slot = CompassSlot(outArm, i);
        if (ok(slot)) return slot;
      }
      if (loop && !from.isCenter) {
        for (var i = side(backArm).length - 1; i >= 0; i--) {
          final slot = CompassSlot(backArm, i);
          if (ok(slot)) return slot;
        }
      }
      return null;
    }
    if (from.arm == backArm) {
      for (var i = from.index - 1; i >= 0; i--) {
        final slot = CompassSlot(backArm, i);
        if (ok(slot)) return slot;
      }
      // The center always shows: it is the view the kiosk rests on.
      return CompassSlot.center;
    }
    return null;
  }

  CompassLayout copyWith({
    CompassView? center,
    List<CompassView>? up,
    List<CompassView>? right,
    List<CompassView>? down,
    List<CompassView>? left,
  }) => CompassLayout(
    center: center ?? this.center,
    up: up ?? this.up,
    right: right ?? this.right,
    down: down ?? this.down,
    left: left ?? this.left,
  );

  /// The layout with [view] at [slot] in place of what was there.
  CompassLayout withViewAt(CompassSlot slot, CompassView view) {
    if (slot.isCenter) return copyWith(center: view);
    final views = [...side(slot.arm)];
    views[slot.index] = view;
    return withSide(slot.arm, views);
  }

  /// The layout with [arm]'s views replaced by [views].
  CompassLayout withSide(CompassArm arm, List<CompassView> views) =>
      switch (arm) {
        CompassArm.center => copyWith(center: views.first),
        CompassArm.up => copyWith(up: views),
        CompassArm.right => copyWith(right: views),
        CompassArm.down => copyWith(down: views),
        CompassArm.left => copyWith(left: views),
      };
}

/// The value check for nav.compass_layout: any readable layout passes,
/// and so does an empty one. Writes are normalized by
/// [normalizeCompassLayout], which drops what the layout cannot hold.
String? validateCompassLayout(Object? value) {
  if (value is! String) return 'must be a string';
  if (value.trim().isEmpty) return null;
  try {
    final map = jsonDecode(value);
    if (map is! Map) return 'must be a JSON object';
  } catch (_) {
    return 'must be JSON';
  }
  return null;
}

/// Stores the layout the way [CompassLayout.decode] reads it: sides over
/// the limit trimmed, repeats and unknown kinds dropped.
Object normalizeCompassLayout(Object value) {
  if (value is! String || value.trim().isEmpty) return value;
  return CompassLayout.decode(value).encode();
}
