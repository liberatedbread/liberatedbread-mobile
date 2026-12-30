// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Writing a plan as a file CHIRP can open, and reading one CHIRP wrote.
//
// The column names, value spellings and number formats below were read off
// CHIRP's own generic-CSV driver rather than remembered: `Memory.CSV_FORMAT`
// and `Memory.to_csv()` in chirp_common.py, and `CSVRadio.ATTR_MAP` in
// drivers/generic_csv.py. Only facts are used -- no CHIRP code is copied.
// CHIRP is GPL-3.0 and this crate is Apache-2.0, so that distinction is the
// whole reason this file is written from the format rather than from the
// implementation.

import 'dart:math' show max;

import '../core/error_text.dart';
import '../core/frequency.dart';
import '../models/radio_channel.dart';
import '../models/radio_profile.dart';

/// The columns CHIRP writes, minus `Power`.
///
/// `Power` is deliberately absent. CHIRP parses that cell with `parse_power`,
/// which rejects an empty string outright and fails the whole row -- and this
/// app models power as high/low, not as watts, so any number it wrote would
/// be one the user never chose. An absent column is the documented way to say
/// "not specified": CHIRP skips headers it was not given and then applies its
/// own default power. The four trailing D-STAR columns are kept because a
/// real CHIRP export has them, which keeps a diff against one readable.
const List<String> chirpCsvHeader = [
  'Location',
  'Name',
  'Frequency',
  'Duplex',
  'Offset',
  'Tone',
  'rToneFreq',
  'cToneFreq',
  'DtcsCode',
  'DtcsPolarity',
  'RxDtcsCode',
  'CrossMode',
  'Mode',
  'TStep',
  'Skip',
  'Comment',
  'URCALL',
  'RPT1CALL',
  'RPT2CALL',
  'DVCODE',
];

/// CHIRP's own defaults for cells this app has nothing to say about, so an
/// exported row reads like one CHIRP wrote.
const String _defaultTone = '88.5';
const String _defaultDtcs = '023';
const String _defaultCrossMode = 'Tone->Tone';
const String _defaultTuningStep = '5.00';

/// CHIRP writes CRLF: Python's csv writer defaults to it and the file is
/// opened with `newline=''`, so the terminator reaches the file untouched.
const String _lineEnding = '\r\n';

/// Format Hz the way CHIRP's `format_freq` does: whole megahertz, a dot, and
/// exactly six digits of hertz.
String chirpFrequency(int hz) {
  final magnitude = hz.abs();
  final whole = magnitude ~/ 1000000;
  final fraction = (magnitude % 1000000).toString().padLeft(6, '0');
  return '$whole.$fraction';
}

/// Encode [channels] as a CHIRP generic CSV document.
///
/// Slots are numbered as [profile]'s radio numbers them, which is what the
/// plan screen shows and where the app writes them: from its
/// [RadioProfile.firstPlanSlot], 31 on the UV-5G Mini. CHIRP holds that
/// radio's 1-30 as its fixed GMRS channels and will not change their
/// frequencies, so a plan numbered from 1 landed on them in an import.
/// Without a [profile] the file names no radio and counts from 1.
String encodeChirpCsv(List<RadioChannel> channels, {RadioProfile? profile}) {
  final first = profile?.firstPlanSlot ?? 1;
  final buffer = StringBuffer()
    ..write(_csvRow(chirpCsvHeader))
    ..write(_lineEnding);
  for (var i = 0; i < channels.length; i++) {
    buffer
      ..write(_csvRow(chirpRow(channels[i], location: first + i)))
      ..write(_lineEnding);
  }
  return buffer.toString();
}

/// One channel as the cells of a CHIRP row.
List<String> chirpRow(RadioChannel channel, {required int location}) {
  final tone = _toneCells(channel);
  return [
    '$location',
    channel.name,
    chirpFrequency(channel.rxFreqHz),
    _duplex(channel),
    chirpFrequency(channel.offsetHz.abs()),
    tone.mode,
    tone.rTone,
    tone.cTone,
    tone.dtcs,
    tone.polarity,
    tone.rxDtcs,
    tone.crossMode,
    channel.mode.chirpName,
    _defaultTuningStep,
    // CHIRP's Skip column: an empty cell scans, 'S' skips, 'P' is a priority
    // scan this app has no notion of. The flag only ever comes off a radio,
    // so a plan read from one exports the owner's skips rather than losing
    // them in the file.
    channel.skip ? 'S' : '',
    channel.comment,
    '', '', '', '',
  ];
}

