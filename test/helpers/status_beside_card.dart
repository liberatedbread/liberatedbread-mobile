// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// A Status reading mounted beside a control card. The switch, action and
// setpoint cards all owe the same thing — a write re-reads every other
// reading in the service it wrote to — and each suite needs a reading that
// is NOT the card's own to see it happen.
import 'package:flutter/material.dart';
import 'package:liberated_bread_mobile/services/spec_codec.dart';
import 'package:liberated_bread_mobile/widgets/decoded_value_widget.dart';

/// A second readable characteristic in the written service, which no card
/// reads itself.
const statusChar = '0000beef-0000-1000-8000-00805f9b34fb';

/// A readable Status under [serviceUuid], mounted beside the card: the
/// reading the card's writes must re-read.
///
/// The device id `'d'` and spec `'y'` are the ones the card suites' own
/// `_wrap` builders use; the re-read is keyed on the device, so they must
/// match.
Widget besideStatus(Widget card, String serviceUuid) => SingleChildScrollView(
  child: Column(
    children: [
      card,
      DecodedValueWidget(
        deviceId: 'd',
        serviceUuid: serviceUuid,
        specYaml: 'y',
        specChar: const CharacteristicDto(
          uuid: statusChar,
          name: 'Status',
          canRead: true,
          canWrite: false,
          canNotify: false,
          commands: [],
          formatFields: [],
        ),
        canRead: true,
        canNotify: false,
      ),
    ],
  ),
);

/// [card] alone, or beside a Status in [svc] when the test names one.
Widget maybeBesideStatus(Widget card, String? svc) =>
    svc == null ? card : besideStatus(card, svc);
