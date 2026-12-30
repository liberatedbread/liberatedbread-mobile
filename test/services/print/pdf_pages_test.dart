// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/services/print/pdf_pages.dart';

import '../../fakes/fake_os_print_service.dart';

void main() {
  Future<PdfPages> open(FakeOsPrintService service) =>
      PdfPages.open(service, Uint8List(4), dpi: 203);

  List<Uint8List> pages(int count) => [
    for (var i = 0; i < count; i++) Uint8List.fromList([i]),
  ];

  test('a page is drawn when it is asked for, and once', () async {
    final service = FakeOsPrintService(pages: pages(3));
    final pdf = await open(service);
    expect((pdf.count, pdf.more), (3, false));
    expect(service.rasterized, isEmpty);
    expect(await pdf.page(2), [2]);
    expect(await pdf.page(2), [2]);
    expect(service.rasterized, hasLength(1));
    expect(await pdf.page(0), [0]);
  });

  test('a book is cut short, and says so', () async {
    final pdf = await open(
      FakeOsPrintService(pages: pages(PdfPages.maxPages + 9)),
    );
    expect((pdf.count, pdf.more), (PdfPages.maxPages, true));
  });

  test('a PDF of nothing does not open', () {
    expect(open(FakeOsPrintService()), throwsStateError);
  });
}
