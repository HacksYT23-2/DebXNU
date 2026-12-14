#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="${XNU_KEXT_MANIFEST:-$ROOT/config/xnu-kext-sources.tsv}"
OUT="${XNU_KEXT_SRC_DIR:-$ROOT/build/third_party/apple-oss-kexts}"
PROVENANCE="$OUT/SOURCE_REVISION.txt"

[[ -f "$MANIFEST" ]] || { echo "Kext source manifest not found: $MANIFEST" >&2; exit 2; }
command -v git >/dev/null 2>&1 || { echo "git is required." >&2; exit 2; }
if command -v sha256sum >/dev/null 2>&1; then
    sha256_file() { sha256sum "$1" | awk '{print $1}'; }
elif command -v shasum >/dev/null 2>&1; then
    sha256_file() { shasum -a 256 "$1" | awk '{print $1}'; }
else
    echo "sha256sum or shasum is required." >&2
    exit 2
fi

mkdir -p "$OUT"
TMP_PROVENANCE="$(mktemp "$OUT/.SOURCE_REVISION.XXXXXX")"
trap 'rm -f "$TMP_PROVENANCE"' EXIT

{
    echo "Debxnu Apple OSS source pins"
    echo "Primary release family: macOS 15.5"
    echo "Includes explicitly documented archival x86 platform source pins."
    echo "XNU release: 11417.121.6"
    echo "Manifest: config/xnu-kext-sources.tsv"
    echo "Fetched at: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo
} > "$TMP_PROVENANCE"

count=0
while IFS=$'\t' read -r project tag expected_commit role || [[ -n "${project:-}" ]]; do
    [[ -z "${project:-}" || "$project" == \#* ]] && continue

    if [[ ! "$project" =~ ^[A-Za-z0-9._-]+$ || ! "$tag" =~ ^[A-Za-z0-9._-]+$ || ! "$expected_commit" =~ ^[0-9a-f]{40}$ ]]; then
        echo "Invalid manifest row for project: ${project:-<empty>}" >&2
        exit 2
    fi

    url="https://github.com/apple-oss-distributions/$project.git"
    src="$OUT/$project"

    if [[ ! -d "$src/.git" ]]; then
        if [[ -e "$src" ]]; then
            echo "Refusing to overwrite non-Git directory: $src" >&2
            exit 2
        fi
        mkdir -p "$src"
        git -C "$src" init -q
        git -C "$src" remote add origin "$url"
    fi

    origin="$(git -C "$src" remote get-url origin)"
    if [[ "$origin" != "$url" ]]; then
        echo "Unexpected origin for $project: $origin" >&2
        exit 2
    fi

    echo "Fetching $project ($tag)"
    git -C "$src" fetch --quiet --force --depth 1 origin \
        "refs/tags/$tag:refs/tags/$tag"

    resolved="$(git -C "$src" rev-parse "$tag^{commit}")"
    if [[ "$resolved" != "$expected_commit" ]]; then
        echo "$project tag mismatch: expected $expected_commit, got $resolved" >&2
        exit 1
    fi

    git -C "$src" checkout --quiet --force --detach "$expected_commit"
    actual="$(git -C "$src" rev-parse HEAD)"
    [[ "$actual" == "$expected_commit" ]] || {
        echo "$project checkout mismatch: expected $expected_commit, got $actual" >&2
        exit 1
    }

    license_path=""
    if [[ -f "$src/APPLE_LICENSE" ]]; then
        license_path="APPLE_LICENSE"
    elif [[ -f "$src/LICENSE" ]]; then
        license_path="LICENSE"
    fi
    if [[ -n "$license_path" ]]; then
        license_hash="$(sha256_file "$src/$license_path")"
    else
        license_hash="no top-level license file found; inspect bundled source notices"
    fi

    {
        printf '%s\n' "Project: $project" "Tag: $tag" \
            "Commit: $expected_commit" "Role: $role" \
            "License file: ${license_path:-<not found>}" \
            "License SHA256: $license_hash" ""
    } >> "$TMP_PROVENANCE"

    count=$((count + 1))
done < "$MANIFEST"

(( count > 0 )) || { echo "No project pins were found in $MANIFEST" >&2; exit 2; }
mv -f "$TMP_PROVENANCE" "$PROVENANCE"
trap - EXIT

echo "Fetched and verified $count Apple OSS source pins."
echo "Source root: $OUT"
echo "Provenance: $PROVENANCE"
echo "These are source checkouts only; no kext binaries were built."
