#!/bin/zsh
# Construit build/MacTendly-<version>.dmg, prêt à joindre à une version GitHub, avec son empreinte SHA-256.
set -e
cd "$(dirname "$0")/.."
scripts/build_app.sh
codesign --verify --deep --strict build/MacTendly.app
VERSION=$(cat VERSION)
DMG="build/MacTendly-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto build/MacTendly.app "$STAGE/MacTendly.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -ov -volname MacTendly -srcfolder "$STAGE" -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
(cd build && shasum -a 256 "MacTendly-$VERSION.dmg" | tee "MacTendly-$VERSION.dmg.sha256")
