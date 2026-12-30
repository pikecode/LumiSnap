#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LumiSnap"
DEFAULT_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
APP_VERSION="${APP_VERSION:-$DEFAULT_VERSION}"
BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo "1")"
BUNDLE_ID="com.pikecode.LumiSnap"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"

UNIVERSAL=false
CREATE_DMG=false
INSTALL_APP=false
NOTARIZE=false

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=true ;;
    --dmg)       CREATE_DMG=true ;;
    --install)   INSTALL_APP=true ;;
    --notarize)  NOTARIZE=true; CREATE_DMG=true ;;
    -h|--help)
      echo "Usage: $0 [--universal] [--dmg] [--install] [--notarize]"
      echo "  --universal  Build Universal Binary (Apple Silicon arm64 + Intel x86_64)"
      echo "  --dmg        Create a local .dmg disk image in dist/"
      echo "  --install    Install LumiSnap.app to /Applications/"
      echo "  --notarize   Sign and notarize a DMG with Developer ID and NOTARY_PROFILE"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

if [[ "$NOTARIZE" == true && -z "${NOTARY_PROFILE:-}" ]]; then
  echo "Error: Set NOTARY_PROFILE to a notarytool keychain profile for --notarize." >&2
  exit 1
fi

SIGN_IDENTITY="${CODESIGN_IDENTITY:-}"
AUTO_SELECTED_IDENTITY=false
if [[ -z "$SIGN_IDENTITY" ]]; then
  AUTO_SELECTED_IDENTITY=true
  IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  if [[ "$CREATE_DMG" == "true" ]]; then
    SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | awk -F'"' '/Developer ID Application/ {print $2; exit}' || true)"
  else
    for pattern in "Developer ID Application" "LumiSnap Local Dev" "Apple Development"; do
      SIGN_IDENTITY="$(printf '%s\n' "$IDENTITIES" | awk -F'"' -v pat="$pattern" '$0 ~ pat {print $2; exit}' || true)"
      [[ -n "$SIGN_IDENTITY" ]] && break
    done
  fi
fi

if [[ "$NOTARIZE" == true && ( -z "$SIGN_IDENTITY" || "$SIGN_IDENTITY" == "-" ) ]]; then
  echo "Error: --notarize requires a valid Developer ID Application signing identity." >&2
  exit 1
fi

cd "$ROOT_DIR"
mkdir -p "$DIST_DIR"

if [[ "$UNIVERSAL" == "true" ]]; then
  echo "==> Building $APP_NAME Universal Binary (arm64 + x86_64)..."
  swift build -c release --product "$APP_NAME" --arch arm64 --arch x86_64
  BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"
  ARCH_SUFFIX="universal"
else
  echo "==> Building $APP_NAME (native release)..."
  swift build -c release --product "$APP_NAME"
  BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
  ARCH_SUFFIX="$(uname -m)"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# Generate .icns icon
ICONSET_DIR="$DIST_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

# Write Info.plist
cat > "$CONTENTS/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION%%-*}</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAccessibilityUsageDescription</key>
    <string>LumiSnap 需要辅助功能权限以移动、调整窗口大小及实现拖拽贴边吸附分屏。</string>
</dict>
</plist>
EOF

