// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Abstract BLE service interface. Implementations:
//   - RealBleService (flutter_blue_plus)
//   - MockBleService (simulated devices for demo mode)

import 'dart:async';

import '../core/constants.dart';
import '../core/error_text.dart';
import '../models/ble_discovered_service.dart';
import '../models/iot_device.dart';

/// Connection state for a BLE device.
enum BleConnectionState { disconnected, connecting, connected, disconnecting }

/// Raised on the [BleService.scan] stream when BLE permissions were denied.
///
/// Surfaced as a distinct error (rather than silently closing the scan) so the
/// UI can show permission-specific guidance and an open-settings recovery path
/// instead of a generic "no devices found" empty state.
class BlePermissionDeniedException implements UserFacingException {
  @override
  final String message;

  /// Whether Android has stopped offering the runtime permission prompt.
  /// The only recovery then is this app's page in system Settings.
  final bool permanentlyDenied;

  const BlePermissionDeniedException([
    this.message =
        'Bluetooth permission denied. Grant Bluetooth (and, on Android, '
        'nearby-devices/location) access to scan for devices.',
  ]) : permanentlyDenied = false;

  const BlePermissionDeniedException.permanent([
    this.message =
        'Bluetooth permission denied. Grant Bluetooth (and, on Android, '
        'nearby-devices/location) access to scan for devices.',
  ]) : permanentlyDenied = true;

  /// The wording for an iPhone, iPad or Mac, where the default text's
  /// "on Android, nearby-devices/location" names permissions that do not
  /// exist and the only place the switch lives is this app's page in
  /// Settings — the system asks once and never again.
  const BlePermissionDeniedException.apple()
    : message =
          'Bluetooth permission is turned off for Liberated Bread. Turn on '
          'Bluetooth for it in Settings, then scan again.',
      permanentlyDenied = false;

  /// The wording for the platform the denial happened on.
  factory BlePermissionDeniedException.forPlatform({
    required bool isApple,
    bool permanentlyDenied = false,
  }) => isApple
      ? const BlePermissionDeniedException.apple()
      : permanentlyDenied
      ? const BlePermissionDeniedException.permanent()
      : const BlePermissionDeniedException();

  @override
  String toString() => message;
}

/// Raised on the [BleService.scan] stream when the Bluetooth radio is off (or
/// otherwise unavailable), as opposed to permission being withheld.
///
/// A distinct type, not a bare `StateError`, so the recovery the UI offers can
/// be specific — and so the message reaching the user is one written for them
/// rather than Dart's "Bad state: ..." rendering of an internal error.
class BleUnavailableException implements UserFacingException {
  @override
  final String message;
  const BleUnavailableException([
    this.message =
        'Bluetooth is turned off. Turn it on to scan for '
        'devices.',
  ]);

  @override
  String toString() => message;
}

/// Raised on the [BleService.scan] stream when there is no Bluetooth radio to
/// turn on: the platform reports the adapter as unavailable (a desktop or
/// simulator without one), not merely off.
///
/// A [BleUnavailableException] still — nothing to retry, every check for an
/// unusable radio holds — but with its own message, because "turn it on" sends
/// the user looking for a switch that does not exist, and the scan screen's
/// "will start again by itself" is a promise nothing will keep.
class BleNoRadioException extends BleUnavailableException {
  const BleNoRadioException([
    super.message =
        'No Bluetooth adapter is available on this device, so it cannot '
        'scan for devices.',
  ]);
}

/// Raised when a peripheral refuses a GATT operation because the link has not
/// been paired (bonded) yet.
///
/// Some BLE devices mark their characteristics as requiring an authenticated
/// link — locks, anything handling payment, and any vendor that followed the
/// security guidance. Such a device advertises, connects and answers service
/// discovery exactly like an open one; the refusal only arrives on the first
/// read or write, as ATT error 0x05. Without a distinct type for it the user
/// got the generic "the device did not accept that command", which points them
/// at the command rather than at the pairing prompt that is the actual next
/// step — so this exists to say the one useful thing instead.
class BlePairingRequiredException implements UserFacingException {
  @override
  final String message;
  const BlePairingRequiredException([
    this.message =
        'This device needs to be paired before it will share '
        'data. Accept the pairing request from your system Bluetooth '
        'settings, then try again.',
  ]);

