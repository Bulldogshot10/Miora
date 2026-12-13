# Miora: Native C/C++ Migration and Frontend Architecture

**Status:** Active native migration for refactor/cpp-native-frontend  
**Implementation status:** The C++20 domain, prediction engine, application services, SQLCipher repository, encrypted-backup adapter, Qt Quick/QML screens, C++ presentation controller, Android Keystore bridge, and Qt Android CMake packaging path are implemented. Native backup UI, widget migration, and Android emulator feature tests remain outstanding.

## 1. Target decision

Build Miora as a native Qt for Android application:

- **Core and application logic:** C++20.
- **UI:** Qt Quick / QML, with C++ presentation models and application services.
- **Build system:** CMake as the primary native build definition; Gradle handles Android packaging and deployment.
- **Android integration:** Keep the generated Qt Java/Kotlin bootstrap. Keep app-specific Java/Kotlin code limited to Android framework entry points that require it, such as the existing home-screen widget provider. Cycle logic, prediction, persistence rules, and backup cryptography belong in C++.
- **No Rust or Tauri runtime in the final app.** Rust can temporarily remain as a reference implementation while C++ parity tests are established.

This is a C++ application/domain implementation, not literally a repository containing only .cpp files. QML is Qt's declarative UI language and should be limited to view composition, bindings, and presentation. If "C/C++ only" forbids QML too, Qt Widgets is the all-C++ alternative, but Qt's own guidance says Qt Quick is better suited to touch-first interfaces and new applications.

## 2. Why Qt Quick

Qt 6.12 documents a full Qt Android application as typically using QML for the UI and C++ for implementation. Qt Quick Controls provides reusable buttons, dialogs, menus, layouts, and Material styling. Qt's UI comparison recommends Qt Quick for dynamic touch interfaces and recommends it over Qt Widgets for new applications.

Miora is a touch-first tracker: Home dashboard, calendar, daily check-in forms, insight cards, encrypted backup flows, and bottom navigation. Qt Quick maps to these controls better than hand-building an NDK NativeActivity renderer or using desktop-oriented Qt Widgets.

### Alternatives considered

| Option | Strength | Why it is not the default |
|---|---|---|
| Qt Quick + C++ | Mature Android deployment, C++ domain layer, adaptive/touch UI, CMake | QML remains a declarative UI language; Qt has a larger runtime footprint and licensing obligations |
| Qt Widgets | Imperative C++ UI | Less suited to fluid touch-first applications; more manual work for mobile interactions |
| Jetpack Compose + C++ core | Most Android-native UI toolkit and platform integration | UI is Kotlin, so this is not a C++-centered frontend |
| Slint + C++ | Compact declarative UI with a C++ API and Android target | Slint's Android C++ setup still documents a Rust toolchain/backend dependency, conflicting with removing Rust from the build |
| NativeActivity + custom NDK renderer | C++ entry point and minimal framework UI layer | Miora would need to implement ordinary form controls, accessibility, navigation, text input, and layouts itself; poor trade-off for this app |

References:
- Qt for Android: https://doc.qt.io/qt-6/android.html
- Qt UI technology comparison: https://doc.qt.io/qt-6/topics-ui.html
- Slint Android C++ setup: https://docs.slint.dev/latest/docs/slint/guide/platforms/mobile/android/
- Android app architecture: https://developer.android.com/topic/architecture

## 3. Toolchain constraints

Qt 6.12 currently documents this Android matrix:

| Component | Qt 6.12 documented configuration |
|---|---|
| Android support | Android 9 / API 28 through Android 17 / API 37 |
| NDK | r30 / 30.0.16248370 |
| Compiler | Clang 21.0.0 |
| JDK | 21 |
| Gradle | 9.5.1 |
| Android Gradle Plugin | 9.2.1 |
| Packaging | APK, AAB, AAR; multi-ABI through CMake |

Implications for the current repository:

1. Miora currently declares minSdkVersion 26; adopting this Qt target raises the minimum supported API to 28.
2. Current CI uses Java 17 and a customized Gradle 9.6.1 setup. The Qt build should use the Qt-supported JDK/Gradle/AGP matrix rather than inheriting the Tauri-generated Gradle configuration.
3. The repository already builds with NDK r30, which aligns with Qt 6.12's documented NDK version. Pin the exact Qt kit, NDK, CMake, JDK, Gradle, and AGP versions in CI.

Reference: https://doc.qt.io/qt-6/android.html

## 4. Current repository audit

The existing application is separated into a Rust domain/core, a Tauri host, and a Svelte UI, but the UI boundary is not yet a clean native presentation boundary.

### Existing responsibilities

