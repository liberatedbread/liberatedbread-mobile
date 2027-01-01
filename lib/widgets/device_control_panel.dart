// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/light_modes.dart';
import '../core/device_category.dart';
import '../core/hex.dart';
import '../core/plain_commands.dart';
import '../models/ble_discovered_service.dart';
import '../models/health_measurement_plan.dart';
import '../providers/ble_session_provider.dart';
import '../providers/casambi_provider.dart';
import '../providers/device_description_provider.dart';
import '../providers/device_spec_match_provider.dart';
import '../providers/network_control_provider.dart';
import '../providers/saved_device_provider.dart' show savedDevicesProvider;
import '../providers/spec_choice_provider.dart';
import '../providers/spec_codec_provider.dart';
import '../screens/device_type_picker_screen.dart' show chooseDeviceType;
import '../services/ble_credentials.dart';
import '../services/ipl_setup_session.dart' show foreoProModeCommands;
import '../services/number_registry.dart';
import '../services/reading_recorder.dart'
    show ReadingRecorder, recordedEntities;
import '../services/spec_codec.dart';
import 'binary_sensor_card.dart';
import 'ble_credentials_section.dart';
import 'ble_session_panel.dart';
import 'casambi_network_panel.dart';
import 'entity_sensor_card.dart';
import 'entity_cards/ble_entity_action_card.dart';
import 'health/health_measurement_panel.dart';
import 'ipl_setup_panel.dart';
import 'led_image_widget.dart';
import 'local_access_notice.dart';
import 'light_control_card.dart';
import 'light_modes_card.dart';
import 'rabbit_air_controls_panel.dart';
import 'raw_characteristic_widget.dart';
import 'reading_history_card.dart';
import 'setpoint_control_card.dart';
import 'standard_io_card.dart';
import 'standard_treadmill_card.dart';
import 'switch_control_card.dart';
import 'treadmill_control_card.dart';
import 'typed_characteristic_widget.dart';
import 'typed_command_widget.dart';
import '../core/mono_text.dart';
import 'phone_music_card.dart';
import 'print/print_label_entry.dart';

/// Whether a device's "Advanced" section — its raw Bluetooth services — is
/// open, per device id. Closed until the user opens it.
///
/// A provider rather than state on the header tile: the service cards it
/// shows and hides are separate items of the panel's lazy list (see the
/// note on `findChildIndexCallback` for why they must stay that way).
final _advancedOpenProvider = StateProvider.autoDispose.family<bool, String>(
  (ref, deviceId) => false,
);

/// Displays the services/characteristics of a connected device. When the device
/// matches a bundled device spec, characteristics are rendered as typed
/// controls (command buttons, sliders, decoded values); anything unmatched
/// falls back to the raw GATT/hex browser.
class DeviceControlPanel extends ConsumerWidget {
  final String deviceId;
  final String deviceName;
  final List<BleDiscoveredService> services;

  /// The device's advertised manufacturer data (company id -> value bytes),
  /// from the scan. Forwarded to the pixel editor so a panel that advertises
  /// its real resolution can size the canvas to it. Empty for devices reached
  /// without a fresh scan (e.g. reconnect), which just falls back to defaults.
  final Map<int, List<int>> manufacturerData;

  /// The device screen's connection summary (name, Find, Disconnect), drawn
  /// as the list's first item so it scrolls away with the content instead of
  /// holding a third of the screen. Pinned above the body on the two paths
  /// that are not this list, so Find and Disconnect stay reachable there too.
  final Widget? header;

  /// What keeps the readings of the device type in use, or null for one whose
  /// readings are not kept.
  final ReadingRecorder? Function(MatchedSpec chosen)? recorderFor;

  const DeviceControlPanel({
    super.key,
    required this.deviceId,
    required this.deviceName,
    required this.services,
    this.manufacturerData = const {},
    this.header,
    this.recorderFor,
  });

