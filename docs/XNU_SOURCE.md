# XNU source provenance

Debxnu uses Apple's upstream XNU source from
`https://github.com/apple-oss-distributions/xnu`.

- Pinned revision: `f6217f891ac0bb64f3d375211650a4c1ff8ca1ea`
- Upstream version: `xnu-12377.1.9` (2025-10-16)
- License notice: `third_party/xnu/APPLE_LICENSE` (Apple Public Source License);
  review individual source file headers for component-specific terms
- Local source: `third_party/xnu` (ignored by Git; fetched separately)

The pin is stored in `config/build.env.example` and used by
`scripts/fetch-xnu.sh`. Override `XNU_REVISION` only when intentionally testing
another upstream revision, and record that choice here and in the project
configuration.

Upstream's build instructions require a macOS SDK/toolchain for this target.
This Ubuntu host can fetch and inspect the source and build Debxnu's UEFI
application, but it cannot validate an XNU kernel build without that macOS
environment. Upstream also documents kernelcache generation as a separate step;
the development kernel artifact alone is not the complete Debxnu boot image.

`.github/workflows/uefi-build.yml` builds and tests the UEFI app on Ubuntu and
uploads it as a short-lived Actions artifact. `.github/workflows/xnu-build.yml`
builds the pinned XNU source on a GitHub-hosted Intel macOS runner and uploads
`kernel.development` as a short-lived artifact. Neither workflow puts generated
binaries into the source repository or claims that the XNU kernel can boot
through Debxnu's current loader.
