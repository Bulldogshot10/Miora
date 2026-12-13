# Miora

**Understand your rhythm.**

Miora is a private, offline-first menstrual cycle and symptom tracker for Android. The active app is a native C++20 application with a Qt Quick/QML interface.

## Native Android application

The active Android app uses a C++20 domain and prediction engine, SQLCipher-backed local storage, a Qt Quick interface, and an Android Keystore adapter for the database key. The Qt app currently includes Home, Calendar, Check-in, and Insights screens.

The debug APK is built by GitHub Actions from the native CMake/Qt Android project. Open the [Native CI workflow](https://github.com/Bulldogshot10/Miora/actions/workflows/native-ci.yml) and download the `miora-native-debug-apk` artifact from a successful run.

## Build and test the native backend

Requirements: CMake 3.24+, a C++20 compiler, SQLCipher, OpenSSL, and Qt 6.6+.

```sh
cmake -S native -B build/native \
  -DMIORA_BUILD_TESTS=ON \
  -DMIORA_BUILD_STORAGE=ON \
  -DMIORA_BUILD_BACKUP=ON \
  -DMIORA_BUILD_APP=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

For a portable core-only build:

```sh
cmake -S native -B build/native -DMIORA_BUILD_TESTS=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Android toolchain

The Android build uses Qt 6.12, NDK r30, JDK 21, Android API 28+, and the ARM64 SQLCipher Android native library. GitHub Actions installs these pinned toolchains, builds the APK, checks the package ID and bundled SQLCipher library, and uploads the artifact.

## Migration boundary

Rust, Tauri, Svelte, and Vite are no longer part of the active Android build or CI workflow. Their previous sources remain in the repository as a temporary compatibility reference while the Android home-screen widget and encrypted backup UI are completed in the native app. The native runtime does not load Rust or Tauri.

## Privacy and security

Cycle and symptom records are stored locally in SQLCipher. Android protects the 32-byte database key with a non-exportable Android Keystore AES-GCM key. The wrapped key retains the existing v1 file format so existing installs can keep using their local database.

## Remaining native work

- Connect the existing C++ encrypted-backup service to the Insights screen.
- Port the home-screen widget to the native repository and remove its old UniFFI bridge.
- Add Android emulator coverage for first launch, encrypted database reopen, existing-install migration, and widget actions.

## License

MIT
