#!/usr/bin/env bash
# Remove the patched btusb.ko override and verify clean rollback to stock btusb.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

if [[ -f "${OVERRIDE_KO}" ]]; then
  info "Removing ${OVERRIDE_KO}"
  sudo rm -f "${OVERRIDE_KO}"
else
  info "Override ${OVERRIDE_KO} not present"
fi

if [[ -d "${OVERRIDE_DIR}" ]]; then
  sudo rmdir --ignore-fail-on-non-empty "${OVERRIDE_DIR}" || true
fi

info "Running depmod -a ${KVER}"
sudo depmod -a "${KVER}"

if command -v lsinitramfs >/dev/null 2>&1 && lsinitramfs "/boot/initrd.img-${KVER}" 2>/dev/null | grep -q 'updates/ats2851/btusb'; then
  info "Updating initramfs for ${KVER}"
  sudo update-initramfs -u -k "${KVER}"
fi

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

info "Rollback verified: stock btusb is active (srcversion=$(cat /sys/module/btusb/srcversion))"