/// `off` for a receive-only memory, `+`/`-` for a repeater, empty for
/// simplex. `off` is what stops a radio keying on a channel it should only
/// listen to, so it takes priority over any offset the channel happens to
/// carry.
String _duplex(RadioChannel channel) {
  if (channel.rxOnly) return 'off';
  final offset = channel.offsetHz;
  if (offset == 0) return '';
  return offset > 0 ? '+' : '-';
}

/// Map this app's per-direction tones onto CHIRP's single `Tone` column.
///
/// The mapping, and why:
///
/// | transmit | receive        | Tone     | CrossMode    |
/// |----------|----------------|----------|--------------|
/// | none     | none           | ``       | default      |
/// | CTCSS    | none           | `Tone`   | default      |
/// | CTCSS    | same CTCSS     | `TSQL`   | default      |
/// | CTCSS    | other CTCSS    | `Cross`  | `Tone->Tone` |
/// | DCS      | none           | `Cross`  | `DTCS->`     |
/// | DCS      | same DCS code  | `DTCS`   | default      |
/// | DCS      | other DCS code | `Cross`  | `DTCS->DTCS` |
/// | none     | CTCSS          | `Cross`  | `->Tone`     |
/// | none     | DCS            | `Cross`  | `->DTCS`     |
/// | CTCSS    | DCS            | `Cross`  | `Tone->DTCS` |
/// | DCS      | CTCSS          | `Cross`  | `DTCS->Tone` |
///
/// `TSQL` and `DTCS` are single-value modes: CHIRP transmits and squelches on
/// `cToneFreq` alone in TSQL, and on `DtcsCode` alone in DTCS, ignoring the
/// other column. So a channel that sends 100.0 and listens for 107.2 must not
/// be written as TSQL -- CHIRP would import it as 107.2 both ways and the
/// repeater would never open. Two different values in one direction each is
/// what CHIRP's `Cross` mode is for, and `Tone->Tone` / `DTCS->DTCS` are
/// both modes it lists. Polarity does not come into it: DTCS reads
/// `DtcsPolarity` per direction, so 023 inverted out and 023 normal in is
/// still plain `DTCS`.
///
/// The row that looks surprising is DCS-out with nothing on receive. CHIRP's
/// plain `DTCS` mode squelches the receiver on the same code, and this app
/// does not turn receive squelch on by itself -- doing so silences every
/// station on the frequency that is not sending the code, which is a surprise
/// nobody asked for. The repeater clients follow the same rule when they read
/// a directory's receive-tone column, so the two agree.
({
  String mode,
  String rTone,
  String cTone,
  String dtcs,
  String polarity,
  String rxDtcs,
  String crossMode,
})
_toneCells(RadioChannel channel) {
  final tx = channel.txTone;
  final rx = channel.rxTone;

  String ctcss(ToneSetting tone) => tone.mode == ToneMode.ctcss
      ? _formatTone(tone.ctcssTenthHz)
      : _defaultTone;
  String dcs(ToneSetting tone) => tone.mode == ToneMode.dcs
      ? tone.dcsCode.toString().padLeft(3, '0')
      : _defaultDtcs;

  // Polarity is two characters: transmit, then receive. 'N' is normal, 'R'
  // inverted.
  final polarity =
      '${tx.mode == ToneMode.dcs && tx.dcsInverted ? 'R' : 'N'}'
      '${rx.mode == ToneMode.dcs && rx.dcsInverted ? 'R' : 'N'}';

  final cells = (
    rTone: ctcss(tx),
    cTone: ctcss(rx),
    dtcs: dcs(tx),
    polarity: polarity,
    rxDtcs: dcs(rx),
  );

  final (String mode, String crossMode) = switch ((tx.mode, rx.mode)) {
    (ToneMode.none, ToneMode.none) => ('', _defaultCrossMode),
    (ToneMode.ctcss, ToneMode.none) => ('Tone', _defaultCrossMode),
    (ToneMode.ctcss, ToneMode.ctcss) when tx.ctcssTenthHz == rx.ctcssTenthHz =>
      ('TSQL', _defaultCrossMode),
    (ToneMode.ctcss, ToneMode.ctcss) => ('Cross', 'Tone->Tone'),
    (ToneMode.dcs, ToneMode.dcs) when tx.dcsCode == rx.dcsCode => (
      'DTCS',
      _defaultCrossMode,
    ),
    (ToneMode.dcs, ToneMode.dcs) => ('Cross', 'DTCS->DTCS'),
    (ToneMode.dcs, ToneMode.none) => ('Cross', 'DTCS->'),
    (ToneMode.none, ToneMode.ctcss) => ('Cross', '->Tone'),
    (ToneMode.none, ToneMode.dcs) => ('Cross', '->DTCS'),
    (ToneMode.ctcss, ToneMode.dcs) => ('Cross', 'Tone->DTCS'),
    (ToneMode.dcs, ToneMode.ctcss) => ('Cross', 'DTCS->Tone'),
  };

  return (
    mode: mode,
    rTone: cells.rTone,
    cTone: cells.cTone,
    dtcs: cells.dtcs,
    polarity: cells.polarity,
    rxDtcs: cells.rxDtcs,
    crossMode: crossMode,
  );
}