  /// The same refusal, worded for where the prompt actually appears.
  ///
  /// The default message says "from your system Bluetooth settings", which is
  /// true on Android and BlueZ and wrong on Apple platforms. CoreBluetooth
  /// raises its own "Bluetooth Pairing Request" alert directly over the app in
  /// response to the failed operation, and an unbonded BLE peripheral does not
  /// appear under Settings > Bluetooth at all — so on iOS the original text
  /// sent the user to a screen that shows nothing, at the moment the alert
  /// they needed was on top of the one they left.
  ///
  /// Kept as a factory on the exception rather than resolved at the throw site
  /// so the wording lives next to the type that carries it, and so tests can
  /// construct either form without faking a platform.
  factory BlePairingRequiredException.forPlatform({required bool isApple}) =>
      isApple
      ? const BlePairingRequiredException(
          'This device needs to be paired before it will share data. '
          'Tap Pair on the Bluetooth Pairing Request, then try again. '
          'If you already dismissed it, retrying brings it back.',
        )
      : const BlePairingRequiredException();

  @override
  String toString() => message;
}

/// A characteristic the device never answered.
///
/// Found on a real Schlage lock (2026-09-17): one of its vendor
/// characteristics declares `read` and then simply does not reply, so the
/// operation times out after 15 s. That is not a refusal — an ATT error would
/// say "insufficient authentication" and become a
/// [BlePairingRequiredException] — and it is not the device being out of
/// range, because the link is up and every other characteristic answered. It
/// is a characteristic that advertises a capability it will not honour for
/// this central, which on a lock usually means the real conversation happens
/// through its write/notify pair after a pairing exchange this app has not
/// done.
///
/// Typed because the alternative is what shipped: the plugin's own
/// `FlutterBluePlusException | readCharacteristic | fbp-code: 1 | Timed out
/// after 15s` reaching the screen verbatim.
class BleCharacteristicSilentException implements UserFacingException {
  @override
  final String message;
  const BleCharacteristicSilentException([
    this.message =
        'The device did not answer that reading. It may need to be paired '
        'with this phone first, or that value may not be readable the way '
        'the device advertises it.',
  ]);

  /// The silent characteristic also notifies or indicates.
  ///
  /// Found on a WalkingPad (2026-11-30): `0xFE01` declares `read` beside
  /// `notify` and only ever speaks through the second. Pairing advice is
  /// wrong for it — nothing the user does makes the read answer — so this
  /// says what is actually true of the value.
  const BleCharacteristicSilentException.notifies()
    : message =
          "This value isn't readable; it updates by notification. "
          'It will appear when the device next sends it.';

  @override
  String toString() => message;
}

/// A [BleService] whose reads can be given longer than the default to
/// answer.
///
/// A separate capability, not a parameter on [BleService.readCharacteristic],
/// because most services (the mock, the fakes) answer at once and have no
/// wait to tune. Callers go through [BleReadWithin.readCharacteristicWithin],
/// which falls back to an ordinary read on a service without it.
abstract interface class BleTimedReader implements BleService {
  /// [BleService.readCharacteristic], waiting up to [timeout] for the
  /// device to answer before it is reported silent.
  Future<List<int>> readCharacteristicWithin(
    String deviceId,
    String serviceUuid,
    String charUuid,
    Duration timeout,
  );
}

/// The RSSI of a device that is known to be present but was not heard
/// advertising, so no signal strength was measured — 127 is what the
/// Bluetooth HCI itself uses for "RSSI not available". Carried by the
/// devices [BleSystemDevices.systemDevices] returns. Positive, which no
/// measured BLE RSSI is, so `rssi == rssiUnavailable` cannot collide with a
/// real reading; a UI should show such a device as present with no signal
/// reading rather than as five full bars.
const int rssiUnavailable = 127;

/// A [BleService] that can list peripherals already connected to this
/// phone by something else — the vendor's own app, Health, the system.
///
/// Such a peripheral usually stops advertising, so a scan never sees it and
/// the device a person is holding is simply missing from Nearby. Apple
/// platforms will name the ones exposing given services
/// (`retrieveConnectedPeripherals(withServices:)`); they will not list them
/// all, which is why the caller passes the catalogue's service UUIDs.
///
/// A capability rather than a member of [BleService] for the reason
/// [BleConnectCanceller] gives: only one stack has it.
abstract interface class BleSystemDevices implements BleService {
  /// Peripherals connected to the system that expose any of [serviceUuids].
  ///
  /// Each comes back as a scan-shaped [IoTDevice] with
  /// `rssi == rssiUnavailable`, connectable, stamped now, and with no
  /// advertisement fields: there was no advertisement. Connecting to one
  /// is an ordinary `connect` — the system shares the existing link. Empty
  /// off Apple platforms, for an empty [serviceUuids], and on any failure:
  /// this only ever adds rows to a scan, so it must not be able to fail one.
  ///
  /// Call it once Bluetooth is authorized and on (alongside a scan), not
  /// before: asking earlier raises the permission prompt out of context.
  Future<List<IoTDevice>> systemDevices(List<String> serviceUuids);
}

