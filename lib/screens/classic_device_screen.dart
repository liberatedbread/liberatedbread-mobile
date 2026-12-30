// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';

import '../providers/classic_link_provider.dart';
import '../widgets/classic_device_panel.dart';
import '../widgets/saved_record_actions.dart';

/// A device the system is paired with, driven over its serial stream.
class ClassicDeviceScreen extends StatelessWidget {
  final String address;
  final String name;
  final ClassicStreamProfile profile;

  const ClassicDeviceScreen({
    super.key,
    required this.address,
    required this.name,
    required this.profile,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: SavedTitle(savedBluetooth(address), fallback: name),
      actions: [DeviceMenuButton(savedBluetooth(address))],
    ),
    body: SafeArea(
      child: ClassicDevicePanel(address: address, name: name, profile: profile),
    ),
  );
}
