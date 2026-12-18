#!/usr/bin/env bash
# Back up the stock distribution btusb module and record a manifest.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

STOCK_MOD="$(find_stock_btusb || true)"
[[ -n "${STOCK_MOD}" ]] || die "Stock btusb module not found under /lib/modules/${KVER}/kernel/drivers/bluetooth/"

INITRD="/boot/initrd.img-${KVER}"
mkdir -p "${BACKUP_DIR}"

cp -a "${STOCK_MOD}" "${BACKUP_DIR}/$(basename "${STOCK_MOD}")"

{
  printf 'timestamp=%s\n' "$(date -Is)"
  printf 'kernel=%s\n' "${KVER}"
  printf 'stock_module=%s\n' "${STOCK_MOD}"
  printf 'stock_vermagic=%s\n' "$(modinfo -F vermagic "${STOCK_MOD}")"
  printf 'stock_srcversion=%s\n' "$(modinfo -F srcversion "${STOCK_MOD}")"
  printf 'stock_sha256=%s\n' "$(sha256sum "${STOCK_MOD}" | awk '{print $1}')"
  if [[ -r "${INITRD}" ]]; then
    printf 'initrd_path=%s\n' "${INITRD}"
    printf 'initrd_size=%s\n' "$(stat -c '%s' "${INITRD}")"
    printf 'initrd_sha256=%s\n' "$(sha256sum "${INITRD}" | awk '{print $1}')"
    if command -v lsinitramfs >/dev/null 2>&1 && lsinitramfs "${INITRD}" 2>/dev/null | grep -q 'btusb'; then
      printf 'initrd_contains_btusb=yes\n'
    else
      printf 'initrd_contains_btusb=no\n'
    fi
  fi
  if command -v mokutil >/dev/null 2>&1; then
    printf 'secure_boot=%s\n' "$(mokutil --sb-state 2>&1 || echo unknown)"
  else
    printf 'secure_boot=mokutil-not-installed\n'
  fi
} > "${BACKUP_DIR}/stock-manifest.txt"

info "Stock backup saved to ${BACKUP_DIR}/"
cat "${BACKUP_DIR}/stock-manifest.txt"
