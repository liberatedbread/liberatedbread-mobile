// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/log.dart';
import '../../models/uv_printer.dart';
import '../../services/uv/uv_printer_controller.dart';

/// Rebuilds with each word from a printer, having asked it how it is once.
class UvPrinterStatusBuilder extends StatefulWidget {
  final UvPrinterController printer;
  final Widget Function(BuildContext context, UvPrinterStatus status) builder;

  const UvPrinterStatusBuilder({
    super.key,
    required this.printer,
    required this.builder,
  });

  @override
  State<UvPrinterStatusBuilder> createState() => _UvPrinterStatusBuilderState();
}

class _UvPrinterStatusBuilderState extends State<UvPrinterStatusBuilder> {
  @override
  void initState() {
    super.initState();
    unawaited(_ask());
  }

  @override
  void didUpdateWidget(UvPrinterStatusBuilder old) {
    super.didUpdateWidget(old);
    if (!identical(old.printer, widget.printer)) unawaited(_ask());
  }

  Future<void> _ask() async {
    try {
      await widget.printer.refresh();
    } on Object catch (e) {
      // Nobody asked for this one, so it only shows as a status not known.
      Log.ui.info('a UV printer did not say how it is', error: e);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<UvPrinterStatus>(
    // A different printer is a different stream, with nothing carried over.
    key: ObjectKey(widget.printer),
    stream: widget.printer.statusChanges,
    // The controller always holds the latest, so the event is only a nudge.
    builder: (context, _) => widget.builder(context, widget.printer.status),
  );
}
