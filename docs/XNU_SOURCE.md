# XNU source provenance

Debxnu uses Apple's upstream XNU source from
`https://github.com/apple-oss-distributions/xnu`.

- Pinned revision: `a1e26a70f38d1d7daa7b49b258e2f8538ad81650`
- Upstream version: `xnu-11417.121.6` (macOS 15.5 / Darwin 24.5.0)
- Availability helper pin: Apple `AvailabilityVersions-151`, commit
  `80d3cf03b6e9a9eebe90be15bea964dfa10c476e`
- `libdispatch` pin: Apple `libdispatch-1521.120.4`, commit
  `7184643a77f4f7d5ea7c6efa1ecff03b73164ee7`
- TrustCache header pin: Apple XNU commit
  `aca3beaa3dfbd42498b42c5e5ce20a938e6554e5`
- License notice: `third_party/xnu/APPLE_LICENSE` (Apple Public Source License);
  review individual source file headers for component-specific terms
- Local source: `third_party/xnu` (ignored by Git; fetched separately)

The pin is stored in `config/build.env.example` and used by
`scripts/fetch-xnu.sh`. Override `XNU_REVISION` only when intentionally testing
another upstream revision, and record that choice here and in the project
configuration. On macOS, the build script passes `RC_DARWIN_KERNEL_VERSION`;
by default it uses the host's Darwin version from `uname -r`.

The availability helper pin is stored in `config/build.env.example` and fetched
by `scripts/fetch-availabilityversions.sh` into `third_party/AvailabilityVersions`.
The libdispatch pin is stored in the same configuration example and fetched by
`scripts/fetch-libdispatch.sh` into `third_party/libdispatch`.

Apple's external build instructions also require XNU's exported headers and
`libdispatch`'s `libfirehose_kernel`. `scripts/prepare-xnu-build-deps.sh`
builds the matching x86_64 dependencies and stages their files into the selected
macOS SDK. Staging uses `sudo ditto` when the SDK is not writable by the current
user; the GitHub workflow does this on its temporary macOS runner.

The pinned XNU source still includes TrustCache APIs but omits the public
`EXTERNAL_HEADERS/TrustCache` files. The build restores those five Apple headers
from the last XNU source revision that contained them. The XNU build uses
`BUILD_WERROR=0` by default because Xcode 16.4 promotes several old-source Clang
warnings to errors; set `BUILD_WERROR=1` to request strict warning handling.

The public Xcode macOS SDK can omit XNU's expected `availability.pl` helper.
Debxnu pins Apple's `AvailabilityVersions` source separately and applies a
small build-only patch that lets XNU use its official helper from that checkout.
The XNU source itself remains Apple's pinned upstream revision.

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
