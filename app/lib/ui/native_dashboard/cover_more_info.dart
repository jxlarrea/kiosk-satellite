import 'dart:async';

import 'package:flutter/material.dart';

import '../../managers/native_dashboards/entity_store.dart';
import 'dashboard_cards.dart';
import 'group_members.dart';

/// Home Assistant's cover features, by their `supported_features` bits.
const _open = 1, _close = 2, _setPosition = 4, _stop = 8;
const _openTilt = 16, _closeTilt = 32, _stopTilt = 64, _setTilt = 128;

bool _has(EntityState? s, int bits) => (s?.supportedFeatures ?? 0) & bits != 0;

/// Whether a cover takes a position: Home Assistant's SET_POSITION bit.
bool coverHasPosition(EntityState? s) => _has(s, _setPosition);

/// Whether a cover opens, closes or takes a position. One that does not
/// say what it supports does.
bool coverMoves(EntityState? s) =>
    s?.supportedFeatures == null ||
    _has(s, _open | _close | _setPosition | _stop);

/// Whether the slats of a cover tilt.
bool coverTilts(EntityState? s) =>
    _has(s, _openTilt | _closeTilt | _stopTilt | _setTilt);

/// Whether a cover's tilt takes a position, rather than only open or close.
bool coverHasTiltPosition(EntityState? s) => _has(s, _setTilt);

/// The tilt buttons a cover supports, in Home Assistant's order and with
/// its icons.
List<({String icon, String service, String fallback})> coverTiltButtons(
  EntityState? s,
) => [
  if (_has(s, _openTilt))
    (
      icon: 'mdi:arrow-top-right',
      service: 'open_cover_tilt',
      fallback: 'Open tilt',
    ),
  if (_has(s, _stopTilt))
    (icon: 'mdi:stop', service: 'stop_cover_tilt', fallback: 'Stop tilt'),
  if (_has(s, _closeTilt))
    (
      icon: 'mdi:arrow-bottom-left',
      service: 'close_cover_tilt',
      fallback: 'Close tilt',
    ),
];

/// How far open a cover's slats are, 0 closed to 1 open, or null when it
/// does not say.
double? coverTilt(EntityState? s) =>
    switch (s?.attributes['current_tilt_position']) {
      final num n => (n / 100).clamp(0, 1).toDouble(),
      _ => null,
    };

/// How far open a cover is, 0 closed to 1 open. One without a position is
/// at one end or the other, by its state.
double coverPosition(EntityState? s) =>
    switch (s?.attributes['current_position']) {
      final num n when coverHasPosition(s) => (n / 100).clamp(0, 1).toDouble(),
      _ => s == null || s.state == 'closed' ? 0 : 1,
    };

/// The service that opens the cover, or its slats when [tilt], as far as
/// [v], from 0 to 1. A cover that takes no position goes to the nearer
/// end.
(String, Map<String, Object?>?) coverSetService(
  EntityState? s,
  double v, {
  required bool tilt,
}) => tilt
    ? coverHasTiltPosition(s)
          ? (
              'cover.set_cover_tilt_position',
              {'tilt_position': (v * 100).round()},
            )
          : (v >= .5 ? 'cover.open_cover_tilt' : 'cover.close_cover_tilt', null)
    : coverHasPosition(s)
    ? ('cover.set_cover_position', {'position': (v * 100).round()})
    : (v >= .5 ? 'cover.open_cover' : 'cover.close_cover', null);

/// The covers of a group, each with its icon, its name and state and a
/// slider for its position, or for its [tilt] while the group's controls
/// set that. A cover without the one the sliders set has no slider. A tap
/// on a row opens the cover's own more info. Its icon does the same rather
/// than move the cover, so a stray tap never opens a garage door.
class CoverGroupMembers extends StatelessWidget {
  const CoverGroupMembers({
    super.key,
    required this.scope,
    required this.members,
    required this.tilt,
  });

  final CardScope scope;
  final List<String> members;
  final bool tilt;

  @override
  Widget build(BuildContext context) => GroupMemberList(
    members: members,
    row: (id) => GroupMemberRow(
      scope: scope,
      id: id,
      control: (s, color, width) {
        if (s == null || !(tilt ? coverHasTiltPosition(s) : coverMoves(s))) {
          return null;
        }
        final slats = coverTilt(s);
        return GroupMemberSlider(
          // One slider's drag never carries over to the other.
          key: ValueKey(tilt),
          width: width,
          enabled: !s.unavailable,
          child: FeatureSlider(
            scope: scope,
            value: tilt ? slats ?? 0 : coverPosition(s),
            unset: tilt && slats == null,
            color: color,
            onSet: (v) {
              final (service, data) = coverSetService(s, v, tilt: tilt);
              unawaited(
                scope.run({
                  'action': 'perform-action',
                  'perform_action': service,
                  'target': {'entity_id': id},
                  'data': ?data,
                }),
              );
            },
          ),
        );
      },
    ),
  );
}
