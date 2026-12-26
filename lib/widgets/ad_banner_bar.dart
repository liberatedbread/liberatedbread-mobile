// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log.dart';
import '../models/ad_banner.dart';
import '../providers/ad_banner_provider.dart';
import '../providers/ha_provider.dart';

/// The small house-ad bar docked under the scan screens — the promotions for
/// the devices the user has saved in turn with the global one, or that alone
/// when nothing saved has one.
///
/// Renders nothing while there is nothing to show, so it can sit permanently in
/// the Scaffold's bottomNavigationBar slot. Everything about it is non-blocking:
/// the provider seeds synchronously from bundled/cached content, and a tap hands
/// off to the external browser without awaiting it.
class AdBannerBar extends ConsumerWidget {
  const AdBannerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _RotatingAds(
      placement: 'the saved devices',
      banners: ref.watch(scanAdBannersProvider),
    );
  }
}

/// The house-ad bar docked under a device screen — the banners TARGETED at that
/// device (label-roll supplies for a label printer, filter kits for a Rabbit
/// Air, …) in turn with the global promotion, or that alone when nothing
/// targets it.
///
/// [category] and [specKey] come from the device's matched spec
/// (`device.category` and `specKeyFor`); pass what is known and null for the
/// rest — an unmatched device still gets the global banner.
class DeviceAdBannerBar extends ConsumerWidget {
  final String? category;
  final String? specKey;

  const DeviceAdBannerBar({super.key, this.category, this.specKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banners = ref.watch(
      deviceAdBannersProvider(
        DeviceAdContext(category: category, specKey: specKey),
      ),
    );
    return _RotatingAds(
      placement: 'category "$category", spec "$specKey"',
      banners: banners,
    );
  }
}

/// How long one ad stays up before the next takes its place.
const Duration adRotationInterval = Duration(minutes: 1);

/// Shows [banners] one at a time, the first of them first, moving on every
/// [adRotationInterval]. A single banner just stays.
class _RotatingAds extends StatefulWidget {
  /// What the banners were chosen for, for the log.
  final String placement;

  /// Most relevant first.
  final List<AdBanner> banners;

  const _RotatingAds({required this.placement, required this.banners});

  @override
  State<_RotatingAds> createState() => _RotatingAdsState();
}

class _RotatingAdsState extends State<_RotatingAds> {
  int _index = 0;
  Timer? _timer;

  /// False while another screen covers this one: nobody is looking, so the
  /// ads stand still.
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    _logCandidates();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _restartTimer();
  }

  @override
  void didUpdateWidget(_RotatingAds old) {
    super.didUpdateWidget(old);
    final banners = widget.banners;
    if (listEquals(banners, old.banners)) return;
    if (banners.any((b) => !old.banners.contains(b))) {
      // Something new: the device was identified, or a fetched config came
      // in. The most relevant ad goes up at once, not after a turn.
      _index = 0;
    } else if (banners.isNotEmpty) {
      // Only removals. Stay on the ad that is up, or if it is the one that
      // was dismissed, go to what followed it.
      final kept = banners.indexOf(old.banners[_index]);
      _index = kept >= 0 ? kept : _index % banners.length;
    } else {
      _index = 0;
    }
    _logCandidates();
    _restartTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = _visible && widget.banners.length > 1
        ? Timer.periodic(adRotationInterval, (_) => _next())
        : null;
  }

  void _next() {
    setState(() => _index = (_index + 1) % widget.banners.length);
    Log.ads.debug('now showing "${widget.banners[_index].id}"');
  }

  void _logCandidates() {
    final ids = widget.banners.map((b) => '"${b.id}"').join(', ');
    Log.ads.debug(
      'potential ads for ${widget.placement}: ${ids.isEmpty ? 'none' : ids}',
    );
  }

  @override
  Widget build(BuildContext context) => _AdBannerContent(
    banner: widget.banners.isEmpty ? null : widget.banners[_index],
  );
}

/// The most the ad bar's text grows with the system text size.
const double adBannerMaxTextScale = 1.3;

/// The shared visual. Renders nothing (zero height) when [banner] is null, so
/// both bars can sit permanently in a bottomNavigationBar slot.
class _AdBannerContent extends ConsumerWidget {
  final AdBanner? banner;

  const _AdBannerContent({required this.banner});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banner = this.banner;
    if (banner == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surfaceContainerHigh,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        // The bar is the bottom-most widget, so it owns the bottom inset
        // (gesture bar / home indicator); the Scaffold body's SafeArea no
        // longer reaches down here.
        child: SafeArea(
          top: false,
          // The bar is a promotion sitting on top of the screen's real
          // content, so it does not grow all the way with the system text
          // size: at the largest setting it took a seventh of the screen to
          // show "Cloud-de…". Capped, it stays one or two lines and whole;
          // a screen reader gets the full message from the label below
          // either way.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: adBannerMaxTextScale,
            child: _row(context, ref, banner),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, WidgetRef ref, AdBanner banner) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          // The ad is one link: MergeSemantics folds the InkWell's tap
          // node and the labelled node into one, and the inner content is
          // ExcludeSemantics'd so the message/CTA/tag do not also announce
          // as separate fragments — a screen reader hears "<message> —
          // <cta>, link" once. (Same fix as the light_control_card swatch;
          // this bar had been left out of it.)
          child: MergeSemantics(
            child: Semantics(
              link: true,
              label: '${banner.message} — ${banner.cta}',
              child: InkWell(
                onTap: () {
                  final open = ref.read(urlOpenerProvider);
                  // Fire-and-forget like every hand-off to the platform in
                  // this app: a browser that fails to open must not become
                  // an unhandled async error.
                  unawaited(
                    open(banner.url).catchError((Object e) {
                      Log.ads.warning('could not open ${banner.url}', error: e);
                      return false;
                    }),
                  );
                },
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                    child: Row(
                      children: [
                        _AdTag(scheme: scheme),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            banner.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(height: 1.3),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Bounded so a long remote CTA (or large
                        // accessibility text) ellipsizes instead of
                        // overflowing — the message must keep some width.
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 120),
                          child: Text(
                            banner.cta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.labelLarge?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: scheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Full-size hit target, kept OUT of the link above so a dismiss
        // tap near the ad's own tap area can't misfire into the browser.
        IconButton(
          icon: const Icon(Icons.close),
          iconSize: 18,
          color: scheme.onSurfaceVariant,
          tooltip: 'Dismiss ad',
          onPressed: () => unawaited(
            ref.read(adBannerStateProvider.notifier).dismiss(banner.id),
          ),
        ),
      ],
    );
  }
}

/// Tiny "AD" pill so the bar is honest about being a promotion.
class _AdTag extends StatelessWidget {
  final ColorScheme scheme;

  const _AdTag({required this.scheme});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: scheme.outline),
      ),
      child: Text(
        'AD',
        style: text.labelSmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
          fontSize: 10,
        ),
      ),
    );
  }
}
