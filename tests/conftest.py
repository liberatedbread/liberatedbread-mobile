# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
"""Fixtures shared by every test module."""

import pytest

from catalogue import catalogue


@pytest.fixture(scope="session")
def specs() -> dict[str, dict]:
    """Every device spec by filename stem. Shared: copy a spec before changing it."""
    return catalogue()
