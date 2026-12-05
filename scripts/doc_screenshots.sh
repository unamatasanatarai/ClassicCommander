#!/usr/bin/env bash
# Renders the design-system screenshots (docs/images/design-system/*.png) from the real dialog code,
# offscreen, in light and dark. Nothing is shown, opened or connected.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$(cd "${script_dir}/.." && pwd)"
source "${script_dir}/config.sh"

sdk_path="$(xcrun --show-sdk-path)"
work="$(mktemp -d "${TMPDIR:-/tmp}/DocScreenshots.XXXXXX")"
trap 'rm -rf "$work"' EXIT INT TERM

# App sources without their entry point (@main), plus the renderer.
sources=()
while IFS= read -r file; do
    grep -q "@main" "$file" || sources+=("$file")
done < <(find Sources/App -type f -name "*.swift" | sort)

printf '%s\n' "Compiling screenshot renderer..."
swiftc -sdk "$sdk_path" -Onone -module-name RenderDocScreenshots \
    "${sources[@]}" tools/doc-screenshots/RenderDocScreenshots.swift -o "$work/${APP_NAME}"
"$work/${APP_NAME}" docs/images/design-system   # named after the app: its window titles use the process name
