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

# Apply the narrow QEMU/TCG TSC fallback only to the pinned XNU revision.
# The UEFI loader publishes a calibrated TSCFrequency in /efi/platform;
# upstream XNU 11417's Skylake/Kaby Lake path otherwise divides by a zero
# CPUID 0x15 ratio under QEMU TCG before it can use that measured value.
XNU_EXPECTED_REVISION="a1e26a70f38d1d7daa7b49b258e2f8538ad81650"
XNU_ACTUAL_REVISION="$(git -C "$XNU_DIR" rev-parse HEAD 2>/dev/null || true)"
if [[ "$XNU_ACTUAL_REVISION" != "$XNU_EXPECTED_REVISION" ]]; then
  echo "Refusing to patch unexpected XNU revision: $XNU_ACTUAL_REVISION" >&2
  echo "Expected: $XNU_EXPECTED_REVISION" >&2
  exit 2
fi
XNU_TSC_PATCH="$ROOT/patches/xnu/qemu-tcg-tsc-frequency-fallback.patch"
[[ -s "$XNU_TSC_PATCH" ]] || {
  echo "Missing DebXNU XNU compatibility patch: $XNU_TSC_PATCH" >&2
  exit 2
}
if git -C "$XNU_DIR" apply --reverse --check "$XNU_TSC_PATCH" >/dev/null 2>&1; then
  echo "DebXNU QEMU/TCG TSC fallback is already applied."
else
  git -C "$XNU_DIR" apply --check "$XNU_TSC_PATCH"
  git -C "$XNU_DIR" apply "$XNU_TSC_PATCH"
  git -C "$XNU_DIR" diff --check
  echo "Applied DebXNU QEMU/TCG TSC-frequency fallback."
fi

# QEMU-only bring-up fallback when the matching corecrypto provider KEXT is absent.
# Other crypto APIs remain unsupported; never enable this for physical boot.
XNU_KMEM_PATCH="$ROOT/patches/xnu/qemu-tcg-kmem-crypto-fallback.patch"
[[ -s "$XNU_KMEM_PATCH" ]] || {
  echo "Missing DebXNU kmem fallback patch: $XNU_KMEM_PATCH" >&2
  exit 2
}
if git -C "$XNU_DIR" apply --reverse --check "$XNU_KMEM_PATCH" >/dev/null 2>&1; then
  echo "DebXNU QEMU-only kmem fallback is already applied."
else
  git -C "$XNU_DIR" apply --check "$XNU_KMEM_PATCH"
  git -C "$XNU_DIR" apply "$XNU_KMEM_PATCH"
  git -C "$XNU_DIR" diff --check
  echo "Applied DebXNU QEMU-only kmem crypto-provider fallback."
fi
python3 "$ROOT/scripts/patch-xnu-kmem-crypto-fallback.py" "$XNU_DIR"

# QEMU-only fallback for early startup callbacks that call read_random()
# before the corecrypto PRNG provider KEXT is loaded. The normal read_random()
# path remains unchanged unless debxnu_no_corecrypto=1 is explicitly passed.
XNU_PRNG_PATCH="$ROOT/patches/xnu/qemu-tcg-read-random-fallback.patch"
[[ -s "$XNU_PRNG_PATCH" ]] || {
  echo "Missing DebXNU early-PRNG fallback patch: $XNU_PRNG_PATCH" >&2
  exit 2
}
if git -C "$XNU_DIR" apply --reverse --check "$XNU_PRNG_PATCH" >/dev/null 2>&1; then
  echo "DebXNU QEMU-only early-PRNG fallback is already applied."
else
  git -C "$XNU_DIR" apply --check "$XNU_PRNG_PATCH"
  git -C "$XNU_DIR" apply "$XNU_PRNG_PATCH"
  git -C "$XNU_DIR" diff --check
  echo "Applied DebXNU QEMU-only early-PRNG fallback."
fi
git -C "$XNU_DIR" diff --check
SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
[[ -d "$SDKROOT" ]] || { echo "SDKROOT does not exist: $SDKROOT" >&2; exit 2; }
JOBS="${BUILD_JOBS:-$(sysctl -n hw.ncpu)}"
BUILD_WERROR="${BUILD_WERROR:-0}"
XNU_SLIDE="${XNU_SLIDE:-0x00}"
if [[ ! "$XNU_SLIDE" =~ ^(0[xX][0-9a-fA-F]+|[0-9]+)$ ]]; then
  echo "Invalid XNU_SLIDE: $XNU_SLIDE" >&2
  exit 2
fi
RC_DARWIN_KERNEL_VERSION="${RC_DARWIN_KERNEL_VERSION:-$(uname -r)}"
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
