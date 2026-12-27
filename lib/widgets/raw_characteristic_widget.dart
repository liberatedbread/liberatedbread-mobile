// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/gatt_read_policy.dart';
import '../core/hex.dart';
import '../models/ble_discovered_service.dart';
import '../providers/ble_provider.dart';
import '../core/error_text.dart';
import '../core/mono_text.dart';
import 'decoded_value_widget.dart';

/// GATT services whose whole job is replacing the device's firmware, keyed by
/// [normalizeUuid] spelling, with the name shown beside the lock.
///
/// A raw hex field on one of these is the one place in the app where a few
/// mistyped bytes can leave a device unable to start: the bootloader takes
/// whatever arrives as an image, or erases the running one to make room. So
/// the raw browser locks writes to them behind an explicit unlock, and asks
/// again on every write (see [RawCharacteristicWidget]).
const Map<String, String> _firmwareUpdateServices = {
  // Nordic Secure DFU, and the legacy DFU service before it.
  'fe59': 'Nordic firmware update',
  '00001530-1212-efde-1523-785feabcd123': 'Nordic firmware update',
  '00010203-0405-0607-0809-0a0b0c0d1912': 'Telink firmware update',
  'f000ffc0-0451-4000-b000-000000000000': 'Texas Instruments firmware update',
  // MCUmgr SMP: Zephyr, nRF Connect SDK and ESP-IDF builds.
  '8d53dc1d-1db7-4cd3-868b-8a527460aa84': 'Firmware update (MCUmgr)',
  '1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0': 'Silicon Labs firmware update',
};

/// What the firmware-update service [serviceUuid] is called, or null when it
/// is not one the app knows to be a firmware-update (DFU/OTA) service.
String? firmwareUpdateServiceName(String serviceUuid) =>
    _firmwareUpdateServices[normalizeUuid(serviceUuid)];

/// Whether [serviceUuid] is a known firmware-update (DFU/OTA) service.
bool isFirmwareUpdateService(String serviceUuid) =>
    firmwareUpdateServiceName(serviceUuid) != null;

/// The characteristics the user has already agreed to send raw bytes to, and
/// the firmware-update characteristics they have unlocked, for this run of
/// the app.
///
/// Held in a provider rather than the tile's state: the tile is an item of a
/// lazy list, so scrolling it away and back would otherwise ask again (and
/// re-lock a firmware service) for a decision made seconds earlier.
final rawWriteConfirmationsProvider = Provider<Set<String>>(
  (ref) => <String>{},
);

/// Raw characteristic widget — shows hex values and provides basic read/write.
/// This is the fallback for characteristics not matched to a device spec;
/// spec-matched characteristics render typed controls instead (see
/// TypedCharacteristicWidget / TypedCommandWidget).
class RawCharacteristicWidget extends ConsumerStatefulWidget {
  final String deviceId;
  final String serviceUuid;
  final BleDiscoveredCharacteristic characteristic;

  /// Draw only the hex write row: no read, no notify subscription, no value.
  /// For a spec-matched characteristic whose reading a [DecodedValueWidget]
  /// already owns but whose spec gives no sendable command — a second
  /// reader there would double the read and the CCCD subscription.
  final bool writeOnly;

  const RawCharacteristicWidget({
    super.key,
    required this.deviceId,
    required this.serviceUuid,
    required this.characteristic,
    this.writeOnly = false,
  });

  @override
  ConsumerState<RawCharacteristicWidget> createState() =>
      _RawCharacteristicWidgetState();
}

/// Refuses, at the keyboard, any character [tryParseHex] could only ever
/// reject at send time (see [isHexInputPlausible], which shares the parser's
/// grammar so the two cannot drift).
///
/// The whole edit is refused, not filtered: stripping characters from a
/// paste turned '01 02 // comment' into '01 02 ce', valid bytes nobody
/// typed.
final _hexInputChars = TextInputFormatter.withFunction(
  (oldValue, newValue) =>
      isHexInputPlausible(newValue.text) ? newValue : oldValue,
);

