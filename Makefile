KVER ?= $(shell uname -r)
KDIR ?= /lib/modules/$(KVER)/build
BUILD_DIR ?= $(CURDIR)/build/$(KVER)

.PHONY: help fetch patch build verify test-unit load-test install uninstall install-dkms uninstall-dkms deb backup clean

help:
	@echo "Targets:"
	@echo "  make fetch          Fetch exact drivers/bluetooth/ sources for $(KVER)"
	@echo "  make patch          Apply the ATS2851 General Bonding SSP patch"
	@echo "  make build          Fetch, patch, and build btusb.ko (signs if SIGN_KEY & SIGN_CERT set)"
	@echo "  make verify         Verify built btusb.ko vermagic and module parameters"
	@echo "  make load-test      Non-destructively load patched btusb.ko in memory (requires sudo)"
	@echo "  make install-dkms   Install via DKMS (auto-rebuilds across kernel upgrades)"
	@echo "  make uninstall-dkms Remove from DKMS and verify rollback to stock btusb"
	@echo "  make deb            Build Debian/Ubuntu DKMS .deb package into dist/"
	@echo "  make install        Install manual override to /lib/modules/$(KVER)/updates/ats2851/"
	@echo "  make uninstall      Remove manual override and verify rollback to stock btusb"
	@echo "  make backup         Back up stock btusb and record SHA256/initramfs manifest"
	@echo "  make test-unit      Run Python unit tests and shell syntax checks"
	@echo "  make clean          Remove build/$(KVER)"

fetch:
	KVER=$(KVER) BUILD_DIR=$(BUILD_DIR) ./scripts/fetch-source.sh

patch: fetch
	python3 ./scripts/apply-patch.py "$(BUILD_DIR)/btusb.c"

build: patch
	$(MAKE) -C "$(BUILD_DIR)" KVER=$(KVER) KDIR=$(KDIR) all
	@bash -c 'source ./scripts/common.sh && sign_module_if_configured "$(BUILD_DIR)/btusb.ko"'

verify: build
	@bash -c 'source ./scripts/common.sh && check_vermagic "$(BUILD_DIR)/btusb.ko"'
	@modinfo -F parm "$(BUILD_DIR)/btusb.ko" | grep -q '^actions_general_bonding:'
	@echo "==> Verified $(BUILD_DIR)/btusb.ko for $(KVER)"

backup:
	KVER=$(KVER) ./scripts/backup-stock.sh

load-test: verify
	KVER=$(KVER) BUILD_DIR=$(BUILD_DIR) ./scripts/load-test.sh

install: verify
	KVER=$(KVER) BUILD_DIR=$(BUILD_DIR) ./scripts/install-override.sh

uninstall:
	KVER=$(KVER) ./scripts/uninstall-override.sh

install-dkms:
	KVER=$(KVER) ./scripts/install-dkms.sh

uninstall-dkms:
	KVER=$(KVER) ./scripts/uninstall-dkms.sh

deb:
	./scripts/build-deb.sh

test-unit:
	@for s in scripts/*.sh; do bash -n "$$s" || exit 1; done
	python3 -m unittest discover -s tests -v

clean:
	rm -rf "$(BUILD_DIR)"
