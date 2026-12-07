#!/usr/bin/env bash
# Offline checks only. No device access, firmware changes or network requests.
set -euo pipefail
cd "$(dirname "$0")/.."
for f in wireless/*.sh platform/*/*.sh; do bash -n "$f"; done
sh -n tools/ethernet/build.sh
timeout 30 sh device/tests.sh
python3 -m py_compile platform/kernel/boot_v2.py
gcc -std=gnu11 -Wall -Wextra -fsyntax-only wireless/go-check.c
git apply --numstat wireless/indoor.patch >/dev/null
git apply --numstat platform/kernel/api66-port.patch >/dev/null
python3 tests/check_tree.py
echo 'Offline checks passed.'
