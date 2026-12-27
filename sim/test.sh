#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# test.sh [PYTEST ARGS...] : build the simulator, check the pictures it draws, and test tools/clip.py
set -e; cd "$(dirname "$0")"
OSS=${OSS:-/opt/oss-cad-suite}
PATH=$OSS/bin:$PATH ./build.sh
exec python3 -m pytest -q -p no:cacheprovider -n auto --dist=worksteal "$@" test_monogreen.py ../tools/test_clip.py
