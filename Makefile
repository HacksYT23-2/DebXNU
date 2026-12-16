SHELL := /bin/bash
.PHONY: help check-host tools-debian fetch-xnu fetch-availabilityversions fetch-libdispatch prepare-xnu-deps build-xnu build-uefi build-puredarwin-xnu-loader build-puredarwin-kc-tools build-kernel-collection build-uefi-transition-probe test-macho test-uefi test-xnu-entry test-uefi-transition test-puredarwin-xnu-loader test-macho-bundle-inspector inspect-kernel build-rootfs inspect-hardware test-hp-platform-profile test-dw-i2c-readonly test-acpi-resources test-i2c-hid-descriptor test-i2c-hid-transport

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
	@echo "  make build-puredarwin-xnu-loader  Build pinned external XNU loader candidate (GNU-EFI/CMake)"
	@echo "  make build-puredarwin-kc-tools     Build pinned PureDarwin kc-builder"
	@echo "  make build-kernel-collection XNU_KERNEL=...  Build and inspect kernel-only MH_FILESET"
	@echo "  make test-puredarwin-xnu-loader   Test XNU_COLLECTION=... under QEMU/OVMF (build loader first)"
	@echo "  make build-uefi-transition-probe  Build isolated UEFI long-mode exit test"
	@echo "  make test-macho        Test the host-side Mach-O validator with valid and malformed fixtures"
	@echo "  make test-macho-bundle-inspector  Test x86_64 MH_BUNDLE header validation"
	@echo "  make test-hp-platform-profile    Validate HP Pavilion hardware profile and regressions"
	@echo "  make test-dw-i2c-readonly        Test DesignWare I2C component decoder"
	@echo "  make test-acpi-resources         Test bounded ACPI I2C/interrupt resource parser"
	@echo "  make test-i2c-hid-descriptor    Test HID-over-I2C descriptor decoder"
	@echo "  make test-i2c-hid-transport     Test HID-over-I2C command and report framing"
	@echo "  make test-xnu-entry    Test the pinned XNU 32-bit protected-mode entry contract in QEMU"
	@echo "  make test-uefi-transition  Test the real UEFI long-mode-to-protected-mode transition in QEMU"
	@echo "  make test-uefi         Run the UEFI diagnostic in QEMU/OVMF using a temporary FAT image"
	@echo "  make inspect-kernel XNU_KERNEL=<path>  Inspect a real XNU Mach-O artifact"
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

build-puredarwin-xnu-loader:
	bash ./scripts/build-puredarwin-xnu-loader.sh

test-puredarwin-xnu-loader:
	bash ./scripts/test-puredarwin-xnu-loader-qemu.sh

build-puredarwin-kc-tools:
	bash ./scripts/build-puredarwin-kc-tools.sh

build-kernel-collection:
	bash ./scripts/build-kernel-collection.sh

build-uefi-transition-probe:
	./scripts/build-uefi-transition-probe.sh

test-macho:
	./scripts/test-macho-inspector.sh

test-macho-bundle-inspector:
	python3 tools/test-macho-bundle-inspector.py

test-hp-platform-profile:
	python3 tools/validate-hp-platform-profile.py
	python3 tools/test-hp-platform-profile.py

test-dw-i2c-readonly:
	@tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		$(CC) -std=c11 -Wall -Wextra -Werror -pedantic \
			drivers/i2c/designware/dw_i2c_readonly.c \
			tools/test-dw-i2c-readonly.c -o "$$tmp"; \
		"$$tmp"

test-acpi-resources:
	@tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		$(CC) -std=c11 -Wall -Wextra -Werror -pedantic \
			drivers/acpi/acpi_resource_parser.c \
			tools/test-acpi-resource-parser.c -o "$$tmp"; \
		"$$tmp"

test-i2c-hid-descriptor:
	@tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		$(CC) -std=c11 -Wall -Wextra -Werror -pedantic \
			drivers/hid/i2c_hid/i2c_hid_descriptor.c \
			tools/test-i2c-hid-descriptor.c -o "$$tmp"; \
		"$$tmp"

test-i2c-hid-transport:
	@tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
		$(CC) -std=c11 -Wall -Wextra -Werror -pedantic \
			drivers/hid/i2c_hid/i2c_hid_descriptor.c \
			drivers/hid/i2c_hid/i2c_hid_transport.c \
			tools/test-i2c-hid-transport.c -o "$$tmp"; \
		"$$tmp"

test-xnu-entry:
	./scripts/test-xnu-entry-contract.sh

test-uefi-transition: build-uefi-transition-probe
	./scripts/test-uefi-transition-probe.sh

test-uefi:
	./scripts/test-uefi-qemu.sh

inspect-kernel:
	@test -n "$(XNU_KERNEL)" || { echo "Usage: make inspect-kernel XNU_KERNEL=/path/to/kernel.development" >&2; exit 2; }
	python3 tools/inspect-macho.py "$(XNU_KERNEL)"

build-rootfs:
	./scripts/build-rootfs.sh

inspect-hardware:
	./scripts/inspect-hardware.sh