extension BleReadWithin on BleService {
  /// Read a characteristic that is known to be slow to answer.
  ///
  /// The ordinary read gives up after a few seconds
  /// (`RealBleService.readTimeout`) so a characteristic that never answers
  /// does not hold a screen on a spinner; this is for the caller that has a
  /// reason to wait longer.
  Future<List<int>> readCharacteristicWithin(
    String deviceId,
    String serviceUuid,
    String charUuid,
    Duration timeout,
  ) {
    final self = this;
    return self is BleTimedReader
        ? self.readCharacteristicWithin(
            deviceId,
            serviceUuid,
            charUuid,
            timeout,
          )
        : readCharacteristic(deviceId, serviceUuid, charUuid);
  }
}

/// The link dropped while an operation was in flight.
///
/// Found on the same Schlage lock (2026-09-17): after refusing one read it
/// hung up, and the next read arrived as the plugin's
/// `fbp-code: 6 | Device is disconnected`. A security device dropping a
/// central that asked for something it should not have is ordinary behaviour,
/// not a bug — but "Device is disconnected" is the plugin talking to a
/// developer, and the user needs to know the device went away and a retry
/// reconnects.
class BleLinkDroppedException implements UserFacingException {
  @override
  final String message;
  const BleLinkDroppedException([
    this.message =
        'The device disconnected before it answered. Some devices hang up '
        'when asked for something they will not share. Try again to '
        'reconnect.',
  ]);

  @override
  String toString() => message;
}

/// A connect that `RealBleService.cancelConnect` stopped before it reached
/// the platform.
///
/// Only the caller that backed out ever sees it, and that caller has already
/// stopped listening (a disposed screen, a timed-out group run), so it is
/// never shown to anyone. A type of its own so the log says "cancelled"
/// rather than looking like the device refused.
class BleConnectCancelledException implements Exception {
  final String deviceId;
  const BleConnectCancelledException(this.deviceId);

  @override
  String toString() => 'connect to $deviceId was cancelled';
}

/// A saved device the system has no record of any more.
///
/// Distinct from "connect timed out" because the remedy is different, and the
/// generic advice ("move closer, then retry") is actively wrong here. On Apple
/// platforms a device id is a system-minted per-app UUID rather than a MAC,
/// and CoreBluetooth drops it for an unbonded peripheral after a Bluetooth
/// reset or reboot, or when the peripheral's random address rotated. The link
/// cannot be opened at any distance until the device advertises again and the
/// system re-registers it — so the useful instruction is "make sure it is
/// powered on and in range, then scan", not "move closer".
///
/// The other way to get here is a new phone. The saved-devices list is
/// restored from an iCloud backup, but the identifiers in it were minted by
/// the OLD phone's CoreBluetooth and mean nothing to this one (decided
/// 2026-12-01: the rows are kept, and say this when opened). The wording
/// covers both: what is true either way is that THIS phone has not heard the
/// device, and that a scan from the Nearby tab is what links it.
class BleDeviceUnheardException implements UserFacingException {
  @override
  final String message;
  const BleDeviceUnheardException([
    this.message =
        'This phone hasn\'t seen this device yet — it was saved on another '
        'phone, or Bluetooth has restarted since. Make sure it is powered '
        'on and in range, then scan for it on the Nearby tab to link it '
        'again.',
  ]);

  @override
  String toString() => message;
}

/// How hard [BleService.scan] should drive the radio.
///
/// The dial is real only on Android, where scan mode sets the radio's duty
/// cycle — balanced listens roughly a quarter of the time, low latency all of
/// it. Apple platforms expose no equivalent, so there the two are the same
/// scan; the enum still names the caller's intent, which is what the screen's
/// burst-then-downshift logic runs on.
enum ScanIntensity {
  /// The user just pressed Scan and is watching the list: discovery latency
  /// is the product, so the radio listens continuously.
  active,

  /// The app is keeping watch on its own — nobody asked for this particular
  /// moment of scanning, so it duty-cycles the radio and takes the slightly
  /// later discoveries.
  ambient,
}

