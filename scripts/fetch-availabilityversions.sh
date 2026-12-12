#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/third_party/AvailabilityVersions"
URL="${AVAILABILITY_VERSIONS_REPO:-https://github.com/apple-oss-distributions/AvailabilityVersions}"
REVISION="${AVAILABILITY_VERSIONS_REVISION:-80d3cf03b6e9a9eebe90be15bea964dfa10c476e}"

[[ "$REVISION" =~ ^[0-9a-fA-F]{40}$ ]] || {
	echo "AVAILABILITY_VERSIONS_REVISION must be a full 40-character Git commit ID." >&2
	exit 2
}

mkdir -p "$ROOT/third_party"
if [[ -d "$DEST/.git" ]]; then
	echo "AvailabilityVersions checkout exists: $DEST"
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

[[ -x "$DEST/availability.pl" && -x "$DEST/availability" && -f "$DEST/availability.dsl" ]] || {
	echo "Fetched AvailabilityVersions checkout is missing its executable helper or DSL." >&2
	exit 2
}
echo "Fetched Apple's AvailabilityVersions at $(git -C "$DEST" rev-parse HEAD)."
