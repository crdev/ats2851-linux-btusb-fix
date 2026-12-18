"""Unit tests for scripts/apply-patch.py."""

from __future__ import annotations

import importlib.util
import pathlib
import tempfile
import unittest

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPT_PATH = REPO_ROOT / "scripts" / "apply-patch.py"

SPEC = importlib.util.spec_from_file_location("apply_patch", SCRIPT_PATH)
assert SPEC is not None and SPEC.loader is not None
apply_patch = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(apply_patch)


SYNTHETIC_BTUSB = """\
// SPDX-License-Identifier: GPL-2.0-or-later
#include <net/bluetooth/hci_core.h>

static bool disable_scofix;
static bool reset = true;

static int btusb_send_frame(struct hci_dev *hdev, struct sk_buff *skb)
{
\tstruct urb *urb;

\tBT_DBG("%s", hdev->name);

\tswitch (hci_skb_pkt_type(skb)) {
\tcase HCI_COMMAND_PKT:
\t\turb = alloc_ctrl_urb(hdev, skb);
\t\tif (IS_ERR(urb))
\t\t\treturn PTR_ERR(urb);
\t\treturn submit_or_queue_tx_urb(hdev, urb);
\t}
\treturn -EILSEQ;
}

module_param(reset, bool, 0644);
MODULE_PARM_DESC(reset, "Send HCI reset command on initialization");

MODULE_LICENSE("GPL");
"""


class ApplyPatchTests(unittest.TestCase):
    def test_semantic_patch_applies_cleanly(self) -> None:
        patched = apply_patch.apply_semantic_patch(SYNTHETIC_BTUSB)
        self.assertTrue(apply_patch.is_already_patched(patched))
        self.assertIn("static bool actions_general_bonding = true;", patched)
        self.assertIn("HCI_AT_DEDICATED_BONDING", patched)
        self.assertIn("HCI_AT_DEDICATED_BONDING_MITM", patched)
        self.assertIn("HCI_AT_GENERAL_BONDING", patched)
        self.assertIn("HCI_AT_GENERAL_BONDING_MITM", patched)
        self.assertIn("skb_ensure_writable", patched)
        self.assertIn("btusb_actions_fix_io_cap_reply(hdev, skb);", patched)
        self.assertIn("module_param(actions_general_bonding, bool, 0644);", patched)

    def test_cli_is_idempotent_and_respects_dry_run(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            target = pathlib.Path(tmpdir) / "btusb.c"
            target.write_text(SYNTHETIC_BTUSB, encoding="utf-8")

            # Dry-run should succeed without modifying file
            rc = apply_patch.main([str(target), "--dry-run"])
            self.assertEqual(rc, 0)
            self.assertEqual(target.read_text(encoding="utf-8"), SYNTHETIC_BTUSB)

            # Real run should patch the file
            rc = apply_patch.main([str(target)])
            self.assertEqual(rc, 0)
            first_pass = target.read_text(encoding="utf-8")
            self.assertTrue(apply_patch.is_already_patched(first_pass))

            # Second run should be a clean no-op
            rc = apply_patch.main([str(target)])
            self.assertEqual(rc, 0)
            self.assertEqual(target.read_text(encoding="utf-8"), first_pass)

    def test_missing_anchor_raises(self) -> None:
        with self.assertRaises(ValueError):
            apply_patch.apply_semantic_patch("int unrelated(void) { return 0; }\n")


if __name__ == "__main__":
    unittest.main()
