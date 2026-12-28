#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export IPHONEOS_DEPLOYMENT_TARGET=17.0
build=$(mktemp -d)
export CARGO_TARGET_DIR="$build"
cargo build --manifest-path Vendor/TinyASR/Cargo.toml --release --offline --features c-api --lib \
  --target aarch64-apple-ios --target aarch64-apple-ios-sim --target x86_64-apple-ios
mkdir "$build/headers" "$build/simulator"
cp Vendor/TinyASR/include/*.h "$build/headers/"
echo 'module TinyASR { header "tinyasr.h" export * }' > "$build/headers/module.modulemap"
xcrun lipo -create "$build"/{aarch64-apple-ios-sim,x86_64-apple-ios}/release/libtinyasr.a \
  -output "$build/simulator/libtinyasr.a"
xcodebuild -create-xcframework \
  -library "$build/aarch64-apple-ios/release/libtinyasr.a" -headers "$build/headers" \
  -library "$build/simulator/libtinyasr.a" -headers "$build/headers" \
  -output "$build/TinyASR.xcframework"
ditto "$build/TinyASR.xcframework" Vendor/TinyASR.xcframework

