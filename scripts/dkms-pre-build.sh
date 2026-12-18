#!/usr/bin/env bash
# DKMS PRE_BUILD hook: fetches the exact drivers/bluetooth/ sources for the
# target kernel version ($1) and applies the ATS2851 General Bonding SSP patch.

set -euo pipefail

TARGET_KVER="${1:-$(uname -r)}"
BUILD_ROOT="$(pwd)"

export KVER="${TARGET_KVER}"
export BUILD_DIR="${BUILD_ROOT}"

"${BUILD_ROOT}/scripts/fetch-source.sh" --force
python3 "${BUILD_ROOT}/scripts/apply-patch.py" "${BUILD_ROOT}/btusb.c"
