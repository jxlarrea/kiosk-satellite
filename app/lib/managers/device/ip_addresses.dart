import 'dart:io';

import 'device_details.dart';

/// One address family as the entities report it (issue #213).
///
/// The raw reading is a map of interface name to the addresses on it. The
/// ESPHome protocol has no attributes, so each detail becomes its own text
/// sensor. The reading is summarized here, once, so the sensors and the
/// remote admin can never disagree about which address leads or how an
/// interface is spelled.
class IpFamily {
  const IpFamily({
    required this.primary,
    required this.byInterface,
    required this.others,
  });

  /// The address the sensor's state carries; empty when the device has no
  /// address of this family, which Home Assistant reads as unknown.
  final String primary;

  /// Every address, keyed by the interface it belongs to.
  final Map<String, List<String>> byInterface;

  /// Every address except [primary].
  final List<String> others;

  /// The interface map as one line, for a surface that can only carry a
  /// string: `wlan0: 192.168.1.5; eth0: 10.0.0.2`. Home Assistant refuses a
  /// state longer than 255 characters, so a device with more addresses than
  /// that loses whole interfaces off the end rather than the whole reading.
  String get oneLine {
    final parts = [
      for (final entry in byInterface.entries)
        if (entry.value.isNotEmpty) '${entry.key}: ${entry.value.join(", ")}',
    ];
    var line = parts.join('; ');
    while (line.length > 255 && parts.length > 1) {
      parts.removeLast();
      line = '${parts.join('; ')}; ...';
    }
    return line.length > 255 ? '${line.substring(0, 252)}...' : line;
  }
}

/// Every non-loopback address of [type], keyed by interface name, with the
/// default network's interface first and VPNs and point-to-point links last
/// unless [preferVpn] puts active VPN tunnels first (see [orderInterfaces]).
/// Link-local addresses are included. Throws when the platform cannot list
/// interfaces.
Future<Map<String, List<String>>> listAddresses(
  InternetAddressType type, {
  bool preferVpn = false,
}) async {
  final interfaces = await NetworkInterface.list(
    type: type,
    includeLoopback: false,
    includeLinkLocal: true,
  );
  final byInterface = {
    for (final interface in interfaces)
      if (interface.addresses.isNotEmpty)
        interface.name: [
          for (final address in interface.addresses) address.address,
        ],
  };
  final order = await DeviceDetails.interfaceOrder(preferVpn: preferVpn);
  if (order == null) return byInterface;
  return orderInterfaces(
    byInterface,
    preferred: order.preferred,
    last: order.last,
  );
}

/// The IPv4 address the network reaches the device on, or null when there is
/// none. With [preferVpn] false (the default, used by local DLNA and Cast
/// callbacks), physical LAN interfaces lead. With [preferVpn] true, active
/// VPN interfaces lead. A 169.254 address is skipped: it means DHCP failed
/// and routes nowhere. Throws when the platform cannot list interfaces.
Future<String?> lanIpv4({bool preferVpn = false}) async {
  for (final addresses in (await listAddresses(
    InternetAddressType.IPv4,
    preferVpn: preferVpn,
  )).values) {
    for (final address in addresses) {
      if (!address.startsWith('169.254.')) return address;
    }
  }
  return null;
}

/// Every usable non-loopback, non-link-local IPv4 address from a
/// `getIpAddresses` `ipv4` map, preserving interface priority order.
List<String> routableIpv4Addresses(Object? raw) {
  final out = <String>[];
  if (raw is! Map) return out;
  for (final entry in raw.entries) {
    final list = entry.value;
    if (list is! List) continue;
    for (final item in list) {
      final addr = '$item'.trim();
      if (addr.isEmpty ||
          addr == '0.0.0.0' ||
          addr.startsWith('127.') ||
          addr.startsWith('169.254.')) {
        continue;
      }
      if (!out.contains(addr)) out.add(addr);
    }
  }
  return out;
}

/// [byInterface] reordered so the interface that carries the device's
/// address comes first (issue #1371). The [preferred] interfaces lead in the
/// order given, the ones in [last] trail and every other keeps its place in
/// between. Interface order alone put a OnePlus's `vgate0`, a point-to-point
/// link with a 172.30 address, ahead of `wlan0`.
Map<String, List<String>> orderInterfaces(
  Map<String, List<String>> byInterface, {
  List<String> preferred = const [],
  List<String> last = const [],
}) {
  int group(String name) => preferred.contains(name)
      ? 0
      : last.contains(name)
      ? 2
      : 1;
  final names = byInterface.keys.toList();
  final position = {for (var i = 0; i < names.length; i++) names[i]: i};
  names.sort((a, b) {
    final byGroup = group(a).compareTo(group(b));
    if (byGroup != 0) return byGroup;
    if (group(a) == 0) {
      return preferred.indexOf(a).compareTo(preferred.indexOf(b));
    }
    return position[a]!.compareTo(position[b]!);
  });
  return {for (final name in names) name: byInterface[name]!};
}

/// Summarizes one family of the `getIpAddresses` reading.
///
/// [preferGlobal] is for IPv6: an interface lists its link-local `fe80::`
/// address before the routable one, and the routable one is what a person
/// means by "the device's address", so it takes the state slot whenever the
/// device has one.
IpFamily summarizeIpFamily(Object? raw, {required bool preferGlobal}) {
  final byInterface = <String, List<String>>{
    if (raw is Map)
      for (final entry in raw.entries)
        if (entry.value is List)
          '${entry.key}': [
            // Dart reports IPv6 addresses with their scope id suffix
            // ("fd42::1%9", "fe80::1%wlan0"); the interface is already named
            // by the key, so the suffix is only noise in Home Assistant.
            for (final address in entry.value as List)
              if ('$address'.split('%').first.isNotEmpty)
                '$address'.split('%').first,
          ],
  };
  final all = [for (final addresses in byInterface.values) ...addresses];
  var primary = all.isEmpty ? '' : all.first;
  if (preferGlobal) {
    primary = all.firstWhere(
      (a) => !a.startsWith('fe80'),
      orElse: () => primary,
    );
  }
  return IpFamily(
    primary: primary,
    byInterface: byInterface,
    others: [
      for (final address in all)
        if (address != primary) address,
    ],
  );
}
