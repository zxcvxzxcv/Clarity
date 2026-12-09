#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="Clarity"
APP_BUNDLE="$PROJECT_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ENGINE_DEST="$RESOURCES_DIR/engine"
ENGINE_CACHE="$PROJECT_DIR/engine"
RELEASE_URL="https://github.com/xinntao/Real-ESRGAN/releases/download/v0.2.5.0/realesrgan-ncnn-vulkan-20220424-macos.zip"

# Preserve engine from existing bundle if local cache doesn't exist yet
if [[ ! -x "$ENGINE_CACHE/realesrgan-ncnn-vulkan" || ! -d "$ENGINE_CACHE/models" ]]; then
    if [[ -x "$ENGINE_DEST/realesrgan-ncnn-vulkan" && -d "$ENGINE_DEST/models" ]]; then
        mkdir -p "$ENGINE_CACHE"
        cp "$ENGINE_DEST/realesrgan-ncnn-vulkan" "$ENGINE_CACHE/realesrgan-ncnn-vulkan"
        cp -R "$ENGINE_DEST/models" "$ENGINE_CACHE/models"
    elif [[ -x "$PROJECT_DIR/../사진업스케일러/bin/realesrgan-ncnn-vulkan" && -d "$PROJECT_DIR/../사진업스케일러/bin/models" ]]; then
        mkdir -p "$ENGINE_CACHE"
        cp "$PROJECT_DIR/../사진업스케일러/bin/realesrgan-ncnn-vulkan" "$ENGINE_CACHE/realesrgan-ncnn-vulkan"
        cp -R "$PROJECT_DIR/../사진업스케일러/bin/models" "$ENGINE_CACHE/models"
    fi
fi

# Auto-download if still missing
if [[ ! -x "$ENGINE_CACHE/realesrgan-ncnn-vulkan" || ! -d "$ENGINE_CACHE/models" ]]; then
    echo "📥 Downloading Real-ESRGAN AI engine..."
    mkdir -p "$ENGINE_CACHE"
    curl -fL -o "$ENGINE_CACHE/realesrgan.zip" "$RELEASE_URL"
    unzip -oq "$ENGINE_CACHE/realesrgan.zip" -d "$ENGINE_CACHE"
    rm -f "$ENGINE_CACHE/realesrgan.zip" "$ENGINE_CACHE/input.jpg" "$ENGINE_CACHE/input2.jpg" "$ENGINE_CACHE/onepiece_demo.mp4" "$ENGINE_CACHE/README_macos.md"
    chmod +x "$ENGINE_CACHE/realesrgan-ncnn-vulkan"
fi

echo "🔨 Building ${APP_NAME} (release)..."
swift build --disable-sandbox -c release --product "${APP_NAME}" --package-path "$PROJECT_DIR"

BIN_DIR="$(swift build --disable-sandbox -c release --show-bin-path --package-path "$PROJECT_DIR")"
BIN_PATH="$BIN_DIR/${APP_NAME}"

echo "🎨 Generating AppIcon.icns..."
ICNS_PATH="$PROJECT_DIR/.build/AppIcon.icns"
rm -f "$ICNS_PATH"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICNS_PATH"

echo "📦 Creating ${APP_NAME}.app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ENGINE_DEST"

cp "$BIN_PATH" "$MACOS_DIR/${APP_NAME}"
chmod +x "$MACOS_DIR/${APP_NAME}"
cp "$ICNS_PATH" "$RESOURCES_DIR/AppIcon.icns"

echo "🧠 Bundling Real-ESRGAN AI engine..."
cp "$ENGINE_CACHE/realesrgan-ncnn-vulkan" "$ENGINE_DEST/realesrgan-ncnn-vulkan"
chmod +x "$ENGINE_DEST/realesrgan-ncnn-vulkan"
cp -R "$ENGINE_CACHE/models" "$ENGINE_DEST/models"

cat > "$CONTENTS_DIR/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ko</string>
    <key>CFBundleDisplayName</key>
    <string>Clarity</string>
    <key>CFBundleExecutable</key>
    <string>Clarity</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.clarity.upscaler.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Clarity</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Image</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.jpeg</string>
                <string>public.png</string>
                <string>org.webmproject.webp</string>
                <string>public.heic</string>
                <string>public.heif</string>
                <string>public.tiff</string>
                <string>com.microsoft.bmp</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

echo "🔏 Signing ${APP_NAME}.app (ad-hoc)..."
xattr -cr "$APP_BUNDLE" 2>/dev/null || true
codesign --force --deep --sign - "$APP_BUNDLE"

APP_SIZE="$(du -sh "$APP_BUNDLE" | awk '{print $1}')"
echo "✅ Built ${APP_NAME}.app (${APP_SIZE}) at: $APP_BUNDLE"
