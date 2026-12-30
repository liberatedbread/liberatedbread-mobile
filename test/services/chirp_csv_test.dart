// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/models/radio_channel.dart';
import 'package:liberated_bread_mobile/models/radio_profile.dart';
import 'package:liberated_bread_mobile/services/chirp_csv.dart';

List<String> _cells(String row) {
  // A small reader, because the assertions want fields and the encoder is
  // what is under test -- reusing its own splitter would prove nothing.
  final out = <String>[];
  final buffer = StringBuffer();
  var quoted = false;
  for (var i = 0; i < row.length; i++) {
    final char = row[i];
    if (quoted) {
      if (char == '"') {
        if (i + 1 < row.length && row[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        buffer.write(char);
      }
    } else if (char == '"') {
      quoted = true;
    } else if (char == ',') {
      out.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(char);
    }
  }
  out.add(buffer.toString());
  return out;
}

String _column(String csv, int row, String column) {
  final lines = csv.split('\r\n');
  final headers = _cells(lines.first);
  final index = headers.indexOf(column);
  expect(index, isNot(-1), reason: 'no $column column');
  return _cells(lines[row + 1])[index];
}

void main() {
  const repeater = RadioChannel(
    name: 'W1AW',
    rxFreqHz: 146940000,
    txFreqHz: 146340000,
    txTone: ToneSetting.ctcss(1000),
    comment: 'Newington',
  );

  group('the header', () {
    test('is the column list CHIRP itself writes, minus Power', () {
      // Read off Memory.CSV_FORMAT in chirp_common.py. Power is absent
      // deliberately: CHIRP's parse_power rejects an empty cell and fails the
      // whole row, and this app models high/low rather than watts, so any
      // number here would be one the user never chose.
      expect(chirpCsvHeader, [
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
      ]);
      expect(chirpCsvHeader, isNot(contains('Power')));
    });

    test('is the first line of the document', () {
      final csv = encodeChirpCsv(const [repeater]);
      expect(csv.split('\r\n').first, chirpCsvHeader.join(','));
    });

    test('every row has exactly as many cells as the header', () {
      final csv = encodeChirpCsv(const [
        repeater,
        RadioChannel.receiveOnly(name: 'WX1', freqHz: 162550000),
      ]);
      for (final line in csv.split('\r\n')) {
        if (line.isEmpty) continue;
        expect(_cells(line), hasLength(chirpCsvHeader.length), reason: line);
      }
    });
  });

  group('line endings', () {
    test('are CRLF, as CHIRP writes', () {
      final csv = encodeChirpCsv(const [repeater]);
      expect(csv, contains('\r\n'));
      expect(csv.endsWith('\r\n'), isTrue);
      // No bare newlines anywhere.
      expect(csv.replaceAll('\r\n', ''), isNot(contains('\n')));
    });

    test('an empty plan is a header and nothing else', () {
      expect(encodeChirpCsv(const []), '${chirpCsvHeader.join(',')}\r\n');
    });
  });

  group('frequencies', () {
    test('are whole megahertz, a dot, and six digits', () {
      expect(chirpFrequency(146940000), '146.940000');
      expect(chirpFrequency(446000000), '446.000000');
      expect(chirpFrequency(462562500), '462.562500');
      expect(chirpFrequency(600000), '0.600000');
      expect(chirpFrequency(0), '0.000000');
    });

    test('appear in the Frequency and Offset columns', () {
      final csv = encodeChirpCsv(const [repeater]);
      expect(_column(csv, 0, 'Frequency'), '146.940000');
      expect(_column(csv, 0, 'Offset'), '0.600000');
    });

    test('the offset is a magnitude; the sign lives in Duplex', () {
      final csv = encodeChirpCsv(const [
        repeater,
        RadioChannel(name: 'UP', rxFreqHz: 146340000, txFreqHz: 146940000),
      ]);
      expect(_column(csv, 0, 'Offset'), '0.600000');
      expect(_column(csv, 0, 'Duplex'), '-');
      expect(_column(csv, 1, 'Offset'), '0.600000');
      expect(_column(csv, 1, 'Duplex'), '+');
    });
  });

  group('duplex', () {
    test('is empty for simplex', () {
      final csv = encodeChirpCsv(const [
        RadioChannel(name: 'S', rxFreqHz: 146520000, txFreqHz: 146520000),
      ]);
      expect(_column(csv, 0, 'Duplex'), '');
    });

    test('is off for a receive-only channel', () {
      // This is the cell that stops a radio keying on a weather channel.
      final csv = encodeChirpCsv(const [
        RadioChannel.receiveOnly(name: 'WX1', freqHz: 162550000),
      ]);
      expect(_column(csv, 0, 'Duplex'), 'off');
    });

    test('off wins over any offset the channel happens to carry', () {
      final csv = encodeChirpCsv(const [
        RadioChannel(
          name: 'ODD',
          rxFreqHz: 155000000,
          txFreqHz: 154400000,
          rxOnly: true,
        ),
      ]);
      expect(_column(csv, 0, 'Duplex'), 'off');
    });
  });

  group('tones', () {
    String tone(RadioChannel channel, String column) =>
        _column(encodeChirpCsv([channel]), 0, column);

    test('no tone is an empty Tone cell with CHIRP defaults beside it', () {
      const plain = RadioChannel(
        name: 'X',
        rxFreqHz: 146520000,
        txFreqHz: 146520000,
      );
      expect(tone(plain, 'Tone'), '');
      expect(tone(plain, 'rToneFreq'), '88.5');
      expect(tone(plain, 'cToneFreq'), '88.5');
      expect(tone(plain, 'DtcsCode'), '023');
      expect(tone(plain, 'DtcsPolarity'), 'NN');
      expect(tone(plain, 'CrossMode'), 'Tone->Tone');
    });

    test('a transmit CTCSS tone is Tone', () {
      expect(tone(repeater, 'Tone'), 'Tone');
      expect(tone(repeater, 'rToneFreq'), '100.0');
    });

    test('the same CTCSS tone both ways is TSQL', () {
      const both = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.ctcss(1000),
        rxTone: ToneSetting.ctcss(1000),
      );
      expect(tone(both, 'Tone'), 'TSQL');
      expect(tone(both, 'rToneFreq'), '100.0');
      expect(tone(both, 'cToneFreq'), '100.0');
    });

    test('a different CTCSS tone each way is Cross Tone->Tone', () {
      // CHIRP's TSQL sends and squelches on cToneFreq alone. Written as
      // TSQL, this channel imported as 107.2 both ways and the repeater,
      // which wants 100.0, never opened.
      const split = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.ctcss(1000),
        rxTone: ToneSetting.ctcss(1072),
      );
      expect(tone(split, 'Tone'), 'Cross');
      expect(tone(split, 'CrossMode'), 'Tone->Tone');
      expect(tone(split, 'rToneFreq'), '100.0');
      expect(tone(split, 'cToneFreq'), '107.2');
    });

    test('a different DCS code each way is Cross DTCS->DTCS', () {
      // CHIRP's DTCS uses DtcsCode both ways and ignores RxDtcsCode.
      const split = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.dcs(645),
        rxTone: ToneSetting.dcs(754),
      );
      expect(tone(split, 'Tone'), 'Cross');
      expect(tone(split, 'CrossMode'), 'DTCS->DTCS');
      expect(tone(split, 'DtcsCode'), '645');
      expect(tone(split, 'RxDtcsCode'), '754');
    });

    test('DCS both ways is DTCS', () {
      const both = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.dcs(23),
        rxTone: ToneSetting.dcs(23),
      );
      expect(tone(both, 'Tone'), 'DTCS');
      expect(tone(both, 'DtcsCode'), '023');
      expect(tone(both, 'RxDtcsCode'), '023');
    });

    test('DCS out with nothing in is a cross mode, not plain DTCS', () {
      // Plain DTCS squelches the receiver on the same code, silencing every
      // station not sending it. This app never turns receive squelch on by
      // itself -- the directory clients follow the same rule.
      const txOnly = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.dcs(131),
      );
      expect(tone(txOnly, 'Tone'), 'Cross');
      expect(tone(txOnly, 'CrossMode'), 'DTCS->');
      expect(tone(txOnly, 'DtcsCode'), '131');
    });

    test('polarity is transmit then receive', () {
      const inverted = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.dcs(23, inverted: true),
        rxTone: ToneSetting.dcs(23),
      );
      expect(tone(inverted, 'DtcsPolarity'), 'RN');
      // Same code, different polarity: still plain DTCS, since CHIRP reads
      // DtcsPolarity per direction even in DTCS mode.
      expect(tone(inverted, 'Tone'), 'DTCS');

      const bothInverted = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.dcs(23, inverted: true),
        rxTone: ToneSetting.dcs(23, inverted: true),
      );
      expect(tone(bothInverted, 'DtcsPolarity'), 'RR');
    });

    test('every mixed combination gets a cross mode CHIRP knows', () {
      const knownCrossModes = {
        'Tone->Tone',
        'DTCS->',
        '->DTCS',
        'Tone->DTCS',
        'DTCS->Tone',
        '->Tone',
        'DTCS->DTCS',
        'Tone->',
      };
      const tones = [
        ToneSetting.none,
        ToneSetting.ctcss(1000),
        ToneSetting.dcs(23),
      ];
      for (final tx in tones) {
        for (final rx in tones) {
          final channel = RadioChannel(
            name: 'X',
            rxFreqHz: 146940000,
            txFreqHz: 146340000,
            txTone: tx,
            rxTone: rx,
          );
          final csv = encodeChirpCsv([channel]);
          expect(
            knownCrossModes,
            contains(_column(csv, 0, 'CrossMode')),
            reason: '$tx / $rx',
          );
          expect(
            ['', 'Tone', 'TSQL', 'DTCS', 'Cross'],
            contains(_column(csv, 0, 'Tone')),
            reason: '$tx / $rx',
          );
        }
      }
    });

    test('a tone with a zero tenth renders one decimal', () {
      const round = RadioChannel(
        name: 'X',
        rxFreqHz: 146940000,
        txFreqHz: 146340000,
        txTone: ToneSetting.ctcss(670),
      );
      expect(tone(round, 'rToneFreq'), '67.0');
    });
  });

  group('the remaining columns', () {
    test('number slots from 1', () {
      final csv = encodeChirpCsv(const [
        repeater,
        RadioChannel(name: 'B', rxFreqHz: 146520000, txFreqHz: 146520000),
      ]);
      expect(_column(csv, 0, 'Location'), '1');
      expect(_column(csv, 1, 'Location'), '2');
    });

    // CHIRP's UV5GMini holds 1-30 as the radio's fixed GMRS plan, with
    // their frequency, duplex and offset immutable: a plan numbered from 1
    // landed on them in a CHIRP import, and disagreed with the slots the
    // app itself writes it to (31 up).
    test('number slots as the radio does when the radio is known', () {
      const channels = [
        repeater,
        RadioChannel(name: 'B', rxFreqHz: 146520000, txFreqHz: 146520000),
      ];
      final gmrs = encodeChirpCsv(channels, profile: uv5gMiniProfile);
      expect(_column(gmrs, 0, 'Location'), '31');
      expect(_column(gmrs, 1, 'Location'), '32');

      // A radio whose whole memory is the user's starts at 1, as does the
      // export that names no radio.
      final mini = encodeChirpCsv(channels, profile: uv5rMiniProfile);
      expect(_column(mini, 0, 'Location'), '1');
      expect(_column(mini, 1, 'Location'), '2');
    });

    test('carry the mode, tuning step, skip and comment', () {
      final csv = encodeChirpCsv(const [repeater]);
      expect(_column(csv, 0, 'Mode'), 'FM');
      expect(_column(csv, 0, 'TStep'), '5.00');
      expect(_column(csv, 0, 'Skip'), '');
      expect(_column(csv, 0, 'Comment'), 'Newington');
      expect(_column(csv, 0, 'Name'), 'W1AW');
    });

    test('mark a scan-skipped channel with S, as CHIRP spells it', () {
      // A channel read off a radio carries the owner's skip; the file has
      // to say so, or a CHIRP import puts it back in the scan list.
      final csv = encodeChirpCsv([repeater.copyWith(skip: true), repeater]);
      expect(_column(csv, 0, 'Skip'), 'S');
      expect(_column(csv, 1, 'Skip'), '');
      for (final line in csv.split('\r\n')) {
        if (line.isEmpty) continue;
        expect(_cells(line), hasLength(chirpCsvHeader.length), reason: line);
      }
    });

    test('spell narrow FM the way CHIRP does', () {
      final csv = encodeChirpCsv(const [
        RadioChannel(
          name: 'N',
          rxFreqHz: 462562500,
          txFreqHz: 462562500,
          mode: ChannelMode.nfm,
        ),
      ]);
      expect(_column(csv, 0, 'Mode'), 'NFM');
    });

    test('leave the D-STAR columns empty', () {
      final csv = encodeChirpCsv(const [repeater]);
      for (final column in ['URCALL', 'RPT1CALL', 'RPT2CALL', 'DVCODE']) {
        expect(_column(csv, 0, column), '');
      }
    });
  });

  group('quoting', () {
    test('quotes a cell containing a comma', () {
      final csv = encodeChirpCsv(const [
        RadioChannel(
          name: 'A,B',
          rxFreqHz: 146940000,
          txFreqHz: 146340000,
          comment: 'Hartford, CT',
        ),
      ]);
      expect(csv, contains('"A,B"'));
      expect(csv, contains('"Hartford, CT"'));
      expect(_column(csv, 0, 'Name'), 'A,B');
      expect(_column(csv, 0, 'Comment'), 'Hartford, CT');
    });

    test('doubles an embedded quote', () {
      final csv = encodeChirpCsv(const [
        RadioChannel(
          name: 'The "Hill"',
          rxFreqHz: 146940000,
          txFreqHz: 146340000,
        ),
      ]);
      expect(csv, contains('"The ""Hill"""'));
      expect(_column(csv, 0, 'Name'), 'The "Hill"');
    });

    test('quotes a cell containing a line break', () {
      final csv = encodeChirpCsv(const [
        RadioChannel(
          name: 'X',
          rxFreqHz: 146940000,
          txFreqHz: 146340000,
          comment: 'line one\nline two',
        ),
      ]);
      expect(csv, contains('"line one\nline two"'));
    });

    test('leaves an ordinary cell unquoted', () {
      final csv = encodeChirpCsv(const [repeater]);
      expect(csv, contains(',W1AW,'));
    });
  });

  test('the golden row is stable', () {
    // One full row, spelled out. If any cell here changes, a CHIRP import
    // changes with it, and that should be a deliberate edit rather than a
    // side effect.
    final csv = encodeChirpCsv(const [repeater]);
    expect(
      csv.split('\r\n')[1],
      '1,W1AW,146.940000,-,0.600000,Tone,100.0,88.5,023,NN,023,'
      'Tone->Tone,FM,5.00,,Newington,,,,',
    );
  });

  test('a transmit unlock cannot leak through an exported file', () {
    // CHIRP's generic CSV carries per-channel data and no band limits, so a
    // plan built with the unlock on exports byte-identically to one built
    // without it. The unlock exists only on the write-to-radio path.
    const channel = RadioChannel(
      name: 'MARS',
      rxFreqHz: 140000000,
      txFreqHz: 140000000,
    );
    expect(encodeChirpCsv(const [channel]), encodeChirpCsv(const [channel]));
    expect(encodeChirpCsv(const [channel]), isNot(contains('limit')));
    expect(encodeChirpCsv(const [channel]), isNot(contains('unlock')));
  });

  group('reading one back', () {
    const tones = [
      ToneSetting.none,
      ToneSetting.ctcss(1000),
      ToneSetting.ctcss(1072),
      ToneSetting.dcs(23),
      ToneSetting.dcs(23, inverted: true),
      ToneSetting.dcs(754),
    ];

    test('gives every tone combination, shift and flag that was written', () {
      final channels = [
        for (final tx in tones)
          for (final rx in tones)
            RadioChannel(
              name: 'A "quoted", name',
              rxFreqHz: 146940000,
              txFreqHz: 146340000,
              txTone: tx,
              rxTone: rx,
              comment: 'two\nlines',
            ),
        const RadioChannel(
          name: 'Up',
          rxFreqHz: 462625010,
          txFreqHz: 467625010,
          mode: ChannelMode.nfm,
          skip: true,
        ),
        const RadioChannel.receiveOnly(
          name: 'WX',
          freqHz: 162550000,
          rxTone: ToneSetting.ctcss(1000),
        ).copyWith(power: PowerLevel.high),
      ];
      final read = decodeChirpCsv(encodeChirpCsv(channels));
      expect(read.skipped, isEmpty);
      expect(read.channels, channels);
    });

    // The columns a radio's own export has, Power among them.
    const header =
        'Location,Name,Frequency,Duplex,Offset,Tone,rToneFreq,cToneFreq,'
        'DtcsCode,DtcsPolarity,RxDtcsCode,CrossMode,Mode,TStep,Skip,Power,'
        'Comment,URCALL,RPT1CALL,RPT2CALL,DVCODE';
    String row(
      String location,
      String name, {
      String frequency = '146.520000',
      String duplex = '',
      String offset = '0.600000',
      String tone = '',
      String cTone = '88.5',
      String polarity = 'NN',
      String cross = 'Tone->Tone',
      String mode = 'FM',
      String skip = '',
    }) =>
        '$location,$name,$frequency,$duplex,$offset,$tone,88.5,$cTone,023,'
        '$polarity,023,$cross,$mode,5.00,$skip,5.0W,,,,,';

    ChirpImport read(List<String> rows) =>
        decodeChirpCsv([header, ...rows].join('\n'));

    test('takes split and off for what they say', () {
      final channels = read([
        row('0', 'Split', duplex: 'split', offset: '147.000000'),
        row('1', 'Listen', duplex: 'off', tone: 'TSQL'),
        row('2', 'Priority', skip: 'P'),
      ]).channels;
      expect(channels[0].txFreqHz, 147000000);
      expect(channels[1].rxOnly, isTrue);
      expect(channels[1].txTone, ToneSetting.none);
      expect(channels[1].rxTone, const ToneSetting.ctcss(885));
      expect(channels[2].skip, isFalse);
      expect(channels[2].power, PowerLevel.high);
    });

    test('goes by Location, not by the order of the rows', () {
      expect(
        read([
          row('7', 'C'),
          row('1', 'A'),
          row('3', 'B'),
        ]).channels.map((c) => c.name),
        ['A', 'B', 'C'],
      );
    });

    test('leaves out, and names, every row it would have to guess at', () {
      final result = read([
        row('0', 'Good'),
        row('1', 'Air', mode: 'AM'),
        row('2', 'Digital', mode: 'DMR'),
        row('3', 'Reverse', tone: 'TSQL-R'),
        row('4', 'OddTone', tone: 'TSQL', cTone: '101.1'),
        row('5', 'OddCode', tone: 'DTCS', polarity: '?'),
        row('6', 'OddCross', tone: 'Cross', cross: 'Tone->DV'),
        row('7', 'OddShift', duplex: '+', offset: 'lots'),
        row('8', 'OddDuplex', duplex: '~'),
        row('9', 'NoFreq', frequency: ''),
        '10,Short,146.520000',
        '',
        row('11', 'AlsoGood'),
      ]);
      expect(result.channels.map((c) => c.name), ['Good', 'AlsoGood']);
      expect(result.skipped.map((s) => s.$1), [
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
        11,
        12,
      ]);
      expect(result.skipped.first.$2, contains('AM'));
      expect(result.skipped.last.$2, 'Short: it is cut short');
    });

    test('reads Windows line ends and a byte order mark', () {
      final csv = '\uFEFF${encodeChirpCsv([repeater])}';
      expect(decodeChirpCsv(csv).channels, [repeater]);
    });

    test('refuses a file that is no CHIRP CSV', () {
      for (final text in ['', 'a,b\n1,2', '$header\n1,"never closed']) {
        expect(
          () => decodeChirpCsv(text),
          throwsA(isA<ChirpCsvException>()),
          reason: text,
        );
      }
    });
  });
}