  /// [body] under the header, for the paths that do not build the list.
  Widget _underHeader(Widget body) {
    final header = this.header;
    if (header == null) return body;
    return Column(
      children: [
        header,
        Expanded(child: body),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (services.isEmpty) {
      return _underHeader(
        const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Connected, but no controllable features were found. Go back '
              'and reconnect, or open the pairing guide from Nearby.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    // Names standard services the spec does not describe. Watched, not read:
    // it resolves a frame or two after the first build, and the cards should
    // gain their names when it does rather than on the next unrelated
    // rebuild.
    final registry = ref.watch(numberRegistryProvider);

    // What the core reads with no spec: the services the Bluetooth SIG
    // defines. A spec that describes one keeps the last word on it.
    final standard =
        ref
            .watch(
              standardServicesProvider(
                standardServicesKey(services.map((s) => s.uuid)),
              ),
            )
            .valueOrNull ??
        const <String, ServiceDto>{};
    final standardNames = {
      for (final service in services)
        if (!isInfrastructureService(service.uuid))
          ?standard[normalizeUuid(service.uuid)]?.name,
    };

    // valueOrNull rather than asData: on a recompute (e.g. a spec choice was
    // just saved) riverpod re-emits AsyncLoading, and asData would go null —
    // momentarily unmounting typed controls and the LED editor (destroying
    // its drawn frames) before the fresh result lands. valueOrNull keeps the
    // previous outcome through the reload; a first load still starts null,
    // showing the raw browser until the match resolves.
    final request = SpecMatchRequest.forServices(
      deviceId: deviceId,
      deviceName: deviceName,
      services: services,
    );
    final outcome = ref.watch(matchedDeviceSpecProvider(request)).valueOrNull;
    final match = outcome?.chosen;

    // Which of a family spec's entities belong to THIS model. A spec declares
    // one per model — seeblue and leds2rave4 each declare two lights with the
    // same name on different command dialects — and the BLE path used to hand
    // every model's across at once, leaving the dedupe below to keep whichever
    // came first. That is how a LEDGlowV2 got driven with the Direct dialect's
    // frames.
    //
    // Null while it resolves and for a device matching no variant, and BOTH
    // mean "do not narrow": showing everything is what shipped before this,
    // and narrowing a device we cannot identify would blank it.
    //
    // A device that only listens to its owner says what it is by what they
    // gave, and shows nothing it would not answer until they have.
    final sessionSetup = match == null || !mayNeedBleSession(match.spec)
        ? null
        : ref.watch(
            bleSessionSetupProvider((deviceId: deviceId, specYaml: match.yaml)),
          );
    final session = sessionSetup?.valueOrNull;
    final sessionClosed =
        sessionSetup != null &&
        !sessionSetup.hasError &&
        (!sessionSetup.hasValue ||
            (session != null &&
                (session.setup.missing.isNotEmpty ||
                    session.setup.problem != null)));
    final sessionVariant = session?.setup.variant;
    final matchedVariants = sessionVariant != null
        ? {sessionVariant}
        : match == null
        ? null
        : ref
              .watch(
                bleVariantNamesProvider((request: request, yaml: match.yaml)),
              )
              .valueOrNull;

    /// Whether [entity] belongs to the model in front of us. An unscoped
    /// entity always does; a scoped one does when the narrowing picked one of
    /// its variants. A null or empty narrowing means show everything.
    bool forThisDevice(EntityDto entity) =>
        matchedVariants == null ||
        matchedVariants.isEmpty ||
        entity.variants.isEmpty ||
        entity.variants.any(matchedVariants.contains);

    // A Rabbit Air purifier matched over BLE: its spec's entities ride the
    // encrypted envelope protocol, not the typed GATT command model — the
    // same check NetworkDeviceScreen makes, from this side's spec match. The
    // whole panel is the shared Rabbit Air surface over the BLE transport.
    final rabbitAirEntities = match == null
        ? null
        : ref.watch(rabbitAirBleControlsProvider(match.yaml)).valueOrNull;
    // The way back from a type the user picked. On every path that has one:
    // without it a wrong pick is for good.
    final savedChoice = outcome?.source == SpecChoiceSource.saved
        ? _SavedChoiceBanner(
            key: const ValueKey('saved-choice-banner'),
            deviceId: deviceId,
            chosen: outcome!.chosen!,
            confirmed: outcome.confirmed,
          )
        : null;
    if (match != null && rabbitAirEntities != null) {
      return _underHeader(
        RabbitAirBleControlsPanel(
          key: const ValueKey('rabbit-air-ble-controls'),
          deviceId: deviceId,
          specYaml: match.yaml,
          entities: rabbitAirEntities,
          services: services,
          leading: savedChoice,
        ),
      );
    }

    // Entities the spec declares, paired with the discovered service that
    // actually carries them. An entity whose characteristics were not
    // discovered on this device is dropped: the spec may describe a variant
    // with more hardware than the unit in front of us.
    //
    // Sensors and binary sensors become readings; `switch` and `light`
    // entities become control cards when the spec resolved something for
    // them (a sendable action, or at least readable state for a switch).
    // Anything else still comes through the typed command widgets below.
    //
    // One display name renders once. A family spec declares the same logical
    // reading once per variant-specific binding — Airthings' "Radon 24h
    // Average" exists against the Gen 1 radon characteristic AND each model's
    // combined packet, with disjoint variants — and most hardware carries
    // exactly one of those characteristics, so the bindings dedupe themselves.
    // Anything that carries two variants' services would show one reading
    // several times. First spec-order binding that resolved wins.
    final healthPlan = match == null
        ? null
        : healthMeasurementPlan(match.spec, services);
    bool handledByHealthPanel(EntityDto entity) {
      final stateChar = entity.stateCharacteristic;
      return stateChar != null &&
          (healthPlan?.handledCharacteristicUuids.contains(
                normalizeUuid(stateChar),
              ) ??
              false);
    }

    final seen = <String>{};
    final readings = <({EntityDto entity, String serviceUuid})>[];
    final controls = <({EntityDto entity, String? stateServiceUuid})>[];
    for (final entity
        in sessionClosed
            ? const <EntityDto>[]
            : match?.spec.entities ?? const <EntityDto>[]) {
      // An entity scoped to a model this device is NOT does not exist here —
      // it is not hidden, and it is not counted below. bindings.rs states that
      // rule where variant scoping is decided; this is the BLE end of it.
      if (!forThisDevice(entity)) continue;
      if (handledByHealthPanel(entity)) continue;
      // The discovered service owning the entity's state characteristic,
      // when it has one and this device carries it.
      final stateChar = entity.stateCharacteristic;
      final owningState = stateChar == null
          ? null
          : services
                .where(
                  (s) => s.characteristics.any(
                    (c) => normalizeUuid(c.uuid) == normalizeUuid(stateChar),
                  ),
                )
                .firstOrNull;

      switch (entity.platform) {
        case null || 'sensor' || 'binary_sensor':
          if (owningState == null) continue;
          if (!seen.add('${entity.platform}|${entity.name}')) continue;
          readings.add((entity: entity, serviceUuid: owningState.uuid));
        case 'switch' ||
            'light' ||
            'number' ||
            'climate' ||
            'button' ||
            'select' ||
            'fan' ||
            'cover':
          // At least one action must target a characteristic this device
          // actually has; a switch or setpoint may instead ride on readable
          // state alone (ember's temperature control has no sendable command,
          // and is still worth showing as a live reading).
          final actionsDiscovered = entity.actions.any(
            (a) => services.any(
              (s) => s.characteristics.any(
                (c) =>
                    normalizeUuid(c.uuid) ==
                    normalizeUuid(a.characteristicUuid),
              ),
            ),
          );
          // A button/select/fan/cover without a resolved action on discovered
          // hardware is a dead control, not a reading — hide it (the count
          // below says so) rather than draw something that cannot send.
          final stateOnly =
              owningState != null &&
              switch (entity.platform) {
                'light' || 'button' || 'select' || 'fan' || 'cover' => false,
                _ => true,
              };
          if (!actionsDiscovered && !stateOnly) continue;
          if (!seen.add('${entity.platform}|${entity.name}')) continue;
          controls.add((entity: entity, stateServiceUuid: owningState?.uuid));
        default:
          continue;
      }
    }

    // The hide rule's honest half: everything declared for this device that
    // is not on screen — dropped at the spec level (unsendable encodings,
    // unresolved bindings) or here (its characteristic absent from this
    // unit, a platform this panel cannot draw). Dedup survivors: a name
    // rendered once under any binding is not hidden.
    final shownNames = {
      for (final r in readings) r.entity.name,
      for (final c in controls) c.entity.name,
      ...?match?.spec.entities
          .where(forThisDevice)
          .where(handledByHealthPanel)
          .map((entity) => entity.name),
    };
    // Nothing is said of what waits for the owner's details: the panel that
    // asks for them does.
    final hiddenNames = <String>{
      if (!sessionClosed) ...{
        ...?match?.spec.hiddenEntityNames,
        ...?match?.spec.entities
            // Another model's entity is not "not available on this device yet",
            // it is not this device's at all. Counting it would put a permanent
            // "2 controls are not available" on every family device.
            .where(forThisDevice)
            .map((e) => e.name)
            .where((name) => !shownNames.contains(name)),
      },
    }.toList();

    // A sensor device's product is its readings; the GATT tree below them is
    // plumbing. When the matched spec says this is a sensor and its readings
    // are on screen, the raw service cards start folded so the first screen
    // is radon and CO₂, not the OAD firmware service — still one tap away.
    final category = DeviceCategory.parse(match?.spec.category);
    final foldRawServices =
        healthPlan != null ||
        (readings.isNotEmpty && category == DeviceCategory.sensor);

    // One nobody wrote a spec for gets the same card from the Bluetooth
    // standard. Not before the match is in: a walking pad speaks the standard
    // too, and its own spec knows better.
    final standardTreadmill =
        outcome == null || category == DeviceCategory.treadmill
        ? null
        : services
              .where(
                (s) =>
                    isStandardTreadmill(s) &&
                    standard.containsKey(normalizeUuid(s.uuid)) &&
                    (match == null ||
                        findServiceForUuid(match.spec, s.uuid) == null),
              )
              .firstOrNull;

    // A treadmill's Start/Stop/Target Speed are the card's big buttons and
    // slider above everything; listing them again as generic cards under it
    // drew every verb twice.
    final drawnByTreadmillCard =
        match != null && category == DeviceCategory.treadmill
        ? treadmillCardEntityNames(
            match.spec.services,
            services,
            match.spec.entities.where(forThisDevice).toList(),
          )
        : const <String>{};
    final listedControls = [
      for (final control in controls)
        if (!drawnByTreadmillCard.contains(control.entity.name)) control,
    ];

    // The same double-drawing for a light, one level down: its Control
    // Service opened expanded under the light card and repeated Power on,
    // Power off, brightness and colour as generic command cards. Those
    // services start folded — not removed, the raw commands and the decoded
    // status are still one tap away — like a sensor's under its readings.
    // Matched by the characteristics the light binds, against what was
    // discovered — the same test that let the entity through above — so the
    // spec's service spelling never has to agree with the peripheral's.
    final lightChars = <String>{
      for (final control in listedControls)
        if (control.entity.platform == 'light') ...[
          for (final action in control.entity.actions)
            normalizeUuid(action.characteristicUuid),
          if (control.entity.stateCharacteristic case final state?)
            normalizeUuid(state),
        ],
    };
    bool drawnByLightCard(BleDiscoveredService service) => service
        .characteristics
        .any((c) => lightChars.contains(normalizeUuid(c.uuid)));

    // And for any device, a service that is nothing but readings already on
    // screen: a light's Battery Service drew "Battery 85 %" a second time,
    // under the Readings card's own. EVERY characteristic, not any: a service
    // that also carries something no card draws opens with that in sight.
    final readingChars = <String>{
      for (final r in readings)
        if (r.entity.stateCharacteristic case final state?)
          normalizeUuid(state),
      ...?healthPlan?.handledCharacteristicUuids,
    };
    bool drawnByReadings(BleDiscoveredService service) =>
        service.characteristics.isNotEmpty &&
        service.characteristics.every(
          (c) => readingChars.contains(normalizeUuid(c.uuid)),
        );

    // What the cards on screen send themselves.
    final cardCommands = <String>{
      for (final control in controls)
        for (final action in control.entity.actions)
          if (action.commandName case final name?)
            '${normalizeUuid(action.characteristicUuid)}|$name',
      // And what the cards ask in order to read.
      for (final entity in [
        for (final control in controls) control.entity,
        for (final reading in readings) reading.entity,
      ])
        if (entity.poll case EntityActionDto(
          :final characteristicUuid,
          commandName: final name?,
        ))
          '${normalizeUuid(characteristicUuid)}|$name',
    };
    CharacteristicDto? specCharFor(
      BleDiscoveredService service,
      BleDiscoveredCharacteristic char,
    ) {
      if (match == null) return null;
      final specService = findServiceForUuid(match.spec, service.uuid);
      return (specService == null
              ? null
              : findCharForUuid(specService, char.uuid)) ??
          findCharacteristicSpec(match.spec, char.uuid)?.characteristic;
    }

    // Raw hex is for the device nothing else is known about. Once a device
    // definition matched and put real controls on screen, the GATT tree under
    // them is plumbing at best and a loaded gun at worst — a UUID-titled
    // card with a "Write hex" field, open by default, on a device whose
    // owner came to change a light's colour. So a matched device's services
    // move under one closed "Advanced" row, and the plain settings among
    // their commands are lifted out of it below.
    //
    // Unless there is nothing else: a matched spec whose entities resolved
    // nothing on this unit has only its GATT tree to show, and hiding it
    // would leave a header and one closed row. There, what the spec describes
    // stays on screen.
    bool describedBySpec(BleDiscoveredService service) =>
        service.characteristics.any((c) => specCharFor(service, c) != null);
    bool foldedService(BleDiscoveredService service) =>
        foldRawServices ||
        drawnByLightCard(service) ||
        drawnByReadings(service);
    final hasCards =
        match != null &&
        (sessionClosed ||
            listedControls.isNotEmpty ||
            readings.isNotEmpty ||
            healthPlan != null ||
            match.spec.imageUpload != null ||
            drawnByTreadmillCard.isNotEmpty ||
            (match.spec.protocolHandler?.startsWith('ipl_') ?? false));
    final advancedPositions = <int>{
      if (match != null)
        for (var i = 0; i < services.length; i++)
          if (hasCards || !describedBySpec(services[i])) i,
    };
    final discovered = {
      for (final service in services)
        for (final char in service.characteristics) normalizeUuid(char.uuid),
    };
    // Only where light is what the thing is for: a mug has a coloured light
    // too, and a thermostat has a clock.
    final lightsFirst =
        category == DeviceCategory.light || category == DeviceCategory.display;
    final lightModes = match != null && lightsFirst
        ? lightModesOf(
            match.spec,
            match.spec.entities.where(forThisDevice),
            discovered: discovered,
          )
        : const <LightMode>[];
    // What went under Advanced that somebody would look for: a thermometer's
    // units, a cuff's clock, a mug's volume. A light's own service is left
    // out on purpose, as [lightModesOf] names what is worth having there; a
    // lock's stay where it takes a decision to reach them; a treadmill's card
    // has the belt to itself; and a printer the app prints to has only the
    // steps of a job, which the app sends itself.
    final more =
        <({String serviceUuid, CharacteristicDto char, Set<String> names})>[];
    final lifted = <String>{};
    if (match != null &&
        hasCards &&
        !sessionClosed &&
        category != DeviceCategory.lock &&
        category != DeviceCategory.treadmill &&
        (category != DeviceCategory.printer ||
            match.spec.imageUpload == null)) {
      final drawn = {
        ...cardCommands,
        for (final mode in lightModes)
          '${normalizeUuid(mode.charUuid)}|${mode.command.name}',
      };
      final setupOwned = _setupOwnedCommands(match.spec);
      final now = clock.now();
      for (final service in services) {
        if (lightsFirst && drawnByLightCard(service)) continue;
        for (final char in service.characteristics) {
          final uuid = normalizeUuid(char.uuid);
          if (healthPlan?.handledCharacteristicUuids.contains(uuid) ?? false) {
            continue;
          }
          final specChar = specCharFor(service, char);
          final names = {
            for (final command in specChar?.commands ?? const <CommandDto>[])
              if (isPlainCommand(command, now) &&
                  !setupOwned.contains(command.name) &&
                  !drawn.contains('$uuid|${command.name}') &&
                  lifted.add('$uuid|${command.name}'))
                command.name,
          };
          if (names.isEmpty) continue;
          more.add((serviceUuid: service.uuid, char: specChar!, names: names));
        }
      }
    }
    final groupAdvanced =
        advancedPositions.isNotEmpty &&
        (hasCards || advancedPositions.length < services.length);
    final advancedOpen =
        groupAdvanced && ref.watch(_advancedOpenProvider(deviceId));
    // List order: the services still on the main surface, then the Advanced
    // row, then the services under it. Positions, not copies — a card's key
    // is its position in `services`, wherever the list puts it.
    // With no spec, what the device is for comes before what every device has.
    bool leads(int i) =>
        match == null &&
        !isInfrastructureService(services[i].uuid) &&
        standard.containsKey(normalizeUuid(services[i].uuid));
    final mainPositions = [
      for (var i = 0; i < services.length; i++)
        if (!groupAdvanced || !advancedPositions.contains(i)) i,
    ];
    final serviceOrder = <int>[
      ...mainPositions.where(leads),
      ...mainPositions.where((i) => !leads(i)),
      if (groupAdvanced) ...advancedPositions,
    ];
    final primaryCount = groupAdvanced
        ? services.length - advancedPositions.length
        : services.length;

    // Leading slots above the raw service list: the spec chooser when several
    // specs tie (raw controls stay usable below it), a banner when the active
    // spec is a saved user choice (with the way to change it), the LED image
    // editor for specs declaring a pixel surface, then any spec-declared
    // readings once a spec is chosen. Chooser and banner are mutually
    // exclusive today — no spec is chosen while a choice is pending — but
    // built as a list so that isn't load-bearing.
    // Every slot is keyed: leading slots appear/disappear as the match
    // resolves or the user answers the chooser, and without keys Flutter
    // re-pairs the STATEFUL service cards positionally — a card labeled with
    // service B would keep service A's element state (including notify
    // subscriptions bound in initState) after the shift.
    final header = this.header;
    final isCasambi = isCasambiHandler(match?.spec.protocolHandler);
    final target = isCasambi
        ? ref.watch(casambiTargetProvider(deviceId))
        : null;
    void askType() => unawaited(
      chooseDeviceType(
        context,
        ref,
        deviceId: deviceId,
        services: services,
        current: match == null ? null : specKeyFor(match.spec),
      ),
    );
    final leading = <Widget>[
      if (header != null)
        KeyedSubtree(key: const ValueKey('connected-header'), child: header),
      if (outcome != null && outcome.needsChoice)
        _SpecChoicePrompt(
          key: const ValueKey('spec-choice-prompt'),
          deviceId: deviceId,
          candidates: outcome.candidates,
          onNoneOfThese: askType,
        ),
      ?savedChoice,
      // Which spec is driving this screen, when the app worked it out on its
      // own. The scan list stated a device's name and type before the tap;
      // arriving here and finding neither — just controls, appearing — leaves
      // the user to infer what the app decided and no way to check it. The
      // banner above already answers this for a spec the user picked.
      if (outcome != null && outcome.source == SpecChoiceSource.auto)
        _MatchedSpecHeader(
          key: const ValueKey('matched-spec-header'),
          chosen: outcome.chosen!,
          onChange: askType,
        ),
      if (outcome?.source == SpecChoiceSource.none)
        Card(
          key: const ValueKey('unmatched-device-header'),
          margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  standardNames.isEmpty
                      ? 'No typed controls matched this device. Its raw '
                            'Bluetooth services are below; values and writes '
                            'are hexadecimal bytes. If you know what it is, '
                            'choose its type to get its controls.'
                      : 'This device uses standard Bluetooth: '
                            '${standardNames.join(', ')}. Anything the '
                            'standard does not cover is shown as hexadecimal '
                            'bytes. If you know what it is, choosing its type '
                            'may add more controls.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: askType,
                  child: const Text('Choose device type'),
                ),
              ],
            ),
          ),
        ),
      if (match != null && healthPlan != null)
        HealthMeasurementPanel(
          key: const ValueKey('health-measurement-panel'),
          deviceId: deviceId,
          specYaml: match.yaml,
          spec: match.spec,
          plan: healthPlan,
        ),
      if (match != null &&
          (match.spec.protocolHandler?.startsWith('ipl_') ?? false))
        IplSetupPanel(
          key: const ValueKey('ipl-setup-panel'),
          deviceId: deviceId,
          specYaml: match.yaml,
          spec: match.spec,
          services: services,
        ),
      // A raster printer gets the label composer ahead of the pixel editor:
      // typing a label is what a printer is for; drawing dots is the
      // fallback. Renders nothing for a device that is not one.
      if (match != null && match.spec.imageUpload != null)
        PrintLabelEntry(
          key: const ValueKey('print-label-entry'),
          deviceId: deviceId,
          specYaml: match.yaml,
          deviceName: match.spec.deviceName,
          matchedVariants: matchedVariants,
        ),
      if (match != null && match.spec.imageUpload != null)
        LedImageWidget(
          key: const ValueKey('led-image-editor'),
          deviceId: deviceId,
          imageUpload: match.spec.imageUpload!,
          storedUpload: match.spec.storedUpload,
          specYaml: match.yaml,
          manufacturerData: manufacturerData,
          isPrinter: category == DeviceCategory.printer,
        ),
      // A treadmill gets its transport-and-speed card above everything else:
      // the per-characteristic command widgets below expose the same commands,
      // but start/stop on a moving belt should not require finding the right
      // characteristic first. The card decides for itself whether the matched
      // spec resolves any verbs and renders nothing when it does not.
      if (standardTreadmill != null)
        StandardTreadmillCard(
          key: const ValueKey('standard-treadmill-card'),
          deviceId: deviceId,
          service: standardTreadmill,
          standard: standard[normalizeUuid(standardTreadmill.uuid)]!,
        ),
      if (match != null && category == DeviceCategory.treadmill)
        TreadmillControlCard(
          key: const ValueKey('treadmill-control-card'),
          deviceId: deviceId,
          specYaml: match.yaml,
          specServices: match.spec.services,
          services: services,
          // Narrowed by the same rule the cards below use. A walking-pad spec
          // declares a Start, a Stop and a Target Speed per protocol
          // GENERATION, all under the same names, so handing the card every
          // entity made it drive whichever generation the spec listed first.
          entities: match.spec.entities.where(forThisDevice).toList(),
        ),
      if (isCasambi)
        CasambiNetworkPanel(
          key: const ValueKey('casambi-network-panel'),
          deviceId: deviceId,
          manufacturerData: manufacturerData,
        ),
      // Above the controls, because it is why they do not work yet.
      if (match != null && sessionSetup == null)
        BleCredentialsSection(
          key: const ValueKey('ble-credentials'),
          deviceId: deviceId,
          specYaml: match.yaml,
          typedAsBytes: !bleSessionTakesCredentials(match.spec),
          serviceUuids: [for (final service in services) service.uuid],
        ),
      if (session != null)
        BleSessionPanel(
          key: const ValueKey('ble-session-panel'),
          deviceId: deviceId,
          specYaml: match!.yaml,
          setup: session,
        ),
      if (listedControls.isNotEmpty)
        _ControlsSection(
          // Per target on a Casambi network: a card remembers what it last
          // sent, and what was sent to the kitchen says nothing about the
          // hall.
          key: ValueKey(('controls-section', target)),
          deviceId: deviceId,
          controls: listedControls,
          specYaml: match!.yaml,
          spec: match.spec,
          discovered: discovered,
          category: category,
        ),
      if (match != null && lightsFirst) ...[
        if (lightModes.isNotEmpty)
          LightModesCard(
            key: const ValueKey('light-modes-card'),
            deviceId: deviceId,
            specYaml: match.yaml,
            modes: lightModes,
          ),
        if (phoneMusicTarget(
              match.spec,
              match.spec.entities.where(forThisDevice),
            )
            case final target?)
          PhoneMusicCard(
            key: const ValueKey('phone-music-card'),
            deviceId: deviceId,
            specYaml: match.yaml,
            target: target,
          ),
      ],
      if (readings.isNotEmpty)
        _ReadingsSection(
          key: const ValueKey('readings-section'),
          deviceId: deviceId,
          readings: readings,
          specYaml: match!.yaml,
          // The health panel keeps what it shows itself.
          recorder: healthPlan == null ? recorderFor?.call(match) : null,
        ),
      if (match != null && more.isNotEmpty)
        Card(
          key: const ValueKey('more-commands'),
          margin: _listCardMargin,
          child: ExpansionTile(
            key: const PageStorageKey('more-commands-tile'),
            shape: const Border(),
            collapsedShape: const Border(),
            leading: const Icon(Icons.tune),
            title: Text(
              category == DeviceCategory.sensor ? 'Settings' : 'More commands',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            children: [
              for (final (:serviceUuid, :char, :names) in more)
                TypedCommandWidget(
                  deviceId: deviceId,
                  serviceUuid: serviceUuid,
                  specYaml: match.yaml,
                  specChar: char,
                  excludedCommands: {
                    for (final command in char.commands)
                      if (!names.contains(command.name)) command.name,
                  },
                ),
            ],
          ),
        ),
      if (match != null &&
          healthPlan == null &&
          recordedEntities(match.spec).isNotEmpty)
        ReadingHistoryCard(
          key: const ValueKey('reading-history'),
          deviceId: deviceId,
        ),
      if (hiddenNames.isNotEmpty)
        _HiddenEntitiesNote(
          key: const ValueKey('hidden-entities-note'),
          names: hiddenNames,
        ),
    ];

    // The keys above are only half the job. A lazy builder's delegate has no
    // way back from a key to an index unless it is given one, so it still
    // reconciles strictly per-index: at index i the old child holds
    // `service:B` and the new one wants `service:A`, `Widget.canUpdate` is
    // false, and the element is torn down and re-inflated rather than carried
    // across. That is not a cosmetic rebuild here. Every notify-capable
    // characteristic subscribes in `initState` and unsubscribes in `dispose`;
    // the incoming element's `setNotifyValue(true)` runs during the rebuild
    // and the outgoing one's `setNotifyValue(false)` in `finalizeTree` later
    // in the same frame, against the same characteristic, with no reference
    // counting between them. When the disable lands last that characteristic
    // goes quiet for the rest of the session. And `leading.length` changes on
    // essentially every connect: the match provider is `AsyncLoading` for the
    // first frame, so the list starts empty and grows a slot a microtask
    // later. It also throws away whatever the user had typed into a raw write
    // field. `findChildIndexCallback` closes that: the delegate looks the key
    // up, finds the child at its new index, and updates it in place.
    final childIndexByKey = <Key, int>{
      for (var i = 0; i < leading.length; i++) ?leading[i].key: i,
      // The index is part of the key, not just the value. GATT permits a
      // peripheral to expose several instances of one service UUID, and a
      // UUID-only key made those instances collide: two children built with
      // the same key, and a map that kept only the last of them — so
      // `findChildIndexCallback` handed both cards the same index and the
      // per-index reconciliation this callback exists to prevent came
      // straight back.
      //
      // The value is where the card sits NOW: the Advanced row takes one
      // slot after the main-surface services, and the services under it
      // follow. A card moving between the two groups (the match resolving)
      // keeps its key, so it is carried across like any other shift.
      for (var slot = 0; slot < serviceOrder.length; slot++)
        ValueKey(
          'service:${serviceOrder[slot]}:'
          '${normalizeUuid(services[serviceOrder[slot]].uuid)}',
        ): leading.length +
            slot +
            (groupAdvanced && slot >= primaryCount ? 1 : 0),
      if (groupAdvanced) _advancedRowKey: leading.length + primaryCount,
    };

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: services.length + leading.length + (groupAdvanced ? 1 : 0),
      findChildIndexCallback: (key) => childIndexByKey[key],
      itemBuilder: (context, index) {
        if (index < leading.length) return leading[index];
        var slot = index - leading.length;
        if (groupAdvanced) {
          if (slot == primaryCount) {
            return _AdvancedRow(
              key: _advancedRowKey,
              count: advancedPositions.length,
              open: advancedOpen,
              onToggle: () =>
                  ref.read(_advancedOpenProvider(deviceId).notifier).state =
                      !advancedOpen,
            );
          }
          if (slot > primaryCount) slot--;
        }
        // Keyed on the service's own position, NOT the list index: the list
        // index shifts as slots appear and disappear, and a key that shifts
        // with it is not a key — it remounts the very cards
        // findChildIndexCallback exists to carry across.
        final position = serviceOrder[slot];
        final service = services[position];
        return _ServiceCard(
          key: ValueKey('service:$position:${normalizeUuid(service.uuid)}'),
          deviceId: deviceId,
          service: service,
          matched: match,
          standard: standard[normalizeUuid(service.uuid)],
          repeated: _repeats(services.take(position), service),
          registry: registry,
          handledCharacteristics:
              healthPlan?.handledCharacteristicUuids ?? const {},
          lifted: lifted,
          foldedForReadings: foldedService(service),
          hidden:
              groupAdvanced &&
              advancedPositions.contains(position) &&
              !advancedOpen,
        );
      },
    );
  }
}

