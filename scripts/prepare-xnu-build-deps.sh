#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XNU_DIR="$ROOT/third_party/xnu"
DISPATCH_DIR="$ROOT/third_party/libdispatch"
if [[ "$(uname -s)" != "Darwin" ]]; then
	cat >&2 <<'MSG'
ERROR: XNU's upstream SDK dependencies must be prepared on macOS with Xcode.
This script will not substitute Linux headers or a Linux kernel.
MSG
	exit 2
fi
command -v xcodebuild >/dev/null || { echo "Install Xcode first." >&2; exit 2; }
command -v xcrun >/dev/null || { echo "xcrun is required." >&2; exit 2; }
SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
JOBS="${BUILD_JOBS:-$(sysctl -n hw.ncpu)}"
RC_DARWIN_KERNEL_VERSION="${RC_DARWIN_KERNEL_VERSION:-$(uname -r)}"
XNU_AVAILABILITY_PL="${XNU_AVAILABILITY_PL:-$ROOT/third_party/AvailabilityVersions/availability.pl}"
BUILD_WERROR="${BUILD_WERROR:-0}"
XNU_TRUSTCACHE_HEADERS_REVISION="${XNU_TRUSTCACHE_HEADERS_REVISION:-aca3beaa3dfbd42498b42c5e5ce20a938e6554e5}"
XNU_HEADERS_DST="$ROOT/build/xnu-headers-dst"
DISPATCH_DST="$ROOT/build/libdispatch-dst"
SDK_STAMP="$ROOT/build/xnu-sdk-deps-ready"

[[ -d "$SDKROOT" ]] || { echo "SDKROOT does not exist: $SDKROOT" >&2; exit 2; }
[[ -d "$XNU_DIR" ]] || { echo "Run make fetch-xnu first." >&2; exit 2; }
[[ -d "$XNU_DIR/.git" ]] || { echo "XNU source must be fetched with scripts/fetch-xnu.sh." >&2; exit 2; }
if [[ ! -x "$XNU_AVAILABILITY_PL" && -x "$SDKROOT/usr/local/libexec/availability.pl" ]]; then
	XNU_AVAILABILITY_PL="$SDKROOT/usr/local/libexec/availability.pl"
fi
[[ -x "$XNU_AVAILABILITY_PL" ]] || {
	echo "Apple availability helper not found at $XNU_AVAILABILITY_PL; run make fetch-availabilityversions." >&2
	exit 2
}
[[ -x "$(dirname "$XNU_AVAILABILITY_PL")/availability" && -f "$(dirname "$XNU_AVAILABILITY_PL")/availability.dsl" ]] || {
	echo "XNU_AVAILABILITY_PL must be from a complete AvailabilityVersions checkout." >&2
	exit 2
}
if [[ ! -d "$DISPATCH_DIR/.git" ]]; then
	"$ROOT/scripts/fetch-libdispatch.sh"
fi
export XNU_TRUSTCACHE_HEADERS_REVISION
"$ROOT/scripts/prepare-xnu-trustcache-headers.sh"
AVAILABILITY_REVISION="$(git -C "$(dirname "$XNU_AVAILABILITY_PL")" rev-parse HEAD 2>/dev/null || printf '%s' "$XNU_AVAILABILITY_PL")"
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
XCODE_VERSION="$(xcodebuild -version | tr '\n' ' ')"

required_sdk_paths=(
	"$SDKROOT/usr/local/include/kernel"
	"$SDKROOT/usr/local/include/kernel/os"
	"$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders/AppleFeatures"
	"$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders/platform"
	"$SDKROOT/usr/local/lib/kernel/libfirehose_kernel.a"
)
stamp_contents="$(printf '%s\n' "$SDKROOT" "$SDK_VERSION" "$XCODE_VERSION" "$RC_DARWIN_KERNEL_VERSION" "$(git -C "$XNU_DIR" rev-parse HEAD)" "$XNU_TRUSTCACHE_HEADERS_REVISION" "$AVAILABILITY_REVISION" "$(git -C "$DISPATCH_DIR" rev-parse HEAD)")"
if [[ -f "$SDK_STAMP" && "$(cat "$SDK_STAMP")" == "$stamp_contents" ]]; then
	echo "XNU SDK dependencies are already prepared for $SDKROOT."
	exit 0
