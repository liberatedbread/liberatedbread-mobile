#!/bin/sh
# Copyright 2026 Pigs Can Fly Labs LLC
# SPDX-License-Identifier: Apache-2.0
#
# Puts the Python packages these scripts use into .venv, a folder of their own
# in this repository, so that nothing else on your computer changes. Run it again
# after an update. To undo it, delete .venv.
set -eu
cd "$(dirname "$0")/.."

python=
for name in python3 python python3.14 python3.13 python3.12 python3.11 python3.10; do
    if "$name" -c 'import sys; sys.exit(sys.version_info < (3, 10))' 2>/dev/null; then
        python=$name
        break
    fi
done
if [ -z "$python" ]; then
    echo "This needs Python 3.10 or newer: https://www.python.org/downloads/" >&2
    exit 1
fi

# If there is a .venv already, it keeps what it has.
.venv/bin/python -m pip --version >/dev/null 2>&1 || "$python" -m venv .venv
.venv/bin/python -m pip install --quiet --disable-pip-version-check -r requirements.txt zeroconf

echo "Done. To see what is on your network: $python scripts/router_setup.py scan"
