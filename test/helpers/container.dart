// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A [ProviderContainer] with [overrides] that is disposed when the test
/// ends.
///
/// What `ProviderContainer.test()` is in Riverpod 3; this project is on 2.x,
/// so every suite spelled the construction and its teardown out by hand.
/// Must be called inside a test or a `setUp`, where `addTearDown` is legal.
///
/// Not for a container the test disposes itself to see what disposal does,
/// nor for a child of another container: build those directly.
ProviderContainer testContainer([List<Override> overrides = const []]) {
  final container = ProviderContainer(overrides: overrides);
  addTearDown(container.dispose);
  return container;
}
