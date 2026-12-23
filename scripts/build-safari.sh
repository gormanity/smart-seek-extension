#!/usr/bin/env bash
# build-safari.sh — Convert the built web extension to a Safari Web Extension app.
#
# Requires macOS with Xcode (xcrun safari-web-extension-converter).
# Run `make build` first to populate dist/chrome/.
#
# Output: dist/smart-seek-{version}-safari-macos.zip
#
# Safari uses the Chrome-flavored unpacked build as its source (service_worker
# only, no background.scripts). A few additional Safari-specific manifest
# tweaks are applied here.

set -euo pipefail

APP_NAME="Smart Seek for YouTube TV"
BUNDLE_ID="com.gormanity.smart-seek"
SAFARI_DIR="safari-build"
VERSION=$(node -p "require('./package.json').version")
SOURCE_DIR="dist/chrome"
MANIFEST="$SOURCE_DIR/manifest.json"
APP_PATH="$SAFARI_DIR/DerivedData/Build/Products/Release/$APP_NAME.app"
ZIP="dist/smart-seek-${VERSION}-safari-macos.zip"

# Save and restore the manifest so dist/chrome/ stays clean for Chrome packaging.
MANIFEST_BACKUP=$(mktemp)
cp "$MANIFEST" "$MANIFEST_BACKUP"
restore_manifest() { cp "$MANIFEST_BACKUP" "$MANIFEST"; rm -f "$MANIFEST_BACKUP"; }
trap restore_manifest EXIT

echo "→ Patching manifest for Safari…"
node -e "
  const fs = require('fs');
  const m = JSON.parse(fs.readFileSync('$MANIFEST', 'utf8'));
  delete m.background.type;             // unsupported by Safari (service workers are modules by default)
  if (m.options_ui) delete m.options_ui.open_in_tab;  // unsupported by Safari
  delete m.key;
  delete m.externally_connectable;
  delete m.browser_specific_settings;   // Firefox-only key
  fs.writeFileSync('$MANIFEST', JSON.stringify(m, null, 2));
"

echo "→ Converting extension to Xcode project…"
xcrun safari-web-extension-converter "$SOURCE_DIR" \
  --project-location "$SAFARI_DIR" \
  --app-name "$APP_NAME" \
  --bundle-identifier "$BUNDLE_ID" \
  --swift \
  --macos-only \
  --no-open \
  --no-prompt \
  --force

PROJECT="$SAFARI_DIR/$APP_NAME/$APP_NAME.xcodeproj"
# Xcode 27 generates project.xcproj. Earlier converters use project.pbxproj.
# Both may derive the host identifier from the display name.
python3 - "$PROJECT" "$BUNDLE_ID" <<'PYTHON'
import pathlib, re, sys
root, bundle = pathlib.Path(sys.argv[1]), sys.argv[2]
path = root / "project.xcproj"
modern = path.exists()
if not modern:
    path = root / "project.pbxproj"
seen = set()
def patch(match):
    kind = "EXTENSION" if match[1].endswith(".Extension") else "APP"
    seen.add(kind)
    identifier = bundle + (".Extension" if kind == "EXTENSION" else "")
    profile = "$(SAFARI_" + kind + "_PROFILE)"
    if modern:
        return f'"PRODUCT_BUNDLE_IDENTIFIER": "{identifier}",\n        "PROVISIONING_PROFILE_SPECIFIER": "{profile}",'
    return f'PRODUCT_BUNDLE_IDENTIFIER = "{identifier}";\n                PROVISIONING_PROFILE_SPECIFIER = "{profile}";'
pattern = r'"PRODUCT_BUNDLE_IDENTIFIER"\s*:\s*"([^"]+)",' if modern else r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*"?([^";]+)"?;'
text = re.sub(pattern, patch, path.read_text())
if seen != {"APP", "EXTENSION"}:
    raise SystemExit("Unexpected Safari project identifiers")
path.write_text(text)
PYTHON

if [[ "${SAFARI_DISTRIBUTION:-}" == app-store-connect ]]; then
  : "${SAFARI_OUTPUT_DIR:?}" "${SAFARI_BUILD_NUMBER:?}" "${APPLE_TEAM_ID:?}"
  : "${SAFARI_APP_PROFILE:?}" "${SAFARI_EXTENSION_PROFILE:?}"
  plutil -replace ITSAppUsesNonExemptEncryption -bool NO \
    "$SAFARI_DIR/$APP_NAME/$APP_NAME/Info.plist"
  plutil -replace LSApplicationCategoryType -string public.app-category.utilities \
    "$SAFARI_DIR/$APP_NAME/$APP_NAME/Info.plist"
  archive="$SAFARI_OUTPUT_DIR/$APP_NAME.xcarchive"
  xcodebuild archive -project "$PROJECT" -scheme "$APP_NAME" -configuration Release \
    -destination "generic/platform=macOS" -archivePath "$archive" \
    -derivedDataPath "$SAFARI_OUTPUT_DIR/DerivedData" \
    CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
    CODE_SIGN_IDENTITY="Apple Distribution" \
    SAFARI_APP_PROFILE="$SAFARI_APP_PROFILE" SAFARI_EXTENSION_PROFILE="$SAFARI_EXTENSION_PROFILE" \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$SAFARI_BUILD_NUMBER"
  app="$archive/Products/Applications/$APP_NAME.app"
  resources="$app/Contents/PlugIns/$APP_NAME Extension.appex/Contents/Resources"
  while IFS= read -r -d '' file; do
    cmp "$file" "$resources/${file#"$SOURCE_DIR"/}"
  done < <(find "$SOURCE_DIR" -type f ! -name '*.map' -print0)
  exit 0
fi

echo "→ Building (ad-hoc signed)…"
xcodebuild \
  -project "$SAFARI_DIR/$APP_NAME/$APP_NAME.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration Release \
  -derivedDataPath "$SAFARI_DIR/DerivedData" \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=YES \
  DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  build

if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: app not found at $APP_PATH" >&2
  exit 1
fi

echo "→ Packaging…"
ditto -c -k --keepParent "$APP_PATH" "$ZIP"
echo "Created $ZIP"
