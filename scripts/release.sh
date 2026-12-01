#!/bin/bash
# Builds a universal, ad-hoc signed PencilsDown.app and zips it for a GitHub release.
# Ad-hoc (not your Apple Development cert) so the public binary carries no personal identity.
# It is not notarised: users approve it once via System Settings → Privacy & Security → Open Anyway.
#
# Usage: scripts/release.sh          → build.noindex/release/PencilsDown-<version>.zip
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(awk -F'"' '/MARKETING_VERSION/ {print $2}' project.yml)
out=build.noindex/release
app="$out/PencilsDown.app"
zip="$out/PencilsDown-$version.zip"

xcodegen generate --quiet
xcodebuild -scheme PencilsDown -configuration Release -derivedDataPath build.noindex/release-build \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= -quiet build

rm -rf "$out" && mkdir -p "$out"
cp -R build.noindex/release-build/Build/Products/Release/PencilsDown.app "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$zip"  # ditto keeps the signature and bundle metadata intact

echo "version: $version"
echo "archs:   $(lipo -archs "$app/Contents/MacOS/PencilsDown")"
echo "zip:     $zip ($(du -h "$zip" | cut -f1))"
echo "sha256:  $(shasum -a 256 "$zip" | cut -d' ' -f1)"