/// Whether one of [before] has the UUID of [service] and one of its
/// characteristics. The phone's Bluetooth layer finds both by their UUIDs, so
/// whatever is asked of [service] would go to that one.
bool _repeats(
  Iterable<BleDiscoveredService> before,
  BleDiscoveredService service,
) {
  Set<String> held(BleDiscoveredService service) => {
    for (final c in service.characteristics) normalizeUuid(c.uuid),
  };
  return before.any(
    (other) =>
        normalizeUuid(other.uuid) == normalizeUuid(service.uuid) &&
        held(other).intersection(held(service)).isNotEmpty,
  );
}

/// The commands [IplSetupPanel] sends, with what it asks first.
Set<String> _setupOwnedCommands(DeviceSpecDto spec) =>
    switch (spec.protocolHandler) {
      'ipl_braun' => const {'measure_skin_tone', 'start_patch_test'},
      'ipl_foreo' => foreoProModeCommands,
      _ => const {},
    };

const _advancedRowKey = ValueKey('advanced-services');

/// The closed-by-default row a matched device's raw Bluetooth services sit
/// under. One tap opens it; the service cards are the list items after it.
class _AdvancedRow extends StatelessWidget {
  final int count;
  final bool open;
  final VoidCallback onToggle;

  const _AdvancedRow({
    super.key,
    required this.count,
    required this.open,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: _listCardMargin,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        expanded: open,
        child: ListTile(
          leading: const Icon(Icons.build_outlined),
          // Never broken mid-word: at the largest text size the trailing
          // chevron left room for "Advance / d".
          title: const Text(
            'Advanced',
            style: TextStyle(fontWeight: FontWeight.bold),
            softWrap: false,
            overflow: TextOverflow.fade,
          ),
          subtitle: Text(
            '$count raw Bluetooth service${count == 1 ? '' : 's'}, for '
            'troubleshooting. Sending the wrong raw values can upset the '
            'device.',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
          onTap: onToggle,
        ),
      ),
    );
  }
}

