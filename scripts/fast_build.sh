#!/bin/bash
# Fast build script for iOS - optimizes build performance

echo "🧹 Cleaning build cache..."
cd "$(dirname "$0")/.."

# Clean Flutter build
flutter clean

# Clean iOS build
cd ios
rm -rf Pods
rm -rf Podfile.lock
rm -rf .symlinks
rm -rf Flutter/Flutter.framework
rm -rf Flutter/Flutter.podspec

echo "📦 Reinstalling pods..."
pod install --repo-update

cd ..

echo "🚀 Building in profile mode (faster than debug)..."
echo "Run: flutter run --profile"
echo ""
echo "Or for even faster hot reload during development:"
echo "Run: flutter run --debug --no-sound-null-safety"
