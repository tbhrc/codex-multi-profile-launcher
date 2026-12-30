#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHATGPT_APP="${CHATGPT_APP:-/Applications/ChatGPT.app}"
APP_BIN="$CHATGPT_APP/Contents/MacOS/ChatGPT"
APPS_DIR="${APPS_DIR:-$HOME/Applications}"
C1_APP_NAME="${C1_APP_NAME:-Codex C1 Business}"

if [ ! -x "$APP_BIN" ]; then
  echo "Could not find the ChatGPT/Codex desktop app at: $CHATGPT_APP" >&2
  exit 1
fi
for tool in qlmanage sips iconutil; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing required macOS tool: $tool" >&2; exit 1; }
done
[[ "$C1_APP_NAME" != */* ]] || { echo "Use an app name without a path." >&2; exit 1; }
mkdir -p "$APPS_DIR"
APP_DIR="$APPS_DIR/$C1_APP_NAME.app"
# Preserve an existing pin and bundle identifier across reinstalls.
existing="$(/usr/bin/plutil -extract CFBundleIdentifier raw "$APP_DIR/Contents/Info.plist" 2>/dev/null)" || existing=""
C1_BUNDLE_ID="${C1_BUNDLE_ID:-${existing:-com.codex-multi-profile-launcher.c1-business}}"
stage="$(mktemp -d "$APPS_DIR/.c1-install.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
built="$stage/$C1_APP_NAME.app/Contents"
mkdir -p "$built/MacOS" "$built/Resources"
exe="$built/MacOS/Codex C1 Business"
if [[ -n "${C1_DOCK_BINARY:-}" ]]; then
  install -m 755 "$C1_DOCK_BINARY" "$exe"
else
  xcrun swiftc -parse-as-library -O "$ROOT/macos/C1Dock.swift" -o "$exe"
fi
plist="$built/Info.plist"
/usr/bin/plutil -create xml1 "$plist"
set_key() { /usr/bin/plutil -insert "$1" -string "$2" "$plist"; }
set_key CFBundleDisplayName "$C1_APP_NAME"
set_key CFBundleName "$C1_APP_NAME"
set_key CFBundleExecutable "Codex C1 Business"
set_key CFBundleIdentifier "$C1_BUNDLE_ID"
set_key CFBundleIconFile codex
set_key CFBundlePackageType APPL
set_key CFBundleVersion 2
set_key CFBundleShortVersionString 2.0
set_key LSMinimumSystemVersion 12.0
set_key C1LaunchScript "${C1_LAUNCH_SCRIPT:-$ROOT/scripts/launch-codex-business-desktop.sh}"
set_key C1VendorApp "$CHATGPT_APP"
set_key NSAppleEventsUsageDescription "Reopen the verified C1 window when you click the blue C1 icon."
SVG="$stage/codex-c1-icon.svg"
cat > "$SVG" <<SVGEOF
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<rect x="36" y="28" width="952" height="952" rx="220" fill="#1058a6"/>
<text x="196" y="700" font-family="Arial Black, Arial" font-size="560" font-weight="900" fill="#fff">C</text>
<rect x="610" y="560" width="292" height="292" rx="92" fill="#f8fbff"/>
<text x="670" y="795" font-family="Arial Black, Arial" font-size="260" font-weight="900" fill="#0a3c78">1</text>
</svg>
SVGEOF
qlmanage -t -s 1024 -o "$stage" "$SVG" >/dev/null 2>&1
PNG="$SVG.png"; ICONSET="$built/Resources/codex.iconset"; mkdir -p "$ICONSET"
sips -z 16 16 "$PNG" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$PNG" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$PNG" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$PNG" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$PNG" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$PNG" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$PNG" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$PNG" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$PNG" --out "$ICONSET/icon_512x512.png" >/dev/null
cp "$PNG" "$ICONSET/icon_512x512@2x.png"
iconutil -c icns "$ICONSET" -o "$built/Resources/codex.icns"
rm -rf "$ICONSET"
/usr/bin/codesign --force --sign - "$stage/$C1_APP_NAME.app"
/usr/bin/codesign --verify --strict "$stage/$C1_APP_NAME.app"
if [[ -e "$APP_DIR" ]]; then
  [[ -d "$APP_DIR/Contents" && ! -L "$APP_DIR" && "$existing" == "$C1_BUNDLE_ID" ]] ||
    { echo "Refusing to replace an unrelated app." >&2; exit 1; }
  if ! grep -qF '/scripts/launch-codex-business-desktop.sh' "$APP_DIR/Contents/MacOS/launcher" 2>/dev/null &&
     ! /usr/bin/plutil -extract C1LaunchScript raw "$APP_DIR/Contents/Info.plist" 2>/dev/null | grep -qF '/scripts/launch-codex-business-desktop.sh'; then
    echo "Unknown launcher format." >&2; exit 1
  fi
  mv "$APP_DIR/Contents" "$stage/previous"
  if ! mv "$built" "$APP_DIR/Contents"; then
    mv "$stage/previous" "$APP_DIR/Contents"; exit 1
  fi
else
  mv "$stage/$C1_APP_NAME.app" "$APP_DIR"
fi
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DIR" >/dev/null 2>&1 || true
echo "Installed C1 launcher: $APP_DIR"
echo "C2 is the normal/default ChatGPT/Codex app using ~/.codex and ~/Library/Application Support/Codex."
