# Miora Native Core

This directory starts the C++20 replacement for the Rust domain and inference core.

## Current scope

- ISO calendar date and cycle arithmetic using C++20 chrono.
- Domain types for periods, predictions, and symptoms.
- Discrete cycle-length posterior.
- Bayesian online changepoint detector.
- Normal-normal hierarchical inference and beta-binomial symptom pooling.
- Weibull/Gamma survival fitting with a right-censored active cycle.
- Cycle-start prediction, median/MAD baseline, cycle-phase posterior, and symptom-cycle-day estimate.
- Host-side unit tests using CTest.

The numerical implementation is ported from the Rust implementation in the preceding main-branch revision. It is not yet the final Android application and does not yet replace the database, Android Keystore, widget, encrypted-backup, or Qt presentation layers.

## Build and test

```sh
cmake -S native -B build/native -DMIORA_BUILD_TESTS=ON
cmake --build build/native --parallel
ctest --test-dir build/native --output-on-failure
```

The engine has no Qt, Android, JNI, SQL, Rust, or Tauri dependency. This permits fast host-side parity testing before Android integration.

## Migration rules

- Keep all domain calculations in this C++ library.
- Keep QML limited to presentation and user-intent dispatch.
- Preserve existing SQLCipher database and encrypted-backup formats when porting storage and security.
- Retain the old Rust implementation as a temporary parity reference until golden tests and data-compatibility tests pass. It must not remain part of the final runtime or release build.
