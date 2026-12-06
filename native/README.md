# Miora Native Core

This is the C++20 replacement for the Rust domain, inference, application, persistence, and backup core.

## Implemented in C++

- ISO calendar date and cycle arithmetic using C++20 chrono.
- Domain types for periods, predictions, and symptoms.
- Discrete cycle-length posterior.
- Bayesian online changepoint detector.
- Normal-normal hierarchical inference and beta-binomial symptom pooling.
- Weibull/Gamma survival fitting with a right-censored active cycle.
- Cycle-start prediction, median/MAD baseline, cycle-phase posterior, and symptom-cycle-day inference.
- Application services for dashboard composition, period logging, bleeding check-ins, daily check-ins, and symptom-pattern summaries.
- SQLCipher-backed database open/migration and repository implementation.
- Qt Core/OpenSSL encrypted backup envelope implementation using the existing Miora backup format.

The prediction engine and application layer have no Qt, Android, JNI, SQL, Rust, or Tauri dependency. The persistence adapter uses SQLCipher's SQLite C API and verifies the SQLCipher runtime rather than accepting plain SQLite.

## Build and test the portable core

```sh
cmake -S native -B build/native -DMIORA_BUILD_TESTS=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Build storage and encrypted-backup support

Provide SQLCipher, Qt 6 Core, and OpenSSL development installations:

```sh
SQLCIPHER_ROOT=/path/to/sqlcipher cmake -S native -B build/native \
  -DMIORA_BUILD_TESTS=ON \
  -DMIORA_BUILD_STORAGE=ON \
  -DMIORA_BUILD_BACKUP=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

The storage adapter preserves the current database's 32-byte key convention, SQLCipher PRAGMA configuration, schema versions 1 and 2, and plaintext-to-SQLCipher migration path. The backup adapter preserves envelope version 1: PBKDF2-HMAC-SHA-256 with 600,000 iterations, a 16-byte salt, AES-256-GCM with a 12-byte IV, 128-bit authentication tag, and the existing AAD string.

The migration must be tested against real database fixtures from existing installs, and encrypted-backup interoperability must be tested against browser-generated fixtures, before any Android rollout.

## Migration boundary

- Keep every domain calculation and persistence rule in the native library.
- Keep QML limited to presentation and user-intent dispatch.
- Preserve the existing SQLCipher database and encrypted-backup formats.
- Retain Rust only as a temporary parity reference until golden tests and data-compatibility tests pass; Rust/Tauri are not part of the intended runtime or release build.
