# Native migration status

## Current branch snapshot

Branch: refactor/cpp-native-frontend

The native C++20 core is implemented and is being hardened. The former Rust/Tauri/Svelte source remains in the repository only as a behavior and data-compatibility reference. Active CI must not invoke Cargo, Tauri, or npm.

## Present

- C++ date/domain, prediction, cycle-phase, and symptom inference modules.
- C++ application services for dashboard composition, period logging, bleeding check-ins, daily check-ins, and symptom-pattern summaries.
- SQLCipher storage and schema migration adapter.
- Qt Core/OpenSSL encrypted-backup service using the existing v1 backup envelope.
- Native host CI covering the C++ core, SQLCipher adapter, and backup adapter.

## Still required before a real native Android APK

1. Qt application entry point and Qt Quick/QML module.
2. C++ presentation models/controllers wired to ApplicationService and BackupService.
3. Android Keystore bridge that preserves the existing key alias, wrapped-key file format, AES-GCM parameters, and fail-closed behavior.
4. Android package metadata, app resources, permissions, and CMake/Gradle integration.
5. Port or replace the existing home-screen widget integration without UniFFI/Tauri dependencies.
6. Device/emulator tests for first launch, existing encrypted database reopen, plaintext migration, backup restore, widget operations, and process relaunch.
7. Qt Android workflow producing an ARM64 debug APK and uploading it as a GitHub Actions artifact.

Until items 1–4 are integrated, a successful C++ backend build is not evidence that an Android APK can be packaged or launched. The native CI workflow deliberately tests the actual native backend and does not upload a placeholder APK.

## Qt Android toolchain baseline

Qt 6.12 documents Android API 28–37, NDK r30 (30.0.16248370), JDK 21, and Gradle 9.5.1 with Android Gradle Plugin 9.2.1. Keep the exact Qt patch version and toolchain pinned together in the future Android workflow. Qt recommends CMake-based Qt Quick/QML applications for the full Qt Android application path.

References:
- https://doc.qt.io/qt-6/android.html
- https://doc.qt.io/qt-6/deployment-android.html
- https://doc.qt.io/qt-6/cmake-build-qml-application.html

