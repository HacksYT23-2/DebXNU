#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECTS="${XNU_KEXT_PROJECT_MANIFEST:-$ROOT/config/xnu-kext-xcode-projects.tsv}"
SOURCE_ROOT="${XNU_KEXT_SRC_DIR:-$ROOT/build/third_party/apple-oss-kexts}"
OUT="${XNU_KEXT_INVENTORY_DIR:-$ROOT/build/xnu-kext-inventory}"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "Xcode project inventory requires macOS." >&2
    exit 2
}
command -v xcodebuild >/dev/null 2>&1 || {
    echo "xcodebuild not found. Install Xcode or Command Line Tools." >&2
    exit 2
}
[[ -f "$PROJECTS" ]] || { echo "Project manifest not found: $PROJECTS" >&2; exit 2; }

bash "$ROOT/scripts/fetch-xnu-kext-sources.sh"
mkdir -p "$OUT"
: > "$OUT/PROJECTS.txt"

while IFS=$'\t' read -r repo project_path role || [[ -n "${repo:-}" ]]; do
    [[ -z "${repo:-}" || "$repo" == #* ]] && continue
    if [[ ! "$repo" =~ ^[A-Za-z0-9._-]+$ ||
          ! "$project_path" =~ ^[A-Za-z0-9._-]+\.xcodeproj$ ]]; then
        echo "Invalid Xcode project manifest row: $repo $project_path" >&2
        exit 2
    fi

    project="$SOURCE_ROOT/$repo/$project_path"
    [[ -d "$project" ]] || {
        echo "Expected Xcode project is missing: $project" >&2
        exit 1
    }

    log="$OUT/$repo-xcodebuild-list.txt"
    echo "Inspecting $repo ($role)"
    xcodebuild -list -project "$project" > "$log" 2>&1
    grep -q "Targets:" "$log" || {
        echo "xcodebuild did not report targets for $repo; see $log" >&2
        cat "$log" >&2
        exit 1
    }

    {
        printf '%s\n' "Project: $repo" "Path: $project_path" "Role: $role" \
            "Targets file: $(basename "$log")"
        awk '/Targets:/ {show=1; next} /Build Configurations:/ {show=0} show {print "  " $0}' "$log"
        echo
    } >> "$OUT/PROJECTS.txt"
done < "$PROJECTS"

[[ -s "$OUT/PROJECTS.txt" ]] || { echo "No Xcode projects inventoried." >&2; exit 1; }
echo "Xcode project inventory saved: $OUT/PROJECTS.txt"
