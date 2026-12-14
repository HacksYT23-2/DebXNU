#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MANIFEST="${XNU_KEXT_BUILD_MANIFEST:-$ROOT/config/xnu-kext-build-targets.tsv}"
SOURCE_ROOT="${XNU_KEXT_SRC_DIR:-$ROOT/build/third_party/apple-oss-kexts}"
OUT="${XNU_KEXT_BUILD_DIR:-$ROOT/build/xnu-kext-build}"

[[ "$(uname -s)" == "Darwin" ]] || {
    echo "XNU kext source builds require macOS and Xcode." >&2
    exit 2
}
command -v xcodebuild >/dev/null 2>&1 || {
    echo "xcodebuild not found." >&2
    exit 2
}
command -v xcrun >/dev/null 2>&1 || {
    echo "xcrun not found." >&2
    exit 2
}
command -v sysctl >/dev/null 2>&1 || {
    echo "sysctl not found." >&2
    exit 2
}

SDKROOT="${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}"
JOBS="${BUILD_JOBS:-$(sysctl -n hw.ncpu)}"
LOG_DIR="$OUT/logs"
PRODUCTS_DIR="$OUT/products"
STATUS="$OUT/BUILD_STATUS.tsv"

[[ -d "$SDKROOT" ]] || { echo "SDKROOT does not exist: $SDKROOT" >&2; exit 2; }
[[ -f "$MANIFEST" ]] || { echo "Kext build manifest not found: $MANIFEST" >&2; exit 2; }
[[ -d "$SOURCE_ROOT" ]] || {
    echo "Apple OSS source root not found. Run scripts/fetch-xnu-kext-sources.sh first." >&2
    exit 2
}

mkdir -p "$LOG_DIR" "$PRODUCTS_DIR" "$OUT/obj" "$OUT/install"
: > "$STATUS"
failed=0
count=0

