# Miora Native Core

This is the C++20 replacement for the Rust domain, inference, and application core.

## Implemented in C++

- ISO calendar date and cycle arithmetic using C++20 chrono.
- Domain types for periods, predictions, and symptoms.
- Discrete cycle-length posterior.
- Bayesian online changepoint detector.
- Normal-normal hierarchical inference and beta-binomial symptom pooling.
- Weibull/Gamma survival fitting with a right-censored active cycle.
- Cycle-start prediction, median/MAD baseline, cycle-phase posterior, and symptom-cycle-day inference.
- Application services for dashboard composition, period logging, bleeding check-ins, daily check-ins, and symptom-pattern summaries.
- SQLCipher-backed database open/migration and repository implementation, opt-in through the storage build flag.

The prediction engine and application layer have no Qt, Android, JNI, SQL, Rust, or Tauri dependency. The persistence adapter uses SQLCipher's SQLite C API and deliberately rejects a plain SQLite build.

## Build and test the portable core

```sh
cmake -S native -B build/native -DMIORA_BUILD_TESTS=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

## Build the SQLCipher storage adapter

Provide a SQLCipher development installation or an Android-built SQLCipher library, then configure:

```sh
SQLCIPHER_ROOT=/path/to/sqlcipher cmake -S native -B build/native \
  -DMIORA_BUILD_TESTS=ON -DMIORA_BUILD_STORAGE=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

The storage adapter preserves the current database's 32-byte key convention, SQLCipher PRAGMA configuration, schema versions 1 and 2, and plaintext-to-SQLCipher migration path. The migration must be tested against real database fixtures from existing installs before any Android rollout.

## Migration boundary

- Keep every domain and calculation in this library.
- Keep QML limited to presentation and user-intent dispatch.
- Preserve the existing SQLCipher database and encrypted-backup formats.
- Retain Rust only as a temporary parity reference until golden tests pass; it is not part of the intended runtime or release build.
