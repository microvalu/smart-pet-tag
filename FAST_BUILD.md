# Fast Build Guide

## Quick Solutions for Slow Builds

### 1. **Use Profile Mode (Recommended)**
Profile mode is faster than debug and still allows hot reload:
```bash
flutter run --profile
```

### 2. **Use Release Mode for Testing**
Release mode is the fastest (but no hot reload):
```bash
flutter run --release
```

### 3. **Clean and Rebuild**
If builds are consistently slow, clean everything:
```bash
# Run the fast build script
./scripts/fast_build.sh

# Or manually:
flutter clean
cd ios && rm -rf Pods Podfile.lock && pod install && cd ..
flutter pub get
```

### 4. **Use Physical Device Instead of Simulator**
Physical devices are often faster than simulators for installation.

### 5. **Optimize Xcode Build Settings**
The Podfile has been optimized with:
- Parallel builds enabled
- Swift compilation optimizations
- Reduced build time settings

### 6. **Use Incremental Builds**
After the first build, subsequent builds are faster. Avoid `flutter clean` unless necessary.

### 7. **Check Available Space**
Ensure you have at least 10GB free disk space. Low space slows builds.

### 8. **Close Other Apps**
Xcode and Flutter builds are resource-intensive. Close other heavy apps.

## Build Time Expectations

- **First build**: 3-5 minutes (compiles all native code)
- **Subsequent builds**: 30-60 seconds (incremental)
- **Hot reload**: < 1 second (after initial build)

## Troubleshooting

If builds are still very slow:

1. **Check Flutter doctor:**
   ```bash
   flutter doctor -v
   ```

2. **Update dependencies:**
   ```bash
   flutter pub upgrade
   cd ios && pod update && cd ..
   ```

3. **Check Xcode version:**
   Ensure you're using a recent Xcode version (14+ recommended)

4. **Restart Xcode:**
   Sometimes Xcode caches cause issues

5. **Use Flutter's build cache:**
   ```bash
   flutter build ios --debug --no-codesign
   ```

## Performance Tips

- **During development**: Use `--profile` mode for best balance
- **For testing**: Use `--release` mode for fastest performance
- **For debugging**: Use `--debug` mode (slowest but best debugging)