while IFS=$'\t' read -r repo target configuration || [[ -n "${repo:-}" ]]; do
    [[ -z "${repo:-}" || "$repo" == \#* ]] && continue
    repo_re='^[A-Za-z0-9._-]+
        echo "Invalid kext target manifest row: $repo / $target / $configuration" >&2
        exit 2
    fi

    project="$SOURCE_ROOT/$repo/$repo.xcodeproj"
    if [[ ! -d "$project" ]]; then
        echo "Missing Xcode project: $project" | tee -a "$STATUS" >&2
        failed=1
        continue
    fi

    safe_target="${target//[^A-Za-z0-9._-]/_}"
    log="$LOG_DIR/$repo-$safe_target.log"
    objroot="$OUT/obj/$repo"
    symroot="$PRODUCTS_DIR/$repo"
    dstroot="$OUT/install/$repo"
    mkdir -p "$objroot" "$symroot" "$dstroot"

    echo "Building $repo target '$target' ($configuration, x86_64)"
    if xcodebuild \
        -project "$project" \
        -target "$target" \
        -configuration "$configuration" \
        -sdk macosx \
        -jobs "$JOBS" \
        ARCHS=x86_64 \
        ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO \
        CODE_SIGNING_REQUIRED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO \
        SDKROOT="$SDKROOT" \
        OBJROOT="$objroot" \
        SYMROOT="$symroot" \
        DSTROOT="$dstroot" \
        build >"$log" 2>&1; then
        printf 'PASS\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "PASS: $repo / $target"
    else
        printf 'FAIL\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "FAIL: $repo / $target (see $log)" >&2
        tail -n 60 "$log" >&2 || true
        failed=1
    fi
    count=$((count + 1))
done < "$MANIFEST"

(( count > 0 )) || { echo "No kext build targets found." >&2; exit 2; }

{
    echo "DebXNU XNU 11417 source-build product inventory"
    echo "Kernel source pin: a1e26a70f38d1d7daa7b49b258e2f8538ad81650"
    echo "No binaries from a different macOS/XNU release are included."
    echo
    find "$PRODUCTS_DIR" -type d \( -name '*.kext' -o -name '*.framework' \) -print | sort
} > "$OUT/PRODUCT_INVENTORY.txt"

echo
echo "Build status: $STATUS"
echo "Product inventory: $OUT/PRODUCT_INVENTORY.txt"
echo "Built targets attempted: $count"
if [[ "$failed" -ne 0 ]]; then
    echo "One or more source targets failed. Partial products and logs are preserved." >&2
    exit 1
fi
echo "All listed XNU 11417 source targets built successfully."

    target_re='^[A-Za-z0-9._ -]+
        echo "Invalid kext target manifest row: $repo / $target / $configuration" >&2
        exit 2
    fi

    project="$SOURCE_ROOT/$repo/$repo.xcodeproj"
    if [[ ! -d "$project" ]]; then
        echo "Missing Xcode project: $project" | tee -a "$STATUS" >&2
        failed=1
        continue
    fi

    safe_target="${target//[^A-Za-z0-9._-]/_}"
    log="$LOG_DIR/$repo-$safe_target.log"
    objroot="$OUT/obj/$repo"
    symroot="$PRODUCTS_DIR/$repo"
    dstroot="$OUT/install/$repo"
    mkdir -p "$objroot" "$symroot" "$dstroot"

    echo "Building $repo target '$target' ($configuration, x86_64)"
    if xcodebuild \
        -project "$project" \
        -target "$target" \
        -configuration "$configuration" \
        -sdk macosx \
        -jobs "$JOBS" \
        ARCHS=x86_64 \
        ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO \
        CODE_SIGNING_REQUIRED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO \
        SDKROOT="$SDKROOT" \
        OBJROOT="$objroot" \
        SYMROOT="$symroot" \
        DSTROOT="$dstroot" \
        build >"$log" 2>&1; then
        printf 'PASS\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "PASS: $repo / $target"
    else
        printf 'FAIL\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "FAIL: $repo / $target (see $log)" >&2
        tail -n 60 "$log" >&2 || true
        failed=1
    fi
    count=$((count + 1))
done < "$MANIFEST"

(( count > 0 )) || { echo "No kext build targets found." >&2; exit 2; }

{
    echo "DebXNU XNU 11417 source-build product inventory"
    echo "Kernel source pin: a1e26a70f38d1d7daa7b49b258e2f8538ad81650"
    echo "No binaries from a different macOS/XNU release are included."
    echo
    find "$PRODUCTS_DIR" -type d \( -name '*.kext' -o -name '*.framework' \) -print | sort
} > "$OUT/PRODUCT_INVENTORY.txt"

echo
echo "Build status: $STATUS"
echo "Product inventory: $OUT/PRODUCT_INVENTORY.txt"
echo "Built targets attempted: $count"
if [[ "$failed" -ne 0 ]]; then
    echo "One or more source targets failed. Partial products and logs are preserved." >&2
    exit 1
fi
echo "All listed XNU 11417 source targets built successfully."

    configuration_re='^[A-Za-z0-9._-]+
        echo "Invalid kext target manifest row: $repo / $target / $configuration" >&2
        exit 2
    fi

    project="$SOURCE_ROOT/$repo/$repo.xcodeproj"
    if [[ ! -d "$project" ]]; then
        echo "Missing Xcode project: $project" | tee -a "$STATUS" >&2
        failed=1
        continue
    fi

    safe_target="${target//[^A-Za-z0-9._-]/_}"
    log="$LOG_DIR/$repo-$safe_target.log"
    objroot="$OUT/obj/$repo"
    symroot="$PRODUCTS_DIR/$repo"
    dstroot="$OUT/install/$repo"
    mkdir -p "$objroot" "$symroot" "$dstroot"

    echo "Building $repo target '$target' ($configuration, x86_64)"
    if xcodebuild \
        -project "$project" \
        -target "$target" \
        -configuration "$configuration" \
        -sdk macosx \
        -jobs "$JOBS" \
        ARCHS=x86_64 \
        ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO \
        CODE_SIGNING_REQUIRED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO \
        SDKROOT="$SDKROOT" \
        OBJROOT="$objroot" \
        SYMROOT="$symroot" \
        DSTROOT="$dstroot" \
        build >"$log" 2>&1; then
        printf 'PASS\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "PASS: $repo / $target"
    else
        printf 'FAIL\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "FAIL: $repo / $target (see $log)" >&2
        tail -n 60 "$log" >&2 || true
        failed=1
    fi
    count=$((count + 1))
done < "$MANIFEST"

(( count > 0 )) || { echo "No kext build targets found." >&2; exit 2; }

{
    echo "DebXNU XNU 11417 source-build product inventory"
    echo "Kernel source pin: a1e26a70f38d1d7daa7b49b258e2f8538ad81650"
    echo "No binaries from a different macOS/XNU release are included."
    echo
    find "$PRODUCTS_DIR" -type d \( -name '*.kext' -o -name '*.framework' \) -print | sort
} > "$OUT/PRODUCT_INVENTORY.txt"

echo
echo "Build status: $STATUS"
echo "Product inventory: $OUT/PRODUCT_INVENTORY.txt"
echo "Built targets attempted: $count"
if [[ "$failed" -ne 0 ]]; then
    echo "One or more source targets failed. Partial products and logs are preserved." >&2
    exit 1
fi
echo "All listed XNU 11417 source targets built successfully."

    if [[ ! "$repo" =~ $repo_re ||
          ! "$target" =~ $target_re ||
          ! "$configuration" =~ $configuration_re ]]; then
        echo "Invalid kext target manifest row: $repo / $target / $configuration" >&2
        exit 2
    fi

    project="$SOURCE_ROOT/$repo/$repo.xcodeproj"
    if [[ ! -d "$project" ]]; then
        echo "Missing Xcode project: $project" | tee -a "$STATUS" >&2
        failed=1
        continue
    fi

    safe_target="${target//[^A-Za-z0-9._-]/_}"
    log="$LOG_DIR/$repo-$safe_target.log"
    objroot="$OUT/obj/$repo"
    symroot="$PRODUCTS_DIR/$repo"
    dstroot="$OUT/install/$repo"
    mkdir -p "$objroot" "$symroot" "$dstroot"

    echo "Building $repo target '$target' ($configuration, x86_64)"
    if xcodebuild \
        -project "$project" \
        -target "$target" \
        -configuration "$configuration" \
        -sdk macosx \
        -jobs "$JOBS" \
        ARCHS=x86_64 \
        ONLY_ACTIVE_ARCH=NO \
        CODE_SIGNING_ALLOWED=NO \
        CODE_SIGNING_REQUIRED=NO \
        COMPILER_INDEX_STORE_ENABLE=NO \
        SDKROOT="$SDKROOT" \
        OBJROOT="$objroot" \
        SYMROOT="$symroot" \
        DSTROOT="$dstroot" \
        build >"$log" 2>&1; then
        printf 'PASS\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "PASS: $repo / $target"
    else
        printf 'FAIL\t%s\t%s\t%s\t%s\n' "$repo" "$target" "$configuration" "$log" >> "$STATUS"
        echo "FAIL: $repo / $target (see $log)" >&2
        tail -n 60 "$log" >&2 || true
        failed=1
    fi
    count=$((count + 1))
done < "$MANIFEST"

(( count > 0 )) || { echo "No kext build targets found." >&2; exit 2; }

{
    echo "DebXNU XNU 11417 source-build product inventory"
    echo "Kernel source pin: a1e26a70f38d1d7daa7b49b258e2f8538ad81650"
    echo "No binaries from a different macOS/XNU release are included."
    echo
    find "$PRODUCTS_DIR" -type d \( -name '*.kext' -o -name '*.framework' \) -print | sort
} > "$OUT/PRODUCT_INVENTORY.txt"

echo
echo "Build status: $STATUS"
echo "Product inventory: $OUT/PRODUCT_INVENTORY.txt"
echo "Built targets attempted: $count"
if [[ "$failed" -ne 0 ]]; then
    echo "One or more source targets failed. Partial products and logs are preserved." >&2
    exit 1
fi
echo "All listed XNU 11417 source targets built successfully."
