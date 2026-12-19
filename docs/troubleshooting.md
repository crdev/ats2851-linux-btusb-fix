# Troubleshooting

## Secure Boot Enabled

If `mokutil --sb-state` reports `SecureBoot enabled`, Linux will reject unsigned out-of-tree modules. The scripts in this repository intentionally **refuse** to force-load (`insmod -f` is never used).

To sign `btusb.ko` with a Machine Owner Key (MOK):

1. Generate a local MOK keypair (store it outside this repo, e.g., `~/.local/share/mok/`):
   ```bash
   mkdir -p ~/.local/share/mok && chmod 700 ~/.local/share/mok
   openssl req -new -x509 -newkey rsa:2048 \
     -keyout ~/.local/share/mok/MOK.priv \
     -outform DER -out ~/.local/share/mok/MOK.der \
     -days 36500 -subj "/CN=Local btusb ATS2851 MOK/" -nodes
   ```
2. Enroll the certificate (prompts for a one-time password, then reboot to complete enrollment in MokManager):
   ```bash
   sudo mokutil --import ~/.local/share/mok/MOK.der
   ```
3. Build and sign:
   ```bash
   SIGN_KEY=~/.local/share/mok/MOK.priv SIGN_CERT=~/.local/share/mok/MOK.der make build
   ```

## Audio Stuttering Over A2DP (PipeWire / VLC)

This patch only touches outgoing `HCI_COMMAND_PKT` packets during pairing and is **not** in the A2DP audio path. If you experience audio stuttering:

1. **Stop active Bluetooth scanning:** Having GNOME/desktop Bluetooth Settings open keeps `Discovering: yes` active, which shares the 2.4 GHz radio on a single-radio USB dongle and causes A2DP dropouts. Close the Bluetooth Settings window or run:
   ```bash
   bluetoothctl scan off
   bluetoothctl show | grep Discovering
   ```
2. **Switch from AAC to SBC-XQ or SBC:** On Linux PipeWire, `fdk-aac` uses larger ~23 ms variable frames that can stutter on some headphones (notably Bose) and Full-Speed USB dongles. `a2dp-sink-sbc_xq` delivers ~452–551 kbps dual-channel SBC with much better jitter resilience, though some headphones reject the non-standard SBC-XQ bitpool and silently fall back to `a2dp-sink` (AAC). In that case, use standard `a2dp-sink-sbc`:
   ```bash
   pactl list cards short | grep bluez
   pactl set-card-profile bluez_card.AA_BB_CC_DD_EE_FF a2dp-sink-sbc_xq
   # Verify it stuck (did not revert to a2dp-sink); if it reverted, use standard SBC:
   pactl list cards | grep -E 'Name: bluez_card|Active Profile:'
   pactl set-card-profile bluez_card.AA_BB_CC_DD_EE_FF a2dp-sink-sbc
   ```
3. **Make SBC persistent across reconnects (WirePlumber 0.5+):** By default, WirePlumber gives AAC higher priority than SBC and will switch back to `a2dp-sink` when headphones reconnect. To restrict A2DP to SBC while keeping HFP microphone codecs (`msbc`, `cvsd`) enabled:
   ```bash
   mkdir -p ~/.config/wireplumber/wireplumber.conf.d
   cat <<'EOF' > ~/.config/wireplumber/wireplumber.conf.d/51-bluez-sbc.conf
   monitor.bluez.properties = {
     bluez5.codecs = [ sbc msbc cvsd ]
   }
   EOF
   systemctl --user restart wireplumber
   ```
   *(Use `[ sbc sbc_xq msbc cvsd ]` if your headphones support SBC-XQ. Do **not** omit `msbc cvsd` or your headset microphone profiles will disappear. Note that with `aac` omitted, the A2DP profile is named `a2dp-sink` and uses SBC.)*
4. **No audio after reconnecting or restarting WirePlumber:** When headphones disconnect/reconnect or `wireplumber` restarts, PipeWire may fall back to your HDMI/analog device as the default sink, leaving already-open apps (VLC, browsers) playing to the wrong output. Check and re-route:
   ```bash
   pactl get-default-sink
   pactl list sinks short
   # Set the Bluetooth sink as default (use the exact bluez_output.* name from above):
   pactl set-default-sink bluez_output.AA_BB_CC_DD_EE_FF.1
   # Move any already-running app streams (get IDs from `pactl list sink-inputs short`):
   pactl list sink-inputs short
   pactl move-sink-input <STREAM_ID> bluez_output.AA_BB_CC_DD_EE_FF.1
   ```
   *(If `bluetoothctl connect` fails with `org.bluez.Error.InProgress br-connection-busy`, cycle adapter power with `bluetoothctl power off && sleep 1 && bluetoothctl power on` and retry.)*

## Full-Duplex Microphone (HFP / mSBC)

Bluetooth Classic A2DP profiles are playback-only. When an application opens the headset microphone, PipeWire switches to HFP (`headset-head-unit`, mSBC 16 kHz wideband) or `headset-head-unit-cvsd` (8 kHz). You can test it directly:

```bash
pactl set-card-profile bluez_card.AA_BB_CC_DD_EE_FF headset-head-unit
# Record 3s and play back, then return to A2DP (use a2dp-sink if AAC is disabled via 51-bluez-sbc.conf):
pactl set-card-profile bluez_card.AA_BB_CC_DD_EE_FF a2dp-sink
```

## After a Kernel Upgrade

- **If installed via DKMS (`make install-dkms`):** DKMS automatically runs `scripts/dkms-pre-build.sh <new-kernel>`, fetches the new kernel's `drivers/bluetooth/` sources, applies the patch, and builds/installs `btusb.ko` (note: internet access is required during kernel upgrade so `fetch-source.sh` can fetch the new kernel's `btusb.c`; if a kernel upgrade occurs offline, run `sudo dkms autoinstall` once back online). On Ubuntu with Secure Boot enabled, DKMS also automatically signs modules using `/var/lib/shim-signed/mok/MOK.priv` when enrolled.
- **If installed via manual override (`make install`):** Because the manual override is installed per kernel version (`/lib/modules/$(uname -r)/updates/ats2851/btusb.ko`), a kernel upgrade returns you to the distro's stock `btusb`. Already-bonded devices will generally keep reconnecting on stock `btusb`; if you need the workaround for pairing new devices on the new kernel, simply re-run `make install`.
