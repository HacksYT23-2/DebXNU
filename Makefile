SHELL := /bin/bash
.PHONY: help check-host tools-debian fetch-xnu fetch-availabilityversions fetch-libdispatch prepare-xnu-deps build-xnu build-uefi test-uefi build-rootfs inspect-hardware

help:
	@echo "Debxnu development targets:"
	@echo "  make check-host        Check current build host"
	@echo "  make tools-debian      Install Debian project tools (sudo)"
	@echo "  make fetch-xnu         Clone upstream Apple XNU source"
	@echo "  make fetch-availabilityversions  Fetch Apple's XNU availability helper"
	@echo "  make fetch-libdispatch Fetch the matching Apple kernel firehose dependency"
	@echo "  make prepare-xnu-deps  Build and stage XNU SDK dependencies (macOS + Xcode)"
	@echo "  make build-xnu         Build XNU x86_64 (macOS + SDK only)"
	@echo "  make build-uefi        Build the UEFI diagnostic loader (GNU-EFI)"
	@echo "  make test-uefi         Run it in QEMU/OVMF using a temporary FAT image"
	@echo "  make build-rootfs      Build the Debian-format Debxnu base-files skeleton"
	@echo "  make inspect-hardware  Print x86_64 hardware inventory"

check-host:
	./scripts/host-check.sh

tools-debian:
	sudo ./scripts/install-debian-tools.sh

fetch-xnu:
	./scripts/fetch-xnu.sh

fetch-availabilityversions:
	./scripts/fetch-availabilityversions.sh

fetch-libdispatch:
	./scripts/fetch-libdispatch.sh

prepare-xnu-deps:
	./scripts/prepare-xnu-build-deps.sh

build-xnu:
	./scripts/build-xnu-macos.sh

build-uefi:
	./scripts/build-uefi.sh

test-uefi:
	./scripts/test-uefi-qemu.sh

build-rootfs:
	./scripts/build-rootfs.sh

inspect-hardware:
	./scripts/inspect-hardware.sh
