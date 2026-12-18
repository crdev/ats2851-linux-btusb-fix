# Contributing

Contributions that improve kernel version compatibility, documentation, or upstreaming efforts for Actions Semiconductor ATS2851 (`10d7:b012`) Linux Bluetooth support are welcome.

## Guidelines

1. **Keep the kernel patch minimal and scoped:** Changes to `btusb.c` must remain strictly scoped to `10d7:b012` (or verified affected PIDs) and guarded by a runtime-toggleable module parameter.
2. **Never commit secrets or sensitive traces:** Do not commit signing keys (`*.priv`, `*.pem`, `*.key`) or raw `btmon`/`.btsnoop` captures (which may contain Bluetooth link keys).
3. **Verify before opening a PR:**
   ```bash
   make test-unit
   shellcheck -x scripts/*.sh
   ```
4. **License:** All contributions are licensed under **GPL-2.0** (matching `LICENSE` and Linux `drivers/bluetooth/btusb.c`).
