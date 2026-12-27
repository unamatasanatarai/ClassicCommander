#!/usr/bin/env bash

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_dir="$(cd "${script_dir}/.." && pwd)"
cd "$project_dir"

source "${script_dir}/config.sh"

cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/$(printf '%s' "$APP_NAME" | tr '[:upper:]' '[:lower:]')"
mkdir -p "$cache_dir"

sdk_file="${cache_dir}/sdk_path.tmp"
xcrun --show-sdk-path >"$sdk_file" 2>/dev/null
if [[ ! -s "$sdk_file" ]]; then
    rm -f "$sdk_file"
    printf '%s\n' "Error: Failed to locate macOS SDK via xcrun" >&2
    exit 1
fi
IFS= read -r sdk_path <"$sdk_file"
rm -f "$sdk_file"

test_dir="$(mktemp -d "${TMPDIR:-/tmp}/RunSwiftTests.XXXXXX")"
test_bin="${test_dir}/RunSwiftTests"
trap 'rm -rf "$test_dir"' EXIT INT TERM

# Collect app sources excluding entry points with @main (e.g. Main.swift)
sources=()
while IFS= read -r file; do
    if ! grep -q "@main" "$file" 2>/dev/null; then
        sources+=("$file")
    fi
done < <(find Sources/App -type f -name "*.swift" | sort)

# Collect test sources: every Swift file in Tests/AppTests (new test files are picked up automatically)
tests=()
while IFS= read -r file; do
    tests+=("$file")
done < <(find Tests/AppTests -type f -name "*.swift" | sort)

if [[ ${#tests[@]} -eq 0 ]]; then
    printf '%s\n' "Error: No test files found under Tests" >&2
    exit 1
fi

obj_dir="${cache_dir}/test-obj"
mkdir -p "$obj_dir"
file_map="${obj_dir}/output-file-map.json"
{
    printf '{\n  "": {"swift-dependencies": "%s/master.swiftdeps"}' "$obj_dir"
    for f in "${sources[@]}" "${tests[@]}"; do
        key="${f//\//_}"
        printf ',\n  "%s": {"object": "%s/%s.o", "swiftdeps": "%s/%s.swiftdeps"}' "$f" "$obj_dir" "$key" "$obj_dir" "$key"
    done
    printf '\n}\n'
} >"$file_map"

printf '%s\n' "Compiling unit test suite..."
swiftc -sdk "$sdk_path" \
    -Onone \
    -incremental \
    -output-file-map "$file_map" \
    -module-name RunSwiftTests \
    -num-threads "$(sysctl -n hw.ncpu)" \
    "${sources[@]}" \
    "${tests[@]}" \
    -o "$test_bin"

test_status=0
"$test_bin" || test_status=$?
rm -f "$test_bin"

if [[ "$test_status" -ne 0 ]]; then
    printf '%s\n' "Error: Swift unit tests failed with status ${test_status}" >&2
    exit "$test_status"
fi
