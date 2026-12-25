// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Glyphs for things that switch, heat, blow or light up. See README.md in
// this directory for why the tables are split by device domain.

import 'package:flutter/material.dart';

import 'custom_glyphs.dart';

/// MDI names the lighting, plug and climate half of the catalogue asks for.
const Map<String, IconData> applianceGlyphs = {
  'mdi:lightbulb': Icons.lightbulb_outline,
  'mdi:fan': Icons.air_outlined,
  'mdi:air-purifier': CustomGlyphs.airPurifier,
  'mdi:air-filter': CustomGlyphs.airFilter,
  'mdi:power-plug': Icons.power_outlined,
  'mdi:radiator': Icons.thermostat_auto,
  'mdi:led-on': Icons.highlight_outlined,
  'mdi:bullhorn': Icons.campaign_outlined,
  'mdi:pot-steam': Icons.soup_kitchen_outlined,
  'mdi:pot': Icons.soup_kitchen_outlined,
  'mdi:stove': Icons.local_fire_department_outlined,
  'mdi:fire': Icons.local_fire_department_outlined,
  'mdi:kettle': Icons.coffee_maker_outlined,
  'mdi:lock': Icons.lock_outline,
  'mdi:lock-open-variant': Icons.lock_open,
  'mdi:sleep': Icons.bedtime_outlined,
  'mdi:power-sleep': Icons.bedtime_outlined,
  'mdi:power-socket': Icons.outlet_outlined,
  'mdi:camera': Icons.photo_camera_outlined,
  'mdi:thermostat-auto': Icons.thermostat_auto,
  'mdi:robot-vacuum': Icons.cleaning_services_outlined,
  'mdi:robot-vacuum-variant': Icons.cleaning_services_outlined,
  'mdi:printer': Icons.print_outlined,
  'mdi:leaf': Icons.eco_outlined,
  'mdi:palette': Icons.palette_outlined,
  'mdi:ev-station': Icons.ev_station_outlined,
  'mdi:garage-variant': Icons.garage_outlined,
  'mdi:restart': Icons.restart_alt,
};
