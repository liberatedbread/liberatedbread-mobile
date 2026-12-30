// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/temperature_display.dart';
import '../providers/temperature_unit_provider.dart';

/// Which unit temperatures are shown in.
class TemperatureUnitScreen extends ConsumerWidget {
  const TemperatureUnitScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Temperature units')),
    body: RadioGroup<TemperatureUnit>(
      groupValue: ref.watch(temperatureUnitProvider),
      onChanged: (unit) {
        if (unit != null) {
          ref.read(temperatureUnitProvider.notifier).choose(unit);
        }
      },
      child: ListView(
        children: [
          for (final unit in TemperatureUnit.values)
            RadioListTile(value: unit, title: Text(unit.label)),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Temperatures are set in the unit the device uses, with yours '
              'beside it. A device that lets its own setting choose the unit '
              'is shown as it is.',
            ),
          ),
        ],
      ),
    ),
  );
}
