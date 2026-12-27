#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# test.sh [PYTEST ARGS...] : build the simulator and check the pictures it draws
set -e; cd "$(dirname "$0")"
OSS=${OSS:-/opt/oss-cad-suite}
PATH=$OSS/bin:$PATH ./build.sh
exec python3 -m pytest -q -p no:cacheprovider -n auto --dist=worksteal "$@" test_monogrid.py
