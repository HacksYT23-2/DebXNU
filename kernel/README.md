# Kernel integration

The upstream XNU source is fetched into `third_party/xnu` and is not vendored
into this repository. `scripts/build-xnu-macos.sh` requests the upstream
`X86_64` `DEVELOPMENT` configuration on macOS.

This directory will hold Debxnu-specific kernel configuration, patches, and
integration notes. Do not place unreviewed binary kernel artifacts in Git.
