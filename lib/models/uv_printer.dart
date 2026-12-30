// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a UV printer is, said once for every make of one.
//
// Nothing here names a protocol. A printer describes itself in these terms
// and the screens draw what it describes, so a new make is a new
// `UvPrinterController`, never a new screen.

import 'dart:io';

/// One surface a printer can print on, with its corner at the top left.
class UvBed {
  final String id;
  final String name;
  final double widthMm;
  final double heightMm;

  const UvBed({
    required this.id,
    required this.name,
    required this.widthMm,
    required this.heightMm,
  });
}

/// The order the colour and white inks go down in.
enum UvLayers {
  colour('Colour only', 'For something white.'),
  whiteUnder('White under', 'For anything that is not white.'),
  whiteOver(
    'White over',
    'For printing behind something clear. Mirror the artwork.',
  ),
  whiteBetween('White between', 'For something clear, seen from both sides.');

  final String label;
  final String detail;
  const UvLayers(this.label, this.detail);
}

/// Something that can be asked of a print, on or off.
enum UvOption {
  gloss('Gloss on top', 'Clear ink over the artwork.'),
  bidirectional(
    'Bidirectional printing',
    'Faster: the head prints on the way back too. Fine detail can suffer.',
  );

  final String label;
  final String detail;
  const UvOption(this.label, this.detail);
}

/// What a printer can print, known without being connected to it.
class UvPrinterProfile {
  /// At least one. The first is the one a new layout starts on.
  final List<UvBed> beds;

  /// The tallest relief it can build up.
  final double maxReliefMm;

  /// In dots per inch, the everyday one first.
  final List<int> resolutions;

  /// The usual one first. Empty where the printer decides.
  final List<UvLayers> layers;
  final Set<UvOption> options;

  /// The tallest thing that fits under the head, for a printer that has to be
  /// told how tall the thing it prints on is. Null for one that measures it.
  final double? asksHeightUpToMm;

  const UvPrinterProfile({
    required this.beds,
    required this.maxReliefMm,
    this.resolutions = const [300, 720],
    this.layers = const [],
    this.options = const {},
    this.asksHeightUpToMm,
  });
}

/// What a printer is doing.
enum UvPhase {
  /// Not asked yet, or it answered with something the driver does not know.
  unknown('Not known'),
  offline('Not reachable'),
  idle('Ready'),
  printing('Printing'),
  paused('Paused'),

  /// Anything else it has to finish first: cleaning, moving, measuring.
  working('Working');

  final String label;
  const UvPhase(this.label);
}

/// Something a printer uses up, or in a waste tank's case fills up.
class UvSupply {
  /// What its owner would call it: "White", "Cleaning fluid".
  final String name;

  /// How full it is, 0..1, or null when the printer does not say.
  final double? level;

  /// When it stops being good, which for UV ink is about a year.
  final DateTime? expires;

  /// A tank that has to be emptied, rather than one that runs out.
  final bool isWaste;

  const UvSupply(this.name, {this.level, this.expires, this.isWaste = false});

  /// Why nothing can print until this is seen to.
  String? get blocker => switch (level) {
    final level? when isWaste && level >= 1 => '$name is full.',
    final level? when !isWaste && level <= 0 => '$name has run out.',
    _ => null,
  };

  /// What its owner should know of it at [now], [blocker] included.
  String? warning(DateTime now) => switch (level) {
    _ when blocker != null => blocker,
    _ when expires?.isBefore(now) ?? false => '$name is past its date.',
    final level? when isWaste && level >= 0.8 => '$name is nearly full.',
    final level? when !isWaste && level < 0.1 => '$name is low.',
    _ => null,
  };
}

/// Something the printer says its owner should deal with.
class UvFault {
  /// In a few words, without a full stop.
  final String title;

  /// What to do about it.
  final String? detail;

  /// Whether it will not print until this is dealt with.
  final bool blocksPrinting;

  const UvFault(this.title, {this.detail, this.blocksPrinting = false});
}

/// The way a printer is being reached. Its owner is told, since one of them
/// passes everything by somebody else.
enum UvRoute {
  local('On this network', 'Nothing leaves your own network.'),
  cloud(
    "Through its maker's cloud",
    'What you send and what it says go by way of its maker.',
  );

  final String label;
  final String detail;
  const UvRoute(this.label, this.detail);
}

/// The facts as the printer last gave them. What follows from them is worked
/// out here, once, for every make.
class UvPrinterStatus {
  final UvPhase phase;

  /// What it is doing in more words, such as "Cleaning the white channel".
  final String? activity;

  /// 0..1, or null where there is nothing to measure.
  final double? progress;
  final Duration? timeLeft;
  final bool canPause;

  /// Paused, and free to go on when told to from here.
  final bool canResume;
  final bool canStop;

  final List<UvSupply> supplies;
  final List<UvFault> faults;

  /// The bed it says is fitted, as a [UvBed.id].
  final String? bedId;

  /// The tasks it says want doing, as [UvPrinterTask.id]s.
  final Set<String> due;

