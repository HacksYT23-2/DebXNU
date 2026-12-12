#!/usr/bin/env bash
set -euo pipefail
if [[ "$(id -u)" -ne 0 ]]; then
  echo "Run with sudo: sudo $0" >&2
  exit 1
fi
if ! command -v apt-get >/dev/null; then
  echo "This helper is for Debian/Ubuntu hosts using apt-get." >&2
  exit 1
fi
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  git curl ca-certificates make python3 python3-venv \
  build-essential clang lld llvm nasm gnu-efi xorriso mtools \
  dosfstools gdisk parted file binutils pciutils usbutils \
  efibootmgr qemu-system-x86 ovmf
echo
echo "Debxnu project tools installed."
echo "Note: these packages do not provide Apple's macOS SDK or make Linux a supported XNU build host."