- src/domain/: cycle, period, prediction, symptom domain types.
- src/engine/: Bayesian estimation, changepoint detection, cycle estimation and phase, hierarchical pooling, survival models, statistics, symptom model, validation.
- src/storage/: database, migrations, repository.
- web/src-tauri/src/lib.rs: Tauri commands, DTO mapping, application state, Rust storage and engine orchestration.
- web/src/: Svelte app shell, four screens, API adapter, browser fallback, backup UI and styling.
- web/android-widget/: Android widget provider and Android Keystore integration.

### Frontend findings

1. web/src/App.svelte owns tab navigation, initial refresh, global busy/error/status state, and cross-screen coordination. This should become a small application shell backed by a C++ presentation/controller layer.
2. web/src/lib/api.ts combines Tauri command invocation with a browser/localStorage fallback and browser-side data logic. The C++ migration should establish one canonical domain implementation. UI code should not calculate cycle predictions or maintain a second implementation of domain rules.
3. The four screens are already separate (HomeScreen, CalendarScreen, CheckinScreen, InsightsScreen), which is a good feature boundary to preserve.
4. The shared component layer is thin (BottomNav.svelte is the only listed shared Svelte component). The global app.css is approximately 32 KB and carries design tokens, layout rules, screen styling, and control styling together. The Qt UI should extract reusable primitives and centralize design tokens rather than porting this stylesheet line-for-line.

## 5. Proposed source layout

Keep the core independent from Qt UI types where practical. Qt can be used in the application/presentation layer, while prediction engine and domain types remain straightforward testable C++.

~~~text
native/
  CMakeLists.txt
  cmake/
  android/
    build.gradle.kts
    settings.gradle.kts
    gradle.properties
    src/main/
      AndroidManifest.xml
      java/                 # minimal Android integration only
  src/
    domain/
      date/
      cycle/
      period/
      symptom/
      prediction/
    engine/
      bayesian/
      changepoint/
      cycle_estimator/
      cycle_phase/
      hierarchical/
      survival/
      statistics/
      validation/
    data/
      database/
      migrations/
      repositories/
    security/
      database_key/
      encrypted_backup/
    application/
      services/
      dto/
      use_cases/
    presentation/
      models/
      controllers/
    platform/
      android/
        keystore/
        widget_bridge/
  ui/
    qml/
      Main.qml
      navigation/
      theme/
        MioraTheme.qml
        Palette.qml
        Typography.qml
        Dimensions.qml
      components/
        MioraCard.qml
        PrimaryButton.qml
        SecondaryButton.qml
        IconButton.qml
        FormField.qml
        SectionHeader.qml
        EmptyState.qml
        LoadingState.qml
        StatusMessage.qml
        CalendarDayCell.qml
      features/
        home/HomePage.qml
        calendar/CalendarPage.qml
        checkin/CheckinPage.qml
        insights/InsightsPage.qml
        backup/BackupPanel.qml
  tests/
    unit/
    integration/
    fixtures/
~~~

Dependency direction:

QML UI -> C++ presentation models/controllers -> application services -> domain and repositories -> SQLCipher / platform adapters.

The domain and engine must never depend on QML or Android Activity classes.

## 6. Frontend design system

Do not directly translate each CSS selector into a QML selector. Rebuild the UI around a small, deliberate component system.

### Theme tokens

Define a single QML theme module with:

- light and dark semantic colors: background, surface, elevated surface, text, muted text, border, primary, accent, success, warning, danger;
- typography roles: display, title, body, label, caption;
- spacing scale and content gutters;
- corner-radius scale;
- elevation/shadow levels;
- touch target sizes and motion durations.

Preserve Miora's muted rose/plum identity, but use semantic tokens instead of hard-coded colors inside feature pages. Keep user-facing strings translatable.

### Reusable components

Build primitives before screen layouts:

- surface/card container;
- filled, outlined, and text buttons;
- icon button;
- text/date input and validation message;
- section header and small eyebrow label;
- loading, empty, error, and success states;
- calendar day cell and calendar legend;
- statistic card / metric row;
- bottom navigation item;
- confirmation dialog and snackbar/status feedback.

Each component should expose only the properties needed by callers. Avoid one universal component with dozens of boolean flags.

### Feature pages

Keep the existing product structure:

- **Home:** cycle overview, prediction window, quick actions, tracking summary.
- **Calendar:** month navigation, logged period starts, check-in markers, period-entry form.
- **Check-in:** date selection, mood, energy, symptom severity, save/dirty state.
- **Insights:** cycle metrics, symptom patterns, encrypted export/import.

Use a single persistent navigation shell. On phones, retain bottom navigation. On wider windows, use an adaptive navigation rail or wider content layout. Use Qt Quick Layouts and responsive states instead of fixed pixel positioning.

