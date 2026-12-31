# Miora

**Understand your rhythm.**

Miora is a private, offline-first menstrual cycle and symptom tracker for Android. It combines a Svelte interface with a Rust core and encrypted local storage.

## What you can do

- **Track your cycle and symptoms** with Home, Calendar, Check-in, and Insights.
- **View personal forecasts** based on your recorded history, with prediction windows shown when enough data is available.
- **Save daily check-ins** from the Android home-screen widget.
- **Back up and restore your data** using a passphrase-protected encrypted backup.
- **Use light or dark mode** with a responsive, mobile-first interface.

Miora does not require an account, cloud service, analytics SDK, or remote API. Your data stays on your device.

## Run the web preview

Requires Node.js and npm.

```sh
cd web
npm ci
npm run dev
```

Open the Vite URL shown in the terminal. Browser preview data is stored in that browser's localStorage. The preview uses a development fallback and is not numerically equivalent to the native Android prediction engine.

## Build for Android

Install Android Studio, Java 17, Android SDK Platform 36, and Android NDK r30. Configure `JAVA_HOME`, `ANDROID_HOME`, and `ANDROID_NDK_ROOT`.

```sh
cd web
npm ci
npm run tauri:android:init
npm run tauri:android:build
```

The debug APK is generated under:

```text
src-tauri/gen/android/app/build/outputs/apk/
```

Miora supports Android API 26 and newer.

## Run the desktop app

```sh
cd web
npm ci
npm run tauri -- dev
```

