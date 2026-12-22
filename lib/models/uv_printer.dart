// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// What a UV printer is, said once for every make of one.
//
// Nothing here names a protocol. A printer describes itself in these terms
// and the screens draw what it describes, so a new make is a new
// `UvPrinterController` and a profile, never a new screen.

import 'dart:typed_data';

/// An ink, varnish or primer a UV printer can carry.
enum UvInk {
  cyan('C', 'Cyan'),
  magenta('M', 'Magenta'),
  yellow('Y', 'Yellow'),
  black('K', 'Black'),
  lightCyan('LC', 'Light cyan'),
  lightMagenta('LM', 'Light magenta'),
  white('W', 'White'),
  gloss('G', 'Gloss'),
  primer('P', 'Primer');

  /// The short code printed on the bottle.
  final String code;
  final String label;

  const UvInk(this.code, this.label);
}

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

/// What a model of printer can do, known without being connected to one.
class UvPrinterProfile {
  final String id;
  final String name;

  /// At least one. The first is the one a new layout starts on.
  final List<UvBed> beds;

  /// The tallest relief it can build up.
  final double maxReliefMm;

  final List<UvInk> inks;

  const UvPrinterProfile({
    required this.id,
    required this.name,
    required this.beds,
    required this.maxReliefMm,
    this.inks = const [],
  });

  UvBed bed(String? id) =>
      beds.firstWhere((bed) => bed.id == id, orElse: () => beds.first);
}

/// The size of a printer the app has no profile for, as its owner typed it.
class UvCustomPrinter {
  final double widthMm;
  final double heightMm;
  final double maxReliefMm;

  const UvCustomPrinter({
    this.widthMm = 300,
    this.heightMm = 200,
    this.maxReliefMm = 3,
  });

  /// What is accepted. Outside these it is a typing mistake, or a machine
  /// that takes sheets by the metre.
  static const double minBedMm = 10;
  static const double maxBedMm = 1500;
  static const double minRelief = 0.1;
  static const double maxRelief = 50;

  UvCustomPrinter copyWith({
    double? widthMm,
    double? heightMm,
    double? maxReliefMm,
  }) => UvCustomPrinter(
    widthMm: widthMm ?? this.widthMm,
    heightMm: heightMm ?? this.heightMm,
    maxReliefMm: maxReliefMm ?? this.maxReliefMm,
  );

  UvPrinterProfile get profile => UvPrinterProfile(
    id: otherUvPrinterId,
    name: 'Other UV printer',
    beds: [UvBed(id: 'bed', name: 'Bed', widthMm: widthMm, heightMm: heightMm)],
    maxReliefMm: maxReliefMm,
  );

  Map<String, Object> toJson() => {
    'widthMm': widthMm,
    'heightMm': heightMm,
    'maxReliefMm': maxReliefMm,
  };

  /// Null for anything that does not read as a usable printer.
  static UvCustomPrinter? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    double? number(String key, double min, double max) {
      final value = json[key];
      if (value is! num || value < min || value > max) return null;
      return value.toDouble();
    }

    final width = number('widthMm', minBedMm, maxBedMm);
    final height = number('heightMm', minBedMm, maxBedMm);
    final relief = number('maxReliefMm', minRelief, maxRelief);
    if (width == null || height == null || relief == null) return null;
    return UvCustomPrinter(
      widthMm: width,
      heightMm: height,
      maxReliefMm: relief,
    );
  }
}

const otherUvPrinterId = 'other';

/// The printers with a published size. "Other" covers the rest until someone
/// has measured one.
const builtInUvPrinters = [
  UvPrinterProfile(
    id: 'eufymake-e1',
    name: 'eufyMake E1',
    beds: [
      UvBed(
        id: 'standard',
        name: 'Standard flatbed',
        widthMm: 330,
        heightMm: 420,
      ),
      UvBed(id: 'mini', name: 'Mini flatbed', widthMm: 330, heightMm: 90),
    ],
    maxReliefMm: 5,
    inks: [
      UvInk.cyan,
      UvInk.magenta,
      UvInk.yellow,
      UvInk.black,
      UvInk.white,
      UvInk.gloss,
    ],
  ),
];

/// What a printer is doing.
enum UvPhase {
  /// Not asked yet, or it answered with something the driver does not know.
  unknown('Not known'),
  offline('Not reachable'),
  idle('Ready'),
  preparing('Getting ready'),
  printing('Printing'),
  maintenance('Maintenance'),
  moving('Moving'),
  error('Needs attention');

