# Miora

**Understand your rhythm.**

Miora is a private, offline-first menstrual cycle and symptom tracker for Android. The active migration target is a native C++20 application with a Qt Quick/QML presentation layer.

## Repository status

The C++ domain, prediction engine, application service, SQLCipher storage adapter, and encrypted-backup service are present under native/. The Qt Quick application entry point, QML screens, Android Keystore bridge, and Android packaging integration are still being migrated.

The former Rust/Tauri/Svelte implementation remains in the repository as a parity reference during the migration. It is not part of the active CI workflow and is not the target Android runtime.

## Build and test the native backend

Requirements: CMake 3.24+, a C++20 compiler, SQLCipher, OpenSSL, and Qt 6.6+ Core.

```sh
cmake -S native -B build/native \
  -DMIORA_BUILD_TESTS=ON \
  -DMIORA_BUILD_STORAGE=ON \
  -DMIORA_BUILD_BACKUP=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

For a core-only build without SQLCipher or Qt:

```sh
cmake -S native -B build/native -DMIORA_BUILD_TESTS=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Android application

The intended Android frontend is Qt Quick/QML with C++ presentation models and the native application service. The Qt Android build will use CMake and Android Gradle packaging. A debug APK is not produced by the current branch yet because the Qt application entry point, QML module, and Android platform bridge are not present.

See:
- [Native core](native/README.md)
- [Migration status and remaining integration work](docs/architecture/native-migration-status.md)
- [C++ migration architecture](docs/architecture/cpp-migration-frontend.md)

## Privacy and security

Miora is designed for local-only data storage. The native storage adapter requires SQLCipher and refuses plain SQLite at runtime. Android database-key protection must continue using Android Keystore, and existing encrypted databases and backup exports must remain compatible during the frontend migration.

## License

MIT
