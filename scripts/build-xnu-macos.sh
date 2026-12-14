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
BUILD_WERROR="${BUILD_WERROR:-0}"
RC_DARWIN_KERNEL_VERSION="${RC_DARWIN_KERNEL_VERSION:-$(uname -r)}"
XNU_SLIDE="${XNU_SLIDE:-0x00}"
if [[ ! "$XNU_SLIDE" =~ ^(0[xX][0-9a-fA-F]+|[0-9]+)$ ]]; then
    echo "Invalid XNU_SLIDE: $XNU_SLIDE" >&2
    exit 2
fi
if [[ -z "${XNU_AVAILABILITY_PL:-}" && -x "$ROOT/third_party/AvailabilityVersions/availability.pl" ]]; then
	XNU_AVAILABILITY_PL="$ROOT/third_party/AvailabilityVersions/availability.pl"
fi
SDK_AVAILABILITY_PL="$SDKROOT/${DRIVERKITROOT:-}/usr/local/libexec/availability.pl"
if [[ -z "${XNU_AVAILABILITY_PL:-}" && ! -x "$SDK_AVAILABILITY_PL" ]]; then
	echo "The public SDK has no executable availability.pl helper." >&2
	echo "Run make fetch-availabilityversions or set XNU_AVAILABILITY_PL to Apple's helper." >&2
	exit 2
fi
if [[ -n "${XNU_AVAILABILITY_PL:-}" ]]; then
	[[ -x "$XNU_AVAILABILITY_PL" ]] || { echo "XNU_AVAILABILITY_PL is not executable: $XNU_AVAILABILITY_PL" >&2; exit 2; }
	[[ -x "$(dirname "$XNU_AVAILABILITY_PL")/availability" && -f "$(dirname "$XNU_AVAILABILITY_PL")/availability.dsl" ]] || {
		echo "XNU_AVAILABILITY_PL must be from an AvailabilityVersions checkout containing availability and availability.dsl." >&2
		exit 2
	}
	export XNU_AVAILABILITY_PL
fi
"$ROOT/scripts/prepare-xnu-availability.sh" "$XNU_DIR"
export SDKROOT RC_DARWIN_KERNEL_VERSION
export BUILD_JOBS="$JOBS"
export BUILD_WERROR
"$ROOT/scripts/prepare-xnu-build-deps.sh"
"$ROOT/scripts/prepare-xnu-codesign-headers.sh" "$XNU_DIR"
echo "Building upstream XNU for x86_64 DEVELOPMENT"
echo "SDKROOT=$SDKROOT"
echo "Jobs=$JOBS"
echo "BUILD_WERROR=$BUILD_WERROR"
echo "XNU_SLIDE=$XNU_SLIDE"
echo "RC_DARWIN_KERNEL_VERSION=$RC_DARWIN_KERNEL_VERSION"
if [[ -n "${XNU_AVAILABILITY_PL:-}" ]]; then
	echo "XNU_AVAILABILITY_PL=$XNU_AVAILABILITY_PL"
fi
echo "NOTE: this compiles a kernel artifact; it does not create a standalone Debxnu boot image."
cd "$XNU_DIR"
make_args=("-j$JOBS" "SDKROOT=$SDKROOT" ARCH_CONFIGS=X86_64 KERNEL_CONFIGS=DEVELOPMENT
	"BUILD_WERROR=$BUILD_WERROR" "RC_DARWIN_KERNEL_VERSION=$RC_DARWIN_KERNEL_VERSION")
# x86_64 has no exclaves, so no libTightbeam: its _tb_* exports would fail Private.symbolset.
make_args+=("TIGHTBEAM_EXPORTS=")
make_args+=("SLIDE=$XNU_SLIDE")
if [[ -n "${XNU_AVAILABILITY_PL:-}" ]]; then
	make_args+=("XNU_AVAILABILITY_PL=$XNU_AVAILABILITY_PL")
fi
make "${make_args[@]}"
echo
echo "Build command completed. Inspect XNU's BUILD output and upstream docs."
