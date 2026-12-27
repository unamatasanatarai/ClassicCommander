#!/usr/bin/env bash

# grel release hook
# https://github.com/unamatasanatarai/gemini-dev-tools/blob/master/ggrel
#
# ggrel only writes the release notes, bumps VERSION, tags, pushes and creates the GitHub release.
# Tests, the universal DMG build and the upload run in GitHub Actions when the release is published:
# .github/workflows/release.yml. The build number is the commit count (scripts/config.sh), so
# nothing is committed after the version bump.

APP_NAME="ClassicCommander"
TEST_CMD=''
BUILD_CMD=''
RELEASE_ASSETS=()
