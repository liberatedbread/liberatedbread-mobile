// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Glyphs for a remote control: power, navigation, playback, inputs. See
// README.md in this directory for why the tables are split by device domain.

import 'package:flutter/material.dart';

/// MDI names the Roku spec's remote buttons ask for, and the vocabulary any
/// other remote would draw from.
const Map<String, IconData> remoteGlyphs = {
  'mdi:power': Icons.power_settings_new,
  'mdi:power-off': Icons.power_off,
  'mdi:arrow-u-left-top': Icons.undo,
  'mdi:home': Icons.home_outlined,
  'mdi:chevron-up': Icons.keyboard_arrow_up,
  'mdi:chevron-down': Icons.keyboard_arrow_down,
  'mdi:chevron-left': Icons.keyboard_arrow_left,
  'mdi:chevron-right': Icons.keyboard_arrow_right,
  'mdi:replay': Icons.replay,
  // The medical asterisk is the one asterisk in the Material font, and an
  // asterisk is exactly what Roku's Options key looks like.
  'mdi:asterisk': Icons.emergency,
  'mdi:rewind': Icons.fast_rewind,
  'mdi:play-pause': Icons.play_arrow,
  'mdi:fast-forward': Icons.fast_forward,
  // The discrete transport keys most sets carry beside (or instead of) a
  // combined play/pause. Without these they were wide labelled buttons in the
  // transport row, which is built for icons.
  'mdi:play': Icons.play_arrow,
  'mdi:pause': Icons.pause,
  'mdi:stop': Icons.stop,
  'mdi:skip-next': Icons.skip_next,
  'mdi:skip-previous': Icons.skip_previous,
  'mdi:record': Icons.fiber_manual_record,
  'mdi:record-rec': Icons.fiber_manual_record,
  'mdi:power-standby': Icons.power_settings_new,
  'mdi:volume-plus': Icons.volume_up,
  'mdi:volume-minus': Icons.volume_down,
  'mdi:volume-mute': Icons.volume_off,
  'mdi:chevron-double-up': Icons.keyboard_double_arrow_up,
  'mdi:chevron-double-down': Icons.keyboard_double_arrow_down,
  'mdi:magnify': Icons.search,
  'mdi:remote': Icons.settings_remote,
  'mdi:apps': Icons.apps,
  'mdi:hdmi-port': Icons.settings_input_hdmi,
  'mdi:video-input-component': Icons.settings_input_component,
  'mdi:antenna': Icons.settings_input_antenna,
  'mdi:keyboard': Icons.keyboard_outlined,
  // The rest of what TV and receiver specs ask for most. Keys with a glyph
  // here draw it beside their name; without one they were bare labels.
  'mdi:volume-high': Icons.volume_up,
  'mdi:volume-off': Icons.volume_off,
  'mdi:video-input-hdmi': Icons.settings_input_hdmi,
  'mdi:television': Icons.tv,
  'mdi:television-classic': Icons.tv,
  'mdi:television-guide': Icons.menu_book_outlined,
  'mdi:menu': Icons.menu,
  'mdi:exit-to-app': Icons.exit_to_app,
  'mdi:star-outline': Icons.star_outline,
  'mdi:equalizer': Icons.equalizer,
  'mdi:dots-horizontal-circle-outline': Icons.more_horiz,
  'mdi:closed-caption': Icons.closed_caption_outlined,
  'mdi:subtitles': Icons.subtitles_outlined,
  'mdi:subtitles-outline': Icons.subtitles_outlined,
  'mdi:close': Icons.close,
  'mdi:close-box-outline': Icons.cancel_presentation_outlined,
  'mdi:aspect-ratio': Icons.aspect_ratio,
  'mdi:music': Icons.music_note,
  'mdi:microphone': Icons.mic_none,
  'mdi:headphones': Icons.headphones,
  'mdi:web': Icons.language,
  'mdi:tune': Icons.tune,
  'mdi:eye': Icons.visibility_outlined,
  'mdi:eye-off': Icons.visibility_off_outlined,
  'mdi:help-circle-outline': Icons.help_outline,
  'mdi:playlist-play': Icons.playlist_play,
  'mdi:surround-sound': Icons.surround_sound_outlined,
};
