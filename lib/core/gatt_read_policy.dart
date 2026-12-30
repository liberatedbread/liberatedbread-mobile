// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0

import 'hex.dart';

const _emberDskUuid = 'fc54000e-236c-4c94-8fa9-944a3e5353fa';

/// Whether a generic control surface may read [characteristicUuid] without a
/// user gesture.
///
/// Ember's DSK requires an encrypted link although ordinary mug telemetry does
/// not. Reading it makes BlueZ and the direct-ATT client start security
/// negotiation, which can drop the link when no pairing agent is available.
/// Explicit reads remain available for a deliberate claim or diagnostics flow.
bool allowsAutomaticGattRead(String characteristicUuid) =>
    normalizeUuid(characteristicUuid) != _emberDskUuid;
