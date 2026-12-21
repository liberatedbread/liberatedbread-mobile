// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Say where you are; get channels worth programming.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/decimal_input.dart';
import '../core/error_text.dart';
import '../core/geo.dart';
import '../core/maidenhead.dart';
import '../core/postal_code.dart';
import '../models/channel_plan.dart';
import '../models/radio_profile.dart';
import '../models/suggested_channel.dart';
import '../providers/app_settings_provider.dart';
import '../providers/channel_plan_provider.dart';
import '../providers/location_provider.dart';
import '../providers/radio_bundled_data_provider.dart';
import '../providers/radio_profile_provider.dart';
import '../providers/radio_source_settings_provider.dart';
import '../providers/radio_suggestion_provider.dart';
import '../services/channel_suggestion_service.dart';
import '../services/location_service.dart'
    show LocationPermissionPermanentlyDeniedException;
import '../services/radio_bundled_data.dart';
import '../services/repeater_source.dart';
import '../services/us_state_resolver.dart';
import '../widgets/suggested_channel_card.dart';
import 'radio_source_settings_screen.dart';

class RadioSuggestionScreen extends ConsumerStatefulWidget {
  final RadioProfile profile;

  const RadioSuggestionScreen({super.key, required this.profile});

  @override
  ConsumerState<RadioSuggestionScreen> createState() =>
      _RadioSuggestionScreenState();
}

const _shownDecimals = LastLocationNotifier.coarseDecimals;

class _RadioSuggestionScreenState extends ConsumerState<RadioSuggestionScreen> {
  /// Where the results on screen come from, rounded as the remembered copy
  /// is ([LastLocationNotifier.coarsen]), so this screen never holds a more
  /// precise position than the one 'Forget location' is there to drop.
  SavedLocation? _location;
  bool _locating = false;

  /// An "Add N channels" is picking or creating a plan and appending to it.
  /// Without this a double tap, with no plan for this radio yet, ran the
  /// whole path twice: two "Near X" plans, each holding the channels.
  bool _adding = false;
  String? _locationError;

  /// The location error is one only the system Settings can clear.
  bool _locationNeedsSettings = false;

  /// Set once the user asks to search, so the screen does not fetch anything
  /// merely because it was opened.
  SuggestionRequest? _request;

  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(radioSourceSettingsProvider).value;
    final remembered = ref.watch(lastLocationProvider).value;
    // 'Forget location' (on the Repeater sources screen) clears the
    // remembered position; this screen's own copy, and the results and
    // picks made from it, go with it. Kept, the forgotten point was still
    // shown and searched from on the way back.
    ref.listen(lastLocationProvider, (previous, next) {
      if (previous?.value == null || !next.hasValue || next.value != null) {
        return;
      }
      setState(() {
        _location = null;
        _request = null;
        _selected.clear();
      });
    });
    final location = _location ?? remembered;