/// The margin every full-width card in the panel's list takes, so the
/// service cards line up with the header and section cards above them.
const _listCardMargin = EdgeInsets.fromLTRB(8, 4, 8, 4);

/// Record the user's answer to which type [deviceId] is; see
/// [rememberSpecChoice].
void _remember(WidgetRef ref, String deviceId, String? specKey) => unawaited(
  rememberSpecChoice(
    choices: ref.read(specChoicesProvider.notifier),
    savedDevices: ref.read(savedDevicesProvider.notifier),
    deviceId: deviceId,
    specKey: specKey,
  ),
);

/// Names the spec the app matched this device to, and what kind of device that
/// makes it.
///
/// Same icon and same wording as the scan list, now backed by the device's real
/// GATT database rather than an advertisement — this is where the row's claim
/// gets kept. And where it is put right: a wrong match had no way out, since
/// only a tie was ever asked about.
class _MatchedSpecHeader extends StatelessWidget {
  final MatchedSpec chosen;
  final VoidCallback onChange;

  const _MatchedSpecHeader({
    super.key,
    required this.chosen,
    required this.onChange,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final category = DeviceCategory.parse(chosen.spec.category);

    // At an accessibility text size one line is "Example S…": give the name
    // and the kind a second line before cutting either.
    final nameLines = MediaQuery.textScalerOf(context).scale(1) > 1.5 ? 2 : 1;

    final card = Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Padding(
        // The button is a tap target tall, so it sets the card's height.
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                category?.icon ?? unknownDeviceIcon,
                color: scheme.onSecondaryContainer,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chosen.spec.deviceName,
                    style: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: nameLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    // Reads as a plain noun beside the maker, e.g.
                    // "Light · Govee". A spec predating `category` gets the
                    // manufacturer alone rather than a placeholder that says
                    // nothing.
                    [
                      if (category != null) category.label,
                      chosen.spec.manufacturer,
                    ].join(' · '),
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                    maxLines: nameLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: onChange,
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
    // A spec that says nothing local is known to work says so directly under
    // its name, above what would otherwise be an unexplained empty panel; one
    // that names third-party software says what to use instead.
    if (localAccessWarning(chosen.spec.localAccessStatus) == null &&
        chosen.spec.localAccessSoftware.isEmpty) {
      return card;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        LocalAccessNotice(
          status: chosen.spec.localAccessStatus,
          summary: chosen.spec.localAccessSummary,
          software: chosen.spec.localAccessSoftware,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        ),
      ],
    );
  }
}

/// Shows that this device's controls come from a spec the user picked, with
/// the way to change it.
///
/// Without this, a saved choice is invisible — the panel simply renders the
/// chosen spec's controls, indistinguishable from a confident automatic
/// match — so a wrong pick would be permanent with nothing to revisit.
/// Clearing the stored choice re-runs matching in place: if the candidates
/// still tie, the chooser card returns; if matching has since become
/// unambiguous, the automatic winner takes over and this banner disappears.
class _SavedChoiceBanner extends ConsumerWidget {
  final String deviceId;
  final MatchedSpec chosen;

