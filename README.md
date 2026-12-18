# Actions ATS2851 (`10d7:b012`) Linux `btusb` SSP Pairing Fix

[![CI](https://github.com/crdev/ats2851-linux-btusb-fix/actions/workflows/ci.yml/badge.svg)](https://github.com/crdev/ats2851-linux-btusb-fix/actions/workflows/ci.yml)
[![License: GPL v2](https://img.shields.io/badge/License-GPL_v2-blue.svg)](LICENSE)

Out-of-tree Linux `btusb` patch and build/install tooling to fix Secure Simple Pairing (SSP) hangs on **Actions Semiconductor ATS2851 (`10d7:b012`)** USB Bluetooth 5.3/5.4 adapters (commonly sold under UGREEN and generic brands).

## Symptom

Pairing hangs for ~30 seconds and disconnects right after BlueZ sends `IO Capability Request Reply` with **Dedicated Bonding** (`0x02` or `0x03`), even on modern kernels where `BTUSB_ACTIONS_SEMI` quirks are already enabled.

## What This Fix Does

Scoping strictly to USB VID/PID `10d7:b012` on outgoing `HCI_OP_IO_CAPABILITY_REPLY` commands, the patched `btusb` rewrites Dedicated Bonding to General Bonding before USB submission:

- `HCI_AT_DEDICATED_BONDING` (`0x02`) → `HCI_AT_GENERAL_BONDING` (`0x04`)
- `HCI_AT_DEDICATED_BONDING_MITM` (`0x03`) → `HCI_AT_GENERAL_BONDING_MITM` (`0x05`)

Guardrails built in:
- **Runtime toggleable** via module parameter `actions_general_bonding` (default `Y`, `/sys/module/btusb/parameters/actions_general_bonding`).
- **Kernel-version agnostic:** fetches exact `drivers/bluetooth/` sources matching `$(uname -r)` (Ubuntu Launchpad git, upstream `kernel.org`, or `--src-dir`).
- **Safe `sk_buff` handling:** calls `skb_ensure_writable()` so `btmon` captures are never corrupted.
- **No force-loading:** verifies `vermagic` match and checks Secure Boot state before loading.
- **Clean rollback:** backs up stock `btusb` metadata and provides a verified `make uninstall`.

## Prerequisites

Verify you have the affected adapter:

```bash
lsusb -d 10d7:b012
```

Install kernel build prerequisites (Ubuntu / Debian):

```bash
sudo apt-get update
sudo apt-get install -y build-essential "linux-headers-$(uname -r)" curl dkms kmod patch python3
```

## Quick Start

### Option 1: Install `.deb` DKMS Package (Ubuntu / Debian — Easiest)

Download `btusb-ats2851-dkms_<version>_all.deb` from the [latest GitHub Release](https://github.com/crdev/ats2851-linux-btusb-fix/releases/latest) and install it:

```bash
sudo apt install ./btusb-ats2851-dkms_*_all.deb
sudo systemctl restart bluetooth && sudo modprobe -r btusb && sudo modprobe btusb
```

To uninstall and roll back to stock `btusb`:

```bash
sudo apt remove btusb-ats2851-dkms
sudo systemctl restart bluetooth && sudo modprobe -r btusb && sudo modprobe btusb
```

### Option 2: Build & Test from Source

#### 1. Build & Verify

```bash
make verify
```

This fetches the exact `drivers/bluetooth/` source files for `$(uname -r)`, applies the patch, compiles `build/$(uname -r)/btusb.ko`, and verifies `vermagic` and the `actions_general_bonding` parameter.

*(If Secure Boot is enabled, see [docs/troubleshooting.md](docs/troubleshooting.md#secure-boot-enabled) for `SIGN_KEY`/`SIGN_CERT` signing.)*

### 2. Non-Destructive In-Memory Test (Recommended First)

```bash
make load-test
```

This loads the patched `btusb.ko` in memory only (a reboot or `sudo modprobe -r btusb && sudo modprobe btusb` reverts to stock). Pair your Bluetooth device and confirm the rewrite fired:

```bash
sudo dmesg -T | grep -i ATS2851
# Expected:
# Bluetooth: hci0: ATS2851: rewrote IO Capability Reply auth 0x03 -> 0x05 (General Bonding)
```

### 3. Install Persistently (Recommended: DKMS)

**Option A — DKMS (recommended; automatically rebuilds on kernel upgrades):**

```bash
make install-dkms
```

To remove DKMS and roll back to the stock distro `btusb`:

```bash
make uninstall-dkms
```

**Option B — Manual per-kernel override (`/lib/modules/$(uname -r)/updates/ats2851/btusb.ko`):**

```bash
make install
# Roll back:
make uninstall
```

Both `make uninstall-dkms` and `make uninstall` run `depmod -a`, reload the stock distro `btusb`, and verify `modinfo -F filename btusb` points back to `/lib/modules/$(uname -r)/kernel/drivers/bluetooth/`.

## Repository Layout

```text
.
├── Makefile                    # High-level build/test/install/dkms/uninstall targets
├── dkms.conf                   # DKMS package definition (auto-rebuild on kernel upgrades)
├── module/Makefile             # Kbuild out-of-tree module Makefile
├── patches/
│   └── 0001-btusb-actions-10d7-b012-general-bonding.patch
├── scripts/
│   ├── common.sh               # Shared vermagic, Secure Boot, and signing helpers
│   ├── fetch-source.sh         # Fetches exact drivers/bluetooth/ for $(uname -r)
│   ├── apply-patch.py          # Canonical patch + cross-kernel semantic fallback
│   ├── dkms-pre-build.sh       # DKMS PRE_BUILD hook (fetch + patch for target kernel)
│   ├── backup-stock.sh         # Backs up stock btusb + SHA256/initramfs manifest
│   ├── load-test.sh            # Non-destructive in-memory insmod test
│   ├── install-dkms.sh         # DKMS registration, build, install, and reload
│   ├── uninstall-dkms.sh       # DKMS removal and verified rollback to stock btusb
│   ├── install-override.sh     # Manual per-kernel override install + depmod
│   └── uninstall-override.sh   # Manual override rollback + verification
├── tests/
│   └── test_apply_patch.py     # Unit tests for the patcher
└── docs/
    ├── technical-details.md    # Root cause, HCI trace, and patch details
    └── troubleshooting.md      # Secure Boot, A2DP stutter (SBC-XQ vs AAC), HFP mic
```

## Documentation

- [Technical Details & HCI Evidence](docs/technical-details.md)
- [Troubleshooting (Secure Boot, A2DP Stutter, HFP Microphone)](docs/troubleshooting.md)
- [Contributing](CONTRIBUTING.md)

## Credits & License

Inspired by and based on the SSP General Bonding discovery from [`daoge88/ats2851-linux-pairing-fix`](https://github.com/daoge88/ats2851-linux-pairing-fix), extended to handle `HCI_AT_DEDICATED_BONDING_MITM` (`0x03` → `0x05`), safe cloned `sk_buff` mutation (`skb_ensure_writable`), dynamic kernel-source fetching, and automated verification.

Licensed under the **GNU General Public License v2.0** — see [LICENSE](LICENSE).