    return Scaffold(
      appBar: AppBar(title: const Text('Suggest channels')),
      body: ListView(
        children: [
          _locationSection(location),
          const Divider(height: 24),
          if (settings != null) _radiusSection(settings),
          const Divider(height: 24),
          if (location != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FilledButton.icon(
                onPressed: settings == null
                    ? null
                    : () => _search(location, settings),
                icon: const Icon(Icons.search),
                label: const Text('Find channels'),
              ),
            ),
          if (_request case final SuggestionRequest request)
            ..._results(request),
          const SizedBox(height: 96),
        ],
      ),
      bottomNavigationBar: _selected.isEmpty ? null : _addBar(),
    );
  }

  // --- location -----------------------------------------------------------

  Widget _locationSection(SavedLocation? location) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        leading: const Icon(Icons.place_outlined),
        title: Text(location?.label ?? 'Where are you?'),
        subtitle: Text(
          location == null
              ? 'Use your position, or enter a ZIP or postal code, a grid '
                    'square or coordinates.'
              // No more places than are kept: more would be zeros that
              // read as a precise fix.
              : '${location.point.lat.toStringAsFixed(_shownDecimals)}, '
                    '${location.point.lon.toStringAsFixed(_shownDecimals)}',
        ),
      ),
      if (_locationError case final String error)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            error,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            // The system will not ask again — on iOS after a single "Don't
            // Allow" — so tapping "Use my location" once more can only
            // repeat the error. Settings is the one place it can change.
            if (_locationNeedsSettings)
              FilledButton.icon(
                onPressed: () => ref.read(appSettingsOpenerProvider)(),
                icon: const Icon(Icons.settings),
                label: const Text('Open Settings'),
              ),
            FilledButton.tonalIcon(
              onPressed: _locating ? null : _useGps,
              icon: _locating
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: Text(_locating ? 'Locating…' : 'Use my location'),
            ),
            OutlinedButton.icon(
              onPressed: _enterByHand,
              icon: const Icon(Icons.edit_location_alt_outlined),
              label: const Text('Enter by hand'),
            ),
          ],
        ),
      ),
    ],
  );

  Future<void> _useGps() async {
    final service = ref.read(locationServiceProvider);
    setState(() {
      _locating = true;
      _locationError = null;
      _locationNeedsSettings = false;
    });
    try {
      final point = await service.currentPosition();
      await _remember(point);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _locationError = friendlyErrorText(
          error,
          fallback: 'Could not get your position. Enter it by hand instead.',
          context: 'radio suggestion location',
        );
        _locationNeedsSettings =
            error is LocationPermissionPermanentlyDeniedException;
      });
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  /// Name the position by the state it falls in, so the remembered location
  /// reads as somewhere rather than as two numbers.
  ///
  /// [regionCode] is that state's when it is already known, as it is from a
  /// postal code: the boxes [stateContaining] has can only guess.
  Future<void> _remember(GeoPoint point, {String? regionCode}) async {
    final bundled = ref.read(radioBundledDataProvider);
    final notifier = ref.read(lastLocationProvider.notifier);
    final state =
        (await bundled.stateBounds())
            .where((state) => state.code == regionCode)
            .firstOrNull ??
        await stateContaining(bundled, point);
    final grid = pointToMaidenhead(point);
    final label = state?.name ?? grid ?? 'Manual position';
    final saved = LastLocationNotifier.coarsen(
      SavedLocation(point: point, label: label),
    );

    await notifier.remember(saved);
    if (!mounted) return;
    setState(() {
      _location = saved;
      _locationError = null;
      _locationNeedsSettings = false;
      // A new position invalidates the results that were on screen.
      _request = null;
      _selected.clear();
    });
  }

  Future<void> _enterByHand() async {
    final place = await showDialog<_EnteredPlace>(
      context: context,
      builder: (context) => const _ManualLocationDialog(),
    );
    if (place != null) {
      await _remember(place.point, regionCode: place.regionCode);
    }
  }

  // --- radius -------------------------------------------------------------

  Widget _radiusSection(RadioSourceSettings settings) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ListTile(
        leading: const Icon(Icons.radar_outlined),
        title: const Text('Search radius'),
        subtitle: Text('${settings.radiusKm.round()} km'),
        trailing: IconButton(
          tooltip: 'Repeater sources',
          icon: const Icon(Icons.tune),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const RadioSourceSettingsScreen(),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          children: [
            for (final radius in RadioSourceSettings.radiusChoices)
              ChoiceChip(
                label: Text('${radius.round()} km'),
                selected: settings.radiusKm == radius,
                onSelected: (_) {
                  ref
                      .read(radioSourceSettingsProvider.notifier)
                      .setRadiusKm(radius);
                  setState(() {
                    _request = null;
                    _selected.clear();
                  });
                },
              ),
          ],
        ),
      ),
    ],
  );

  void _search(SavedLocation location, RadioSourceSettings settings) {
    final sources = ref.read(repeaterSourcesProvider);
    setState(() {
      _selected.clear();
      // The position these results come from, pinned with them. On a return
      // visit the search runs from the remembered position while _location
      // was still null, so the plan it made was named "Near me" rather than
      // after the place the location tile was showing.
      _location = location;
      _request = SuggestionRequest(
        where: location.point,
        radiusKm: settings.radiusKm,
        profile: widget.profile,
        enabledSourceIds: {
          for (final source in sources)
            if (settings.isEnabled(source.id)) source.id,
        },
        txUnlockEnabled: ref.read(txUnlockEnabledProvider),
      );
    });
  }

  // --- results ------------------------------------------------------------

  List<Widget> _results(SuggestionRequest request) {
    final async = ref.watch(radioSuggestionProvider(request));
    return async.when(
      loading: () => const [
        Padding(
          padding: EdgeInsets.all(32),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
      error: (error, _) => [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            friendlyErrorText(
              error,
              fallback: 'Could not put a list together.',
              context: 'radio suggestions',
            ),
          ),
        ),
      ],
      data: (result) => _resultBody(result),
    );
  }

  List<Widget> _resultBody(SuggestionResult result) {
    final sources = ref.read(repeaterSourcesProvider);
    return [
      for (final failure in result.sourceFailures)
        _FailureTile(
          failure: failure,
          onFix: failure.isActionable
              ? () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const RadioSourceSettingsScreen(),
                  ),
                )
              : null,
        ),
      if (result.usedStaleCache)
        const ListTile(
          leading: Icon(Icons.history_outlined),
          title: Text('Showing saved listings'),
          subtitle: Text(
            'A directory could not be reached, so results include a copy '
            'kept on this device. It may be out of date.',
          ),
        ),
      for (final category in categoryOrderFor(widget.profile))
        ..._categorySection(category, result.forCategory(category)),
      for (final line in result.attributionsFor(sources))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(line, style: Theme.of(context).textTheme.bodySmall),
        ),
    ];
  }

  List<Widget> _categorySection(
    SuggestionCategory category,
    List<SuggestedChannel> channels,
  ) {
    if (channels.isEmpty) return const [];
    final keys = [for (final channel in channels) _keyFor(channel)];
    final allSelected = keys.every(_selected.contains);

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 8, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${category.label} (${channels.length})',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                if (allSelected) {
                  _selected.removeAll(keys);
                } else {
                  _selected.addAll(keys);
                }
              }),
              child: Text(allSelected ? 'None' : 'All'),
            ),
          ],
        ),
      ),
      for (final channel in channels)
        SuggestedChannelTile(
          suggestion: channel,
          selected: _selected.contains(_keyFor(channel)),
          onSelected: (value) => setState(() {
            if (value) {
              _selected.add(_keyFor(channel));
            } else {
              _selected.remove(_keyFor(channel));
            }
          }),
        ),
    ];
  }

  /// Identity for selection. Includes the category because a frequency can
  /// legitimately appear in two of them -- a GMRS main channel is both a
  /// simplex preset and a repeater output.
  static String _keyFor(SuggestedChannel channel) =>
      '${channel.category.name}/${channel.dedupeKey}/${channel.channel.name}';

  // --- adding to a plan ---------------------------------------------------

  Widget _addBar() => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: FilledButton.icon(
        onPressed: _adding ? null : _addSelected,
        icon: const Icon(Icons.playlist_add),
        label: Text(
          'Add ${_selected.length} '
          '${_selected.length == 1 ? 'channel' : 'channels'}',
        ),
      ),
    ),
  );

  Future<void> _addSelected() async {
    final request = _request;
    if (_adding || request == null || _selected.isEmpty) return;
    setState(() => _adding = true);
    try {
      await _addSelectedTo(request);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _addSelectedTo(SuggestionRequest request) async {
    final messenger = ScaffoldMessenger.of(context);
    final plansNotifier = ref.read(channelPlansProvider.notifier);
    final result = ref.read(radioSuggestionProvider(request)).value;
    if (result == null) return;

    final chosen = [
      for (final category in SuggestionCategory.values)
        for (final channel in result.forCategory(category))
          if (_selected.contains(_keyFor(channel))) channel,
    ];
    if (chosen.isEmpty) return;

    final plan = await _pickPlan();
    if (plan == null || !mounted) return;

    final outcome = await plansNotifier.appendChannels(
      plan.id,
      [for (final channel in chosen) channel.channelForPlan],
      profile: widget.profile,
      builtWithTxUnlock: chosen.any((c) => c.requiresTxUnlock),
    );
    if (!mounted) return;

    setState(_selected.clear);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          outcome.hitCapacity
              ? 'Added ${outcome.added} to "${plan.name}". '
                    '${outcome.rejected} did not fit — '
                    '${widget.profile.displayName} holds ${outcome.capacity}.'
              : 'Added ${outcome.added} to "${plan.name}".',
        ),
      ),
    );
  }

  /// Choose an existing plan or make one. Returns null if dismissed.
  ///
  /// Only plans built for this radio are offered. Every suggestion's
  /// listen-only decision was made against [RadioSuggestionScreen.profile],
  /// and appendChannels takes that profile on trust — so a 2 m repeater
  /// judged transmittable for a UV-5R would land transmit-enabled in a GMRS
  /// radio's plan, and the write path only labels the mismatch. A user whose
  /// plans are all for other radios gets a fresh one, as if they had none.
  Future<ChannelPlan?> _pickPlan() async {
    final plans = [
      for (final plan in ref.read(channelPlansProvider))
        if (plan.radioProfileId == widget.profile.id) plan,
    ];
    final notifier = ref.read(channelPlansProvider.notifier);
    final name = 'Near ${_location?.label ?? 'me'}';

    Future<ChannelPlan> create() =>
        notifier.create(name: name, radioProfileId: widget.profile.id);

    if (plans.isEmpty) return create();

    final choice = await showModalBottomSheet<Object>(
      context: context,
      builder: (context) {
        // Once per sheet: a second tap in the same frame would otherwise pop
        // again, and the route under the closing sheet is this screen.
        void choose(Object choice) {
          if (ModalRoute.of(context)?.isCurrent ?? false) {
            Navigator.of(context).pop(choice);
          }
        }

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('Add to which plan?')),
              for (final plan in plans)
                ListTile(
                  leading: const Icon(Icons.list_alt_outlined),
                  title: Text(plan.name),
                  subtitle: Text('${plan.length} channels'),
                  onTap: () => choose(plan),
                ),
              ListTile(
                leading: const Icon(Icons.add),
                title: const Text('New plan'),
                // Pops at once and the plan is made after the sheet closes.
                // Creating it first and popping after the await popped this
                // screen instead when the sheet was dismissed meanwhile or the
                // tile tapped twice, leaving an extra empty plan behind.
                onTap: () => choose(_newPlan),
              ),
            ],
          ),
        );
      },
    );
    return switch (choice) {
      final ChannelPlan plan => plan,
      _newPlan when mounted => create(),
      _ => null,
    };
  }
}

