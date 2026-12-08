#!/bin/bash
# 빌드해서 ~/Applications/Veil.app (베일) 으로 설치합니다.
# 사용법: ./build.sh        (빌드만)
#         ./build.sh test   (자체 테스트)
#         ./build.sh --run  (빌드 후 실행)
#         ./build.sh release (배포용 zip: dist/Veil-<버전>.zip, Apple Silicon + Intel)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME=Veil
# 식별자는 예전 이름(ScreenTranslator) 그대로 둬요. 바꾸면 화면 녹화 권한을 다시 줘야 해요.
BUNDLE_ID=local.ScreenTranslator
APP="$HOME/Applications/$APP_NAME.app"
# iCloud 폴더에 빌드 산출물이 동기화되지 않도록 캐시 폴더에서 빌드
BUILD_DIR="$HOME/Library/Caches/$APP_NAME-build"
# 27 SDK의 SwiftUI는 Xcode 전용 매크로가 필요해서 26 SDK를 써요. 없으면 기본 SDK로 시도해요.
SDK="$(xcode-select -p)/SDKs/MacOSX26.sdk"
if [[ ! -d "$SDK" ]]; then
    SDK="$(xcrun --sdk macosx --show-sdk-path)"
    echo "⚠️  MacOSX26.sdk가 없어서 기본 SDK로 빌드해요: $SDK"
fi
# 빠른 번역 모델(Translation preferredStrategy)이 macOS 26.4 API라서 최소 버전이 26.4예요.
MIN_OS=26.4
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)

mkdir -p "$BUILD_DIR"
# iCloud가 빌드 도중 소스 파일을 건드리면 swiftc가 실패해서, 복사본으로 빌드해요.
rm -rf "$BUILD_DIR/src"
cp -R Sources/ScreenTranslator "$BUILD_DIR/src"
# 등대 SDK (Tools/update-lighthouse.sh 로 복사한 것). 앱과 같은 모듈로 컴파일해요.
cp Vendor/LighthouseSDK/*.swift "$BUILD_DIR/src/"

# ./build.sh test : 자체 테스트만 실행 (앱은 건드리지 않아요)
if [[ "${1:-}" == "test" ]]; then
    mkdir -p "$BUILD_DIR/tests" && cp Tests/main.swift "$BUILD_DIR/tests/main.swift"
    SOURCES=()
    for f in "$BUILD_DIR"/src/*.swift; do
        [[ "$(basename "$f")" == "App.swift" ]] || SOURCES+=("$f")   # @main 진입점 제외
    done
    xcrun swiftc -O \
        -sdk "$SDK" \
        -target "$(uname -m)-apple-macos$MIN_OS" \
        -swift-version 6 \
        -module-name "${APP_NAME}Tests" \
        "${SOURCES[@]}" "$BUILD_DIR/tests/main.swift" \
        -o "$BUILD_DIR/selftest"
    exec "$BUILD_DIR/selftest"
fi

if [[ "${1:-}" == "release" ]]; then ARCHS=(arm64 x86_64); else ARCHS=("$(uname -m)"); fi
BINARIES=()
for ARCH in "${ARCHS[@]}"; do
    xcrun swiftc -O \
        -sdk "$SDK" \
        -target "$ARCH-apple-macos$MIN_OS" \
        -swift-version 6 \
        -parse-as-library \
        -module-name "$APP_NAME" \
        "$BUILD_DIR"/src/*.swift \
        -o "$BUILD_DIR/$APP_NAME-$ARCH"
    BINARIES+=("$BUILD_DIR/$APP_NAME-$ARCH")
done
lipo -create "${BINARIES[@]}" -output "$BUILD_DIR/$APP_NAME"

# 배포용: 설치된 앱은 건드리지 않고, 임시 폴더에서 ad-hoc 서명한 뒤 zip으로 묶어요.
if [[ "${1:-}" == "release" ]]; then
    STAGE="$(mktemp -d)"
    trap 'rm -rf "$STAGE"' EXIT
    R="$STAGE/$APP_NAME.app"
    mkdir -p "$R/Contents/MacOS" "$R/Contents/Resources"
    cp "$BUILD_DIR/$APP_NAME" "$R/Contents/MacOS/"
    cp Resources/Info.plist "$R/Contents/Info.plist"
    cp Resources/AppIcon.icns "$R/Contents/Resources/AppIcon.icns"
    xattr -cr "$R"
    codesign --force --sign - --identifier "$BUNDLE_ID" "$R"
    codesign --verify --strict "$R"
    mkdir -p dist
    ZIP="dist/$APP_NAME-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$R" "$ZIP"
    echo "📦 $ZIP ($(lipo -archs "$R/Contents/MacOS/$APP_NAME"))"
    shasum -a 256 "$ZIP"
    exit 0
fi

pkill -x "$APP_NAME" 2>/dev/null || true
pkill -x ScreenTranslator 2>/dev/null || true          # 예전 이름으로 설치된 앱
rm -rf "$HOME/Applications/ScreenTranslator.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD_DIR/$APP_NAME" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# 서명 순서: 애플 개발자 인증서 → 이 맥 전용 개인 인증서 → 임시(ad-hoc)
# 같은 인증서로 계속 서명해야 다시 빌드해도 화면 녹화 권한이 유지돼요.
# 개인 인증서는 처음 한 번 만들어 둔 것: "ScreenTranslator Local Signing" (로그인 키체인)
LOCAL_CERT="ScreenTranslator Local Signing"
IDENTITY=$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')
LABEL="$IDENTITY"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY=$(security find-identity -p codesigning | awk -v name="\"$LOCAL_CERT\"" '$0 ~ name {print $2; exit}')
    LABEL="$LOCAL_CERT"
fi
codesign --force --sign "${IDENTITY:--}" --identifier "$BUNDLE_ID" "$APP"
echo "✅ 설치 완료: $APP (서명: ${LABEL:-ad-hoc})"

if [[ "${1:-}" == "--run" ]]; then
    open "$APP"
fi
