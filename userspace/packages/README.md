# Debian-inspired package layer

The goal is to reuse Debian package metadata and, where practical, dpkg/APT
workflows. Package format compatibility is not binary ABI compatibility:
Debian Linux executables cannot be presumed to run on XNU. Initially, packages
must be built specifically for the Debxnu/Darwin ABI.

The first package is `debxnu-base-files` (`Architecture: all`), containing only
release metadata and filesystem documentation. Build it with `make build-rootfs`;
the `.deb` is written to `build/packages/` and its staged files to
`build/rootfs/`. These are generated artifacts and should not be committed.