  /// Whether the device itself bears the pick out; see
  /// [SpecMatchOutcome.confirmed].
  final bool confirmed;

  const _SavedChoiceBanner({
    super.key,
    required this.deviceId,
    required this.chosen,
    required this.confirmed,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Icon(Icons.bookmark_outlined, size: 20, color: scheme.secondary),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chosen.spec.deviceName,
                    style: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    'Device type you picked',
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (!confirmed)
                    Text(
                      'Nothing this device says points to this type. If its '
                      'controls do nothing, tap Change.',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => _remember(ref, deviceId, null),
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks the user which spec a device is when ranking cannot decide.
///
/// White-label hardware is why this state exists at all: several brands ship
/// the same GATT platform (identical service UUIDs), each with its own spec.
/// Guessing silently would pin another brand's name — and possibly command
/// set — to the device with nothing telling the user. The choice is stored
/// per device id ([specChoicesProvider]) and honored on future connections;
/// the raw GATT browser stays available below while the question is open.
class _SpecChoicePrompt extends ConsumerWidget {
  final String deviceId;
  final List<MatchedSpec> candidates;
  final VoidCallback onNoneOfThese;

  const _SpecChoicePrompt({
    super.key,
    required this.deviceId,
    required this.candidates,
    required this.onNoneOfThese,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline, color: scheme.secondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Which device is this?',
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${candidates.length} device types match equally well — they '
              'share the same Bluetooth services. Pick one to get named '
              'controls; your choice is remembered for this device.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            for (final candidate in candidates)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      alignment: Alignment.centerLeft,
                    ),
                    onPressed: () =>
                        _remember(ref, deviceId, specKeyFor(candidate.spec)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(candidate.spec.deviceName),
                        Text(
                          candidate.spec.manufacturer,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: onNoneOfThese,
              child: const Text('None of these'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Spec-declared readings, shown above the raw GATT services.
///
/// These come straight from the spec's `entities:` block, so a device gains a
/// named, unit-labelled reading purely by its spec being vendored — no
/// per-device code. `binary_sensor` entities get the on/off presentation;
/// everything else the numeric one.
///
/// Two or more numeric readings render as a grid of compact tiles rather than
/// a scroll of full-width banners: a sensor device is its dashboard, and an
/// Airthings' radon, CO₂, VOC, temperature, humidity and battery should be
/// one glance, not six swipes. A lone reading keeps the roomier row, and
/// binary sensors keep their full-width on/off presentation below the grid —
/// a state line, not a measurement tile.
/// The hide rule's honest half, on the BLE panel: the spec declares entities
/// this screen is not showing — an encoding the app cannot send, a binding
/// that resolved nothing, hardware this unit does not carry — and one muted
/// line says so instead of silently pretending they were never declared.
class _HiddenEntitiesNote extends StatelessWidget {
  final List<String> names;

  const _HiddenEntitiesNote({super.key, required this.names});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final label = names.length == 1
        ? '1 declared control is not available on this device yet '
              '(${names.single}).'
        : '${names.length} declared controls are not available on this '
              'device yet '
              '(${names.take(4).join(', ')}${names.length > 4 ? ', …' : ''}).';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadingsSection extends StatelessWidget {
  final String deviceId;
  final List<({EntityDto entity, String serviceUuid})> readings;
  final String specYaml;
  final ReadingRecorder? recorder;

  const _ReadingsSection({
    super.key,
    required this.deviceId,
    required this.readings,
    required this.specYaml,
    this.recorder,
  });

  /// Tiles narrower than this stop fitting a reading and its unit.
  static const double _minTileWidth = 170;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final numeric = [
      for (final r in readings)
        if (r.entity.platform != 'binary_sensor') r,
    ];
    final binary = [
      for (final r in readings)
        if (r.entity.platform == 'binary_sensor') r,
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Readings',
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 10),
          if (numeric.length == 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: EntitySensorCard(
                deviceId: deviceId,
                serviceUuid: numeric.single.serviceUuid,
                entity: numeric.single.entity,
                specYaml: specYaml,
                recorder: recorder,
              ),
            )
          else if (numeric.length > 1)
            LayoutBuilder(
              builder: (context, constraints) =>
                  _grid(numeric, constraints.maxWidth),
            ),
          for (final reading in binary) ...[
            BinarySensorCard(
              deviceId: deviceId,
              serviceUuid: reading.serviceUuid,
              entity: reading.entity,
              specYaml: specYaml,
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _grid(
    List<({EntityDto entity, String serviceUuid})> numeric,
    double maxWidth,
  ) {
    // As many columns as keep every tile at least [_minTileWidth] wide,
    // capped at three — past that a reading gets smaller than its label.
    // A width too narrow for two tiles falls back to full-width rows.
    final fit = maxWidth.isFinite ? maxWidth ~/ _minTileWidth : 1;
    final columns = fit.clamp(1, 3);
    return Column(
      children: [
        for (var row = 0; row < numeric.length; row += columns)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            // IntrinsicHeight + stretch gives every tile in a row the height
            // of its tallest sibling, so a tile whose value is still loading
            // does not sit shorter than a settled neighbour.
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = row; i < row + columns; i++) ...[
                    if (i > row) const SizedBox(width: 10),
                    Expanded(
                      child: i < numeric.length
                          ? EntitySensorCard(
                              deviceId: deviceId,
                              serviceUuid: numeric[i].serviceUuid,
                              entity: numeric[i].entity,
                              specYaml: specYaml,
                              recorder: recorder,
                              compact: columns > 1,
                            )
                          // Keeps a short last row's tiles the same width as
                          // every other row's.
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Spec-declared controls (switches, lights), shown above the readings.
///
/// Same payoff as the readings section, for the write direction: the spec's
/// resolved actions become working toggles, sliders and color pickers with no
/// per-device code.
class _ControlsSection extends StatefulWidget {
  final String deviceId;
  final List<({EntityDto entity, String? stateServiceUuid})> controls;
  final String specYaml;

  /// The matched spec, for what an entity action does not carry — a light's
  /// brightness unit.
  final DeviceSpecDto spec;

  /// The characteristics this unit has, however its spec's family is made.
  final Set<String> discovered;

  /// The matched spec's device class, for the controls whose meaning depends
  /// on it — a lock's switch is its bolt.
  final DeviceCategory? category;

  const _ControlsSection({
    super.key,
    required this.deviceId,
    required this.controls,
    required this.specYaml,
    required this.spec,
    required this.discovered,
    this.category,
  });

  @override
  State<_ControlsSection> createState() => _ControlsSectionState();
}

/// Kept alive, because this section is one item of the panel's lazy list:
/// scrolled out of view, its element — and every card under it — was
/// disposed, and scrolling back re-seeded each card from device state. The
/// cards hold what the user chose and what a send assumed (a light's 13%
/// brightness and colour, a switch's or setpoint's assumed position), which
/// a write-only light cannot read back, so the rebuilt card showed 80% again
/// for a light that was at 13%. One section, a handful of cards: cheap.
class _ControlsSectionState extends State<_ControlsSection>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final deviceId = widget.deviceId;
    final controls = widget.controls;
    final specYaml = widget.specYaml;
    final spec = widget.spec;
    final category = widget.category;
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Controls',
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 10),
          for (final control in controls) ...[
            // A card's state (what it last sent, the colour or speed the user
            // picked, a pending send) belongs to this entity in this spec.
            // Reused for another entity under the same element it showed that
            // entity's position instead, and a write-only one had no reading
            // to correct it.
            KeyedSubtree(
              key: ValueKey((
                deviceId,
                specYaml,
                control.entity.platform,
                control.entity.entityIndex,
                control.entity.name,
              )),
              child: switch (control.entity.platform) {
                'light' => LightControlCard(
                  deviceId: deviceId,
                  stateServiceUuid: control.stateServiceUuid,
                  entity: control.entity,
                  specYaml: specYaml,
                  spec: spec,
                  discovered: widget.discovered,
                ),
                'number' || 'climate' => SetpointControlCard(
                  deviceId: deviceId,
                  stateServiceUuid: control.stateServiceUuid,
                  entity: control.entity,
                  specYaml: specYaml,
                ),
                'button' || 'select' || 'fan' || 'cover' => BleEntityActionCard(
                  deviceId: deviceId,
                  stateServiceUuid: control.stateServiceUuid,
                  entity: control.entity,
                  specYaml: specYaml,
                  // Every momentary action on a lock asks first: BioKey's
                  // Unlock is a `button`, and it opened on one tap.
                  isLock: category == DeviceCategory.lock,
                  spec: spec,
                ),
                _ => SwitchControlCard(
                  deviceId: deviceId,
                  stateServiceUuid: control.stateServiceUuid,
                  entity: control.entity,
                  specYaml: specYaml,
                  // A lock's switch is its bolt; any other switch on a lock
                  // (an auto-lock setting, say) is an ordinary on/off.
                  isLock:
                      category == DeviceCategory.lock &&
                      (control.entity.key == 'lock' ||
                          control.entity.deviceClass == 'lock' ||
                          control.entity.name == 'Lock'),
                  // The bolt guess above only picks labels; whether a press,
                  // a toggle or an Off asks first must not hang on a name.
                  onLockDevice: category == DeviceCategory.lock,
                ),
              },
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _ServiceCard extends StatefulWidget {
  final String deviceId;
  final BleDiscoveredService service;
  final MatchedSpec? matched;

  /// The core's own definition of this service, when the Bluetooth SIG
  /// defines it. Draws whatever [matched] does not describe.
  final ServiceDto? standard;

  /// Whether a service before this one has the same UUID and characteristics
  /// (see [_repeats]).
  final bool repeated;

  /// The vendored Bluetooth SIG registry, for naming standard services the
  /// matched spec does not describe. `AsyncValue` because it is indexed once
  /// on a background load: until it lands the card shows the bare UUID, which
  /// is what it showed for every unlisted service before.
  final AsyncValue<NumberRegistry> registry;
  final Set<String> handledCharacteristics;

  /// The commands drawn above this card instead, as `characteristic|name`.
  final Set<String> lifted;

  /// Whether this card should sit folded because spec-declared cards above
  /// already present it: readings own the screen (a matched sensor device),
  /// or a light card draws the service's commands. See the panel's
  /// `foldRawServices` and `drawnByLightCard`.
  final bool foldedForReadings;

  /// Whether the card is out of sight under a closed "Advanced" row.
  ///
  /// Hidden, never unbuilt, for the reason `maintainState` is set below: its
  /// characteristic widgets subscribe in initState and cancel in dispose,
  /// and a cancel turns notifications off on the peripheral for every other
  /// listener of that characteristic — the readings cards above included.
  final bool hidden;

  const _ServiceCard({
    super.key,
    required this.deviceId,
    required this.service,
    required this.matched,
    this.standard,
    this.repeated = false,
    required this.registry,
    required this.handledCharacteristics,
    this.lifted = const {},
    required this.foldedForReadings,
    this.hidden = false,
  });

  @override
  State<_ServiceCard> createState() => _ServiceCardState();
}

class _ServiceCardState extends State<_ServiceCard> {
  /// Owned here, not left to the tile: `initiallyExpanded` only speaks at
  /// mount, and on essentially every connect the cards mount a frame before
  /// the spec match resolves — so a sensor device's cards would mount
  /// expanded and stay that way, and the fold would never happen.
  final ExpansibleController _expansion = ExpansibleController();

  @override
  void didUpdateWidget(_ServiceCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Fold exactly on the transition into readings-own-the-screen, so a user
    // who reopens a card afterwards is not fought. The reverse transition
    // (a cleared spec choice) deliberately leaves cards as they are: closed
    // but tappable is still usable, while auto-expanding would yank open
    // cards the user folded personally.
    if (widget.foldedForReadings && !oldWidget.foldedForReadings) {
      // After this frame, not during it: controller methods rebuild the
      // tile, which is not legal from inside the tree's own rebuild.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _expansion.isExpanded) _expansion.collapse();
      });
    }
  }

  @override
  void dispose() {
    _expansion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final matched = widget.matched;
    final service = widget.service;
    final specService = matched == null
        ? null
        : findServiceForUuid(matched.spec, service.uuid);

    // A service somebody named gets its name alone. The 128-bit UUID under
    // "Battery Service" told nobody anything and made every card two lines
    // of hex; it stays only where it is the one thing known about a service.
    final friendlyName =
        specService?.name ?? _friendlyServiceName(service.uuid);

    final card = Card(
      margin: _listCardMargin,
      child: ExpansionTile(
        controller: _expansion,
        // The tile's default expanded shape draws top and bottom dividers
        // edge to edge, straight across the card's rounded corners.
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.account_tree),
        title: Text(
          friendlyName ?? 'Service',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: friendlyName == null
            ? Text(service.uuid, style: monoTextStyleOf(fontSize: 11))
            : null,
        initiallyExpanded: !widget.foldedForReadings,
        // Collapsing must hide the children, never dispose them. Notify-capable
        // characteristic widgets subscribe in initState and cancel in dispose,
        // and RealBleService answers a cancel with setNotifyValue(false) on the
        // peripheral — with no reference counting. The readings cards above
        // this tile subscribe to the SAME characteristics, so a disposal here
        // (the automatic fold, or a user collapsing a card by hand) would mute
        // the very characteristics the dashboard is showing live: every
        // notify-driven tile silently freezes at its first read. Keeping the
        // children mounted offstage preserves their subscriptions — the same
        // steady state the always-expanded panel had before folding existed.
        maintainState: true,
        children: specService == null
            ? _withoutSpec(service) ?? _characteristics(service, null)
            : _characteristics(service, specService),
      ),
    );
    return Offstage(offstage: widget.hidden, child: card);
  }

  /// What a service no spec describes shows in place of its characteristics,
  /// or null to show those.
  List<Widget>? _withoutSpec(BleDiscoveredService service) {
    if (widget.repeated) {
      return const [
        _ServiceNote(
          Icons.filter_none,
          'The device has more than one of this service, and this app can '
          'only reach the first.',
        ),
      ];
    }
    return switch (normalizeUuid(service.uuid)) {
      '1812' => const [
        _ServiceNote(
          Icons.keyboard,
          'This is a keyboard, mouse, remote or game controller. Phones keep '
          "those to themselves: pair it in your phone's Bluetooth settings "
          'to use it.',
        ),
      ],
      '1815' => [
        StandardIoSignals(deviceId: widget.deviceId, service: service),
      ],
      '181f' => [
        const _ServiceNote(
          Icons.info_outline,
          'What the sensor reports, for information only. Do not decide on '
          "treatment by it: use the sensor's own app or a meter.",
        ),
        ..._characteristics(service, null),
      ],
      _ => null,
    };
  }

  List<Widget> _characteristics(
    BleDiscoveredService service,
    ServiceDto? specService,
  ) {
    final matched = widget.matched;
    return service.characteristics.map((char) {
      var specChar = specService == null
          ? null
          : findCharForUuid(specService, char.uuid);
      if (specChar == null && matched != null) {
        specChar = findCharacteristicSpec(
          matched.spec,
          char.uuid,
        )?.characteristic;
      }
      if (widget.handledCharacteristics.contains(normalizeUuid(char.uuid))) {
        return ListTile(
          dense: true,
          leading: const Icon(Icons.monitor_heart_outlined),
          title: Text(specChar?.name ?? 'Health measurement'),
          subtitle: const Text('Shown in the measurement panel above.'),
        );
      }
      final standard = widget.standard;
      final standardChar = standard == null
          ? null
          : findCharForUuid(standard, char.uuid);
      // A spec that only names the characteristic says less than the
      // standard does.
      if (standardChar != null &&
          (specChar == null ||
              specChar.formatFields.isEmpty && specChar.commands.isEmpty)) {
        return TypedCharacteristicWidget(
          deviceId: widget.deviceId,
          serviceUuid: service.uuid,
          specYaml: null,
          specChar: _addressed(standardChar, char),
          discovered: char,
          excludedCommands: isStandardTreadmill(service)
              ? standardTreadmillCommands
              : const {},
        );
      }
      if (matched != null && specChar != null) {
        final setupOwnedCommands = _setupOwnedCommands(matched.spec);
        final typed = TypedCharacteristicWidget(
          deviceId: widget.deviceId,
          serviceUuid: service.uuid,
          specYaml: matched.yaml,
          specChar: specChar,
          discovered: char,
          excludedCommands: {
            ...setupOwnedCommands,
            for (final command in specChar.commands)
              if (widget.lifted.contains(
                '${normalizeUuid(char.uuid)}|${command.name}',
              ))
                command.name,
          },
        );
        final hasSetupOwnedCommands = specChar.commands.any(
          (command) => setupOwnedCommands.contains(command.name),
        );
        if (!hasSetupOwnedCommands) return typed;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              dense: true,
              leading: const Icon(Icons.tune),
              title: const Text('IPL setup commands'),
              subtitle: Text(
                matched.spec.protocolHandler == 'ipl_foreo'
                    ? 'Use the setup panel above to unlock or disable Pro mode.'
                    : 'Use the setup panel above to measure skin tone or start a patch test.',
              ),
            ),
            typed,
          ],
        );
      }
      return RawCharacteristicWidget(
        deviceId: widget.deviceId,
        serviceUuid: service.uuid,
        characteristic: char,
      );
    }).toList();
  }

  /// [standard] for the one of several that [char] is.
  static CharacteristicDto _addressed(
    CharacteristicDto standard,
    BleDiscoveredCharacteristic char,
  ) => char.instance == 0
      ? standard
      : CharacteristicDto(
          uuid: char.address,
          name: '${standard.name} ${char.instance + 1}',
          canRead: standard.canRead,
          canWrite: standard.canWrite,
          canNotify: standard.canNotify,
          commands: standard.commands,
          formatFields: standard.formatFields,
        );

  /// What to call a service the matched spec does not name, or null when
  /// nothing names it.
  ///
  /// Read from the vendored Bluetooth SIG registry rather than a hardcoded
  /// switch. The switch knew four assigned numbers; the registry — already
  /// bundled, already indexed, and already what the scan list names services
  /// from — knows every one the SIG has published, so a Heart Rate or Human
  /// Interface Device service stops rendering as the anonymous "Service".
  ///
  /// The registry answers in the same vocabulary either UUID spelling folds
  /// to, so both the spec's 128-bit form and flutter_blue_plus's short form
  /// resolve. A vendor's own 128-bit UUID is in no registry and keeps the
  /// generic label — there is nothing true to say about it here, which is the
  /// spec matcher's job one level up.
  ///
  /// The registry is an async asset load, so before it resolves — and if it
  /// ever fails to — the four names the old switch guaranteed still hold via
  /// the compiled-in fallback: a Battery Service card must never render as
  /// the anonymous "Service" just because an asset read lost a race.
  String? _friendlyServiceName(String uuid) =>
      widget.registry.valueOrNull?.serviceName(uuid) ??
      _compiledInServiceNames[shortUuid(uuid)];
}

/// A line in a service's card about the service as a whole.
class _ServiceNote extends StatelessWidget {
  final IconData icon;
  final String text;

  const _ServiceNote(this.icon, this.text);

  @override
  Widget build(BuildContext context) =>
      ListTile(dense: true, leading: Icon(icon), title: Text(text));
}

/// The service names the panel guaranteed synchronously before the registry
/// existed, kept as the fallback for the registry's loading/error states.
const Map<String, String> _compiledInServiceNames = {
  '180f': 'Battery Service',
  '1800': 'Generic Access',
  '1801': 'Generic Attribute',
  '181a': 'Environmental Sensing',
};
