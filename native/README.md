# Miora Native Core

This directory contains the C++20 domain, prediction, application, persistence, and encrypted-backup implementation.

## Implemented

- ISO calendar date and cycle arithmetic.
- Period, prediction, and symptom domain types.
- Discrete cycle-length posterior and Bayesian online changepoint detection.
- Hierarchical inference and survival-model prediction.
- Cycle-phase and symptom-cycle-day inference.
- Application services for dashboard composition, period logging, bleeding check-ins, daily check-ins, and symptom-pattern summaries.
- SQLCipher-backed database open/migration and repository implementation.
- Qt Core/OpenSSL encrypted-backup envelope implementation compatible with backup format version 1.

The prediction engine and application layer are independent of Qt UI types, Android framework classes, SQL, Rust, and Tauri. SQLCipher and Qt/OpenSSL adapters are optional CMake features so the statistical core can also be built and tested on a host.

## Build and test the complete native backend

Install SQLCipher, OpenSSL, Qt 6.6+ Core, CMake, and a C++20 compiler.

```sh
cmake -S native -B build/native \
  -DMIORA_BUILD_TESTS=ON \
  -DMIORA_BUILD_STORAGE=ON \
  -DMIORA_BUILD_BACKUP=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Build the portable core only

```sh
cmake -S native -B build/native -DMIORA_BUILD_TESTS=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Android migration boundary

The Qt Quick/QML frontend, Android Keystore bridge, and Android packaging project are not yet present. The native core is therefore not a complete Android application and cannot produce an installable APK by itself.

Preserve these compatibility constraints when connecting the Android frontend:

- SQLCipher database key remains 32 bytes and is wrapped by a non-exportable Android Keystore AES-GCM key.
- Existing database schema versions and plaintext-to-SQLCipher migration behavior remain supported.
- Existing encrypted backup version 1 stays compatible: PBKDF2-HMAC-SHA-256 with 600,000 iterations, a 16-byte salt, AES-256-GCM, 12-byte IV, 128-bit tag, and the existing AAD.
- The Android home-screen widget remains a platform adapter; business rules and persistence belong in the shared C++ core.
