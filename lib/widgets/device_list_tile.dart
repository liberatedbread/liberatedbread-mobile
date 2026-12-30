// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Row and section chrome shared by the three device lists: nearby BLE, saved,
// and Wi-Fi. One component for all of them keeps the lists visually consistent
// and keeps the support-badge wording -- which is the careful part -- in one
// place rather than three.

import 'package:flutter/material.dart';

import '../core/find_device.dart'
    show maxSignalBars, signalBands, signalBars, signalLabel;

/// The subtitle with the trailing detail (signal, last-seen, host:port).
///
/// The detail wins the space: it is the row's one specific fact, so the
/// subtitle gives way first and is ellipsized to nothing before the detail
/// loses a character. But the detail is capped at the row's width, so a long
/// host:port at an accessibility text size ellipsizes instead of overflowing
/// — as a plain non-flex Text in the Row it ran straight past the edge.
class _SubtitleAndDetail extends StatelessWidget {
  final String subtitle;
  final String detail;

  const _SubtitleAndDetail({required this.subtitle, required this.detail});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // At an accessibility text size the two do not fit side by side: the
    // reading came out as "-43 d…". One under the other, each whole.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.5) {
      final style = text.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              style: style,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          if (detail.isNotEmpty)
            Text(
              detail,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Flexible(
            child: Text(
              subtitle,
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // A row with nothing specific to add (a device the system named
          // rather than one a scan measured) has no separator to hang it on.
          if (detail.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth),
              child: Text(
                '  ·  $detail',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  // Tabular figures stop the row jittering as values update.
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Section label with a count pill, e.g. "Found · 2".
class SectionHeader extends StatelessWidget {
  final String label;

  /// The badge count. Null for a header that labels a section with no natural
  /// count (a form step, say); the badge is then simply not drawn.
  final int? count;

  const SectionHeader({super.key, required this.label, this.count});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final count = this.count;
    return Row(
      children: [
        Flexible(
          child: Semantics(
            header: true,
            child: Text(
              label,
              style: text.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: text.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A device row — used for both live scan results and saved history entries.
///
/// One component for both keeps the two lists visually consistent; the only
/// difference is the trailing detail (signal vs. last-seen) and whether a
/// forget action is offered.
class DeviceListTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final String detail;
  final int? rssi;

  /// The band to draw the meter at, 1 to 4, when the caller holds a steadier
  /// judgement of it than [rssi] alone gives. The scan list's manager
  /// smooths each device's reading and keeps its band with hysteresis and a
  /// dwell, because banding the instantaneous reading flipped a row hovering
  /// at a boundary between 2 and 3 bars on every advertisement — and, since
  /// the list sorts by the same band, moved the row each time. Wins over
  /// [rssi] for the bars; the meter is still drawn only when [rssi] is set,
  /// and a caller with one reading per device (the saved list) leaves this
  /// null and bands that.
  final int? signalBand;
  final IconData icon;

  /// Overrides the icon tint when set — used to draw a security-warning row's
  /// glyph in the theme's error/caution colour so it reads as a warning at a
  /// glance, not just another device.
  final Color? iconColor;

  /// A custom glyph drawn in the icon box in place of [icon] — used for the
  /// black-hat pictogram a malicious device gets, which is not a Material icon.
  final Widget? iconWidget;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onForget;

  /// A second trailing action, before Forget. Used for a per-device
  /// setting that has nowhere else to live — a Roomba's transport choice,
  /// which decides who holds the robot's single client slot.
  final VoidCallback? onConfigure;

  /// What [onConfigure] does, for its tooltip and semantics. Required with it.
  final String? configureTooltip;
  final IconData configureIcon;

  /// Print an asset label for this device (name, address, QR code) on a
  /// saved label printer.
  final VoidCallback? onPrintLabel;

  /// Give the device a name of the user's own.
  final VoidCallback? onRename;

  /// What the spec catalogue makes of this device, when it makes anything.
  final String? badge;

  /// Whether [badge] is a claim of support or merely a hint. A hint is styled
  /// down deliberately: "Possibly Xiaomi" off the back of a shared OUI must not
  /// look like the same kind of statement as a matched service UUID.
  final bool badgeIsClaim;

  /// What the device broadcast about itself, for one no spec matched — its
  /// maker, the standard services it offers, its address. Observation, not
  /// identification.
  final String? description;

  /// Lines available to [description]. Ordinary scan observations stay at one;
  /// null lets actionable compatibility guidance use as many as it needs.
  final int? descriptionMaxLines;

  /// Whether this device has stopped being heard from.
  ///
  /// Replaces the signal meter with a warning glyph, because the two say
  /// contradictory things: the bars would report a signal strength measured
  /// back when the device was last on air, drawn identically to one measured a
  /// moment ago. A row is kept rather than dropped — advertising is lossy and
  /// the device is probably still there — but it should not claim a signal it
  /// no longer has.
  final bool stale;

  /// Spelled-out reason for the [stale] glyph, e.g. "No advertisement for 2m".
  /// Surfaces as the icon's tooltip and its semantic label, so the warning is
  /// not shape-only.
  final String? staleReason;

  const DeviceListTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.detail,
    this.rssi,
    this.signalBand,
    this.icon = Icons.bluetooth,
    this.iconColor,
    this.iconWidget,
    this.enabled = true,
    this.onTap,
    this.onForget,
    this.onConfigure,
    this.configureTooltip,
    this.configureIcon = Icons.tune,
    this.onPrintLabel,
    this.onRename,
    this.badge,
    this.badgeIsClaim = false,
    this.description,
    this.descriptionMaxLines = 1,
    this.stale = false,
    this.staleReason,
  }) : assert(descriptionMaxLines == null || descriptionMaxLines > 0),
       assert(
         onConfigure == null || configureTooltip != null,
         'a configure action needs a tooltip: it is an icon with no label',
       );

  @override
  Widget build(BuildContext context) {
    // Checked here rather than in the constructor: a const constructor
    // cannot consult the band table, and the table is the only authority on
    // which bands exist.
    assert(
      signalBand == null || signalBands.any((b) => b.bars == signalBand),
      'a signal band is one of the bands the meter draws',
    );
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    // Unconnectable devices stay visible but recede, so the list still reflects
    // what's on air without inviting a tap that would do nothing.
    final tint = enabled ? scheme.onSurface : scheme.onSurfaceVariant;
    final secondary = [
      if (onRename case final run?)
        (icon: Icons.edit_outlined, label: 'Rename $title', run: run),
      if (onPrintLabel case final run?)
        (
          icon: Icons.label_outline,
          label: 'Print a label for $title',
          run: run,
        ),
      if (onConfigure case final run?)
        (icon: configureIcon, label: configureTooltip!, run: run),
    ];

    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: scheme.outlineVariant),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child:
                      iconWidget ??
                      Icon(icon, color: iconColor ?? tint, size: 22),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Not a Row of two Flexibles: when both the name and the
                    // badge were too wide, the Row split the width between
                    // them and ellipsised BOTH — and the badge, the one thing
                    // on the row that is a claim about the device, lost its
                    // last word ("Likely Nuki Smart L…" beside "Holden's
                    // AirPods Pro #9"). A Wrap hands each child the full run
                    // width, so the title ellipsises only against the whole
                    // line, and the badge stays whole: beside the title when
                    // it fits, otherwise on its own line underneath. Only a
                    // badge wider than the tile by itself still ellipsises,
                    // and that is its own maxLines: 1 doing it.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          title,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: tint,
                          ),
                          // "ACME_L…" at an accessibility text size told
                          // nobody which device the row was: a second line
                          // there costs less than the name.
                          maxLines:
                              MediaQuery.textScalerOf(context).scale(1) > 1.5
                              ? 2
                              : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (badge != null)
                          _SupportBadge(label: badge!, isClaim: badgeIsClaim),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (stale) ...[
                          Tooltip(
                            message: staleReason ?? 'Not seen recently',
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: scheme.error,
                              semanticLabel: staleReason ?? 'Not seen recently',
                            ),
                          ),
                          const SizedBox(width: 6),
                        ] else if (rssi != null) ...[
                          // The caller's band when it has one, and only
                          // otherwise the reading's: the bars a row draws and
                          // the band it sorts into must be the same judgement,
                          // or a row can sit above another while showing
                          // fewer bars.
                          _SignalBars(
                            filled: signalBand ?? signalBars(rssi!),
                            color: scheme.secondary,
                            // Said once: a row whose subtitle already is
                            // the band's words needs no second reading of
                            // them from the meter.
                            spoken:
                                subtitle !=
                                signalLabel(signalBand ?? signalBars(rssi!)),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: _SubtitleAndDetail(
                            subtitle: subtitle,
                            detail: detail,
                          ),
                        ),
                      ],
                    ),
                    if (description != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        description!,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                        maxLines: descriptionMaxLines,
                        overflow: descriptionMaxLines == null
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              // One is a button; more would leave the name no room.
              if (secondary.length == 1)
                IconButton(
                  icon: Icon(secondary.single.icon),
                  iconSize: 18,
                  tooltip: secondary.single.label,
                  onPressed: secondary.single.run,
                )
              else if (secondary.isNotEmpty)
                PopupMenuButton<VoidCallback>(
                  tooltip: 'More for $title',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (run) => run(),
                  itemBuilder: (_) => [
                    for (final action in secondary)
                      PopupMenuItem(
                        value: action.run,
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(action.icon),
                          title: Text(action.label),
                        ),
                      ),
                  ],
                ),
              if (onForget != null)
                // A bin, not a cross: at the end of a row a cross reads as
                // "dismiss this", and what it does is delete the record.
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  iconSize: 20,
                  tooltip: 'Forget $title',
                  onPressed: onForget,
                )
              else if (onTap != null)
                Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pill naming what the catalogue thinks a scanned device is.
///
/// Two visual weights, because there are two different statements to make.
/// A claim ("Ember Mug", "Likely Ember Mug") is filled in the accent colour; a
/// hint ("Possibly Xiaomi", from a shared OUI and nothing else) is outlined and
/// muted. Both carry their own wording, so the distinction survives without
/// colour perception.
class _SupportBadge extends StatelessWidget {
  final String label;
  final bool isClaim;

  const _SupportBadge({required this.label, required this.isClaim});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isClaim ? scheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: isClaim ? null : Border.all(color: scheme.outlineVariant),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: text.labelSmall?.copyWith(
          color: isClaim
              ? scheme.onSecondaryContainer
              : scheme.onSurfaceVariant.withValues(alpha: 0.8),
          fontWeight: isClaim ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    );
  }
}

/// Four-step signal meter.
///
/// Signal strength is conveyed by bar count as well as colour, so it still
/// reads without colour perception.
class _SignalBars extends StatelessWidget {
  /// How many of the four bars are lit — a band from [signalBars] or the
  /// caller's own; this widget draws the judgement rather than making it.
  final int filled;
  final Color color;

  /// Whether the meter says its band to a screen reader. The bars are four
  /// undecorated boxes, which to VoiceOver is nothing at all — so a row that
  /// does not also spell the band out in text had no signal reading.
  final bool spoken;

  const _SignalBars({
    required this.filled,
    required this.color,
    this.spoken = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!spoken) return ExcludeSemantics(child: _bars());
    return Semantics(
      label: signalLabel(filled),
      // One thing to say, not four boxes to visit.
      container: true,
      excludeSemantics: true,
      child: _bars(),
    );
  }

  Widget _bars() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(maxSignalBars, (i) {
        final on = i < filled;
        return Container(
          width: 3,
          height: 5.0 + (i * 3),
          margin: const EdgeInsets.only(right: 2),
          decoration: BoxDecoration(
            color: on ? color : color.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(2),
          ),
        );
      }),
    );
  }
}

/// The pill-shaped action button both scan screens use for retry / scan again /
/// open settings. One widget so the sizing and icon-gap chrome cannot drift
/// between the tabs — this was previously pasted five times.
class ActionPillButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  const ActionPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon), const SizedBox(width: 8), Text(label)],
      ),
    );
  }
}
