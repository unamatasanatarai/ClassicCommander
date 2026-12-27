#!/usr/bin/env bash

# Application Configuration
# These variables configure your application name, bundle ID, and build options.
# Run `make setup` to set the app name and bundle ID, or modify this file directly.

export APP_NAME="${APP_NAME:-ClassicCommander}"
export BUNDLE_ID="${BUNDLE_ID:-com.Classic.Commander}"
export APP_MODE="${APP_MODE:-dock}"
export MIN_MACOS_VERSION="${MIN_MACOS_VERSION:-12.0}"
export ARCHS="${ARCHS:-host}"                         # Target architectures for dev ('host' compiles only current arch; or 'arm64 x86_64')
export RELEASE_ARCHS="${RELEASE_ARCHS:-arm64 x86_64}" # Target architectures for release & DMG packaging
export SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"      # Code signing identity ('-' for ad-hoc, or 'Developer ID Application: ...')
export COPYRIGHT="${COPYRIGHT:-Copyright © $(date +%Y). All rights reserved.}"
export LS_UI_ELEMENT="${LS_UI_ELEMENT:-false}"

project_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# The VERSION file is the single source of truth for the app version.
# Environment overrides are intentionally ignored.
version_file="${project_root}/VERSION"
VERSION=""
if [[ -f "$version_file" ]]; then
    VERSION="$(<"$version_file")"
    VERSION="${VERSION//[[:space:]]/}"
fi
export VERSION="${VERSION:-0.0.0}"

# The build number is the number of commits in HEAD's history: the same on every machine
# (CI needs the full history: fetch-depth 0) and never committed. 0 outside a Git checkout.
BUILD_NUMBER="$(git -C "$project_root" rev-list --count HEAD 2>/dev/null || true)"
export BUILD_NUMBER="${BUILD_NUMBER:-0}"
