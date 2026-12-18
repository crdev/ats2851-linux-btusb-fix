#!/usr/bin/env bash
# Shared helper functions for btusb-ats2851 scripts.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KVER="${KVER:-$(uname -r)}"
BUILD_DIR="${BUILD_DIR:-${REPO_ROOT}/build/${KVER}}"
BACKUP_DIR="${BACKUP_DIR:-${REPO_ROOT}/backup/${KVER}}"
KO_PATH="${BUILD_DIR}/btusb.ko"
OVERRIDE_DIR="/lib/modules/${KVER}/updates/ats2851"
OVERRIDE_KO="${OVERRIDE_DIR}/btusb.ko"
export REPO_ROOT KVER BUILD_DIR BACKUP_DIR KO_PATH OVERRIDE_DIR OVERRIDE_KO

info() {
  printf '==> %s\n' "$*"
}

warn() {
  printf 'WARNING: %s\n' "$*" >&2
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

find_stock_btusb() {
  local base="/lib/modules/${KVER}/kernel/drivers/bluetooth"
  local candidate
  for candidate in "${base}/btusb.ko.zst" "${base}/btusb.ko.xz" "${base}/btusb.ko.gz" "${base}/btusb.ko"; do
    if [[ -f "${candidate}" ]]; then
      printf '%s\n' "${candidate}"
      return 0
    fi
  done
  return 1
}

check_vermagic() {
  local ko_path="$1"
  [[ -f "${ko_path}" ]] || die "Built module not found at ${ko_path}. Run 'make build' first."

  local stock_mod stock_vm built_vm
  if stock_mod="$(find_stock_btusb)"; then
    stock_vm="$(modinfo -F vermagic "${stock_mod}")"
  else
    stock_vm="$(modinfo -F vermagic btusb)"
  fi
  built_vm="$(modinfo -F vermagic "${ko_path}")"

  if [[ "${stock_vm}" != "${built_vm}" ]]; then
    die "vermagic mismatch! Stock=[${stock_vm}] Built=[${built_vm}]. Refusing to load."
  fi
}

is_secure_boot_enabled() {
  if command -v mokutil >/dev/null 2>&1; then
    mokutil --sb-state 2>/dev/null | grep -qi 'SecureBoot enabled'
    return $?
  fi
  return 1
}

check_secure_boot_for_load() {
  local ko_path="$1"
  if is_secure_boot_enabled; then
    if ! modinfo -F sig_id "${ko_path}" 2>/dev/null | grep -q .; then
      die "Secure Boot is enabled and ${ko_path} is unsigned. Sign it with SIGN_KEY/SIGN_CERT (see docs/troubleshooting.md) before loading."
    fi
  fi
}

sign_module_if_configured() {
  local ko_path="$1"
  local key="${SIGN_KEY:-}"
  local cert="${SIGN_CERT:-}"
  local algo="${SIGN_ALGO:-sha512}"

  if [[ -z "${key}" && -z "${cert}" ]]; then
    return 0
  fi
  [[ -n "${key}" && -n "${cert}" ]] || die "Both SIGN_KEY and SIGN_CERT must be set to sign ${ko_path}."
  [[ -f "${key}" ]] || die "SIGN_KEY not found: ${key}"
  [[ -f "${cert}" ]] || die "SIGN_CERT not found: ${cert}"

  local sign_file="/usr/src/linux-headers-${KVER}/scripts/sign-file"
  [[ -x "${sign_file}" ]] || sign_file="/lib/modules/${KVER}/build/scripts/sign-file"
  [[ -x "${sign_file}" ]] || die "Kernel sign-file utility not found under /usr/src/linux-headers-${KVER} or /lib/modules/${KVER}/build"

  info "Signing ${ko_path} with ${algo}"
  "${sign_file}" "${algo}" "${key}" "${cert}" "${ko_path}"
}
