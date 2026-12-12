# Debxnu architecture

## Target layers

1. UEFI firmware initializes hardware and loads a trusted first-stage loader.
2. A Debxnu boot component must provide the exact boot environment expected by
   the selected XNU platform, including required boot arguments and memory maps.
3. XNU provides Mach task/VM/IPC primitives, BSD process and networking layers,
   IOKit driver framework, and kernel services.
4. A Darwin-compatible userspace supplies launch/init, libc, system frameworks,
   device management, login, shell, and service management.
5. A Debian-inspired package layer handles package metadata and dependency
   resolution. Linux-specific Debian binaries remain incompatible unless ported
   or supported by a deliberate compatibility layer.
6. Desktop environment and installer come after a stable console userspace.

## Platform strategy

The initial target is generic x86_64 UEFI PC hardware, not a particular Apple
Mac model. XNU's public x86_64 build target does not imply that arbitrary PC
hardware has working platform support or drivers. Hardware enablement must be
validated component by component.