if [[ "$NOTARIZE" == true ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
  details="$(codesign -dv --verbose=4 "$APP_BUNDLE" 2>&1)"
  if [[ "$details" != *"Authority=Developer ID Application:"* ]]; then
    echo "Error: Distribution requires a Developer ID Application certificate." >&2
    exit 1
  fi
elif [[ -n "$SIGN_IDENTITY" && "$SIGN_IDENTITY" != "-" ]]; then
  echo "==> Code signing with identity: $SIGN_IDENTITY"
  codesign --force --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
  if [[ "$AUTO_SELECTED_IDENTITY" == true ]]; then
    ASSESS_OUT="$(spctl --assess --type execute --verbose=4 "$APP_BUNDLE" 2>&1 || true)"
    if [[ "$ASSESS_OUT" == *"CSSMERR_TP_CERT_REVOKED"* || "$ASSESS_OUT" == *"CSSMERR_TP_CERT_EXPIRED"* ]]; then
      echo "==> Auto-selected certificate expired or revoked. Using local ad-hoc signing."
      codesign --force --sign - "$APP_BUNDLE"
    fi
  fi
else
  echo "==> Local ad-hoc signature. Rebuilding may require granting Accessibility access again."
  codesign --force --sign - "$APP_BUNDLE"
fi

codesign --verify --all-architectures --deep --strict "$APP_BUNDLE"
echo "==> Designated requirement:"
codesign -dr - "$APP_BUNDLE" 2>&1 || true
echo "==> Binary architectures:"
lipo -info "$MACOS_DIR/$APP_NAME"

if [[ "$CREATE_DMG" == "true" ]]; then
  DMG_STAGE="$DIST_DIR/dmg_stage"
  DMG_PATH="$DIST_DIR/${APP_NAME}-${APP_VERSION}-${ARCH_SUFFIX}.dmg"
  echo "==> Creating DMG image: $DMG_PATH..."
  rm -rf "$DMG_STAGE"
  rm -f "$DMG_PATH" "${DMG_PATH}.sha256"
  mkdir -p "$DMG_STAGE"
  cp -R "$APP_BUNDLE" "$DMG_STAGE/"
  ln -s /Applications "$DMG_STAGE/Applications"

  cat > "$DMG_STAGE/安装说明.txt" <<'TXT'
LumiSnap 安装说明
=================

1. 将 LumiSnap.app 拖入右侧的 Applications（应用程序）文件夹。
2. 首次打开前请核对来源和 SHA-256 校验值。若提示已损坏，请停止安装，重新下载或从源码构建。
3. 打开后点击顶部菜单栏的分屏图标，或直接拖拽窗口贴边 / 使用 ⌃⌥← → ↑ ↓ 快捷键快速分屏！
4. 首次使用时，请在「系统设置 → 隐私与安全性 → 辅助功能」中勾选 LumiSnap。
TXT

  for attempt in 1 2 3; do
    if hdiutil create \
      -volname "$APP_NAME $APP_VERSION" \
      -srcfolder "$DMG_STAGE" \
      -ov -format UDZO \
      "$DMG_PATH"; then
      break
    fi
    echo "hdiutil attempt $attempt failed, retrying in 3s..."
    sleep 3
    if [[ "$attempt" == "3" ]]; then
      echo "Error: hdiutil failed after 3 attempts" >&2
      exit 1
    fi
  done
  rm -rf "$DMG_STAGE"
  if [[ "$NOTARIZE" == true ]]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG_PATH"
    codesign --verify --strict "$DMG_PATH"
    notary_args=(--keychain-profile "$NOTARY_PROFILE")
    if [[ -n "${NOTARY_KEYCHAIN:-}" ]]; then
      notary_args+=(--keychain "$NOTARY_KEYCHAIN")
    fi
    echo "==> Submitting signed DMG to Apple for notarization..."
    response="$(xcrun notarytool submit "$DMG_PATH" "${notary_args[@]}" --wait --timeout 30m --output-format plist)"
    if [[ "$(printf '%s' "$response" | plutil -extract status raw -)" != Accepted ]]; then
      printf '%s\n' "$response" >&2
      exit 1
    fi
    xcrun stapler staple "$DMG_PATH"
    xcrun stapler validate "$DMG_PATH"
    spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"
  fi
  # Stapling changes the DMG. Only hash the final file.
  shasum -a 256 "$DMG_PATH" | awk '{print $1 "  " "'"$(basename "$DMG_PATH")"'"}' > "${DMG_PATH}.sha256"
  (cd "$DIST_DIR" && shasum -a 256 -c "$(basename "$DMG_PATH").sha256")
  echo "==> DMG ready: $DMG_PATH"
  echo "==> SHA256 ready: ${DMG_PATH}.sha256"
fi

if [[ "$INSTALL_APP" == "true" ]]; then
  echo "==> Installing to /Applications/$APP_NAME.app..."
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  echo "==> Installed to /Applications/$APP_NAME.app"
fi

echo "==> All done!"
