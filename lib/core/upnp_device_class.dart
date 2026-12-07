// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

/// What a host said it is in the standard UPnP vocabulary, for a row no spec
/// claimed.
///
/// The SSDP search targets every router, television and NAS answers —
/// `upnp:rootdevice`, `InternetGatewayDevice:1`, `MediaRenderer:1` — are not
/// evidence of any product, and the spec matcher refuses to let them name
/// one. They are still true, and they are the most useful thing an unmatched
/// host has said: "a router" is an honest row, where the raw
/// `uuid:5f9ec1b3-…` the list used to print is not a description of anything.
enum UpnpDeviceClass {
  router('Router', Icons.router_outlined),
  mediaRenderer('Media player', Icons.speaker_group_outlined),
  mediaServer('Media server', Icons.storage_outlined),
  castTarget('TV or streaming device', Icons.tv_outlined),
  printer('Printer', Icons.print_outlined),
  generic('UPnP device', Icons.devices_other_outlined);

  final String label;
  final IconData icon;

  const UpnpDeviceClass(this.label, this.icon);

  /// The most specific class [ssdpTargets] names, or null when none of them
  /// is a UPnP announcement at all.
  ///
  /// Most specific first, because one host answers several: a router is also
  /// a root device, and a television is a root device, a renderer and a DIAL
  /// target at once. A gateway wins over the media classes — a router that
  /// also serves a USB disk over DLNA is still the router.
  static UpnpDeviceClass? of(Iterable<String> ssdpTargets) {
    final targets = [for (final t in ssdpTargets) t.toLowerCase()];
    bool any(bool Function(String) test) => targets.any(test);
    if (any(
      (t) =>
          t.contains(':device:internetgatewaydevice:') ||
          t.contains(':device:wandevice:') ||
          t.contains(':device:wanconnectiondevice:') ||
          t.contains(':service:wanipconnection:') ||
          t.contains(':service:wanpppconnection:'),
    )) {
      return router;
    }
    if (any((t) => t.contains(':device:printer:'))) return printer;
    if (any((t) => t.startsWith('urn:dial-multiscreen-org:'))) {
      return castTarget;
    }
    if (any((t) => t.contains(':device:mediarenderer:'))) return mediaRenderer;
    if (any((t) => t.contains(':device:mediaserver:'))) return mediaServer;
    if (any(
      (t) =>
          t == 'upnp:rootdevice' ||
          t.startsWith('urn:schemas-upnp-org:') ||
          t.startsWith('uuid:'),
    )) {
      return generic;
    }
    return null;
  }
}
