# PrimeBridge developer entry points. Run `make help` for the list.
#
# These targets are convenience wrappers; the scripts contain the actual logic
# and the safety checks. Installation targets call sudo and ask for
# confirmation. Nothing here reboots the machine.

SHELL := /bin/bash
VERSION := $(shell sed -n 's/.*PRIMEBRIDGE_VERSION "\(.*\)".*/\1/p' PrimeBridge-source/src/version.h | head -1)
STOCK_KEXT ?=

.PHONY: help doctor build verify package install install-dry-run uninstall uninstall-dry-run clean distclean

help:
	@echo "PrimeBridge $(VERSION)"
	@echo
	@echo "  make doctor              Read-only health check"
	@echo "  make build               Build PrimeBridge.kext (no install)"
	@echo "  make verify              Verify the built kexts and patch"
	@echo "  make package             Build a release zip (needs STOCK_KEXT=...)"
	@echo "  make install             Install the patched NVRMFB (sudo, prompts)"
	@echo "  make install-dry-run     Show what the installer would do"
	@echo "  make uninstall           Restore stock NVRMFB (sudo, prompts)"
	@echo "  make uninstall-dry-run   Show what the uninstaller would do"
	@echo "  make clean               Remove PrimeBridge build/dist output"
	@echo "  make distclean           Also remove release/ staging"
	@echo
	@echo "Examples:"
	@echo "  make package STOCK_KEXT=/path/to/NVRMFB-orig.kext"
	@echo "  make uninstall STOCK_KEXT=/path/to/NVRMFB-orig.kext"

doctor:
	./scripts/doctor.sh

build:
	./scripts/build.sh

verify:
	./scripts/verify-release.sh $(if $(STOCK_KEXT),--stock "$(STOCK_KEXT)")

package:
	@if [ -z "$(STOCK_KEXT)" ]; then \
		echo "STOCK_KEXT is required. Example:" >&2; \
		echo "  make package STOCK_KEXT=/path/to/NVRMFB-orig.kext" >&2; \
		exit 1; \
	fi
	./scripts/package.sh --stock-kext "$(STOCK_KEXT)"

install:
	sudo ./scripts/install-nvrmfb.sh

install-dry-run:
	./scripts/install-nvrmfb.sh --dry-run

uninstall:
	@if [ -n "$(STOCK_KEXT)" ]; then \
		sudo ./scripts/uninstall.sh --restore "$(STOCK_KEXT)"; \
	else \
		sudo ./scripts/uninstall.sh; \
	fi

uninstall-dry-run:
	@if [ -n "$(STOCK_KEXT)" ]; then \
		./scripts/uninstall.sh --restore "$(STOCK_KEXT)" --dry-run; \
	else \
		./scripts/uninstall.sh --dry-run; \
	fi

clean:
	rm -rf PrimeBridge-source/build PrimeBridge-source/dist

distclean: clean
	rm -rf release