/// What the plan sheet returns for its "New plan" tile.
const _newPlan = #newPlan;

class _FailureTile extends StatelessWidget {
  final SourceFailure failure;
  final VoidCallback? onFix;

  const _FailureTile({required this.failure, this.onFix});

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(switch (failure.kind) {
      SourceFailureKind.auth => Icons.settings_outlined,
      // It answered; some of what it listed could not be used.
      SourceFailureKind.incomplete => Icons.info_outline,
      _ => Icons.cloud_off_outlined,
    }),
    title: Text(failure.displayName),
    subtitle: Text(failure.message),
    trailing: onFix == null
        ? null
        : TextButton(onPressed: onFix, child: const Text('Set up')),
    onTap: onFix,
  );
}

/// A position typed by hand, with its state when the entry says which.
typedef _EnteredPlace = ({GeoPoint point, String? regionCode});

/// A ZIP or postal code, a grid square, or latitude and longitude — whichever
/// the operator has.
class _ManualLocationDialog extends ConsumerStatefulWidget {
  const _ManualLocationDialog();

  @override
  ConsumerState<_ManualLocationDialog> createState() =>
      _ManualLocationDialogState();
}

class _ManualLocationDialogState extends ConsumerState<_ManualLocationDialog> {
  final _postal = TextEditingController();
  final _lat = TextEditingController();
  final _lon = TextEditingController();
  final _grid = TextEditingController();
  String? _error;
  bool _lookingUp = false;

