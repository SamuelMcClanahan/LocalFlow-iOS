#!/bin/bash
# Makes the .ipa for other people from the last commit: dist/LocalFlow.ipa, without the log.
# Builds in a neutral folder, because compilers write source paths, and so your user name, into apps.
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD"
work=/private/tmp/localflow-ios-release
private=(-e "$HOME")
for email in "$(git config --global user.email || true)" "$(git log -1 --format=%ae)"; do
  if [ -n "$email" ]; then private+=(-e "$email"); fi
done
rm -rf "$work"
git clone -q --depth 1 "file://$root" "$work"
(cd "$work/ios" && xcodegen generate --quiet)
DERIVED_DATA="$work/derived" "$work/ios/scripts/make-ipa.sh" "$work/LocalFlow.ipa"
mkdir "$work/check"
(cd "$work/check" && unzip -q ../LocalFlow.ipa)
if grep -rqF "${private[@]}" "$work/check"; then
  echo "The app contains your home folder's path or an email address of yours:" >&2
  grep -rlF "${private[@]}" "$work/check" >&2
  exit 1
fi
mkdir -p dist
mv -f "$work/LocalFlow.ipa" dist/LocalFlow.ipa
rm -rf "$work"
shasum -a 256 dist/LocalFlow.ipa