### State and presentation boundary

Use C++ QObject-based presentation models:

- Q_PROPERTY for observable screen state;
- Q_INVOKABLE methods or typed signals for user actions;
- QAbstractListModel for repeating collections such as calendar entries and symptom patterns;
- immutable DTO/value objects for service results.

QML should bind to state and dispatch user intent. It should not open the database, derive predictions, perform backup cryptography, or duplicate domain validation. Long-running database and crypto tasks must not block the UI thread; publish completed state changes back on the Qt UI thread.

Use Android architecture principles that still apply here: layered boundaries, repositories, a single source of truth, and unidirectional UI state flow.

Reference: https://developer.android.com/topic/architecture/recommendations

## 7. Storage and Android integration that must survive the rewrite

This migration must preserve user data and security behavior, not just screens.

### SQLCipher database

The current database is encrypted and stored locally. Port the existing schema and repository behavior to a C/C++ SQLCipher integration. Do not switch to plain SQLite or silently change cipher defaults. Before replacing the old implementation, prove that the C++ implementation can open a copy of a database generated by the current Android app, read all records, write a transaction, close it, and reopen it.

Keep schema migration steps versioned and idempotent. Record the exact SQLCipher version and cipher compatibility settings as part of migration test fixtures.

### Android Keystore

The existing database key is wrapped by an Android Keystore AES-GCM key and stored under the app's no-backup directory. Preserve the current alias, file format, IV/tag layout, and failure behavior while porting. A lost wrapping key must not trigger creation of a new database key for an existing encrypted database.

Prefer a small C++ Android platform adapter using Qt's JNI bridge where practical. Keep Java/Kotlin glue minimal where framework APIs require it.

### Home-screen widget

The current widget is an Android AppWidgetProvider and uses RemoteViews. Preserve it as a thin Android framework entry point if the widget remains a product requirement. Move business rules and database operations behind the shared C++ core API. Do not duplicate prediction or persistence logic in the widget adapter.

If the requirement is literally zero Java/Kotlin source, the existing Android home-screen widget must be removed or redesigned; it cannot remain an ordinary AppWidgetProvider without an Android framework subclass.

### Encrypted backup

Move backup document validation and cryptographic operations behind the C++ application service. Keep the existing backup format and published test vectors compatible so old exports remain restorable. Do not change KDF parameters, salt/nonce sizes, or serialization format as an incidental part of the language migration.

## 8. Migration sequence

1. **Freeze behavior:** capture Rust engine golden fixtures, database fixtures, migration fixtures, and backup round-trip test vectors.
2. **Create the C++ core:** port domain types, date handling, math/statistics, and prediction modules. Compare results against Rust fixtures before switching callers.
3. **Port persistence and security:** implement SQLCipher access, schema migrations, Android Keystore key wrapping, and backup crypto. Prove compatibility with existing encrypted files and backup exports.
4. **Add application services:** expose dashboard, period logging, check-in, insights, and backup use cases through typed C++ APIs.
5. **Build the QML design system:** theme, shared controls, navigation shell, loading/error/empty states.
6. **Port each feature page:** Home, Calendar, Check-in, Insights. Keep behavior parity before visual polish.
7. **Port widget integration:** minimal Android receiver/bridge calling the shared native core.
8. **Remove the old stack:** delete Tauri, UniFFI, Rust runtime integration, Svelte, Vite, and browser fallback only after parity and migration tests pass.
9. **Harden release CI:** build signed APK/AAB, install the actual release APK on an emulator, launch it, verify that the process stays alive, exercise database/backup/widget paths, and retain logcat/native crash diagnostics.

## 9. Acceptance criteria

- Existing SQLCipher databases open without user-visible data loss.
- Existing encrypted backup exports restore successfully.
- New backup exports round-trip with known test vectors.
- Prediction and phase results match Rust reference fixtures within explicit numeric tolerances.
- All four product screens and widget behavior have feature parity.
- No cycle/domain calculations exist in QML.
- UI has one source of truth for theme tokens and reusable controls.
- CI tests the actual signed release artifact on an Android emulator, not just the debug APK.
- Native builds are reproducible for the pinned Qt/NDK/JDK/Gradle/AGP matrix.
- Release diagnostics distinguish Java startup failures, Qt/QML loading failures, JNI errors, and native C++ crashes.

## 10. Licensing checkpoint

Qt is dual-licensed. Open-source licensing options include LGPLv3 and GPLv3, and some modules are GPL-only in the open-source offering. Audit the exact Qt modules and tools selected for the app before shipping. Keep the dependency set to modules whose licensing obligations fit Miora's distribution model; do not add GPL-only modules accidentally.

Reference: https://doc.qt.io/qt-6/licensing.html
