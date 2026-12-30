// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// The small "busy" spinner that stands in a button or a row.

import 'package:flutter/material.dart';

/// A thin spinner [size] pixels square, for a button's icon slot or the end
/// of a row while something is in flight.
///
/// One widget so the 2 px stroke is typed once. [size] stays a parameter
/// because the places it stands in differ: a 16 px one fits a text button,
/// while others fill a slot padded out to an icon button's 48 px, where a
/// different size would shift the row.
class SmallSpinner extends StatelessWidget {
  const SmallSpinner({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CircularProgressIndicator(strokeWidth: 2),
  );
}
