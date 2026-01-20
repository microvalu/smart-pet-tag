#!/bin/bash

# Aggressive cleanup script for Flutter project
# Removes all build artifacts, dependencies, and generated files
# Use this when you want a completely fresh start

set -e

echo "🧹 Starting aggressive cleanup..."

# Change to project directory if script is run from parent
if [ -d "smart-pet-tag" ]; then
  cd smart-pet-tag
fi

# Run basic cleanup first
if [ -f "scripts/clean.sh" ]; then
  echo "  Running basic cleanup..."
  bash scripts/clean.sh
fi

# Remove iOS Pods
if [ -d "ios/Pods" ]; then
  echo "  Removing ios/Pods/ directory..."
  rm -rf ios/Pods/
fi

if [ -f "ios/Podfile.lock" ]; then
  echo "  Removing ios/Podfile.lock..."
  rm -f ios/Podfile.lock
fi

# Remove Android Gradle cache
if [ -d "android/.gradle" ]; then
  echo "  Removing android/.gradle/ directory..."
  rm -rf android/.gradle/
fi

# Remove Android build directories
if [ -d "android/app/build" ]; then
  echo "  Removing android/app/build/ directory..."
  rm -rf android/app/build/
fi

# Remove macOS Pods
if [ -d "macos/Pods" ]; then
  echo "  Removing macos/Pods/ directory..."
  rm -rf macos/Pods/
fi

if [ -f "macos/Podfile.lock" ]; then
  echo "  Removing macos/Podfile.lock..."
  rm -f macos/Podfile.lock
fi

# Remove coverage reports
if [ -d "coverage" ]; then
  echo "  Removing coverage/ directory..."
  rm -rf coverage/
fi

find . -name "*.lcov" -type f -not -path "./.git/*" -delete 2>/dev/null || true

echo "✅ Aggressive cleanup complete!"
echo ""
echo "📦 To restore dependencies:"
echo "   flutter pub get"
echo "   cd ios && pod install && cd .."
echo "   cd macos && pod install && cd .."
