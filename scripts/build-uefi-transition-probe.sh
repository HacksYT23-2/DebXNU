#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/uefi-transition-probe"

for tool in gcc ld objcopy; do
    command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 2; }
done

EFI_INCLUDE="${EFI_INCLUDE:-/usr/include/efi}"
EFI_ARCH_INCLUDE="${EFI_ARCH_INCLUDE:-/usr/include/efi/x86_64}"
EFI_LDS="${EFI_LDS:-/usr/lib/elf_x86_64_efi.lds}"
EFI_LIBDIR="${EFI_LIBDIR:-/usr/lib}"
EFI_CRT="${EFI_CRT:-/usr/lib/crt0-efi-x86_64.o}"
for path in "$EFI_INCLUDE/efi.h" "$EFI_ARCH_INCLUDE/efibind.h" "$EFI_LDS" "$EFI_CRT" \
    "$EFI_LIBDIR/libefi.a" "$EFI_LIBDIR/libgnuefi.a"; do
    [[ -e "$path" ]] || { echo "GNU-EFI file not found: $path" >&2; exit 2; }
done

mkdir -p "$OUT"
gcc -fpic -fshort-wchar -mno-red-zone -fno-stack-protector \
    -fno-stack-check -fno-builtin -fno-asynchronous-unwind-tables \
    -DEFI_FUNCTION_WRAPPER -I"$EFI_INCLUDE" -I"$EFI_ARCH_INCLUDE" \
    -c "$ROOT/boot/uefi/transition-probe.c" -o "$OUT/transition-probe.o"
gcc -m64 -fno-pic -c "$ROOT/boot/uefi/xnu-transition-probe.S" \
    -o "$OUT/xnu-transition-probe.o"
ld -nostdlib -znocombreloc -T "$EFI_LDS" -shared -Bsymbolic \
    "$EFI_CRT" -L"$EFI_LIBDIR" "$OUT/transition-probe.o" \
    "$OUT/xnu-transition-probe.o" -lefi -lgnuefi -o "$OUT/transition-probe.so"
objcopy -j .text -j .rodata -j .sdata -j .data -j .dynamic -j .dynsym \
    -j .rel -j .rela -j .reloc -O pei-x86-64 --subsystem=10 \
    "$OUT/transition-probe.so" "$OUT/BOOTX64.EFI"

file "$OUT/BOOTX64.EFI"
echo "Built isolated UEFI long-mode exit probe: $OUT/BOOTX64.EFI"
