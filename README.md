# Pet Tag Tracker

Flutter app for tracking pet activity using BLE-enabled pet tags.

## Quick Start

```bash
flutter pub get
flutter run
```

## 📁 Project Structure

Overview of project directories. Each directory contains its own README with detailed implementation.

```
smart-pet-tag/
├── lib/                    # Application code
│   ├── core/              # Core utilities (see lib/core/README.md)
│   ├── models/            # Data models (see lib/models/README.md)
│   ├── services/          # Business logic (see lib/services/README.md)
│   ├── database/          # Database layer (see lib/database/README.md)
│   ├── screens/           # UI screens (see lib/screens/README.md)
│   └── widgets/           # Reusable widgets (see lib/widgets/README.md)
├── test/                  # Tests (see test/README.md)
├── android/               # Android platform code
├── ios/                   # iOS platform code
└── hardware/              # nRF52840 pet tracker firmware & tools
```

Each major directory has its own README.md explaining purpose, structure, usage, and patterns.

### Firmware (`hardware/firmware/`)

Details: **[hardware/firmware/README_SKETCH.md](hardware/firmware/README_SKETCH.md)** (sketch layout, sync protocol, wiring).

Summary of recent behaviour:

- **One hour-rollover implementation** for all builds: wall time = phone anchor + scaled elapsed; **`WALL_TIME_SPEEDUP`** (default `1`) multiplies how fast tag Unix advances (use `3600` for ~one tag “hour” per real second on the bench). Separate **`TEST_MODE` / `TEST_HOUR_MS`** paths were removed.
- The **Flutter** app sends **7-byte time** after **connect** and after receiving the **sync end marker** so the tag always gets a proper ACK and clock anchor — see `BleService` / sync flow in `lib/services/`.

## 🔄 Data Flow

```
User Action → Screen → Service → Database → Model
```

**Example: Sync Flow**

1. User taps "Sync" in `PetDetailScreen`
2. Navigate to `SyncScreen`
3. Call `BleService.syncActivityData()`
4. Receive `ActivityHour` models
5. Save via `StorageService.saveActivityData()`
6. Store in SQLite database

## 🚀 Quick Reference

- **New Model?** → `lib/models/` (see README)
- **New Screen?** → `lib/screens/` (see README)
- **New Service?** → `lib/services/` (see README)
- **New Widget?** → `lib/widgets/` (see README)
- **New Constant?** → `lib/core/constants/app_constants.dart`
- **New Error?** → `lib/core/errors/app_error.dart`

---

## 📦 Dependency Management

Flutter uses **pub** (Dart's built-in package manager). No external tools needed.

### Built-in Tools

**`pubspec.yaml`** - Declares dependencies and their version constraints.

**`pubspec.lock`** - Auto-generated lock file that pins exact versions. **Commit this file** to ensure consistent builds.

### Commands

```bash
# Install dependencies
flutter pub get

# Update dependencies (respects version constraints)
flutter pub upgrade

# Check for outdated packages
flutter pub outdated

# Verify dependencies
flutter pub deps

# Clean and reinstall
flutter pub cache repair
flutter pub get
```

### Version Constraints

```yaml
dependencies:
  flutter_blue_plus: ^1.35.2  # ^ means >=1.35.2 <2.0.0
  sqflite: ^2.3.0
```

**Operators:**

- `^1.35.2` - Compatible version (>=1.35.2 <2.0.0)
- `>=1.35.2 <2.0.0` - Explicit range
- `1.35.2` - Exact version (not recommended)

### Current Dependencies

**Production:**

- `flutter_blue_plus: ^1.35.2` - BLE communication
- `sqflite: ^2.3.0` - SQLite database
- `path_provider: ^2.1.0` - File paths
- `image_picker: ^1.0.0` - Photo selection
- `fl_chart: ^0.65.0` - Charts
- `intl: ^0.18.0` - Internationalization

**Development:**

- `flutter_test` - Testing framework
- `flutter_lints: ^6.0.0` - Linting rules
- `mockito: ^5.4.4` - Mocking for tests
- `build_runner: ^2.4.7` - Code generation

### Adding/Removing Dependencies

```bash
# Add production dependency
flutter pub add package_name

# Add dev dependency
flutter pub add --dev package_name

# Remove: Delete from pubspec.yaml, then run flutter pub get
```

### Best Practices

**✅ Do:**

- Use `^` for version constraints
- Commit `pubspec.lock` to version control
- Run `flutter pub outdated` monthly
- Test after major dependency updates

**❌ Don't:**

- Use `any` version constraint
- Ignore `pubspec.lock` in git
- Update all dependencies at once without testing

---

## Development

### Pre-commit Hook

Automatically formats and analyzes code before commits. The hook runs:

1. `flutter format --set-exit-if-changed` (formats code)
2. `flutter analyze --no-fatal-infos` (checks for issues)

If either fails, the commit is blocked.

```bash
# Manual checks
flutter format .
flutter analyze
```

### Testing

```bash
flutter test
flutter test --coverage
```

### Code Quality

```bash
flutter format .
flutter analyze
```

### Keeping Repository Clean

**Cleanup Scripts:**

```bash
# Basic cleanup (removes build artifacts)
./scripts/clean.sh

# Aggressive cleanup (removes everything, including Pods)
./scripts/clean_all.sh
```

**Manual Cleanup:**

```bash
# Remove build artifacts
rm -rf build/ .dart_tool/

# Flutter clean
flutter clean

# Remove IDE files (will regenerate)
find . -name "*.iml" -delete
```

**Files to Never Commit:**

- `build/` - Build artifacts (auto-generated)
- `.dart_tool/` - Dart tool cache
- `*.iml` - IDE configuration files
- `android/local.properties` - Local Android SDK path
- `ios/Pods/` - CocoaPods dependencies
- `coverage/` - Test coverage reports

**Maintenance Checklist:**

- Run cleanup scripts before major commits
- Verify `git status` shows no build artifacts
- Keep `.gitignore` up to date
- Review large files before committing

## Features

- ✅ BLE device scanning and connection
- ✅ Activity data synchronization
- ✅ Local SQLite storage
- ✅ Pet management
- ✅ Activity dashboard with charts

## License

[Add your license here]

---

**Last Updated:** 2026-03-28
