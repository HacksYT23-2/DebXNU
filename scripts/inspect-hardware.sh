#!/usr/bin/env bash
set -euo pipefail
echo "=== Debxnu hardware inventory (read-only) ==="
uname -a
if command -v lscpu >/dev/null; then lscpu; fi
if command -v lspci >/dev/null; then echo; lspci -nn; fi
if command -v lsblk >/dev/null; then echo; lsblk -o NAME,SIZE,MODEL,TYPE,FSTYPE,MOUNTPOINTS; fi
if command -v dmidecode >/dev/null; then
  echo
  echo "DMI system summary (may require sudo):"
  sudo dmidecode -t system -t bios 2>/dev/null || true
fi
echo
echo "No disks are modified by this script."
