#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XNU_DIR="$ROOT/third_party/xnu"
if [[ "$(uname -s)" != "Darwin" ]]; then
  cat >&2 <<'MSG'
ERROR: upstream XNU build is not configured for a generic Debian/Linux host.
Use a macOS build host with Xcode Command Line Tools, a macOS SDK, and the
dependencies required by the checked-out XNU revision. This script will not
attempt a misleading cross-build with Linux headers.
MSG
  exit 2
fi
command -v xcodebuild >/dev/null || { echo "Install Xcode Command Line Tools first." >&2; exit 2; }
command -v xcrun >/dev/null || { echo "xcrun is required." >&2; exit 2; }
[[ -d "$XNU_DIR" ]] || { echo "Run ./scripts/fetch-xnu.sh first." >&2; exit 2; }
SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
[[ -d "$SDKROOT" ]] || { echo "SDKROOT does not exist: $SDKROOT" >&2; exit 2; }
JOBS="${BUILD_JOBS:-$(sysctl -n hw.ncpu)}"
RC_DARWIN_KERNEL_VERSION="${RC_DARWIN_KERNEL_VERSION:-$(uname -r)}"
echo "Building upstream XNU for x86_64 DEVELOPMENT"
echo "SDKROOT=$SDKROOT"
echo "Jobs=$JOBS"
echo "RC_DARWIN_KERNEL_VERSION=$RC_DARWIN_KERNEL_VERSION"
echo "NOTE: this compiles a kernel artifact; it does not create a standalone Debxnu boot image."
cd "$XNU_DIR"
make -j"$JOBS" SDKROOT="$SDKROOT" ARCH_CONFIGS=X86_64 KERNEL_CONFIGS=DEVELOPMENT \
	RC_DARWIN_KERNEL_VERSION="$RC_DARWIN_KERNEL_VERSION"
echo
echo "Build command completed. Inspect XNU's BUILD output and upstream docs."
