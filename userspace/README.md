# Userspace

The intended userspace is Darwin-compatible, not the Debian GNU/Linux
userspace copied unchanged. Initial work must define the syscall ABI, libc,
process model, init/service manager, filesystem layout, device nodes, and
system libraries required by XNU.

`make build-rootfs` builds `debxnu-base-files`, a data-only Debian-format
package, and unpacks it into `build/rootfs`. This creates the initial filesystem
layout and release metadata; it is not a bootable root filesystem because it
contains no Darwin-native init, libc, shell, or commands. The target uses Debian
package conventions while executable packages are built for Debxnu's ABI.
