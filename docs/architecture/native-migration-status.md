# Native migration status

## Current branch snapshot

Branch: refactor/cpp-native-frontend

The active Android application is a Qt Quick/QML frontend backed by C++20 services and SQLCipher storage. Rust/Tauri/Svelte are no longer invoked by the active Android build or CI workflows. Their old source remains only as a temporary compatibility reference while the widget and backup UI are completed.

## Present

- C++ date/domain, prediction, cycle-phase, statistics, and symptom inference modules.
- C++ application services for dashboard composition, period logging, bleeding check-ins, daily check-ins, and symptom-pattern summaries.
- SQLCipher storage, schema migration, encrypted database reopen, and invalid-key failure handling.
- Qt Core/OpenSSL encrypted-backup envelope service using the existing v1 backup format.
- Qt Quick/QML Home, Calendar, Check-in, and Insights screens.
- C++ presentation controller connected to ApplicationService.
- Android Keystore key bridge preserving the existing key alias and wrapped-key v1 format.
- GitHub Actions host build/tests and an ARM64 Qt Android debug APK build.

## Remaining native work

1. Connect BackupService export, encryption, decryption, and restore to the Qt Insights UI.
2. Port the existing Android home-screen widget to the native repository and remove its UniFFI/Rust bridge.
3. Add emulator smoke tests for first launch, existing encrypted database reopen, legacy plaintext migration, and process relaunch.
4. Add widget action and encrypted-backup restore tests on Android.

The native host CI already builds and tests the C++ core, SQLCipher repository, and backup adapter. The Android workflow is intended to produce a real ARM64 debug APK, not a placeholder backend artifact.

## Qt Android toolchain baseline

Qt 6.12 documents Android API 28–37, NDK r30 (30.0.16248370), JDK 21, Gradle 9.5.1, and Android Gradle Plugin 9.2.1. The workflow pins the Qt kit, NDK, JDK, and API platform together.

SQLCipher Android 4.21.0 is sourced from Maven Central. Its ARM64 shared library is bundled and linked to the C++ SQLite C API used by the repository.

References:
- https://doc.qt.io/qt-6/android.html
- https://doc.qt.io/qt-6/deployment-android.html
- https://github.com/sqlcipher/sqlcipher-android
- https://central.sonatype.com/artifact/net.zetetic/sqlcipher-android
