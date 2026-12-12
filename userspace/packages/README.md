# Debian-inspired package layer

The goal is to reuse Debian package metadata and, where practical, dpkg/APT
workflows. Package format compatibility is not binary ABI compatibility:
Debian Linux executables cannot be presumed to run on XNU. Initially, packages
must be built specifically for the Debxnu/Darwin ABI.
