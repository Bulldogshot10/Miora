# Miora Native App and Core

This directory contains the active C++20 core and Qt Quick Android application.

## Implemented

- C++20 date/domain, cycle prediction, phase inference, statistics, and symptom inference.
- Application services for dashboard composition, period logging, bleeding check-ins, daily check-ins, and symptom-pattern summaries.
- SQLCipher-backed storage, schema migration, encrypted database reopen, and fail-closed wrong-key handling.
- Qt Core/OpenSSL encrypted-backup envelope service compatible with the existing backup format version 1.
- Qt Quick/QML Home, Calendar, Check-in, and Insights screens.
- C++ presentation controller connected to the application service.
- Android Keystore bridge preserving the existing alias and wrapped database-key file format.

The Android runtime is native Qt/C++ and does not use Rust or Tauri. The former Rust/Tauri/Svelte implementation is not part of the active CMake or GitHub Actions build.

## Host build and tests

Install CMake 3.24+, a C++20 compiler, SQLCipher, OpenSSL, and Qt 6.6+ with Core, Gui, Qml, Quick, and Quick Controls.

```sh
cmake -S native -B build/native \
  -DMIORA_BUILD_TESTS=ON \
  -DMIORA_BUILD_STORAGE=ON \
  -DMIORA_BUILD_BACKUP=ON \
  -DMIORA_BUILD_APP=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Android build

The reproducible ARM64 debug APK build runs through GitHub Actions. It installs Qt 6.12 Android ARM64, NDK 30.0.16248370, JDK 21, Android API 36, and SQLCipher Android 4.21.0. SQLCipher is declared as a Gradle Maven dependency so the APK includes its Java/JNI classes, transitive Android dependencies, and ABI-specific native library. The C++ storage layer links against the matching ABI library at build time. The app uses Android Keystore to unwrap the 32-byte SQLCipher key before opening the database.

## Security compatibility

- The database key is 32 bytes and is wrapped by a non-exportable Android Keystore AES-GCM key.
- The key alias remains `com.bulldogshot10.miora.database-wrap-v1`.
- The wrapped key remains version 1: one format byte, a 12-byte IV, and AES-256-GCM ciphertext/tag.
- A missing wrapped key with an existing encrypted database fails closed; the app does not mint a replacement key.
- Existing database schema versions and plaintext-to-SQLCipher migration behavior remain supported.
- Existing backup envelope v1 remains implemented in the native backup service: PBKDF2-HMAC-SHA-256 with 600,000 iterations, 16-byte salt, AES-256-GCM, 12-byte IV, 128-bit tag, and the existing AAD.

## Remaining native work

- Connect BackupService export, encrypt, decrypt, and restore operations to the Qt Insights UI.
- Port the Android home-screen widget to call the native application/storage layer without UniFFI.
- Add emulator tests that install and launch the APK, reopen the Keystore-protected database, and exercise restore/widget flows.