  final String label;
  const UvPhase(this.label);

  /// Whether it is in the middle of something, so nothing else may start.
  bool get busy => switch (this) {
    preparing || printing || maintenance || moving => true,
    unknown || offline || idle || error => false,
  };
}

/// How one ink is doing.
class UvInkLevel {
  final UvInk ink;

  /// How full, 0..1, or null when the printer does not say.
  final double? left;

  /// When the ink stops being good, which for UV ink is months, not years.
  final DateTime? expires;

  const UvInkLevel(this.ink, {this.left, this.expires});

  /// Below this a print of any size may run out part way.
  static const lowLevel = 0.1;

  bool get low => (left ?? 1) < lowLevel;

  bool expiredAt(DateTime now) => expires?.isBefore(now) ?? false;
}

/// Something the printer wants its owner to deal with.
class UvFault {
  final String title;

  /// What to do about it.
  final String? detail;

  /// Whether it will not print until this is dealt with.
  final bool blocksPrinting;

  const UvFault(this.title, {this.detail, this.blocksPrinting = false});
}

class UvPrinterStatus {
  final UvPhase phase;

  /// What it is doing in more words, such as "Cleaning the white channel".
  final String? activity;

  /// 0..1, or null where there is nothing to measure.
  final double? progress;
  final Duration? timeLeft;
  final List<UvInkLevel> inks;
  final List<UvFault> faults;

  /// The bed it says is fitted, as a [UvBed.id].
  final String? bedId;

  /// Whether what it is doing now can be stopped.
  final bool canStop;

  const UvPrinterStatus({
    this.phase = UvPhase.unknown,
    this.activity,
    this.progress,
    this.timeLeft,
    this.inks = const [],
    this.faults = const [],
    this.bedId,
    this.canStop = false,
  });

  /// Whether a new job or task would be taken.
  bool get takesWork => phase == UvPhase.idle;

  /// Why a print cannot start now, or null when it can.
  String? get printBlocker {
    if (phase.busy) return 'The printer is busy.';
    if (phase == UvPhase.offline) return 'The printer is not reachable.';
    final fault = faults.where((f) => f.blocksPrinting).firstOrNull;
    if (fault != null) return fault.title;
    return takesWork ? null : 'The printer is not ready.';
  }
}

/// Where a task sits on the controls screen.
enum UvTaskGroup {
  prepare('Prepare'),
  clean('Cleaning'),
  check('Checks');

  final String title;
  const UvTaskGroup(this.title);
}

/// One thing a printer can be told to do that is not printing a job: home
/// the head, clean a channel, run a nozzle check.
class UvPrinterTask {
  /// The driver's own name for it; no screen reads this.
  final String id;
  final String title;
  final String? detail;
  final UvTaskGroup group;

  /// How long it usually takes, when that is known.
  final Duration? usually;

  /// The inks it can be limited to. Empty when it is not done per ink.
  final List<UvInk> inks;

  /// What to agree to first. Set for anything that spends a noticeable
  /// amount of ink or moves the head over the bed.
  final String? warning;

  const UvPrinterTask({
    required this.id,
    required this.title,
    required this.group,
    this.detail,
    this.usually,
    this.inks = const [],
    this.warning,
  });
}

enum UvAxis { x, y, z }

/// How a printer's head or bed can be moved by hand.
class UvJogSupport {
  final Set<UvAxis> axes;

  /// The distances offered, smallest first.
  final List<double> steps;

  /// What a step is measured in. A driver that has not established that its
  /// numbers are millimetres says "steps".
  final String unit;

  const UvJogSupport({
    required this.axes,
    required this.steps,
    this.unit = 'mm',
  });
}

/// Something laid out and ready to print. Both rasters cover the same
/// rectangle of the bed, pixel for pixel.
class UvPrintJob {
  final String name;
  final String bedId;
  final double xMm;
  final double yMm;
  final double widthMm;
  final double heightMm;
  final int dpi;

  /// The colours, as an RGBA PNG. Where it is transparent, nothing prints.
  final Uint8List artworkPng;

  /// The relief as a greyscale PNG, white being [reliefMm] tall. Null for a
  /// flat print.
  final Uint8List? heightMapPng;
  final double reliefMm;

  const UvPrintJob({
    required this.name,
    required this.bedId,
    required this.xMm,
    required this.yMm,
    required this.widthMm,
    required this.heightMm,
    required this.dpi,
    required this.artworkPng,
    this.heightMapPng,
    this.reliefMm = 0,
  });
}