/// Abstract interface for BLE operations.
abstract class BleService {
  /// Request runtime permissions for BLE scanning.
  Future<bool> requestPermissions();

  /// Scan for nearby BLE devices.
  ///
  /// A null [timeout] scans continuously: the stream stays open, and keeps
  /// reporting, until the consumer cancels it or [stopScan] is called. That is
  /// what the scan screen uses — discovery is not an event with an end, it is a
  /// picture of what is on air, and a device that only powers on a minute after
  /// the user opened the app should still appear. A non-null timeout keeps the
  /// old one-shot behaviour, where the stream closes when the window ends.
  ///
  /// Devices are re-reported as they keep advertising, so a consumer can tell a
  /// device still on air from one that has gone quiet — see [IoTDevice.lastSeen].
  ///
  /// [intensity] says whose idea this scan was — see [ScanIntensity]. Defaults
  /// to [ScanIntensity.active], which is the pre-dial behaviour, so a caller
  /// that has not opted into duty-cycling never gets it by surprise.
  Stream<IoTDevice> scan({
    Duration? timeout = const Duration(
      seconds: AppConstants.defaultScanDuration,
    ),
    ScanIntensity intensity = ScanIntensity.active,
  });

  /// Stop an in-progress scan.
  Future<void> stopScan();

  /// Whether the radio is in a state [scan] could succeed in — the current
  /// answer on listen, then every change.
  ///
  /// Exists for one recovery the lifecycle observer cannot make: on Android,
  /// Bluetooth is toggled from quick settings without the app ever losing
  /// focus, so no lifecycle event announces the radio coming back. Without
  /// this, a scan screen showing "Bluetooth is turned off" keeps showing it
  /// after the user has done exactly what it asked, until they find the Retry
  /// button for a problem they already fixed.
  ///
  /// False covers unauthorized as well as off — a permission granted in
  /// system settings requires leaving the app, so the resumed-lifecycle path
  /// already handles that recovery.
  Stream<bool> adapterReady();

  /// Connect to a device by its ID.
  Future<void> connect(String deviceId);

  /// Disconnect from a device.
  Future<void> disconnect(String deviceId);

  /// Stream the connection state of a device.
  Stream<BleConnectionState> connectionState(String deviceId);

  /// Discover GATT services on a connected device.
  Future<List<BleDiscoveredService>> discoverServices(String deviceId);

  /// Read a characteristic value.
  Future<List<int>> readCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  );

  /// Write a value to a characteristic.
  Future<void> writeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<int> value,
  );

  /// Subscribe to characteristic notifications. Returns a stream of byte values.
  Stream<List<int>> subscribeCharacteristic(
    String deviceId,
    String serviceUuid,
    String charUuid,
  );

  /// The most recent raw notifications seen on [charUuid] this connection, oldest
  /// first — a small ring the service fills whenever the characteristic is
  /// subscribed. Lets a late subscriber recover a push it arrived too late for
  /// (e.g. a device's connect-time info notification, which fires before the
  /// editor that wants it has mounted). Empty when none were captured.
  List<List<int>> recentNotifications(
    String deviceId,
    String serviceUuid,
    String charUuid,
  );

  /// The current ATT MTU for a connected device, in bytes.
  ///
  /// Callers that chunk bulk transfers (image frames) size their writes from
  /// this: usable payload per write is `mtu - 3`. Returns the BLE minimum of
  /// 23 when the platform has not reported a negotiated value — sizing for 23
  /// is always safe, just slower.
  Future<int> mtu(String deviceId);

  /// Read the current signal strength (RSSI, dBm) of a *connected* device.
  ///
  /// Drives the Find Device view's live proximity readout. Only valid while
  /// connected — a connected peripheral stops advertising, so the connection
  /// is the one place its RSSI can still be measured. Throws when the device
  /// is not connected.
  Future<int> readRssi(String deviceId);
}

/// A notification stream whose producer can report when subscription setup
/// has finished. Callers that must not miss the first reply should await
/// [ready] before writing their request. Other callers may treat it as a
/// plain stream, as before.
class BleReadyNotificationStream extends Stream<List<int>> {
  final Stream<List<int>> _inner;

  /// Completes when setup finishes, successfully or not. Errors are delivered
  /// on the stream so callers that never await this future see no new failure.
  final Future<void> ready;

  BleReadyNotificationStream(this._inner, this.ready);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> data)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _inner.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
}

