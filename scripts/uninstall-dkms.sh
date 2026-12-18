#!/usr/bin/env bash
# Remove btusb-ats2851 from DKMS and verify clean rollback to stock btusb.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

PACKAGE_NAME="btusb-ats2851"
PACKAGE_VERSION="1.0.0"
DKMS_SRC="/usr/src/${PACKAGE_NAME}-${PACKAGE_VERSION}"

if command -v dkms >/dev/null 2>&1 && dkms status -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}" 2>/dev/null | grep -q "${PACKAGE_NAME}"; then
  info "Removing ${PACKAGE_NAME}/${PACKAGE_VERSION} from DKMS"
  sudo dkms remove -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}" --all
else
  info "${PACKAGE_NAME}/${PACKAGE_VERSION} is not registered in DKMS"
fi

if [[ -d "${DKMS_SRC}" ]]; then
  info "Removing ${DKMS_SRC}"
  sudo rm -rf "${DKMS_SRC}"
fi

info "Running depmod -a ${KVER}"
sudo depmod -a "${KVER}"

info "Reloading stock btusb"
sudo systemctl stop bluetooth
sudo modprobe -r btusb || true
sudo modprobe btusb
sudo systemctl start bluetooth

RESOLVED="$(modinfo -F filename btusb)"
info "modinfo -F filename btusb -> ${RESOLVED}"
if [[ "${RESOLVED}" != "/lib/modules/${KVER}/kernel/drivers/bluetooth/"* ]]; then
  die "btusb did not return to the stock distro kernel tree: ${RESOLVED}"
fi

info "DKMS rollback verified: stock btusb is active (srcversion=$(cat /sys/module/btusb/srcversion))"
