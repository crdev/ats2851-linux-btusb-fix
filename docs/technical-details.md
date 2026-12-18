# Technical Details: Actions ATS2851 (`10d7:b012`) SSP Pairing Stall

## Failure Mode

Even on recent Linux kernels where `BTUSB_ACTIONS_SEMI` quirks are already enabled in `drivers/bluetooth/btusb.c`, pairing with many Bluetooth Classic audio devices (e.g., Bose QC Headphones, Sony earbuds) stalls mid-SSP.

A sanitized `btmon` trace of the failure shows:

```text
> HCI Event: Link Key Request
< HCI Command: Link Key Request Negative Reply
> HCI Event: IO Capability Request
< HCI Command: IO Capability Request Reply (0x01|0x002b)
    IO capability: DisplayYesNo (0x01)           # or NoInputNoOutput (0x03)
    Authentication: Dedicated Bonding - MITM required (0x03)
                                                 # or Dedicated Bonding - MITM not required (0x02)
> HCI Event: Command Complete (0x0e)
    Status: Success (0x00)

[Stalls ~30s waiting for IO Capability Response, then disconnects]
```

## Root Cause & Workaround

The Actions Semiconductor ATS2851 controller (`10d7:b012`, `bcdDevice=88.91`) accepts `HCI_OP_IO_CAPABILITY_REPLY` (`0x042b`) with `Status: Success` when the authentication requirement byte is **Dedicated Bonding**, but fails to progress the Secure Simple Pairing (SSP) state machine.

Rewriting Dedicated Bonding to the corresponding **General Bonding** value immediately before submitting the USB control URB in `btusb_send_frame()` allows SSP to complete normally:

| Outgoing `cp->authentication` | Rewritten To | Notes |
| --- | --- | --- |
| `HCI_AT_DEDICATED_BONDING` (`0x02`) | `HCI_AT_GENERAL_BONDING` (`0x04`) | Seen with `NoInputNoOutput` devices |
| `HCI_AT_DEDICATED_BONDING_MITM` (`0x03`) | `HCI_AT_GENERAL_BONDING_MITM` (`0x05`) | Seen with `DisplayYesNo` devices (e.g., Bose QC Headphones) |

All other values (`No Bonding`, `General Bonding`, etc.) are left untouched.

## Implementation Details

1. **Strict device scoping:** Runs only in `btusb_send_frame()` on `HCI_COMMAND_PKT` when `idVendor == 0x10d7 && idProduct == 0xb012` and `actions_general_bonding == true`. Never touches `HCI_ACLDATA_PKT`, `HCI_SCODATA_PKT`, or `HCI_ISODATA_PKT`.
2. **Safe `sk_buff` mutation:** Calls `skb_ensure_writable(skb, HCI_COMMAND_HDR_SIZE + sizeof(*cp))` before writing `cp->authentication`, because `hci_send_to_monitor()` clones outgoing command skbs when `btmon` is active.
3. **Auditable kernel log:** Logs each rewrite via `bt_dev_info()`:
   ```text
   Bluetooth: hci0: ATS2851: rewrote IO Capability Reply auth 0x03 -> 0x05 (General Bonding)
   ```
   Note that `btmon` taps outgoing HCI packets *before* `btusb_send_frame()`, so `btmon` will still display the original `0x02`/`0x03` byte even though `0x04`/`0x05` is transmitted over USB.

## Attribution

This workaround builds on the root-cause discovery and initial patch by [`daoge88/ats2851-linux-pairing-fix`](https://github.com/daoge88/ats2851-linux-pairing-fix), extending it to cover `HCI_AT_DEDICATED_BONDING_MITM` (`0x03` → `0x05`), adding `skb_ensure_writable()`, and providing dynamic kernel-source fetching and cross-version patching.
