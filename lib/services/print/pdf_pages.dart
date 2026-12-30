// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'os_print_service.dart';

/// A PDF opened to print page by page. Pages are drawn when asked for, and
/// one at a time is kept: at a label printer's resolution each is large.
class PdfPages {
  /// The most pages offered. Past this it is a document for paper.
  static const maxPages = 50;

  final OsPrintService _service;
  final Uint8List _pdf;
  final int _dpi;

  /// How many of its pages can be printed, and whether it has [more].
  final int count;
  final bool more;

  (int, Uint8List)? _kept;

  PdfPages._(this._service, this._pdf, this._dpi, int found)
    : count = found > maxPages ? maxPages : found,
      more = found > maxPages;

  /// Throws when [pdf] cannot be read.
  static Future<PdfPages> open(
    OsPrintService service,
    Uint8List pdf, {
    required int dpi,
  }) async {
    final found = await service.pdfPageCount(pdf, atMost: maxPages + 1);
    if (found == 0) throw StateError('the PDF has no pages');
    return PdfPages._(service, pdf, dpi, found);
  }

  /// Page [index], from 0, as a PNG.
  Future<Uint8List> page(int index) async {
    if (_kept case (final kept, final png) when kept == index) return png;
    final pages = await _service.rasterizePdf(
      _pdf,
      dpi: _dpi,
      firstPage: index,
    );
    if (pages.isEmpty) throw StateError('page ${index + 1} did not draw');
    _kept = (index, pages.first);
    return pages.first;
  }
}
