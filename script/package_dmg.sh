#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Ligents"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_SCRIPT="$ROOT_DIR/script/build_and_run.sh"
DIST_DIR="$ROOT_DIR/dist"
DMG_ROOT="$DIST_DIR/dmg-root"
PLIST_BUDDY="/usr/libexec/PlistBuddy"

APP_BUNDLE="$("$BUILD_SCRIPT" bundle)"
INFO_PLIST="$APP_BUNDLE/Contents/Info.plist"
APP_VERSION="$("$PLIST_BUDDY" -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
DMG_PATH="${LIGENTS_DMG_PATH:-$DIST_DIR/$APP_NAME-$APP_VERSION.dmg}"
TMP_DMG_PATH="$DIST_DIR/$APP_NAME-$APP_VERSION.readwrite.dmg"
VOLUME_NAME="${LIGENTS_DMG_VOLUME_NAME:-$APP_NAME $APP_VERSION}"

cleanup() {
  rm -rf "$DMG_ROOT"
  rm -f "$TMP_DMG_PATH"
}

find_developer_id_identity() {
  if [ -n "${LIGENTS_DMG_CODE_SIGN_IDENTITY:-}" ]; then
    printf '%s\n' "$LIGENTS_DMG_CODE_SIGN_IDENTITY"
    return
  fi

  if [[ "${LIGENTS_CODE_SIGN_IDENTITY:-}" == Developer\ ID\ Application:* ]]; then
    printf '%s\n' "$LIGENTS_CODE_SIGN_IDENTITY"
    return
  fi

  security find-identity -v -p codesigning 2>/dev/null \
    | awk -F '"' '/"Developer ID Application/ { print $2; exit }'
}

sign_dmg_if_possible() {
  local identity
  identity="$(find_developer_id_identity || true)"

  if [ -z "$identity" ]; then
    echo "warning: no Developer ID Application identity found; DMG is local-only until signed and notarized" >&2
    return
  fi

  codesign --force --sign "$identity" "$DMG_PATH" >/dev/null
}

trap cleanup EXIT

rm -rf "$DMG_ROOT"
rm -f "$TMP_DMG_PATH" "$DMG_PATH"
mkdir -p "$DMG_ROOT"

ditto "$APP_BUNDLE" "$DMG_ROOT/$APP_NAME.app"
ln -s /Applications "$DMG_ROOT/Applications"

hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$DMG_ROOT" \
  -fs HFS+ \
  -format UDRW \
  "$TMP_DMG_PATH" >/dev/null

hdiutil convert \
  "$TMP_DMG_PATH" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DMG_PATH" >/dev/null

sign_dmg_if_possible
hdiutil verify "$DMG_PATH" >/dev/null

printf '%s\n' "$DMG_PATH"
