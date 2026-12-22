#!/bin/bash
# Makes an .ipa for SideStore, iloader and similar tools, which sign it again for your account.
# Never contacts Apple and needs no certificate.
#
#   scripts/make-ipa.sh [--log] [output.ipa]      default: ../dist/LocalFlow.ipa
#
# --log keeps the keyboard's diagnostic log (timings and memory, never what you said).
set -euo pipefail
cd "$(dirname "$0")/.."

conditions='$(inherited)'
if [[ "${1:-}" == "--log" ]]; then conditions='$(inherited) DEBUG'; shift; fi
out="${1:-../dist/LocalFlow.ipa}"
mkdir -p "$(dirname "$out")"
out="$(cd "$(dirname "$out")" && pwd)/$(basename "$out")"

work="$(mktemp -d)"
trap 'rm -rf "${work:?}"' EXIT
derived="${DERIVED_DATA:-$work/derived}"

xcodebuild build -quiet -project LocalFlow.xcodeproj -scheme HEXMobile -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$derived" \
  CODE_SIGNING_ALLOWED=NO "SWIFT_ACTIVE_COMPILATION_CONDITIONS=$conditions"

mkdir "$work/Payload"
cp -R "$derived/Build/Products/Release-iphoneos/LocalFlow.app" "$work/Payload/"
app="$work/Payload/LocalFlow.app"

# SideStore gives a copy only the App Group its binaries already ask for, so each one carries its
# entitlements in a signature that names no one. The real signature replaces it.
sign() { # <bundle> [entitlements template]
  local group args=()
  if [[ -n "${2:-}" ]]; then
    group="$(plutil -extract LocalFlowAppGroup raw "$1/Info.plist")"
    cp "$2" "$work/entitlements.plist"
    plutil -replace 'com\.apple\.security\.application-groups' -json "[\"$group\"]" "$work/entitlements.plist"
    args=(--entitlements "$work/entitlements.plist")
  fi
  codesign --force --sign - --timestamp=none ${args[@]+"${args[@]}"} "$1"
}
sign "$app/PlugIns/HEXWidgets.appex"
sign "$app/PlugIns/HEXKeyboard.appex" HEXKeyboard/HEXKeyboard.entitlements
sign "$app" HEXMobile/HEXMobile.entitlements
codesign --verify --deep --strict "$app"

rm -f "$work/LocalFlow.ipa"
(cd "$work" && zip -qryX LocalFlow.ipa Payload)
mv -f "$work/LocalFlow.ipa" "$out"
echo "$out"
