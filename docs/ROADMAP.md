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
- [x] Test an isolated UEFI long-mode-to-legacy-protected-mode transition in QEMU/OVMF (run 49104953631)
- [x] Identify and pin a candidate x86_64 UEFI loader; compare its boot_args ABI with pinned XNU (docs/PUREDARWIN_XNU_LOADER_EVALUATION.md)
- [x] Pin PureDarwin kc-tools and add a kernel-only MH_FILESET build path
- [x] Add structural validation for the kernel collection and low physical alias
- [x] Add static XNU slide selection to the macOS build script
- [ ] Build XNU with static SLIDE=4 in CI and verify the 0x00900000 low alias
- [ ] Build the patched loader and kc-builder in CI
- [ ] Generate and validate the kernel-only XNU 11417 collection in CI
- [ ] Boot the kernel-only collection in QEMU and record the loader/XNU serial output
- [x] Document the boot-time kext and minimum rootfs requirements (docs/BOOT_KEXTS_AND_ROOTFS_PLAN.md)
- [ ] Add the matching boot-time kext set and validate its dependencies
- [ ] Verify complete XNU image/kernel-collection requirements and exact segment relocation/loading rules (design gate: docs/XNU_BOOT_HANDOFF_REQUIREMENTS.md)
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
