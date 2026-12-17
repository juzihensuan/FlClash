#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
TARGET="aarch64-apple-ios"
DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-15.0}"
IOS_BUILD_NAME="${IOS_BUILD_NAME:-0.0.1}"
IOS_BUILD_NUMBER="${IOS_BUILD_NUMBER:-1}"
CONCORD_BUNDLE_ID="${CONCORD_BUNDLE_ID:-com.follow.clash.Concord}"

XCODE_DEV_DIR="$(xcode-select -p)"
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
LIBCLANG_DIR="${LIBCLANG_PATH:-${XCODE_DEV_DIR}/Toolchains/XcodeDefault.xctoolchain/usr/lib}"

export IPHONEOS_DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET}"
export LIBCLANG_PATH="${LIBCLANG_DIR}"
export BINDGEN_EXTRA_CLANG_ARGS_aarch64_apple_ios="-isysroot ${SDK_PATH} --target=arm64-apple-ios${DEPLOYMENT_TARGET}"
export CC_aarch64_apple_ios="$(xcrun --sdk iphoneos --find clang)"
export AR_aarch64_apple_ios="$(xcrun --sdk iphoneos --find ar)"
export CFLAGS_aarch64_apple_ios="-isysroot ${SDK_PATH} -miphoneos-version-min=${DEPLOYMENT_TARGET}"

echo "Building Concord (${TARGET}) with SDK ${SDK_PATH}..."
cargo build \
  --manifest-path "${ROOT_DIR}/concord/Cargo.toml" \
  --release \
  -p concord-android \
  --target "${TARGET}"

DYLIB="${ROOT_DIR}/concord/target/${TARGET}/release/libconcord.dylib"
if [[ ! -f "${DYLIB}" ]]; then
  echo "Expected Concord dylib not found at ${DYLIB}" >&2
  exit 1
fi

FRAMEWORK_DIR="${ROOT_DIR}/ios/Frameworks/Concord.framework"
rm -rf "${FRAMEWORK_DIR}"
mkdir -p "${FRAMEWORK_DIR}"

cp "${DYLIB}" "${FRAMEWORK_DIR}/Concord"
install_name_tool -id "@rpath/Concord.framework/Concord" "${FRAMEWORK_DIR}/Concord"

cat > "${FRAMEWORK_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>Concord</string>
  <key>CFBundleIdentifier</key>
  <string>${CONCORD_BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Concord</string>
  <key>CFBundlePackageType</key>
  <string>FMWK</string>
  <key>CFBundleShortVersionString</key>
  <string>${IOS_BUILD_NAME}</string>
  <key>CFBundleVersion</key>
  <string>${IOS_BUILD_NUMBER}</string>
  <key>MinimumOSVersion</key>
  <string>${DEPLOYMENT_TARGET}</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>iPhoneOS</string>
  </array>
</dict>
</plist>
EOF

echo "Assembled ${FRAMEWORK_DIR}"
