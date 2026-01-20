#!/bin/bash

# Basic cleanup script for Flutter project
# Removes build artifacts and generated files that can be regenerated

set -e

echo "🧹 Starting cleanup..."

# Change to project directory if script is run from parent
if [ -d "smart-pet-tag" ]; then
  cd smart-pet-tag
fi

# Remove build directory
if [ -d "build" ]; then
  echo "  Removing build/ directory..."
  rm -rf build/
fi

# Remove .dart_tool directory
if [ -d ".dart_tool" ]; then
  echo "  Removing .dart_tool/ directory..."
  rm -rf .dart_tool/
fi

# Run Flutter clean
echo "  Running flutter clean..."
if command -v flutter &> /dev/null; then
  FLUTTER_CMD="flutter"
elif [ -f "$HOME/flutter/bin/flutter" ]; then
  FLUTTER_CMD="$HOME/flutter/bin/flutter"
elif [ -f "/Applications/flutter/bin/flutter" ]; then
  FLUTTER_CMD="/Applications/flutter/bin/flutter"
fi

if [ -n "$FLUTTER_CMD" ]; then
  $FLUTTER_CMD clean
else
  echo "  ⚠️  Flutter not found, skipping flutter clean"
fi

# Remove IDE files (will be regenerated)
echo "  Removing IDE files..."
find . -name "*.iml" -type f -not -path "./.git/*" -delete 2>/dev/null || true

echo "✅ Cleanup complete!"