Install the platform prerequisites from the [Tauri v2 documentation](https://v2.tauri.app/).

## Development checks

Run from the repository root:

```sh
cargo fmt --all -- --check
cargo test --locked --all-targets
cargo clippy --locked --all-targets -- -D warnings
```

The Tauri host checks also run separately. Install the web dependencies first:

```sh
cd web && npm ci
cd ..
cargo check --locked --manifest-path web/src-tauri/Cargo.toml --all-targets
cargo test --locked --manifest-path web/src-tauri/Cargo.toml --all-targets
```

## Privacy and security

- Android data is stored locally in an SQLCipher-encrypted SQLite database.
- The database encryption key is protected by Android Keystore.
- Android release builds remove the `INTERNET` permission and disable cleartext traffic.
- The browser preview uses localStorage and is separate from the Android database.
- Encrypted backups are portable between devices and are protected by a separate passphrase.

See the expandable notes below for implementation details, prediction methodology, backup recovery, and release configuration.

<details>
<summary><strong>Architecture and app details</strong></summary>

The app uses **Svelte 5, Vite, Tailwind CSS v4, Lucide icons, and shadcn-svelte conventions** in the frontend. Tauri v2 embeds that frontend in the platform WebView and exposes Rust commands for native operations.

The Rust core handles domain logic, prediction, and storage. Android uses the Rust SQLite repository; the browser preview uses localStorage as a development fallback.

The four main screens are Home, Calendar, Check-in, and Insights. The interface is mobile-first, with a seven-column calendar, four-column bottom navigation, Android safe-area spacing, and light/dark themes. The initial theme follows the device setting, and the selected mode is persisted by mode-watcher.

### Android home-screen widget

The resizable **Daily Check-in** widget lets you set mood and energy (1–5), cycle each symptom through mild, moderate, severe, or off, and save today's entry without opening Miora.

The widget calls the Rust check-in API through UniFFI and writes to the same private SQLite repository as the Tauri app. Kotlin handles Android UI and lifecycle; Rust owns validation and persistence. Unsaved drafts are encrypted with an Android Keystore AES-256-GCM key before being stored in SharedPreferences.

Open Miora once after installation to initialize the database. Widget sources are in `web/android-widget/`. The Android build generates Kotlin bindings, adds the JNA runtime, copies the widget sources into Tauri's generated Android project, and registers the widget receiver.

</details>

<details>
<summary><strong>Prediction methodology</strong></summary>

The native Rust inference engine combines several deterministic statistical components:

- **Bayesian online changepoint detection (BOCPD):** a Gaussian observation model with fixed known variance and a constant 8% per-completed-cycle hazard. The run-length posterior downweights observations unlikely to belong to the current regime.
- **Hierarchical partial pooling:** cycle length uses a Normal-Normal individual posterior with a fixed weak population prior (28-day mean, 5-day between-person standard deviation, 4-day within-person standard deviation). Symptom rates use a Beta-Binomial estimate with four pseudo-observations.
- **Survival models:** Weibull and Gamma candidates are grid-fitted by weighted maximum likelihood, including the right-censored current cycle. Their predictive CDFs are combined using normalized relative maximum log-likelihood scores. Below five effective observations, the mixture is 50/50. The result is blended with the hierarchical predictive CDF according to the amount of personal evidence. These are likelihood-based mixture weights, not integrated Bayesian model probabilities.
- **Censoring and data quality:** the active cycle contributes a right-censored observation each day. Completed intervals outside the 15–60 day modelling range are classified separately; gaps longer than 60 days are flagged as potentially missed logs and excluded from the completed-cycle fit.

The native dashboard returns integer-day P10/P50/P90 predictive quantiles. The median/MAD estimator remains available as `estimate_next_period_baseline`. The core also exposes `evaluate_rolling_origin` and `evaluate_rolling_origin_with` for leakage-safe historical evaluation, reporting interval coverage, width, interval score, and survival-model pinball loss alongside a median/MAD baseline comparison.

BOCPD hazard, distribution priors, grid bounds, and partial-pooling strengths are fixed defaults, not parameters estimated from a Miora population cohort. The median/MAD baseline's 68.27% nominal level is an idealized Gaussian one-sigma reference before integer-day rounding, not a guaranteed empirical coverage rate. The bundled tests use synthetic dates only. Model quality still requires rolling-origin validation and calibration against an independent, appropriately consented dataset before accuracy claims are made.

Cycle-phase classification is a separate discrete Dirichlet-categorical model over cycle lengths, using a uniform 12–16 day luteal-length assumption. It does not consume the BOCPD/survival predictive distribution, and calendar data alone does not confirm ovulation. Treat phase estimates and next-period forecasts as related but distinct outputs.

All native inference runs locally in Rust and adds no runtime network requirement.

</details>

<details>
<summary><strong>Encrypted backup and recovery</strong></summary>

Open **Insights → Encrypted backup** in the native app. Create a backup with a passphrase of at least 12 characters, then save the complete encrypted text in a separate file or password manager.

The backup uses PBKDF2-HMAC-SHA-256 with 600,000 iterations to derive an AES-256-GCM key. Each export uses a fresh random salt and nonce. Miora never stores the passphrase.

To restore on another device, install Miora, open Insights, paste the encrypted backup, enter the passphrase, and confirm. Restore replaces the current period and check-in dataset in one SQLite transaction. A failed validation or write leaves the existing database unchanged.

Keep the passphrase separately. Miora cannot recover a lost passphrase. Backups are portable and are not tied to the Android Keystore key used for the on-device database.

</details>

<details>
<summary><strong>Build, CI, and release details</strong></summary>

### Reproducible builds

The repository tracks `Cargo.lock`, `web/src-tauri/Cargo.lock`, and `web/package-lock.json`. Use `npm ci` and Cargo's `--locked` flag. CI runs `cargo fetch --locked` before compilation and fails if a manifest change would rewrite the lockfiles.

CI pins Rust 1.100.0, Node.js 22.23.4, Temurin Java 17.0.21+9, Android SDK Platform 36, Android Build Tools 36.0.0, Android NDK 30.0.16248370, and Gradle 9.6.1 with its official SHA-256 distribution checksum.

The Android Gradle project is generated by Tauri. Android CI resolves the generated project's lockfiles and SHA-256 dependency-verification metadata from the exact commit, uploads them as the `miora-android-gradle-lockfiles` artifact, and reuses that artifact for the signed production APK build. Production therefore uses the dependency graph verified by the tag-validation run.

### CI and releases

GitHub Actions checks Rust formatting, tests and Clippy; checks Svelte/TypeScript; builds the web frontend; and builds an ARM64 Android debug APK. Tag releases run the same reusable Rust/Web quality workflow against the exact tag commit before signing or publishing.

A tag matching `vMAJOR.MINOR.PATCH` (optionally with a prerelease suffix) triggers a signed Android release. The tag sets the APK version name; the workflow run number sets the monotonically increasing Android version code. The workflow verifies both values in the APK before publishing.

Configure these GitHub Actions repository secrets before creating a release tag:

- `ANDROID_KEY_BASE64`: release keystore encoded as Base64.
- `ANDROID_KEY_ALIAS`: alias inside the keystore.
- `ANDROID_KEY_PASSWORD`: signing key password.
- `ANDROID_KEY_STORE_PASSWORD`: optional keystore password. If omitted, Miora uses `ANDROID_KEY_PASSWORD` for both.

Keep the release keystore private and back it up securely. Never commit it or `keystore.properties`.

### Network and database protection

Vite and preview bind to `127.0.0.1`; HMR is also pinned to loopback. For USB-connected Android development, use ADB reverse forwarding instead of exposing Vite on the LAN:

```sh
adb reverse tcp:5173 tcp:5173
adb reverse tcp:5174 tcp:5174
```

Android release builds remove the `INTERNET` permission and set cleartext traffic to false. The Android network security config permits cleartext only for `localhost`; production CSP only permits Tauri IPC and same-origin resources.

SQLite uses SQLCipher with a 256-bit random key. Android wraps the key with AES-256-GCM using a non-exportable Android Keystore key; the wrapped key file is stored in `noBackupFilesDir`. Existing plaintext databases are exported to SQLCipher, integrity-checked, and atomically replaced on first encrypted open. If the Android Keystore key or wrapped key is missing while an encrypted database remains, Miora fails closed rather than generating a replacement key.

For desktop Tauri development, provide a persistent 64-character hexadecimal key through `MIORA_DATABASE_KEY`. Desktop mode also fails closed if the key is missing.

### RustSec notes

RustSec CI scans the Android target (`aarch64-android`). It records two scoped exceptions: `RUSTSEC-2026-0374` (`basic-toml`) and `RUSTSEC-2024-0370` (`proc-macro-error`), both unmaintained build-time tooling with no patched release available.

The shared Tauri lockfile also contains Linux desktop GTK dependencies, so RustSec reports `RUSTSEC-2024-0429` for `glib 0.18.5` even with Android target flags. GTK is excluded from Android compilation, but remains a tracked risk for optional Linux desktop builds until Tauri's GTK stack moves to `glib 0.20+`.

Miora core and its manifests no longer depend directly on `chrono`. The current Tauri dependency graph still brings it in transitively through `tauri-utils` and `serde_with`; RustSec reports that upstream crate as unmaintained, with no patched release currently available. All other actionable Rust advisories fail CI and release builds.

</details>

## License

MIT


## Local Workspace (Superapp)

Miora now includes a local Workspace module alongside Cycle. The Workspace is designed to run entirely on the device: its native storage uses the same SQLCipher-encrypted SQLite database protected by Android Keystore, and it does not require Cloudflare, D1, an account, or an internet connection.

The first local slice includes page creation, editing, search, favorites, archive/delete, and revision snapshots. The storage schema is being expanded for the Pairspace feature set: Markdown notes and Vault metadata, comments, databases and views, Canvas, events, reminders, automations, forms, templates, attachments, and activity history.

The Pairspace feature set is being migrated into this local architecture rather than embedding its Cloudflare Worker. Reminder and scheduled automation notifications use Android's native notification scheduler and remain available when Miora is closed. Realtime multi-device collaboration, remote publishing, webhooks, third-party network integrations, and all AI features are excluded from the offline build.

The cycle tracker remains isolated from Workspace content. Cycle records are not indexed into Workspace search, automation rules, or notifications. The existing Android release network-permission policy remains unchanged.

