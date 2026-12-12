#!/usr/bin/env bash
set -euo pipefail
echo "=== Debxnu host check ==="
uname -a
printf 'Architecture: '; uname -m
case "$(uname -m)" in
  x86_64|amd64) echo "Host CPU architecture is x86_64-compatible." ;;
  *) echo "WARNING: host is not x86_64; target remains x86_64." ;;
esac
case "$(uname -s)" in
  Darwin)
    echo "Build host: macOS"
    command -v xcodebuild >/dev/null && xcodebuild -version || echo "Xcode not found"
    command -v xcrun >/dev/null && xcrun --sdk macosx --show-sdk-path || true
    ;;
  Linux)
    echo "Build host: Linux"
    echo "Debian can host source management and project tooling."
    echo "The XNU build script requires macOS SDK/tooling and will stop on Linux."
    ;;
  *) echo "Unsupported/untested host OS: $(uname -s)" ;;
esac
echo
echo "Disk space:"
df -h .
echo
echo "WARNING: this project is not yet bootable. Do not write images to a physical disk."