  /// How it is reached, for a printer with more than one way to it.
  final UvRoute? route;

  /// Whether the light inside it is on. Null for a printer that has none to
  /// switch, or has not said.
  final bool? lightOn;

  /// The numbers it now holds for each [UvCalibration], by task id.
  final Map<String, List<double>> calibrated;

  const UvPrinterStatus({
    this.phase = UvPhase.unknown,
    this.activity,
    this.progress,
    this.timeLeft,
    this.canPause = false,
    // Left out by any driver that can resume what it finds paused.
    bool canResume = true,
    this.canStop = false,
    this.supplies = const [],
    this.faults = const [],
    this.bedId,
    this.due = const {},
    this.calibrated = const {},
    this.route,
    this.lightOn,
  }) : canResume = canResume && phase == UvPhase.paused;

  /// Whether it is in the middle of something.
  bool get busy => switch (phase) {
    UvPhase.printing || UvPhase.paused || UvPhase.working => true,
    UvPhase.unknown || UvPhase.offline || UvPhase.idle => false,
  };

  /// Why it cannot be given anything to do now, or null when it can.
  String? get blocker => switch (phase) {
    UvPhase.idle => null,
    UvPhase.unknown => 'The printer has not said how it is.',
    UvPhase.offline => 'The printer is not reachable.',
    _ => 'The printer is busy.',
  };

  /// What its owner should know of it at [now].
  List<String> warnings(DateTime now) => [
    for (final fault in faults) '${fault.title}.',
    ...supplies.map((s) => s.warning(now)).nonNulls,
  ];

  /// Why a print cannot start now, or null when it can.
  String? get printBlocker =>
      blocker ??
      faults.where((f) => f.blocksPrinting).firstOrNull?.title ??
      supplies.map((s) => s.blocker).nonNulls.firstOrNull;
}

/// Where a task sits on the controls screen.
enum UvTaskGroup {
  prepare('Prepare'),
  clean('Cleaning'),
  check('Checks and calibration'),
  care('Care');

  final String title;
  const UvTaskGroup(this.title);
}

/// What a pattern is printed for. A task that prints one is a round trip:
/// print it, look at it, act on what is seen, and print it again.
sealed class UvPattern {
  const UvPattern();
}

/// Gaps in it are blocked nozzles, for a cleaning to clear.
class UvNozzleCheck extends UvPattern {
  const UvNozzleCheck();
}

/// Its best matching lines give the numbers that put the print in register.
class UvCalibration extends UvPattern {
  /// One number each, by name: "Left head". A single one is just "Value".
  final List<String> values;
  final double min;
  final double max;
  final double step;

  /// What the printer cannot do while this calibration is due.
  final UvOption? allows;

  const UvCalibration({
    this.values = const ['Value'],
    required this.min,
    required this.max,
    required this.step,
    this.allows,
  });
}

/// One thing to be done to a printer that is not printing a job: home the
/// head, clean a channel, wipe the lamp.
class UvPrinterTask {
  /// The driver's own name for it.
  final String id;
  final String title;

  /// What it is for. For one done [byHand], how to do it.
  final String? detail;
  final UvTaskGroup group;

  /// How long it usually takes, when that is known.
  final Duration? takes;

  /// What it uses up, such as "0.2 ml of each ink".
  final String? uses;

  /// How often it wants doing, for the app to keep track of. Left out when the
  /// printer does that itself and says when it is [UvPrinterStatus.due].
  final Duration? every;

  /// The channels it can be limited to. Empty when it is not done per channel.
  final List<String> channels;

  /// What to agree to first. Set for anything that uses a noticeable amount
  /// of ink, or moves the head over the bed.
  final String? warning;

  /// Done by a person, with the printer taking no part.
  final bool byHand;

  /// What it prints, for its owner to look at.
  final UvPattern? pattern;

  const UvPrinterTask({
    required this.id,
    required this.title,
    required this.group,
    this.detail,
    this.takes,
    this.uses,
    this.every,
    this.channels = const [],
    this.warning,
    this.byHand = false,
    this.pattern,
  });
}

/// Something laid out and ready to print. Both files cover the same
/// rectangle of the bed, pixel for pixel.
class UvPrintJob {
  final String name;
  final UvBed bed;
  final double xMm;
  final double yMm;
  final double widthMm;
  final double heightMm;
  final int dpi;

  /// The colours, as an RGBA PNG. Where it is transparent, nothing prints.
  final File colours;

  /// The relief as a greyscale PNG, white being [reliefMm] tall. Null for a
  /// flat print.
  final File? heights;
  final double reliefMm;

  /// Null where the printer decides.
  final UvLayers? layers;
  final Set<UvOption> options;

  /// How tall the thing it is printed on is, when the printer asks.
  final double? surfaceMm;

  const UvPrintJob({
    required this.name,
    required this.bed,
    required this.xMm,
    required this.yMm,
    required this.widthMm,
    required this.heightMm,
    required this.dpi,
    required this.colours,
    this.heights,
    this.reliefMm = 0,
    this.layers,
    this.surfaceMm,
    this.options = const {},
  });
}
