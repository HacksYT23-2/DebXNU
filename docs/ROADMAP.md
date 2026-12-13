# Debxnu roadmap

## Phase 0 — source/build foundation (current)
- [x] Define x86_64 target and project layout
- [x] Add host checks and Debian tooling helper
- [x] Add upstream XNU fetch/build scripts
- [x] Pin XNU source revision and record its license location
- [x] Add a GitHub macOS workflow for the pinned XNU build
- [ ] Validate an XNU DEVELOPMENT build on macOS
- [x] Build and verify the UEFI diagnostic application in QEMU/OVMF
- [x] Add host-side Mach-O structural validation and malformed-image tests
- [x] Validate the pinned XNU x86_64 thread-state entry point lies in a file-backed segment
- [x] Add a QEMU protected-mode entry-contract probe for the XNU pstart preconditions
- [ ] Validate the actual pinned XNU kernel artifact in the diagnostic loader

## Phase 1 — platform bring-up
- [x] Validate XNU boot_args ABI and parse a Mach-O fixture in the UEFI app
- [x] Harden Mach-O load-command and segment bounds validation
- [ ] Complete real-kernel image/collection requirements analysis
- [ ] Choose target PC motherboard/firmware and inventory CPU, chipset, storage, GPU, NIC
- [ ] Map XNU platform assumptions to the chosen PC
- [ ] Design and test the actual 64-bit UEFI-to-32-bit protected-mode trampoline
- [ ] Serial console and panic diagnostics
- [ ] Boot XNU in a controlled test environment

## Phase 2 — minimum userspace
- [x] Define initial root filesystem layout and Debian-format base-files package
- [ ] Darwin-compatible init/service manager
- [ ] libc and basic command-line utilities
- [ ] Root filesystem and device management
- [ ] Console login and shell

## Phase 3 — Debian-inspired package system
- [ ] Port dpkg or implement compatible package metadata handling
- [ ] Define package ABI and dependency policy
- [ ] Build native Debxnu packages
- [ ] Port selected Debian source packages

## Phase 4 — hardware and desktop
- [ ] Storage, USB, keyboard, framebuffer/GPU, networking drivers
- [ ] Audio and power management
- [ ] Window server and desktop shell
- [ ] Installer, updates, recovery, signing

## Phase 5 — release engineering
- [ ] Reproducible image build
- [ ] Secure boot strategy
- [ ] Hardware compatibility matrix
- [ ] Upgrade and rollback tests
