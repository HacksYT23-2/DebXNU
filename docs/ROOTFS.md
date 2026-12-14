# Debxnu root filesystem

Debxnu is the operating system target. A separate, unchanged Debian GNU/Linux
installation cannot serve as its XNU userspace: Debian executables use the
Linux syscall ABI and Linux-specific runtime services. Debian contributes the
package format, metadata conventions, and selected source packages; target
executables must be built or ported for Debxnu's Darwin-compatible ABI.

## Current artifact

Run `make build-rootfs` on Debian or Ubuntu with `dpkg-deb` installed. The build
creates:

- `build/packages/debxnu-base-files_0.0.1_all.deb`
- `build/rootfs/`, an extracted x86_64 target filesystem skeleton

The data-only package provides `/etc/os-release`, `/etc/debxnu-release`, a
package documentation file, and the initial directory layout. It does not
contain executable programs, init, libc, device drivers, or an XNU kernel. It
cannot boot by itself and is not an installation ISO. Build output stays under
the ignored `build/` directory. The script does not partition or write directly
to block devices, does not mount filesystems, and refuses to replace mounted
rootfs output paths. If `build/rootfs` already exists, it is moved into a unique
`build/.rootfs-backup.*/rootfs` directory before the new tree is installed. The
old tree is restored automatically if the new tree cannot be moved into place;
backups are intentionally retained for manual inspection and cleanup.

## Root layout

The initial layout includes traditional command and mount paths plus Darwin-style
locations: `/System/Library/LaunchDaemons`, `/System/Library/Frameworks`,
`/System/Library/PrivateFrameworks`, `/System/Library/KernelCollections`,
`/Library/LaunchDaemons`, `/Library/KernelCollections`, `/usr/libexec`,
`/usr/lib/dyld`, `/usr/lib/system`, `/private/etc`, `/private/tmp`, and
`/private/var`. These are directories only. They do not imply that launchd,
dyld, frameworks, kexts, a root filesystem, or an init process are present.
Mount behavior and device nodes remain undefined until XNU PC bring-up
establishes the supported BSD and IOKit interfaces.

## Required before a usable system

1. Implement the UEFI-to-XNU loader and kernel handoff.
2. Provide a Darwin-compatible init/service manager and process startup path.
3. Build a matching C runtime, libc, shell, and essential system utilities.
4. Define device management, `/dev`, mount conventions, and console login.
5. Add native Debxnu package architecture metadata and package install/upgrade
   behavior, then port selected Debian source packages.
6. Boot and verify in QEMU before considering physical hardware.
