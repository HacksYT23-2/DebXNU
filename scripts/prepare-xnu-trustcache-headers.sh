#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
XNU_DIR="$ROOT/third_party/xnu"
REVISION="${XNU_TRUSTCACHE_HEADERS_REVISION:-aca3beaa3dfbd42498b42c5e5ce20a938e6554e5}"
DEST="$XNU_DIR/EXTERNAL_HEADERS/TrustCache"
FILES=(API.h RawTypes.h Return.h Types.h TypesConfig.h)

[[ "$REVISION" =~ ^[0-9a-fA-F]{40}$ ]] || {
	echo "XNU_TRUSTCACHE_HEADERS_REVISION must be a full 40-character Git commit ID." >&2
	exit 2
}
[[ -d "$XNU_DIR/.git" ]] || { echo "Run scripts/fetch-xnu.sh first." >&2; exit 2; }

complete=1
for file in "${FILES[@]}"; do
	if [[ ! -s "$DEST/$file" ]]; then
		complete=0
		break
	fi
done
if [[ "$complete" == 1 ]] && git -C "$XNU_DIR" cat-file -e "$REVISION^{commit}" 2>/dev/null; then
	for file in "${FILES[@]}"; do
		if ! git -C "$XNU_DIR" show "$REVISION:EXTERNAL_HEADERS/TrustCache/$file" | cmp -s - "$DEST/$file"; then
			echo "Existing TrustCache header differs from pinned source: $DEST/$file" >&2
			exit 2
		fi
	done
	echo "Pinned XNU TrustCache headers are present in $DEST."
	exit 0
fi

echo "Fetching Apple's TrustCache headers from XNU revision $REVISION"
git -C "$XNU_DIR" fetch --depth=1 origin "$REVISION"
mkdir -p "$DEST"
for file in "${FILES[@]}"; do
	source="EXTERNAL_HEADERS/TrustCache/$file"
	target="$DEST/$file"
	if [[ -e "$target" ]]; then
		if ! git -C "$XNU_DIR" show "$REVISION:$source" | cmp -s - "$target"; then
			echo "Refusing to overwrite a different local header: $target" >&2
			exit 2
		fi
		continue
	fi
	git -C "$XNU_DIR" show "$REVISION:$source" > "$target"
done

for file in "${FILES[@]}"; do
	[[ -s "$DEST/$file" ]] || { echo "TrustCache header is missing: $DEST/$file" >&2; exit 1; }
done
echo "Restored the five public TrustCache headers required by this XNU source."
