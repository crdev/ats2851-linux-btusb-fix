#!/usr/bin/env bash
# Install btusb-ats2851 via DKMS so it automatically rebuilds across kernel upgrades.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

PACKAGE_NAME="btusb-ats2851"
PACKAGE_VERSION="1.0.0"
DKMS_SRC="/usr/src/${PACKAGE_NAME}-${PACKAGE_VERSION}"

command -v dkms >/dev/null 2>&1 || die "dkms is not installed. Install it first (e.g. 'sudo apt-get install -y dkms')."

if [[ ! -f "${BACKUP_DIR}/stock-manifest.txt" ]]; then
  info "Creating stock backup before DKMS installation"
  "${REPO_ROOT}/scripts/backup-stock.sh"
fi

if [[ -f "${OVERRIDE_KO}" ]]; then
  warn "Removing manual override ${OVERRIDE_KO} to avoid conflicting with DKMS"
  sudo rm -f "${OVERRIDE_KO}"
  sudo rmdir --ignore-fail-on-non-empty "${OVERRIDE_DIR}" || true
fi

if dkms status -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}" 2>/dev/null | grep -q "${PACKAGE_NAME}"; then
  info "Removing existing DKMS registration for ${PACKAGE_NAME}/${PACKAGE_VERSION}"
  sudo dkms remove -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}" --all
fi

info "Staging DKMS source tree at ${DKMS_SRC}"
sudo rm -rf "${DKMS_SRC}"
sudo mkdir -p "${DKMS_SRC}/module" "${DKMS_SRC}/patches" "${DKMS_SRC}/scripts"
sudo install -m 0644 "${REPO_ROOT}/dkms.conf" "${DKMS_SRC}/dkms.conf"
sudo install -m 0644 "${REPO_ROOT}/module/Makefile" "${DKMS_SRC}/module/Makefile"
sudo install -m 0644 \
  "${REPO_ROOT}/patches/0001-btusb-actions-10d7-b012-general-bonding.patch" \
  "${DKMS_SRC}/patches/0001-btusb-actions-10d7-b012-general-bonding.patch"
sudo install -m 0755 \
  "${REPO_ROOT}/scripts/common.sh" \
  "${REPO_ROOT}/scripts/fetch-source.sh" \
  "${REPO_ROOT}/scripts/apply-patch.py" \
  "${REPO_ROOT}/scripts/dkms-pre-build.sh" \
  "${DKMS_SRC}/scripts/"

info "Adding, building, and installing ${PACKAGE_NAME}/${PACKAGE_VERSION} for ${KVER}"
sudo dkms add -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}"
sudo dkms build -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}" -k "${KVER}"
sudo dkms install -m "${PACKAGE_NAME}" -v "${PACKAGE_VERSION}" -k "${KVER}" --force

info "Reloading Bluetooth stack"
sudo systemctl stop bluetooth
sudo modprobe -r btusb || true
sudo modprobe btusb
sudo systemctl start bluetooth

RESOLVED="$(modinfo -F filename btusb)"
info "DKMS install complete"
printf '  modinfo filename: %s\n' "${RESOLVED}"
printf '  srcversion:       %s\n' "$(cat /sys/module/btusb/srcversion)"
printf '  actions_general_bonding: %s\n' "$(cat /sys/module/btusb/parameters/actions_general_bonding)"
dkms status -m "${PACKAGE_NAME}"
