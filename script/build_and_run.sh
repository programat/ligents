#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="Ligents"
BUNDLE_ID="dev.egor.ligents"
MIN_SYSTEM_VERSION="14.0"
APP_VERSION="0.1.0"
BUILD_VERSION="1"
SWIFT_BIN="${SWIFT:-swift}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
INSTALL_DIR="${LIGENTS_INSTALL_DIR:-$HOME/Applications}"
STAGED_APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_BUNDLE="$INSTALL_DIR/$APP_NAME.app"
STAGED_APP_CONTENTS="$STAGED_APP_BUNDLE/Contents"
STAGED_APP_MACOS="$STAGED_APP_CONTENTS/MacOS"
STAGED_APP_RESOURCES="$STAGED_APP_CONTENTS/Resources"
STAGED_APP_BINARY="$STAGED_APP_MACOS/$APP_NAME"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
INFO_PLIST="$STAGED_APP_CONTENTS/Info.plist"
PKG_INFO="$STAGED_APP_CONTENTS/PkgInfo"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
SIGN_IDENTITY="${LIGENTS_CODE_SIGN_IDENTITY:-}"

swift_build() {
  if [ -n "${SWIFT_BUILD_FLAGS:-}" ]; then
    # Intentionally allow shell splitting so Makefile flags like "-c release" stay as two arguments.
    "$SWIFT_BIN" build $SWIFT_BUILD_FLAGS "$@"
  else
    "$SWIFT_BIN" build "$@"
  fi
}

find_sign_identity() {
  if [ -n "$SIGN_IDENTITY" ]; then
    printf '%s\n' "$SIGN_IDENTITY"
    return
  fi

  security find-identity -v -p codesigning 2>/dev/null \
    | awk -F '"' '/"Developer ID Application|Apple Development|Mac Developer"/ { print $2; exit }'
}

sign_staged_app_bundle() {
  local identity
  identity="$(find_sign_identity || true)"

  if [ -n "$identity" ]; then
    codesign \
      --force \
      --deep \
      --sign "$identity" \
      "$STAGED_APP_BUNDLE" >/dev/null
  else
    echo "warning: no Apple code signing identity found; using an ad-hoc signature for local development" >&2
    codesign \
      --force \
      --deep \
      --sign - \
      --requirements "=designated => identifier \"$BUNDLE_ID\"" \
      "$STAGED_APP_BUNDLE" >/dev/null
  fi
}

stage_app_bundle() {
  local build_bin_dir
  local build_binary

  swift_build >&2
  build_bin_dir="$(swift_build --show-bin-path)"
  build_binary="$build_bin_dir/$APP_NAME"

  rm -rf "$STAGED_APP_BUNDLE"
  mkdir -p "$STAGED_APP_MACOS" "$STAGED_APP_RESOURCES"
  cp "$build_binary" "$STAGED_APP_BINARY"
  chmod +x "$STAGED_APP_BINARY"

  cp -R "$build_bin_dir/${APP_NAME}_${APP_NAME}.bundle" "$STAGED_APP_RESOURCES/"

  cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleDisplayName</key>
  <string>$APP_NAME</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$APP_VERSION</string>
  <key>CFBundleVersion</key>
  <string>$BUILD_VERSION</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key>
      <string>$BUNDLE_ID.auth</string>
      <key>CFBundleURLSchemes</key>
      <array>
        <string>ligents</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

  printf "APPL????" >"$PKG_INFO"

  sign_staged_app_bundle
  codesign --verify --deep --strict "$STAGED_APP_BUNDLE" >/dev/null
}

install_app_bundle() {
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true

  mkdir -p "$INSTALL_DIR"
  rm -rf "$APP_BUNDLE"
  ditto "$STAGED_APP_BUNDLE" "$APP_BUNDLE"
  "$LSREGISTER" -f "$APP_BUNDLE" >/dev/null 2>&1 || true
}

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

stage_app_bundle

case "$MODE" in
  --bundle|bundle)
    printf '%s\n' "$STAGED_APP_BUNDLE"
    ;;
  run)
    install_app_bundle
    open_app
    ;;
  --debug|debug)
    install_app_bundle
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    install_app_bundle
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    install_app_bundle
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    install_app_bundle
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [bundle|run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
