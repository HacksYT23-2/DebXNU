#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/third_party/libdispatch"
URL="${LIBDISPATCH_REPO:-https://github.com/apple-oss-distributions/libdispatch}"
REVISION="${LIBDISPATCH_REVISION:-7184643a77f4f7d5ea7c6efa1ecff03b73164ee7}"

[[ "$REVISION" =~ ^[0-9a-fA-F]{40}$ ]] || {
	echo "LIBDISPATCH_REVISION must be a full 40-character Git commit ID." >&2
	exit 2
}

mkdir -p "$ROOT/third_party"
if [[ -d "$DEST/.git" ]]; then
	echo "libdispatch checkout exists: $DEST"
	git -C "$DEST" remote set-url origin "$URL"
	git -C "$DEST" fetch --depth=1 origin "$REVISION"
	git -C "$DEST" checkout --detach FETCH_HEAD
elif [[ -e "$DEST" ]]; then
	echo "Refusing to use existing non-Git path: $DEST" >&2
	exit 2
else
	git init "$DEST"
	git -C "$DEST" remote add origin "$URL"
	git -C "$DEST" fetch --depth=1 origin "$REVISION"
	git -C "$DEST" checkout --detach FETCH_HEAD
fi

[[ -f "$DEST/libdispatch.xcodeproj/project.pbxproj" ]] || {
	echo "Fetched libdispatch checkout has no Xcode project." >&2
	exit 2
}
echo "Fetched Apple's libdispatch at $(git -C "$DEST" rev-parse HEAD)."
