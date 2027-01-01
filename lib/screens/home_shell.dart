// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/serial_port_provider.dart';
import '../widgets/content_width.dart';
import 'groups_screen.dart';
import 'radio_screen.dart';
import 'saved_devices_screen.dart';
import 'scan_screen.dart';
import 'usb_scan_screen.dart';
import 'wifi_scan_screen.dart';

/// The app's top-level destinations.
///
/// Devices arrive by two different radios and are worth keeping afterwards,
/// which is three jobs and used to be one screen: a BLE scan with a saved-device
/// footer and nowhere at all for Wi-Fi hardware. A bottom bar makes each one
/// reachable in a tap and gives Wi-Fi somewhere to live. Groups sits between
/// Saved and Wi-Fi: it is built *from* the saved devices, and it is the tab
/// where acting on several of them at once lives.
///
/// USB is the third way a device arrives — a programming cable, with a radio
/// on the far end — so it sits with the other two, before Radio, which is
/// where plans are made rather than where devices are found. Six is one past
/// the five Material suggests for a bottom bar; they fit a phone because each
/// label is one short word, and a seventh needs a different home.
///
/// USB is only there where a cable can be used. On an iPhone, which gives
/// apps no route to a serial adapter, the tab was a sixth of the bar spent on
/// a screen that could only say "not here"; it is left out, and the Radio tab
/// says what works instead (see `RadioScreen`).
///
/// On a wide window — a tablet, a desktop — the bar becomes a rail down the
/// leading edge and the tab's content keeps to a readable column, rather
/// than a phone layout stretched across thirteen inches.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  /// The narrowest window that gets the rail. Material's "expanded" width
  /// class: tablets in landscape, and the larger ones in portrait.
  static const double railMinWidth = 840;

  /// The widest a tab's content is drawn, centred in whatever is left; the
  /// same column pushed screens keep to (see [CappedContentWidth]).
  static const double maxContentWidth = kMaxContentWidth;

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

/// The tabs, by name rather than position: which positions exist depends on
/// the platform, so nothing may compare against a bare index.
enum _Tab {
  nearby(
    'Nearby',
    Icons.bluetooth_searching_outlined,
    Icons.bluetooth_searching,
  ),
  saved('Saved', Icons.memory_outlined, Icons.memory),
  groups('Groups', Icons.workspaces_outlined, Icons.workspaces),
  wifi('Wi-Fi', Icons.wifi_find_outlined, Icons.wifi_find),
  usb('USB', Icons.usb_outlined, Icons.usb),
  radio(
    'Radio',
    Icons.settings_input_antenna_outlined,
    Icons.settings_input_antenna,
  );

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const _Tab(this.label, this.icon, this.selectedIcon);
}

class _HomeShellState extends ConsumerState<HomeShell> {
  _Tab _current = _Tab.nearby;

  /// Keeps the tabs' state when the window crosses the rail threshold — a
  /// tablet being turned — which moves them to a different place in the tree.
  final GlobalKey _tabsKey = GlobalKey(debugLabel: 'home shell tabs');

  @override
  Widget build(BuildContext context) {
    final usbHere = ref.watch(
      serialPortServiceProvider.select((s) => s.availability.supported),
    );
    final tabs = [
      for (final tab in _Tab.values)
        if (tab != _Tab.usb || usbHere) tab,
    ];
    // Only reachable if the serial service is swapped under a running app
    // (a test, a hot reload): the tab someone was on no longer exists.
    final current = tabs.contains(_current) ? _current : _Tab.nearby;
    final index = tabs.indexOf(current);
    void select(int i) => setState(() => _current = tabs[i]);

    // IndexedStack rather than swapping the child: each tab owns a scan in
    // progress and a list of results, and rebuilding those from scratch every
    // time someone glances at another tab would throw away a scan they are
    // in the middle of.
    //
    // Keeping a tab alive is not the same as letting it work, though. The BLE
    // scan runs continuously, and it is the most expensive thing this app
    // does; running it for a list that is three layers deep in a stack, behind
    // the Wi-Fi tab someone is reading, is spending battery on results nobody
    // can see. So the Nearby tab is told whether it is the visible one, and
    // pauses its radio when it is not — while keeping its state, which is why
    // the IndexedStack is here in the first place.
    //
    // Each child is keyed by its tab, so a tab appearing or leaving does not
    // hand one tab's state to its neighbour.
    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: HomeShell.maxContentWidth),
        child: IndexedStack(
          key: _tabsKey,
          index: index,
          children: [
            for (final tab in tabs)
              KeyedSubtree(
                key: ValueKey(tab),
                child: switch (tab) {
                  _Tab.nearby => ScanScreen(active: current == _Tab.nearby),
                  _Tab.saved => const SavedDevicesScreen(),
                  _Tab.groups => const GroupsScreen(),
                  _Tab.wifi => WifiScanScreen(active: current == _Tab.wifi),
                  _Tab.usb => UsbScanScreen(active: current == _Tab.usb),
                  _Tab.radio => const RadioScreen(),
                },
              ),
          ],
        ),
      ),
    );

    final wide = MediaQuery.sizeOf(context).width >= HomeShell.railMinWidth;
    final scheme = Theme.of(context).colorScheme;

    if (wide) {
      return Scaffold(
        // The tabs' own colour, so the margins either side of the content
        // column read as the same page rather than as a frame around it.
        backgroundColor: scheme.surface,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              onDestinationSelected: select,
              labelType: NavigationRailLabelType.all,
              // A wide window is not always a tall one (a large phone on its
              // side): the destinations scroll rather than overflow.
              scrollable: true,
              destinations: [
                for (final tab in tabs)
                  NavigationRailDestination(
                    icon: Icon(tab.icon),
                    selectedIcon: Icon(tab.selectedIcon),
                    label: Text(tab.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              // The rail has already kept clear of the leading safe area
              // (a notch, a rounded corner); the tabs must not inset for it
              // a second time.
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: Directionality.of(context) == TextDirection.ltr,
                removeRight: Directionality.of(context) == TextDirection.rtl,
                child: content,
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: scheme.surface,
      body: content,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: select,
        destinations: [
          for (final tab in tabs)
            NavigationDestination(
              icon: Icon(tab.icon),
              selectedIcon: Icon(tab.selectedIcon),
              label: tab.label,
            ),
        ],
      ),
    );
  }
}
