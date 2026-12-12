#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$ROOT/build/uefi"
XNU_DIR="${XNU_DIR:-$ROOT/third_party/xnu}"

for tool in gcc ld objcopy; do
	command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 2; }
done
[[ -f "$XNU_DIR/pexpert/pexpert/i386/boot.h" ]] || {
	echo "Pinned XNU boot ABI header not found; run make fetch-xnu first." >&2
	exit 2
}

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
	-fno-stack-check -fno-builtin -DEFI_FUNCTION_WRAPPER \
	-I"$EFI_INCLUDE" -I"$EFI_ARCH_INCLUDE" -I"$XNU_DIR/pexpert" \
	-c "$ROOT/boot/uefi/main.c" -o "$OUT/main.o"
ld -nostdlib -znocombreloc -T "$EFI_LDS" -shared -Bsymbolic \
	"$EFI_CRT" -L"$EFI_LIBDIR" "$OUT/main.o" -lefi -lgnuefi \
	-o "$OUT/loader.so"
objcopy -j .text -j .rodata -j .sdata -j .data -j .dynamic -j .dynsym \
	-j .rel -j .rela -j .reloc -O pei-x86-64 --subsystem=10 \
	"$OUT/loader.so" "$OUT/BOOTX64.EFI"

file "$OUT/BOOTX64.EFI"
echo "Built UEFI diagnostic application: $OUT/BOOTX64.EFI"