class _RawCharacteristicWidgetState
    extends ConsumerState<RawCharacteristicWidget> {
  List<int>? _value;
  bool _loading = false;

  /// Why the last read failed, and why live updates stopped. Two fields,
  /// not one: a single `_error` was cleared only by a read and checked
  /// before the value, so one failed read (a read that needs pairing on a
  /// characteristic that notifies freely) hid every later notification
  /// behind a permanent 'Error:' line. A value that arrives replaces the
  /// failed read's gap, and a notify error does not hide the last value.
  String? _readError;
  String? _notifyError;
  StreamSubscription<List<int>>? _notifySub;

  final TextEditingController _writeController = TextEditingController();
  bool _writing = false;
  String? _writeError;
  String? _writeStatus;

  @override
  void initState() {
    super.initState();
    if (widget.writeOnly) return;
    if (widget.characteristic.canRead &&
        allowsAutomaticGattRead(widget.characteristic.uuid)) {
      _read();
    }
    if (widget.characteristic.canNotify) {
      _subscribe();
    }
  }

  @override
  void dispose() {
    _notifySub?.cancel();
    _writeController.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    setState(() {
      _loading = true;
      _readError = null;
    });

    try {
      final bleService = ref.read(bleServiceProvider);
      final value = await bleService.readCharacteristic(
        widget.deviceId,
        widget.serviceUuid,
        widget.characteristic.uuid,
      );
      // Applied in arrival order, with no arrival-sequence guard like
      // DecodedValueWidget's: there is no async decode here to reorder
      // results, and a read reply landing after a notification left the
      // peripheral after it too, so it is the newer value, not a stale one.
      if (mounted) {
        setState(() {
          _value = value;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _readError = friendlyErrorText(
            e,
            context: 'read ${widget.characteristic.uuid}',
            fallback: 'Could not read this characteristic.',
          );
          _loading = false;
        });
      }
    }
  }

  /// This characteristic's entry in [rawWriteConfirmationsProvider].
  String get _confirmKey =>
      '${widget.deviceId}|${normalizeUuid(widget.serviceUuid)}|'
      '${normalizeUuid(widget.characteristic.uuid)}';

  String get _unlockKey => 'firmware|$_confirmKey';

  String? get _firmwareService => firmwareUpdateServiceName(widget.serviceUuid);

  /// Whether the hex field is withheld: a firmware-update characteristic
  /// nobody has unlocked yet.
  bool get _firmwareLocked =>
      _firmwareService != null &&
      !ref.read(rawWriteConfirmationsProvider).contains(_unlockKey);

  static const String _firmwareWarning =
      'Writing here can replace or erase the software the device runs on. '
      'The wrong bytes can leave it permanently unable to start (“bricked”), '
      'with no way to recover it from this app.';

  /// The unlock for a firmware-update characteristic. Deliberately a second
  /// step in front of the field rather than a warning beside it: the field
  /// is not there to be typed into by someone exploring.
  Future<void> _unlockFirmwareWrites() async {
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: scheme.error),
        title: const Text('Unlock firmware writes?'),
        content: Text(
          'This is the device\'s firmware update service '
          '(${_firmwareService ?? 'firmware update'}). $_firmwareWarning\n\n'
          'Only unlock it if you are deliberately updating the firmware and '
          'know the exact bytes to send.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep locked'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => ref.read(rawWriteConfirmationsProvider).add(_unlockKey));
  }

  /// Ask before raw bytes go out: the first time for an ordinary
  /// characteristic, every time for a firmware-update one. True means write.
  Future<bool> _confirmWrite(List<int> bytes) async {
    final confirmed = ref.read(rawWriteConfirmationsProvider);
    final firmware = _firmwareService != null;
    if (!firmware && confirmed.contains(_confirmKey)) return true;
    final scheme = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: firmware ? scheme.error : scheme.secondary,
        ),
        title: Text(firmware ? 'Write to firmware update?' : 'Send raw bytes?'),
        content: Text(
          firmware
              ? 'You are about to send ${bytesToHex(bytes)} to the device\'s '
                    'firmware update service. $_firmwareWarning'
              : 'You are about to send ${bytesToHex(bytes)} straight to the '
                    'device. The app cannot check raw bytes: the wrong ones '
                    'can change settings or stop the device working until '
                    'it is reset.\n\nYou will not be asked again for this '
                    'value until the app restarts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: firmware
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(firmware ? 'Write anyway' : 'Write'),
          ),
        ],
      ),
    );
    if (ok != true) return false;
    if (!firmware) confirmed.add(_confirmKey);
    return true;
  }

  /// One write at a time, the confirmation included: [_writing] only
  /// disables the button from the next frame and is not set while the
  /// dialog is up, so two quick submits would stack two dialogs.
  bool _writeInFlight = false;

  Future<void> _write() async {
    if (_writeInFlight) return;
    _writeInFlight = true;
    try {
      await _writeOnce();
    } finally {
      _writeInFlight = false;
    }
  }

  Future<void> _writeOnce() async {
    // A submit from the keyboard must not slip past the lock.
    if (_firmwareLocked) return;
    final bytes = tryParseHex(_writeController.text);
    if (bytes == null) {
      setState(() {
        _writeError = 'Invalid hex (expected pairs, e.g. "01 aa")';
        _writeStatus = null;
      });
      _revealResult();
      return;
    }
    if (bytes.isEmpty) {
      setState(() {
        _writeError = 'Enter at least one byte';
        _writeStatus = null;
      });
      _revealResult();
      return;
    }

    // Taken before the dialog's await: the write below must still bump the
    // service's readings if this row unmounts while it is in flight.
    final container = ProviderScope.containerOf(context, listen: false);
    if (!await _confirmWrite(bytes) || !mounted) return;

    setState(() {
      _writing = true;
      _writeError = null;
      _writeStatus = null;
    });

    try {
      // Through writeServiceCommand, not the BLE service directly: the
      // write-only row sits under a DecodedValueWidget of the same service,
      // and a raw write that skipped the bump left that reading on its first
      // read — the very value the bytes just changed. The container is taken
      // before the await so the bump still lands if this row unmounts.
      // The BLE service picks write-with/without-response from the
      // characteristic's advertised properties, so control chars that are
      // write-without-response only are handled correctly.
      await writeServiceCommand(
        container,
        deviceId: widget.deviceId,
        serviceUuid: widget.serviceUuid,
        charUuid: widget.characteristic.uuid,
        bytes: bytes,
      );
      if (mounted) {
        setState(() {
          _writing = false;
          _writeStatus = 'Wrote ${bytesToHex(bytes)}';
        });
        _revealResult();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _writing = false;
          _writeError = friendlyErrorText(
            e,
            context: 'write ${widget.characteristic.uuid}',
            fallback: 'The write was rejected by the device.',
          );
        });
        _revealResult();
      }
    }
  }

  final _writeRowKey = GlobalKey();

  /// Scroll the whole write row, result line included, above the keyboard
  /// once the result is laid out. The field only scrolls ITSELF into view
  /// on a keystroke, and a submit moves no cursor, so a result appearing
  /// under a field already sitting on the keyboard's edge was cut in half.
  void _revealResult() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _writeRowKey.currentContext;
      if (row == null || !row.mounted) return;
      Scrollable.ensureVisible(
        row,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 150),
      );
    });
  }

  void _subscribe() {
    final bleService = ref.read(bleServiceProvider);
    _notifySub = bleService
        .subscribeCharacteristic(
          widget.deviceId,
          widget.serviceUuid,
          widget.characteristic.uuid,
        )
        .listen(
          (value) {
            // Data arriving means the stream is alive and the value on
            // screen is fresh: neither error still describes it.
            if (mounted) {
              setState(() {
                _value = value;
                _readError = null;
                _notifyError = null;
              });
            }
          },
          onError: (Object e) {
            if (mounted) {
              setState(
                () => _notifyError = friendlyErrorText(
                  e,
                  context: 'notify ${widget.characteristic.uuid}',
                  fallback: 'Live updates stopped.',
                ),
              );
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final char = widget.characteristic;
    if (widget.writeOnly) {
      return char.canWrite ? _buildWriteRow() : const SizedBox.shrink();
    }
    final properties = <String>[];
    if (char.canRead) properties.add('Read');
    if (char.canWrite) properties.add('Write');
    if (char.canNotify) properties.add('Notify');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          // The UUID gets the full width, with the property chips and the
          // refresh button beneath it: sharing a row with either wrapped a
          // 128-bit UUID mid-string (a trailing button still left one
          // character on a second line).
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Scaled down, never ellipsized or wrapped: a truncated UUID
              // is useless, and one split across lines is hard to read off.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  char.uuid,
                  style: monoTextStyleOf(fontSize: 12),
                  softWrap: false,
                ),
              ),
              if (properties.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      // Plain text, not chips: these say what the
                      // characteristic supports, and a row of pills beside
                      // the refresh button read as three more buttons.
                      Expanded(
                        child: Text(
                          properties.join(' · '),
                          key: const ValueKey('characteristic-properties'),
                          semanticsLabel: 'Supports ${properties.join(', ')}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                      if (char.canRead)
                        IconButton(
                          tooltip: 'Read this characteristic again',
                          icon: const Icon(Icons.refresh, size: 18),
                          onPressed: _loading ? null : _read,
                        ),
                    ],
                  ),
                ),
            ],
          ),
          subtitle: _buildValue(),
        ),
        if (char.canWrite) _buildWriteRow(),
      ],
    );
  }

  Widget _buildWriteRow() {
    // Theme roles, not Colors.* literals: grey and green fail contrast on the
    // light surface and none of them adapt to dark mode.
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final firmware = _firmwareService;
    if (firmware != null && _firmwareLocked) {
      return Padding(
        key: _writeRowKey,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 18, color: scheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$firmware. Writing is locked: the wrong bytes here can '
                    'permanently break the device.',
                    style: text.bodySmall?.copyWith(color: scheme.error),
                  ),
                ),
              ],
            ),
            TextButton(
              key: const ValueKey('unlock-firmware-writes'),
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: _unlockFirmwareWrites,
              child: const Text('Unlock writes'),
            ),
          ],
        ),
      );
    }
    final row = _buildWriteField(scheme, text);
    if (firmware == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            '$firmware — unlocked. Every write asks first.',
            style: text.bodySmall?.copyWith(color: scheme.error),
          ),
        ),
        row,
      ],
    );
  }

  Widget _buildWriteField(ColorScheme scheme, TextTheme text) {
    return Padding(
      key: _writeRowKey,
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      // Top-aligned: the result line under the field would otherwise pull
      // the send button down off the field it belongs to.
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _writeController,
              enabled: !_writing,
              style: monoTextStyleOf(fontSize: 13),
              // Hex, not prose: autocorrect, suggestions and smart dashes
              // mangle byte tokens and `-` separators. visiblePassword is
              // the plain keyboard with a digit row and no suggestion
              // strip; the number pad would have no a-f.
              autocorrect: false,
              enableSuggestions: false,
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              keyboardType: TextInputType.visiblePassword,
              inputFormatters: [_hexInputChars],
              // Room below the field for a result line while typing: the
              // field scrolls only itself (plus this) above the keyboard.
              // A result appearing on submit is revealed by _revealResult.
              scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 20 + 56),
              decoration: InputDecoration(
                isDense: true,
                labelText: 'Write hex',
                hintText: 'e.g. 01 aa',
                border: const OutlineInputBorder(),
                errorText: _writeError,
                errorMaxLines: 3,
                helperText: _writeStatus,
                helperMaxLines: 2,
                helperStyle: text.bodySmall?.copyWith(color: scheme.tertiary),
              ),
              onSubmitted: (_) => _writing ? null : _write(),
            ),
          ),
          const SizedBox(width: 8),
          _writing
              // Padded to the send button's 48px so the swap does not jump
              // now that the row is top-aligned.
              ? const Padding(
                  padding: EdgeInsets.all(15),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : IconButton(
                  icon: const Icon(Icons.send, size: 20),
                  tooltip: 'Write',
                  onPressed: _write,
                ),
        ],
      ),
    );
  }

  Widget _buildValue() {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    if (_loading) {
      return const Text(
        'Reading...',
        style: TextStyle(fontStyle: FontStyle.italic),
      );
    }
    final errors = [?_readError, ?_notifyError];
    final value = _value;
    if (value == null && errors.isEmpty) {
      return Text(
        '(no value)',
        style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
      );
    }
    // The last value stays visible with any error beneath it, rather than
    // the error replacing it.
    final ascii = value == null ? null : asciiPreview(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Captioned: bare bytes under the property chips read as one more
        // property rather than what the device returned.
        if (value != null) ...[
          Text(
            'Value',
            style: text.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          Text(bytesToHex(value), style: monoTextStyleOf(fontSize: 13)),
        ],
        if (ascii != null)
          Text(
            '"$ascii"',
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        for (final error in errors)
          Text(error, style: text.bodySmall?.copyWith(color: scheme.error)),
      ],
    );
  }
}
