#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST="$ROOT/third_party/xnu"
URL="${XNU_REPO:-https://github.com/apple-oss-distributions/xnu}"
REVISION="${XNU_REVISION:-f6217f891ac0bb64f3d375211650a4c1ff8ca1ea}"
[[ "$REVISION" =~ ^[0-9a-fA-F]{40}$ ]] || {
  echo "XNU_REVISION must be a full 40-character Git commit ID." >&2
  exit 2
}
mkdir -p "$ROOT/third_party"
if [[ -d "$DEST/.git" ]]; then
  echo "XNU checkout exists: $DEST"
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
echo "Fetched XNU revision $(git -C "$DEST" rev-parse HEAD) into $DEST"
echo "Review APPLE_LICENSE and README before modifying or redistributing it."
