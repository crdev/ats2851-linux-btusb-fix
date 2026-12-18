#!/usr/bin/env bash
# Build an architecture-independent Debian/Ubuntu DKMS package (.deb) for btusb-ats2851.

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

PACKAGE_NAME="btusb-ats2851"
DEB_NAME="${PACKAGE_NAME}-dkms"
VERSION="${VERSION:-$(awk -F'"' '/^PACKAGE_VERSION=/{print $2}' "${REPO_ROOT}/dkms.conf")}"
[[ -n "${VERSION}" ]] || die "Could not determine PACKAGE_VERSION from dkms.conf"

DIST_DIR="${DIST_DIR:-${REPO_ROOT}/dist}"
OUT_DEB="${DIST_DIR}/${DEB_NAME}_${VERSION}_all.deb"

command -v dpkg-deb >/dev/null 2>&1 || die "dpkg-deb is required to build .deb packages"

STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT

SRC_DEST="${STAGE}/usr/src/${PACKAGE_NAME}-${VERSION}"
DOC_DEST="${STAGE}/usr/share/doc/${DEB_NAME}"
DEBIAN_DIR="${STAGE}/DEBIAN"

mkdir -p \
  "${DEBIAN_DIR}" \
  "${SRC_DEST}/module" \
  "${SRC_DEST}/patches" \
  "${SRC_DEST}/scripts" \
  "${DOC_DEST}"

# Stage DKMS source tree with PACKAGE_VERSION synchronized to VERSION
sed "s/^PACKAGE_VERSION=\".*\"/PACKAGE_VERSION=\"${VERSION}\"/" \
  "${REPO_ROOT}/dkms.conf" > "${SRC_DEST}/dkms.conf"
chmod 0644 "${SRC_DEST}/dkms.conf"

install -m 0644 "${REPO_ROOT}/module/Makefile" "${SRC_DEST}/module/Makefile"
install -m 0644 \
  "${REPO_ROOT}/patches/0001-btusb-actions-10d7-b012-general-bonding.patch" \
  "${SRC_DEST}/patches/0001-btusb-actions-10d7-b012-general-bonding.patch"
install -m 0755 \
  "${REPO_ROOT}/scripts/common.sh" \
  "${REPO_ROOT}/scripts/fetch-source.sh" \
  "${REPO_ROOT}/scripts/apply-patch.py" \
  "${REPO_ROOT}/scripts/dkms-pre-build.sh" \
  "${SRC_DEST}/scripts/"

# Debian copyright file
cat > "${DOC_DEST}/copyright" <<'EOF'
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: ats2851-linux-btusb-fix
Source: https://github.com/crdev/ats2851-linux-btusb-fix

Files: *
Copyright: 2026 Contributors to ats2851-linux-btusb-fix
License: GPL-2
 On Debian systems, the full text of the GNU General Public License
 version 2 can be found in `/usr/share/common-licenses/GPL-2'.
EOF
chmod 0644 "${DOC_DEST}/copyright"

# DEBIAN/control
cat > "${DEBIAN_DIR}/control" <<EOF
Package: ${DEB_NAME}
Version: ${VERSION}
Section: kernel
Priority: optional
Architecture: all
Maintainer: crdev <https://github.com/crdev/ats2851-linux-btusb-fix>
Homepage: https://github.com/crdev/ats2851-linux-btusb-fix
Depends: dkms (>= 2.1.0.0), curl, patch, python3, kmod
Description: DKMS btusb SSP pairing fix for Actions ATS2851 (10d7:b012)
 Out-of-tree DKMS wrapper that fetches the matching kernel drivers/bluetooth
 sources and applies a minimal btusb patch scoped strictly to Actions
 Semiconductor ATS2851 (USB 10d7:b012) adapters.
 .
 Rewrites outgoing HCI IO Capability Request Reply Dedicated Bonding
 (0x02 / 0x03) to General Bonding (0x04 / 0x05) to resolve 30-second
 Secure Simple Pairing (SSP) stalls on Bluetooth Classic audio devices.
EOF
chmod 0644 "${DEBIAN_DIR}/control"

# DEBIAN/postinst
cat > "${DEBIAN_DIR}/postinst" <<EOF
#!/bin/sh
set -e

DKMS_NAME="${PACKAGE_NAME}"
DKMS_VERSION="${VERSION}"

case "\$1" in
  configure)
    if [ -x /usr/lib/dkms/common.postinst ]; then
      /usr/lib/dkms/common.postinst "\${DKMS_NAME}" "\${DKMS_VERSION}" "" "" "\$@"
    else
      dkms add -m "\${DKMS_NAME}" -v "\${DKMS_VERSION}" || true
      dkms build -m "\${DKMS_NAME}" -v "\${DKMS_VERSION}"
      dkms install -m "\${DKMS_NAME}" -v "\${DKMS_VERSION}" --force
    fi
    ;;
esac

exit 0
EOF
chmod 0755 "${DEBIAN_DIR}/postinst"

# DEBIAN/prerm
cat > "${DEBIAN_DIR}/prerm" <<EOF
#!/bin/sh
set -e

DKMS_NAME="${PACKAGE_NAME}"
DKMS_VERSION="${VERSION}"

case "\$1" in
  remove|upgrade|deconfigure)
    if command -v dkms >/dev/null 2>&1; then
      if dkms status -m "\${DKMS_NAME}" -v "\${DKMS_VERSION}" 2>/dev/null | grep -q "\${DKMS_NAME}"; then
        dkms remove -m "\${DKMS_NAME}" -v "\${DKMS_VERSION}" --all || true
      fi
    fi
    ;;
esac

exit 0
EOF
chmod 0755 "${DEBIAN_DIR}/prerm"

mkdir -p "${DIST_DIR}"
find "${STAGE}" -type d -exec chmod 0755 {} +
dpkg-deb --root-owner-group --build "${STAGE}" "${OUT_DEB}"
(
  cd "${DIST_DIR}"
  sha256sum "$(basename "${OUT_DEB}")" > SHA256SUMS
)
info "Built ${OUT_DEB}"
