#!/bin/zsh
# Construit build/MacTendly.app : binaire universel natif (arm64 + x86_64, sans Rosetta).
# Signature : certificat auto-signé stable « MacTendly Self-Signed » s'il est dans le trousseau
# (les autorisations macOS, dont l'accès complet au disque, survivent aux reconstructions),
# sinon signature ad hoc (autorisations à redonner à chaque build).
set -e
cd "$(dirname "$0")/.."
APP=build/MacTendly.app
BUNDLE_ID=app.mactendly.MacTendly
DISPLAY_NAME=MacTendly
SETUP_PREVIEW=false
if [[ $# -eq 1 && "$1" == "--setup-preview" ]]; then
  APP=build/validation-configuration/MacTendly-Configuration.app
  BUNDLE_ID=app.mactendly.MacTendly.SetupPreview
  DISPLAY_NAME="MacTendly — Configuration"
  SETUP_PREVIEW=true
elif [[ $# -ne 0 ]]; then
  echo "Usage : scripts/build_app.sh [--setup-preview]" >&2
  exit 2
fi
VERSION=$(cat VERSION)
SDKV=$(xcrun --show-sdk-version)
# Déclare le SDK réel : sans ça, macOS traite l'app comme ancienne et désactive Liquid Glass.
FLAGS=(-c release --arch arm64 --arch x86_64 -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$SDKV")
swift build "${FLAGS[@]}"
BIN=$(swift build "${FLAGS[@]}" --show-bin-path)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MacTendly" "$APP/Contents/MacOS/MacTendly"
# Ressources SwiftPM (règles, traductions) : cherchées dans Contents/Resources.
for b in "$BIN"/MacTendly_*.bundle; do cp -R "$b" "$APP/Contents/Resources/"; done
# Illustrations et icône (assets/, voir THIRD_PARTY_NOTICES.md).
cp -R assets/Art "$APP/Contents/Resources/Art"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Traductions de l'app dans le bundle principal, pour que SwiftUI les trouve.
cp -R "$BIN"/MacTendly_MacTendly.bundle/Contents/Resources/*.lproj "$APP/Contents/Resources/" 2>/dev/null \
  || cp -R "$BIN"/MacTendly_MacTendly.bundle/*.lproj "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MacTendly</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>MacTendly</string>
<key>CFBundleDisplayName</key><string>$DISPLAY_NAME</string>
<key>MacTendlySetupPreview</key><$SETUP_PREVIEW/>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleDevelopmentRegion</key><string>fr</string>
<key>NSPhotoLibraryUsageDescription</key><string>MacTendly compare les photos disponibles sur ce Mac pour repérer les images similaires.</string>
<key>NSServices</key><array><dict>
<key>NSMenuItem</key><dict><key>default</key><string>Analyser le dossier avec MacTendly</string></dict>
<key>NSMessage</key><string>scanSelectedFolder</string>
<key>NSPortName</key><string>MacTendly</string>
<key>NSSendFileTypes</key><array><string>public.folder</string></array>
<key>NSRequiredContext</key><dict><key>NSApplicationIdentifier</key><string>com.apple.finder</string></dict>
<key>NSRestricted</key><true/>
</dict></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSHumanReadableCopyright</key><string>GPL-3.0</string>
</dict></plist>
PLIST
IDENTITY="MacTendly Self-Signed"
if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
  # Sans ce droit, macOS refuse l'accès à Photos sans même poser la question.
  codesign --force --options runtime --timestamp=none --entitlements scripts/MacTendly.entitlements --sign "$IDENTITY" "$APP"
else
  echo "Certificat « $IDENTITY » absent : signature ad hoc." >&2
  codesign --force --sign - "$APP"
fi
echo "OK: $APP ($VERSION, $(lipo -archs "$APP/Contents/MacOS/MacTendly"))"
