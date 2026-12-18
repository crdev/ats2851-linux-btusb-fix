#!/usr/bin/env bash
# Fetch the exact drivers/bluetooth/ source files matching the running kernel.
#
# Supported sources (auto-detected, or overridden via CLI flags):
#   1. Local directory:     --src-dir /path/to/linux/drivers/bluetooth
#   2. Ubuntu Launchpad:    Exact tag Ubuntu-<linux-image-version> for Ubuntu kernels
#   3. Upstream kernel.org: Stable tag vX.Y.Z (or vX.Y) for non-Ubuntu kernels

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

REQUIRED_FILES=(btusb.c btintel.h btbcm.h btrtl.h btmtk.h)
SRC_DIR=""
FORCE=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [--src-dir DIR] [--force]

Fetches drivers/bluetooth/{btusb.c,btintel.h,btbcm.h,btrtl.h,btmtk.h} into:
  ${BUILD_DIR}

Options:
  --src-dir DIR   Copy source files from an existing local drivers/bluetooth directory.
  --force         Re-fetch even if ${BUILD_DIR}/btusb.c already exists.
  -h, --help      Show this help message.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --src-dir)
      [[ $# -ge 2 ]] || die "--src-dir requires a directory argument"
      SRC_DIR="$2"
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown argument: $1"
      ;;
  esac
done

mkdir -p "${BUILD_DIR}"

if [[ "${FORCE}" -eq 0 && -f "${BUILD_DIR}/btusb.c" ]]; then
  info "Sources already present in ${BUILD_DIR} (use --force to re-fetch)"
  exit 0
fi

fetch_from_local_dir() {
  local dir="$1"
  info "Copying btusb sources from local directory: ${dir}"
  local f
  for f in "${REQUIRED_FILES[@]}"; do
    [[ -f "${dir}/${f}" ]] || die "Missing ${dir}/${f}"
    cp -f "${dir}/${f}" "${BUILD_DIR}/${f}"
  done
}

fetch_from_url_template() {
  local base_url="$1"
  local suffix="$2"
  local f tmp
  for f in "${REQUIRED_FILES[@]}"; do
    tmp="${BUILD_DIR}/${f}.tmp"
    if ! curl -fsSL "${base_url}/${f}${suffix}" -o "${tmp}"; then
      rm -f "${tmp}"
      return 1
    fi
    mv -f "${tmp}" "${BUILD_DIR}/${f}"
  done
  return 0
}

try_ubuntu_launchpad() {
  [[ -r /etc/os-release ]] || return 1
  local os_id codename pkg_ver lp_url
  # shellcheck disable=SC1091
  os_id="$(. /etc/os-release && printf '%s' "${ID:-}")"
  # shellcheck disable=SC1091
  codename="$(. /etc/os-release && printf '%s' "${VERSION_CODENAME:-}")"
  [[ "${os_id}" == "ubuntu" && -n "${codename}" ]] || return 1
  command -v dpkg-query >/dev/null 2>&1 || return 1

  pkg_ver="$(dpkg-query -W -f='${Version}\n' "linux-image-${KVER}" 2>/dev/null || true)"
  if [[ -z "${pkg_ver}" ]]; then
    pkg_ver="$(dpkg-query -W -f='${Version}\n' "linux-image-unsigned-${KVER}" 2>/dev/null || true)"
  fi
  [[ -n "${pkg_ver}" ]] || return 1

  lp_url="https://git.launchpad.net/~ubuntu-kernel/ubuntu/+source/linux/+git/${codename}/plain/drivers/bluetooth"
  info "Fetching Ubuntu ${codename} kernel source (tag Ubuntu-${pkg_ver})"
  if fetch_from_url_template "${lp_url}" "?h=Ubuntu-${pkg_ver}"; then
    printf 'source=ubuntu-launchpad\ncodename=%s\ntag=Ubuntu-%s\n' "${codename}" "${pkg_ver}" > "${BUILD_DIR}/.source-meta"
    return 0
  fi

  warn "Ubuntu Launchpad tag Ubuntu-${pkg_ver} not found; trying upstream kernel.org fallback"
  return 1
}

try_upstream_kernel_org() {
  local upstream_ver major_minor tag korg_url
  upstream_ver="${KVER%%-*}"
  major_minor="$(printf '%s' "${upstream_ver}" | awk -F. '{print $1 "." $2}')"
  korg_url="https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/drivers/bluetooth"

  for tag in "v${upstream_ver}" "v${major_minor}"; do
    info "Fetching upstream Linux source (tag ${tag})"
    if fetch_from_url_template "${korg_url}" "?h=${tag}"; then
      printf 'source=kernel.org\ntag=%s\n' "${tag}" > "${BUILD_DIR}/.source-meta"
      return 0
    fi
  done
  return 1
}

if [[ -n "${SRC_DIR}" ]]; then
  fetch_from_local_dir "${SRC_DIR}"
  printf 'source=local\npath=%s\n' "${SRC_DIR}" > "${BUILD_DIR}/.source-meta"
else
  command -v curl >/dev/null 2>&1 || die "curl is required to fetch kernel sources (or pass --src-dir)"
  if ! try_ubuntu_launchpad && ! try_upstream_kernel_org; then
    die "Could not fetch btusb sources for ${KVER}. Obtain drivers/bluetooth/ manually and re-run with --src-dir DIR."
  fi
fi

cp -f "${BUILD_DIR}/btusb.c" "${BUILD_DIR}/btusb.c.orig"
cp -f "${REPO_ROOT}/module/Makefile" "${BUILD_DIR}/Makefile"
info "Fetched ${#REQUIRED_FILES[@]} files into ${BUILD_DIR}"
