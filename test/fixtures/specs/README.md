<!-- Copyright 2026 Pigs Can Fly Labs LLC
     SPDX-License-Identifier: Apache-2.0 -->

# Pinned device specs

Verbatim copies of specs from `vendor/protocol-specs/device-specs/devices/`,
taken when the test that reads them was written. They are here for suites
whose subject is the app (a card, the codec chain) and which need a real spec
of a given shape, not the current state of one product upstream.

Read them with `fixtureSpec()` in `test/helpers/vendored_spec.dart`. Do not
refresh them with the subtree: a pinned copy that follows upstream is the
vendored file again. Replace one only when a test needs a shape it lacks.