/// Tenths of a Hz as CHIRP's one-decimal tone: 1072 becomes "107.2".
String _formatTone(int tenthHz) =>
    '${tenthHz ~/ 10}.${(tenthHz % 10).toString()}';

/// RFC 4180 quoting, which is also what Python's csv writer emits: quote only
/// when the cell contains a separator, a quote or a line break, and double an
/// embedded quote.
String _csvRow(List<String> cells) =>
    [for (final cell in cells) _csvCell(cell)].join(',');

String _csvCell(String value) {
  if (!value.contains(',') &&
      !value.contains('"') &&
      !value.contains('\n') &&
      !value.contains('\r')) {
    return value;
  }
  return '"${value.replaceAll('"', '""')}"';
}

/// A file that is no CHIRP CSV at all, as opposed to one with a bad row.
class ChirpCsvException extends MessageException {
  const ChirpCsvException(super.message);
}

/// What a CHIRP CSV held.
typedef ChirpImport = ({
  /// In the order of their `Location`.
  List<RadioChannel> channels,

  /// The rows left out: each one's number, counting the header as 1 as a
  /// spreadsheet does, and why.
  List<(int row, String reason)> skipped,
});

/// The columns that say what a channel does. A row that stops before one of
/// them is left out rather than read as having the cell empty, which for a
/// tone or a duplex would mean something.
const List<String> _meaningfulColumns = [
  'Frequency',
  'Duplex',
  'Offset',
  'Tone',
  'rToneFreq',
  'cToneFreq',
  'DtcsCode',
  'DtcsPolarity',
  'RxDtcsCode',
  'CrossMode',
  'Mode',
  'Skip',
];

