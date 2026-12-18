---
name: flutter-android-build
description: Use this skill whenever analyzing, testing, building, or running ai_video_translat on Android devices (e.g., CPH2127).
---

# Flutter Android Build & Verification Skill

## Prerequisites
- Flutter SDK in PATH (`flutter --version`).
- Android device connected via USB/ADB (e.g., `CPH2127`, device ID `cd69b712`).
- `android/app/build.gradle.kts`: `minSdk = 24` (required by `ffmpeg_kit_flutter_new`).
- `android/gradle.properties`: `kotlin.incremental=false` (prevents cross-drive `C:` pub-cache / `D:` workspace Kotlin incremental cache errors on Windows).

## Standard Verification Commands
Run from `D:\project_pos\tools\at translat for phone\ai_video_translat`:

1. **Dependencies**:
   ```powershell
   flutter pub get
   ```
2. **Static Analysis**:
   ```powershell
   flutter analyze
   ```
3. **Unit Tests**:
   ```powershell
   flutter test
   ```
4. **Run on Connected Phone (`CPH2127`)**:
   ```powershell
   flutter devices
   flutter run -d CPH2127
   ```
5. **Build Release APK**:
   ```powershell
   flutter build apk --release
   ```
   Output: `build/app/outputs/flutter-apk/app-release.apk`