  @override
  void dispose() {
    _postal.dispose();
    _lat.dispose();
    _lon.dispose();
    _grid.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Where are you?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _postal,
            decoration: const InputDecoration(
              labelText: 'ZIP or postal code',
              hintText: '98101 or K1A 0B1',
              helperText: 'US and Canada. Places from GeoNames (CC BY 4.0).',
              helperMaxLines: 2,
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() => _error = null),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('or'),
          ),
          TextField(
            controller: _grid,
            decoration: const InputDecoration(
              labelText: 'Grid square',
              hintText: 'FN31pr',
              border: OutlineInputBorder(),
            ),
            autocorrect: false,
            onChanged: (_) => setState(() => _error = null),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('or'),
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _lat,
                  decoration: const InputDecoration(
                    labelText: 'Latitude',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _lon,
                  decoration: const InputDecoration(
                    labelText: 'Longitude',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
            ],
          ),
          if (_error case final String error)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _lookingUp ? null : _submit,
        child: const Text('Use this'),
      ),
    ],
  );

  Future<void> _submit() async {
    // Whichever is filled in first from the top wins.
    final postal = _postal.text.trim();
    if (postal.isNotEmpty) return _submitPostal(postal);

    final grid = _grid.text.trim();
    if (grid.isNotEmpty) {
      final point = maidenheadToPoint(grid);
      if (point == null) {
        setState(
          () => _error =
              'That is not a grid square. They look like '
              'FN31 or FN31pr.',
        );
        return;
      }
      _done(point);
      return;
    }

    // Typed, so a decimal comma is the point (an iOS decimal pad in several
    // locales has no period key).
    final lat = double.tryParse(normalizeDecimalInput(_lat.text));
    final lon = double.tryParse(normalizeDecimalInput(_lon.text));
    if (lat == null || lon == null) {
      setState(
        () => _error =
            'Enter a ZIP or postal code, a grid square, or both '
            'coordinates.',
      );
      return;
    }
    final point = GeoPoint(lat, lon);
    if (!point.isValid) {
      setState(
        () => _error =
            'Latitude runs -90 to 90 and longitude -180 '
            'to 180.',
      );
      return;
    }
    _done(point);
  }

  Future<void> _submitPostal(String typed) async {
    final code = normalizePostalCode(typed);
    if (code == null) {
      setState(
        () => _error =
            'That is not a ZIP or postal code. They look like '
            '98101 or K1A 0B1.',
      );
      return;
    }
    setState(() => _lookingUp = true);
    final result = await ref
        .read(radioBundledDataProvider)
        .lookUpPostalCode(code);
    // Cancelled meanwhile: a pop now would close the screen underneath.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    setState(() => _lookingUp = false);
    switch (result) {
      case PostalFound(:final place):
        _done(place.point, regionCode: place.regionCode);
      case PostalAreaTooWide():
        setState(
          () => _error =
              '$code covers a very large area. Enter all six '
              'characters.',
        );
      case PostalUnknown():
        setState(
          () => _error =
              'That code is not in the list this app carries. Try a '
              'neighbouring one, or a grid square.',
        );
    }
  }

  void _done(GeoPoint point, {String? regionCode}) => Navigator.of(
    context,
  ).pop<_EnteredPlace>((point: point, regionCode: regionCode));
}
