#!/usr/bin/env python3
"""Apply the Actions ATS2851 (10d7:b012) General Bonding SSP patch to btusb.c.

Strategy:
  1. Detect if btusb.c is already patched (idempotent).
  2. Try applying the canonical unified diff with `patch --forward`.
  3. If context/line offsets differ on another kernel version, apply the exact
     same semantic transformation with strict structural checks.
"""

from __future__ import annotations

import argparse
import pathlib
import re
import subprocess
import sys

MARKER = "btusb_actions_fix_io_cap_reply"

HELPER_CODE = """\
static void btusb_actions_fix_io_cap_reply(struct hci_dev *hdev,
\t\t\t\t\t   struct sk_buff *skb)
{
\tstruct btusb_data *data = hci_get_drvdata(hdev);
\tstruct hci_command_hdr *hdr;
\tstruct hci_cp_io_capability_reply *cp;
\tu8 old_auth, new_auth;

\tif (!actions_general_bonding)
\t\treturn;

\tif (le16_to_cpu(data->udev->descriptor.idVendor) != 0x10d7 ||
\t    le16_to_cpu(data->udev->descriptor.idProduct) != 0xb012)
\t\treturn;

\tif (skb->len < HCI_COMMAND_HDR_SIZE + sizeof(*cp))
\t\treturn;

\thdr = (struct hci_command_hdr *)skb->data;
\tif (le16_to_cpu(hdr->opcode) != HCI_OP_IO_CAPABILITY_REPLY)
\t\treturn;

\tcp = (struct hci_cp_io_capability_reply *)(skb->data +
\t\t\t\t\t\t   HCI_COMMAND_HDR_SIZE);
\told_auth = cp->authentication;
\tswitch (old_auth) {
\tcase HCI_AT_DEDICATED_BONDING:
\t\tnew_auth = HCI_AT_GENERAL_BONDING;
\t\tbreak;
\tcase HCI_AT_DEDICATED_BONDING_MITM:
\t\tnew_auth = HCI_AT_GENERAL_BONDING_MITM;
\t\tbreak;
\tdefault:
\t\treturn;
\t}

\tif (skb_ensure_writable(skb, HCI_COMMAND_HDR_SIZE + sizeof(*cp))) {
\t\tbt_dev_warn(hdev,
\t\t\t    "ATS2851: failed to make IO Capability Reply writable");
\t\treturn;
\t}

\tcp = (struct hci_cp_io_capability_reply *)(skb->data +
\t\t\t\t\t\t   HCI_COMMAND_HDR_SIZE);
\tcp->authentication = new_auth;
\tbt_dev_info(hdev,
\t\t    "ATS2851: rewrote IO Capability Reply auth 0x%02x -> 0x%02x (General Bonding)",
\t\t    old_auth, new_auth);
}

"""

MODULE_PARAM_CODE = """\
module_param(actions_general_bonding, bool, 0644);
MODULE_PARM_DESC(actions_general_bonding,
\t\t "Rewrite Dedicated Bonding to General Bonding on Actions 10d7:b012");
"""


def is_already_patched(source: str) -> bool:
    return (
        MARKER in source
        and "actions_general_bonding" in source
        and "HCI_AT_DEDICATED_BONDING_MITM" in source
    )


def try_unified_patch(target: pathlib.Path, patch_file: pathlib.Path, dry_run: bool) -> bool:
    if not patch_file.is_file():
        return False
    cmd = ["patch", "--batch", "--forward", "--silent", "-p3"]
    if dry_run:
        cmd.append("--dry-run")
    cmd.extend(["-i", str(patch_file), str(target)])
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    except FileNotFoundError:
        return False
    return res.returncode == 0


def apply_semantic_patch(source: str) -> str:
    # 1. Insert `static bool actions_general_bonding = true;` after `static bool reset = true;`
    reset_decl = re.compile(r"^(static bool reset = true;\n)", re.MULTILINE)
    if len(reset_decl.findall(source)) != 1:
        raise ValueError("Expected exactly one 'static bool reset = true;' declaration in btusb.c")
    patched = reset_decl.sub(r"\1static bool actions_general_bonding = true;\n", source, count=1)

    # 2. Insert helper before btusb_send_frame() and invoke it on HCI_COMMAND_PKT
    send_frame_pat = re.compile(
        r"(static int btusb_send_frame\(struct hci_dev \*hdev, struct sk_buff \*skb\)\n"
        r"\{.*?"
        r"switch \(hci_skb_pkt_type\(skb\)\) \{\n"
        r"\tcase HCI_COMMAND_PKT:\n)"
        r"(\t\turb = alloc_ctrl_urb\(hdev, skb\);\n)",
        re.DOTALL,
    )
    if len(send_frame_pat.findall(patched)) != 1:
        raise ValueError("Expected exact btusb_send_frame() HCI_COMMAND_PKT block in btusb.c")
    patched = send_frame_pat.sub(
        HELPER_CODE + r"\1\t\tbtusb_actions_fix_io_cap_reply(hdev, skb);\n\2",
        patched,
        count=1,
    )

    # 3. Insert module_param(actions_general_bonding, ...) after reset module_param
    reset_param = re.compile(
        r'^(module_param\(reset,\s*bool,\s*0644\);\n'
        r'MODULE_PARM_DESC\(reset,\s*"[^"]*"\);\n)',
        re.MULTILINE,
    )
    if len(reset_param.findall(patched)) != 1:
        raise ValueError("Expected exactly one module_param(reset, ...) block in btusb.c")
    patched = reset_param.sub(r"\1\n" + MODULE_PARAM_CODE, patched, count=1)

    if not is_already_patched(patched):
        raise ValueError("Post-patch validation failed")
    return patched


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=pathlib.Path, help="Path to btusb.c to patch")
    parser.add_argument(
        "--patch-file",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent
        / "patches"
        / "0001-btusb-actions-10d7-b012-general-bonding.patch",
        help="Canonical unified diff patch file",
    )
    parser.add_argument("--dry-run", action="store_true", help="Verify patchability without modifying target")
    args = parser.parse_args(argv)

    if not args.target.is_file():
        print(f"ERROR: Target file not found: {args.target}", file=sys.stderr)
        return 1

    original = args.target.read_text(encoding="utf-8")
    if is_already_patched(original):
        print(f"==> {args.target} is already patched")
        return 0

    if try_unified_patch(args.target, args.patch_file, dry_run=args.dry_run):
        mode = "verified (dry-run)" if args.dry_run else "applied"
        print(f"==> Canonical unified patch {mode}: {args.patch_file.name}")
        return 0

    try:
        updated = apply_semantic_patch(original)
    except ValueError as exc:
        print(f"ERROR: Failed to patch {args.target}: {exc}", file=sys.stderr)
        return 1

    if not args.dry_run:
        args.target.write_text(updated, encoding="utf-8")
    mode = "verified (dry-run)" if args.dry_run else "applied"
    print(f"==> Semantic fallback patch {mode} to {args.target}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
