#!/usr/bin/env bash
set -euo pipefail
umask 022

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT/build"
PACKAGE_DIR="$BUILD_DIR/packages"
ROOTFS_DIR="$BUILD_DIR/rootfs"
PACKAGE_NAME="debxnu-base-files"
PACKAGE_VERSION="0.0.1"
PACKAGE_ARCH="all"
OUTPUT_DEB="$PACKAGE_DIR/${PACKAGE_NAME}_${PACKAGE_VERSION}_${PACKAGE_ARCH}.deb"

command -v dpkg-deb >/dev/null || {
	echo "Missing required tool: dpkg-deb (install the Debian dpkg package)." >&2
	exit 2
}
command -v mountpoint >/dev/null || {
	echo "Missing required tool: mountpoint (install util-linux)." >&2
	exit 2
}

mkdir -p "$BUILD_DIR"
WORK_DIR="$(mktemp -d "$BUILD_DIR/.rootfs-build.XXXXXX")"
trap 'rm -rf -- "$WORK_DIR"' EXIT

PACKAGE_ROOT="$WORK_DIR/$PACKAGE_NAME"
mkdir -p "$PACKAGE_ROOT/DEBIAN"
cp -a "$ROOT/userspace/base-files/." "$PACKAGE_ROOT/"
install -m 0644 "$ROOT/userspace/packages/${PACKAGE_NAME}.control" \
	"$PACKAGE_ROOT/DEBIAN/control"

while IFS= read -r path || [[ -n "$path" ]]; do
	[[ -z "$path" || "$path" == \#* ]] && continue
	[[ "$path" == /* && "$path" != *..* ]] || {
		echo "Invalid root filesystem directory in userspace/base-files.dirs: $path" >&2
		exit 2
	}
	install -d -m 0755 "$PACKAGE_ROOT$path"
done < "$ROOT/userspace/base-files.dirs"

find "$PACKAGE_ROOT" -path "$PACKAGE_ROOT/DEBIAN" -prune -o \
	-type d -exec chmod 0755 {} +
find "$PACKAGE_ROOT" -path "$PACKAGE_ROOT/DEBIAN" -prune -o \
	-type f -exec chmod 0644 {} +
chmod 0700 "$PACKAGE_ROOT/root"
chmod 1777 "$PACKAGE_ROOT/tmp" "$PACKAGE_ROOT/var/tmp"
chmod 0755 "$PACKAGE_ROOT"

PACKAGE_TMP="$WORK_DIR/${PACKAGE_NAME}_${PACKAGE_VERSION}_${PACKAGE_ARCH}.deb"
dpkg-deb --build --root-owner-group "$PACKAGE_ROOT" "$PACKAGE_TMP"

ROOTFS_TMP="$WORK_DIR/rootfs"
dpkg-deb --extract "$PACKAGE_TMP" "$ROOTFS_TMP"
chmod 0700 "$ROOTFS_TMP/root"
chmod 1777 "$ROOTFS_TMP/tmp" "$ROOTFS_TMP/var/tmp"

if [[ -L "$PACKAGE_DIR" || -L "$OUTPUT_DEB" ]]; then
	echo "Refusing symlink at generated package output path." >&2
	exit 2
fi
if mountpoint -q "$PACKAGE_DIR"; then
	echo "Refusing to write package into a mounted output directory: $PACKAGE_DIR" >&2
	exit 2
fi
install -d "$PACKAGE_DIR"
install -m 0644 "$PACKAGE_TMP" "$OUTPUT_DEB"

if [[ -L "$ROOTFS_DIR" ]]; then
	echo "Refusing to replace symlink at generated output path: $ROOTFS_DIR" >&2
	exit 2
fi
if [[ -e "$ROOTFS_DIR" ]]; then
	if mountpoint -q "$ROOTFS_DIR"; then
		echo "Refusing to replace mounted rootfs output: $ROOTFS_DIR" >&2
		exit 2
	fi
	while IFS= read -r -d '' directory; do
		if mountpoint -q "$directory"; then
			echo "Refusing to replace rootfs containing a mounted directory: $directory" >&2
			exit 2
		fi
	done < <(find "$ROOTFS_DIR" -type d -print0)
fi
BACKUP_DIR=""
if [[ -e "$ROOTFS_DIR" ]]; then
	BACKUP_DIR="$(mktemp -d "$BUILD_DIR/.rootfs-backup.XXXXXX")"
	if ! mv -- "$ROOTFS_DIR" "$BACKUP_DIR/rootfs"; then
		rmdir -- "$BACKUP_DIR"
		echo "Could not preserve the previous rootfs output; refusing to replace it." >&2
		exit 1
	fi
fi

if ! mv -- "$ROOTFS_TMP" "$ROOTFS_DIR"; then
	if [[ -n "$BACKUP_DIR" && -d "$BACKUP_DIR/rootfs" && ! -e "$ROOTFS_DIR" ]]; then
		mv -- "$BACKUP_DIR/rootfs" "$ROOTFS_DIR" || {
			echo "ERROR: new rootfs install failed and automatic restore failed; old rootfs is preserved at $BACKUP_DIR/rootfs" >&2
			exit 1
		}
	fi
	echo "Could not install the new rootfs output." >&2
	exit 1
fi

echo "Built Debian-format data package: $OUTPUT_DEB"
echo "Staged root filesystem skeleton: $ROOTFS_DIR"
if [[ -n "$BACKUP_DIR" ]]; then
	echo "Preserved previous rootfs output at: $BACKUP_DIR/rootfs"
fi
echo "This skeleton has no init, libc, shell, or executable userspace."