/// An optional [BleService] capability: the platform can tell this app it may
/// not use Bluetooth, and can do so AFTER the fact.
///
/// iOS reports a denied CoreBluetooth authorization as an adapter STATE
/// (`unauthorized`), and it arrives as a transition: the user answers the
/// system prompt long after the scan that raised it asked, or revokes the
/// grant in Settings. The scan screen needs to hear that as "permission
/// needed", with its open-settings shortcut — not as [BleService.adapterReady]
/// going false, which it cannot tell apart from the radio being switched off.
///
/// A separate interface rather than a member of [BleService], because only a
/// stack that reports authorization through the adapter state has anything to
/// say here; a consumer checks for it with `is` and does without otherwise.
/// Declared as a [BleService] so that check promotes the service in place.
abstract interface class BleAuthorizationWatcher implements BleService {
  /// Whether the platform has refused this app permission to use Bluetooth —
  /// the current answer on listen, then every change.
  Stream<bool> adapterUnauthorized();

  /// Whether the platform lets this app use Bluetooth RIGHT NOW, asked
  /// without raising a prompt.
  ///
  /// The question the scan screen asks when it comes back to the foreground
  /// on the permission guidance: on Android a grant made in Settings restarts
  /// nothing and streams nothing, so nobody tells the screen unless it asks.
  /// A no leaves the guidance where it was; only a yes clears it. Must not
  /// prompt — a screen that re-asked on every resume would be the flicker the
  /// guidance exists to stop.
  Future<bool> isAuthorized();
}

/// An optional [BleService] capability: abandon a connect that has not
/// resolved yet without releasing a link somebody else holds.
///
/// [BleService.disconnect] means "I am done with my claim": on the last
/// claim it tears the platform link down, and with no claim at all it tears
/// down whatever is there as a best-effort cleanup. A caller that backs out
/// of a connect it is still waiting on holds no claim yet, so calling
/// disconnect there released SOMEONE ELSE's — a group run or a device
/// client already connected to the same peripheral lost its link because a
/// screen was left during "Connecting...".
///
/// A separate interface rather than a member of [BleService], for the same
/// reason as [BleAuthorizationWatcher]: only a stack with a cancellable
/// platform connect has anything to do here, and a consumer without it
/// simply lets the connect resolve and releases the claim it gets.
abstract interface class BleConnectCanceller implements BleService {
  /// Cancel the caller's pending [BleService.connect] to [deviceId], if doing
  /// so cannot touch a link anyone owns: a no-op when the device already has
  /// a connection claim or another connect is queued for it. Never releases
  /// a claim. If the connect wins the race anyway, it resolves normally and
  /// its caller owns (and must release) the claim it took.
  Future<void> cancelConnect(String deviceId);
}

/// An optional [BleService] capability: read what a characteristic says about
/// itself, such as its unit or the name its maker gave it.
abstract interface class BleDescriptorReader implements BleService {
  /// The value of the descriptor [descriptorUuid], or null for a
  /// characteristic that has none.
  Future<List<int>?> readDescriptor(
    String deviceId,
    String serviceUuid,
    String charUuid,
    String descriptorUuid,
  );
}

/// An optional [BleService] capability: write one command's packets as a
/// unit.
///
/// Some commands only mean something as a run of GATT writes. An Orba's
/// BLE-MIDI SysEx is split across several packets that the device reassembles
/// in arrival order, so another write to the same device landing between two
/// of them corrupts the message while every write on its own succeeds — the
/// screen said "Sent" over a SysEx the device could not parse. Issuing the
/// packets one [BleService.writeCharacteristic] at a time cannot prevent
/// that: flutter_blue_plus queues each call separately, so a second command
/// tapped mid-send slots its packets between the first's.
///
/// A separate interface rather than a member of [BleService], for the reason
/// [BleConnectCanceller] gives: only a stack that can actually hold other
/// writes back has anything to offer here. A caller without it writes the
/// packets one by one, which is all such a stack can do anyway.
abstract interface class BlePacketWriter implements BleService {
  /// Write [packets] to one characteristic, in order, with no other write to
  /// [deviceId] — through this method or [BleService.writeCharacteristic] —
  /// landing between the first and the last.
  ///
  /// Stops at the first packet that fails and throws what it threw, after
  /// calling [onPacketWritten] once for each packet that landed before it, so
  /// a caller can tell a command refused outright from one cut off partway.
  Future<void> writeCharacteristicPackets(
    String deviceId,
    String serviceUuid,
    String charUuid,
    List<List<int>> packets, {
    void Function()? onPacketWritten,
  });
}
