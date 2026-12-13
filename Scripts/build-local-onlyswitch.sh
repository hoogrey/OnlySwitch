#!/bin/zsh

set -euo pipefail

repo=${0:A:h:h}
derived_data=${DERIVED_DATA:-$repo/build/DerivedData}
output=
ad_hoc=()
for arg in "$@"; do
    case "$arg" in
        --ad-hoc) ad_hoc=(--ad-hoc) ;;
        --help|-h) print "Usage: $0 [--ad-hoc] [output.app]"; exit 0 ;;
        -*) print -u2 "Unknown option: $arg"; exit 64 ;;
        *) if [[ -n "$output" ]]; then print -u2 "Only one output is allowed"; exit 64; fi
           output=$arg ;;
    esac
done
output=${output:-$repo/build/local/Only Switch Local.app}

if [[ -e "$output" || -L "$output" ]]; then
    print -u2 "Output already exists: $output"
    exit 1
fi

xcodebuild \
    -project "$repo/OnlySwitch.xcodeproj" \
    -scheme OnlySwitch \
    -configuration Release \
    -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$derived_data" \
    -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO \
    ONLY_ACTIVE_ARCH=NO \
    build

exec python3 "$repo/Scripts/package-local-onlyswitch.py" \
    --source "$derived_data/Build/Products/Release/OnlySwitch.app" \
    --output "$output" "${ad_hoc[@]}"
