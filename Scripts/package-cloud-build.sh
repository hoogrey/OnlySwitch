#!/bin/bash
# Accept only a successful manual build of the checked-out commit. Never publish.
set -euo pipefail
if [[ $# -ne 3 || ! "$1" =~ ^[0-9]+$ ]]; then
    echo "Usage: $0 RUN_ID NOTES_FILE NEW_OUTPUT_DIRECTORY" >&2
    exit 64
fi
run_id="$1"
notes="$2"
output="$3"
repo=hoogrey/OnlySwitch
root="$(cd "$(dirname "$0")/.." && pwd -P)"
if [[ ! -s "$notes" || -e "$output" || -L "$output" ]]; then
    echo "Supply release notes and an unused output path." >&2
    exit 1
fi
commit="$(git -C "$root" rev-parse HEAD)"
git -C "$root" diff --quiet HEAD -- Scripts .github/workflows/local-build.yml
actual="$(gh api "repos/$repo/actions/runs/$run_id" --jq \
    '[.head_repository.full_name,.head_branch,.path,.event,.conclusion,.head_sha] | join(" ")')"
if [[ "$actual" != "$repo main .github/workflows/local-build.yml workflow_dispatch success $commit" ]]; then
    echo "Expected a successful manual main build of $commit. Found $actual" >&2
    exit 1
fi

temp="$(mktemp -d "${TMPDIR:-/tmp}/onlyswitch-cloud.XXXXXXXX")"
trap 'rm -rf "$temp"' EXIT
gh run download "$run_id" --repo "$repo" --name "onlyswitch-unsigned-$commit" --dir "$temp/input"
(
    cd "$temp/input"
    test "$(cat commit.txt)" = "$commit"
    test "$(shasum -a 256 OnlySwitch.zip)" = "$(cat SHA256SUMS.txt)"
    ditto -x -k OnlySwitch.zip "$temp/unpacked"
)
app="$temp/unpacked/OnlySwitch.app"
case "$(lipo -archs "$app/Contents/MacOS/OnlySwitch")" in
  "arm64 x86_64"|"x86_64 arm64") ;;
  *) echo "Expected a universal macOS app" >&2; exit 1 ;;
esac
test "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")" = jacklandrin.OnlySwitch

# The companion plugin must come from the same reviewed revision and successful run.
gh run download "$run_id" --repo "$repo" --name "onlyswitch-streamdeck-$commit" --dir "$temp/plugin"
plugin=local.onlyswitch.streamdeck.streamDeckPlugin
(
    cd "$temp/plugin"
    test "$(cat commit.txt)" = "$commit"
    test "$(shasum -a 256 "$plugin")" = "$(cat SHA256SUMS.txt)"
)

# Use the official Sparkle 2.10.0 binary target and checksum from its Package.swift.
# Never run signing tools supplied by an Actions artifact.
curl --fail --location --silent --show-error --retry 3 --proto '=https' \
    'https://github.com/sparkle-project/Sparkle/releases/download/2.10.0/Sparkle-for-Swift-Package-Manager.zip' \
    -o "$temp/sparkle.zip"
(
    cd "$temp"
    echo '17e28312b8e18ab7cdbbe09a6fb28cc55a5479ec6c371dbc07cdecd2a14fd959  sparkle.zip' | shasum -a 256 -c -
    ditto -x -k sparkle.zip sparkle
)
signed="$temp/signed/Only Switch Local.app"
python3 "$root/Scripts/package-local-onlyswitch.py" --source "$app" --output "$signed"
python3 "$root/Scripts/prepare-local-release.py" --app "$signed" --notes "$notes" \
    --sparkle-bin "$temp/sparkle/bin" --output "$output"
cp "$temp/plugin/$plugin" "$output/$plugin"
(cd "$output" && shasum -a 256 "$plugin" >> SHA256SUMS.txt)
(cd "$output" && shasum -a 256 -c SHA256SUMS.txt)
