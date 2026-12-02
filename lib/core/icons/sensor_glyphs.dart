// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Glyphs for readings: environment, air quality, power. See README.md in this
// directory for why the tables are split by device domain.

import 'package:flutter/material.dart';

/// MDI names the sensor half of the catalogue asks for.
const Map<String, IconData> sensorGlyphs = {
  'mdi:heat-wave': Icons.waves,
  'mdi:thermometer': Icons.thermostat,
  'mdi:battery': Icons.battery_full,
  'mdi:water-percent': Icons.water_drop_outlined,
  'mdi:gauge': Icons.speed,
  'mdi:signal': Icons.signal_cellular_alt,
  // Material ships no radiation glyph, so radon gets the diffuse-particles
  // one — a gas hanging in the air, which is the true picture anyway.
  'mdi:radioactive': Icons.blur_on,
  'mdi:molecule-co2': Icons.co2,
  'mdi:water-thermometer': Icons.dew_point,
  // Airthings' ambient light reports raw counts, not lux, so its entity
  // carries an icon instead of an `illuminance` device class — same glyph
  // that class would have implied.
  'mdi:brightness-5': Icons.light_mode_outlined,
  // The commonest names the catalogue asks for beyond air quality — each of
  // these drew as the anonymous sensor glyph, so a board's firmware version,
  // ride mode and trip timer were three copies of one picture.
  'mdi:chip': Icons.memory,
  'mdi:information-outline': Icons.info_outline,
  'mdi:information': Icons.info_outline,
  'mdi:alarm-off': Icons.alarm_off,
  'mdi:state-machine': Icons.account_tree_outlined,
  'mdi:motion-sensor': Icons.directions_walk,
  'mdi:weather-windy': Icons.air,
  'mdi:timer-sand': Icons.hourglass_empty,
  'mdi:timer-play-outline': Icons.timer_outlined,
  'mdi:timer-stop-outline': Icons.timer_off_outlined,
  'mdi:progress-clock': Icons.schedule,
  'mdi:speedometer': Icons.speed,
  'mdi:map-marker-radius': Icons.share_location,
  'mdi:identifier': Icons.tag,
  'mdi:history': Icons.history,
  'mdi:heart-pulse': Icons.monitor_heart_outlined,
  'mdi:current-ac': Icons.electric_bolt,
  'mdi:sine-wave': Icons.graphic_eq,
  'mdi:waveform': Icons.graphic_eq,
  'mdi:format-text': Icons.text_fields,
  'mdi:format-list-numbered': Icons.format_list_numbered,
  'mdi:tape-measure': Icons.straighten,
  'mdi:propane-tank': Icons.propane_tank_outlined,
  'mdi:thermometer-alert': Icons.thermostat,
};