fi

export XNU_AVAILABILITY_PL
"$ROOT/scripts/prepare-xnu-availability.sh" "$XNU_DIR"

# Apple's external build instructions install XNU's headers into the SDK,
# then build and install libdispatch's kernel firehose library there.
mkdir -p "$XNU_HEADERS_DST"
echo "Exporting XNU headers for x86_64 into $XNU_HEADERS_DST"
make -C "$XNU_DIR" -j"$JOBS" \
	"SDKROOT=$SDKROOT" "DSTROOT=$XNU_HEADERS_DST" \
	ARCH_CONFIGS=X86_64 KERNEL_CONFIGS=DEVELOPMENT \
	"BUILD_WERROR=$BUILD_WERROR" \
	"RC_DARWIN_KERNEL_VERSION=$RC_DARWIN_KERNEL_VERSION" \
	"XNU_AVAILABILITY_PL=$XNU_AVAILABILITY_PL" installhdrs
[[ -d "$XNU_HEADERS_DST/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders" ]] || {
	echo "XNU installhdrs did not produce Kernel.framework private headers." >&2
	exit 1
}

# libdispatch's kernel target needs the source-built XNU headers in the SDK.
if [[ "$(id -u)" -eq 0 ]]; then
	ditto "$XNU_HEADERS_DST" "$SDKROOT"
	mkdir -p "$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders/AppleFeatures"
	mkdir -p "$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders/platform"
else
	sudo ditto "$XNU_HEADERS_DST" "$SDKROOT"
	sudo mkdir -p "$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders/AppleFeatures"
	sudo mkdir -p "$SDKROOT/System/Library/Frameworks/Kernel.framework/Versions/A/PrivateHeaders/platform"
fi

mkdir -p "$ROOT/build/libdispatch-obj" "$ROOT/build/libdispatch-sym" "$DISPATCH_DST"
echo "Building libdispatch's x86_64 libfirehose_kernel for $SDKROOT"
xcodebuild install \
	-project "$DISPATCH_DIR/libdispatch.xcodeproj" \
	-sdk macosx \
	-target libfirehose_kernel \
	ARCHS=x86_64 VALID_ARCHS=x86_64 \
	PRODUCT_NAME=firehose_kernel \
	"SRCROOT=$DISPATCH_DIR" \
	"OBJROOT=$ROOT/build/libdispatch-obj" \
	"SYMROOT=$ROOT/build/libdispatch-sym" \
	"DSTROOT=$DISPATCH_DST"
[[ -d "$DISPATCH_DST/usr/local/include/kernel/os" ]] || {
	echo "libdispatch did not install usr/local/include/kernel/os." >&2
	exit 1
}
[[ -e "$DISPATCH_DST/usr/local/lib/kernel/libfirehose_kernel.a" ]] || {
	echo "libdispatch did not install libfirehose_kernel.a." >&2
	exit 1
}

if [[ "$(id -u)" -eq 0 ]]; then
	ditto "$DISPATCH_DST/usr/local" "$SDKROOT/usr/local"
else
	sudo ditto "$DISPATCH_DST/usr/local" "$SDKROOT/usr/local"
fi

# XNU unconditionally adds these search paths. The corresponding private
# Apple-only headers are not part of the Intel open-source build, so keep the
# include roots present without inventing header contents.

for path in "${required_sdk_paths[@]}"; do
	[[ -e "$path" ]] || { echo "Required XNU SDK dependency is still missing: $path" >&2; exit 1; }
done
mkdir -p "$ROOT/build"
printf '%s\n' "$stamp_contents" > "$SDK_STAMP"
echo "XNU private headers and libfirehose_kernel are staged in $SDKROOT."
