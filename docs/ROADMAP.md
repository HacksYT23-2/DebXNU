# Debxnu roadmap

## Phase 0 — source/build foundation
- [x] Define x86_64 target and project layout
- [x] Add host checks and Debian tooling helper
- [x] Add upstream XNU fetch/build scripts
- [x] Pin XNU source revision and record its license location
- [x] Add a GitHub macOS workflow for the pinned XNU build
- [x] Validate a pinned XNU DEVELOPMENT build on the macOS CI runner
- [x] Build and verify the UEFI diagnostic application in QEMU/OVMF
- [x] Add host-side Mach-O structural validation and malformed-image tests
- [x] Validate the pinned XNU x86_64 thread-state entry point lies in a file-backed segment
- [x] Add a QEMU protected-mode entry-contract probe for the XNU `pstart` preconditions

## Phase 1 — platform bring-up
- [x] Validate XNU `boot_args` ABI and parse a Mach-O fixture in the UEFI app
- [x] Harden Mach-O load-command and segment bounds validation
- [x] Inspect the fresh pinned XNU artifact's symbols, entry bytes and candidate low-memory segment layout
- [x] Add a read-only automated audit for candidate low-32-bit segment aliases and malformed layouts
- [x] Add compile-time checks for critical pinned x86 boot_args and memory-range ABI offsets
- [x] Test an isolated UEFI long-mode-to-legacy-protected-mode transition in QEMU/OVMF (run 49104953631)
- [ ] Choose and implement one complete startup-extension path: primary kernel collection or reserved-memory booter kexts described in the device tree
- [ ] Verify complete XNU image/kernel-collection requirements and exact segment relocation/loading rules
- [ ] Choose target PC motherboard/firmware and inventory CPU, chipset, storage, GPU, NIC
- [ ] Map XNU platform assumptions to the chosen PC
- [ ] Design production page tables and memory-map reservations from the final UEFI memory map
- [ ] Construct complete XNU `boot_args`, memory map and device tree
- [ ] Implement the actual XNU Mach-O load and entry handoff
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