/// Read a CHIRP generic CSV: the opposite of [encodeChirpCsv].
///
/// A row that says something a [RadioChannel] cannot hold is left out and
/// reported. It is never read as nearly the same channel: a lost tone or a
/// guessed offset is a channel that does not work, or that transmits
/// somewhere it should not.
ChirpImport decodeChirpCsv(String text) {
  final rows = _csvRows(text);
  final header = [
    for (final cell in rows.isEmpty ? const <String>[] : rows.first)
      cell.trim(),
  ];
  if (!header.contains('Frequency')) {
    throw const ChirpCsvException(
      'This is not a CHIRP CSV: it has no Frequency column.',
    );
  }
  final needed = _meaningfulColumns.map(header.indexOf).reduce(max);
  final read = <(int location, int row, RadioChannel channel)>[];
  final skipped = <(int, String)>[];
  for (final (i, cells) in rows.indexed.skip(1)) {
    if (cells.every((cell) => cell.trim().isEmpty)) continue;
    String cell(String column) {
      final at = header.indexOf(column);
      return at < 0 || at >= cells.length ? '' : cells[at].trim();
    }

    try {
      if (cells.length <= needed) throw const _RowProblem('it is cut short');
      read.add((
        int.tryParse(cell('Location')) ?? i,
        i,
        _channelOf(cell, name: cell('Name'), comment: cell('Comment')),
      ));
    } on _RowProblem catch (problem) {
      final name = cell('Name');
      skipped.add((i + 1, '${name.isEmpty ? '' : '$name: '}${problem.reason}'));
    }
  }
  read.sort(
    (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
  );
  return (
    channels: [for (final (_, _, channel) in read) channel],
    skipped: skipped,
  );
}

class _RowProblem implements Exception {
  final String reason;
  const _RowProblem(this.reason);
}

RadioChannel _channelOf(
  String Function(String column) cell, {
  required String name,
  required String comment,
}) {
  int frequency(String column) {
    final hz = parseMegahertzToHz(cell(column));
    if (hz != null && hz > 0) return hz;
    throw _RowProblem('its $column "${cell(column)}" is not a frequency');
  }

  final rx = frequency('Frequency');
  final duplex = cell('Duplex');
  final tx = switch (duplex) {
    '' || 'off' => rx,
    '+' => rx + frequency('Offset'),
    '-' => rx - frequency('Offset'),
    // The one case where the Offset cell is the frequency itself.
    'split' => frequency('Offset'),
    _ => throw _RowProblem('duplex "$duplex" is not one this app knows'),
  };
  if (tx <= 0) throw const _RowProblem('its offset is below 0 MHz');
  final (txTone, rxTone) = _tonesOf(cell);
  return RadioChannel(
    name: name,
    rxFreqHz: rx,
    txFreqHz: tx,
    rxOnly: duplex == 'off',
    // Nothing to send it on.
    txTone: duplex == 'off' ? ToneSetting.none : txTone,
    rxTone: rxTone,
    mode: switch (cell('Mode')) {
      '' || 'FM' => ChannelMode.fm,
      'NFM' => ChannelMode.nfm,
      final mode => throw _RowProblem('$mode channels are not supported'),
    },
    comment: comment,
    // 'P' is a priority scan, which is a scan.
    skip: switch (cell('Skip')) {
      '' || 'P' => false,
      'S' => true,
      final skip => throw _RowProblem('skip "$skip" is not one CHIRP uses'),
    },
  );
}

/// The transmit and receive tone of a row: [_toneCells] read backwards.
(ToneSetting tx, ToneSetting rx) _tonesOf(String Function(String column) cell) {
  ToneSetting ctcss(String column) {
    // 100.0 is read as a frequency is, digit by digit: here in units of
    // 0.000001 Hz, so a tenth is 100000 of them.
    final units = parseMegahertzToHz(cell(column));
    if (units != null && units % 100000 == 0) {
      final tenths = units ~/ 100000;
      if (ctcssTonesTenthHz.contains(tenths)) return ToneSetting.ctcss(tenths);
    }
    throw _RowProblem('its $column "${cell(column)}" is not a CTCSS tone');
  }

  ToneSetting dcs(String column, {required int direction}) {
    final code = int.tryParse(cell(column));
    if (code == null || !dcsCodes.contains(code)) {
      throw _RowProblem('its $column "${cell(column)}" is not a DCS code');
    }
    final polarity = cell('DtcsPolarity');
    if (!RegExp(r'^[NR]{2}$').hasMatch(polarity)) {
      throw _RowProblem('its DtcsPolarity "$polarity" cannot be read');
    }
    return ToneSetting.dcs(code, inverted: polarity[direction] == 'R');
  }

  final mode = cell('Tone');
  switch (mode) {
    case '':
      return (ToneSetting.none, ToneSetting.none);
    case 'Tone':
      return (ctcss('rToneFreq'), ToneSetting.none);
    case 'TSQL':
      final tone = ctcss('cToneFreq');
      return (tone, tone);
    case 'DTCS':
      return (dcs('DtcsCode', direction: 0), dcs('DtcsCode', direction: 1));
    case 'Cross':
      final cross = cell('CrossMode');
      if (cross.split('->') case [final tx, final rx]) {
        return (
          switch (tx) {
            '' => ToneSetting.none,
            'Tone' => ctcss('rToneFreq'),
            'DTCS' => dcs('DtcsCode', direction: 0),
            _ => throw _RowProblem('cross mode "$cross" is not supported'),
          },
          switch (rx) {
            '' => ToneSetting.none,
            'Tone' => ctcss('cToneFreq'),
            'DTCS' => dcs('RxDtcsCode', direction: 1),
            _ => throw _RowProblem('cross mode "$cross" is not supported'),
          },
        );
      }
      throw _RowProblem('cross mode "$cross" is not supported');
    default:
      // TSQL-R and DTCS-R among them, which open the squelch when the tone
      // is NOT there. No channel here can say that.
      throw _RowProblem('tone mode "$mode" is not supported');
  }
}

/// RFC 4180, with either line ending and an optional byte order mark.
List<List<String>> _csvRows(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  for (var i = text.startsWith('\uFEFF') ? 1 : 0; i < text.length; i++) {
    final char = text[i];
    if (quoted) {
      if (char != '"') {
        cell.write(char);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (char == '"' && cell.isEmpty) {
      quoted = true;
    } else if (char == ',') {
      endCell();
    } else if (char == '\n') {
      endCell();
      rows.add(row);
      row = [];
    } else if (char != '\r') {
      cell.write(char);
    }
  }
  if (quoted) {
    throw const ChirpCsvException(
      'This CSV is damaged: a quoted cell never ends.',
    );
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    endCell();
    rows.add(row);
  }
  return rows;
}
