#!/usr/bin/env bash
# Non-destructively load the built patched btusb.ko in memory (reverts on reboot).

set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

check_vermagic "${KO_PATH}"
check_secure_boot_for_load "${KO_PATH}"

restore_stock() {
  warn "Restoring stock btusb and bluetooth.service"
  sudo modprobe btusb || true
  sudo systemctl start bluetooth || true
}

info "Stopping bluetooth.service"
sudo systemctl stop bluetooth

info "Unloading current btusb"
sudo modprobe -r btusb || true

info "Loading btusb dependency modules"
sudo modprobe -a bluetooth btintel btbcm btrtl btmtk

info "Loading patched ${KO_PATH}"
if ! sudo insmod "${KO_PATH}"; then
  sudo dmesg -T | grep -iE 'btusb|Unknown symbol' | tail -n 10 || true
  restore_stock
  die "insmod failed; stock btusb restored."
fi

info "Starting bluetooth.service"
sudo systemctl start bluetooth

info "Loaded module verified"
printf '  srcversion=%s\n' "$(cat /sys/module/btusb/srcversion)"
printf '  actions_general_bonding=%s\n' "$(cat /sys/module/btusb/parameters/actions_general_bonding)"

cat <<'EOF'

Patched btusb is active in memory only (reboot or run `sudo modprobe -r btusb && sudo modprobe btusb` to revert).
Next: pair your Bluetooth device and check:
  sudo dmesg -T | grep -i ATS2851
  bluetoothctl info AA:BB:CC:DD:EE:FF
EOF
