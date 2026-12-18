#!/usr/bin/env bash
# Install the patched btusb.ko as a persistent kernel module override for KVER.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

check_vermagic "${KO_PATH}"
check_secure_boot_for_load "${KO_PATH}"

if [[ ! -f "${BACKUP_DIR}/stock-manifest.txt" ]]; then
  info "Creating stock backup before installing override"
  "${REPO_ROOT}/scripts/backup-stock.sh"
fi

info "Installing override to ${OVERRIDE_KO}"
sudo install -D -m 0644 "${KO_PATH}" "${OVERRIDE_KO}"

info "Running depmod -a ${KVER}"
sudo depmod -a "${KVER}"

RESOLVED="$(modinfo -F filename btusb)"
info "modinfo -F filename btusb -> ${RESOLVED}"
if [[ "${RESOLVED}" != "${OVERRIDE_KO}" ]]; then
  warn "depmod resolved btusb to ${RESOLVED} instead of ${OVERRIDE_KO}."
fi

if command -v lsinitramfs >/dev/null 2>&1 && lsinitramfs "/boot/initrd.img-${KVER}" 2>/dev/null | grep -q 'btusb'; then
  info "btusb found in initramfs; updating initramfs for ${KVER}"
  sudo update-initramfs -u -k "${KVER}"
else
  info "btusb is not embedded in /boot/initrd.img-${KVER}; skipping update-initramfs"
fi

info "Reloading Bluetooth stack"
sudo systemctl stop bluetooth
sudo modprobe -r btusb || true
sudo modprobe btusb
sudo systemctl start bluetooth

info "Override active: srcversion=$(cat /sys/module/btusb/srcversion) actions_general_bonding=$(cat /sys/module/btusb/parameters/actions_general_bonding)"
