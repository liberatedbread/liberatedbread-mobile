# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""`allowed` values must fit the integer type their parameter declares.

The schema cannot express it, so `validate_specs.py` checks it on top:
blackmagic-cinema-cameras shipped an `int8` gain that listed 128, and the
mobile app's parser rejected the whole spec for it — every install of the
default pack was one device family short until a client noticed.
"""

from __future__ import annotations

from validate_specs import allowed_out_of_range


def parameter(type_name: str, **extra: object) -> dict:
    return {"commands": {"set": {"parameters": {"gain": {"type": type_name, **extra}}}}}


def test_a_value_the_type_cannot_hold_is_reported_with_its_path() -> None:
    errors = allowed_out_of_range(parameter("int8", allowed=[1, 64, 128]))
    assert errors == [
        "$.commands.set.parameters.gain.allowed: 128 does not fit int8 (-128..127)"
    ]


def test_the_same_values_fit_the_unsigned_byte() -> None:
    assert allowed_out_of_range(parameter("uint8", allowed=[1, 64, 128])) == []


def test_scaled_bounds_are_not_wire_values_and_are_left_alone() -> None:
    # A uint8 with an offset legitimately declares a negative minimum.
    assert allowed_out_of_range(parameter("uint8", min=-6, max=6, default=-1)) == []


def test_non_integer_types_and_booleans_are_ignored() -> None:
    assert allowed_out_of_range(parameter("string", allowed=["a", "b"])) == []
    assert allowed_out_of_range(parameter("uint8", allowed=[True, False])) == []
