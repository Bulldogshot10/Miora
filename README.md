# Miora

**Understand your rhythm. Organize your life.**

Miora is a private, offline-first app that brings menstrual cycle tracking and a personal workspace into one place. Track your cycle, write notes, organize projects, and plan your days. Your data stays on your device. The interface supports light and dark themes and is designed for mobile screens.

## Features

### Cycle

- **Cycle overview:** See your current cycle day, period history, average cycle length, and a personal estimate of your next period window.
- **Period calendar:** Log period start and end dates, and view your history alongside daily check-ins.
- **Daily check-ins:** Record your mood, energy, and symptoms. The Android home-screen widget lets you save a check-in without opening the app.
- **Cycle insights:** Explore your cycle history and estimated cycle phases as you build a personal record.
- **Encrypted backup:** Export and restore your period history and check-ins with a passphrase-protected backup.

### Workspace

A private space for notes, ideas, planning, and everyday organization.

- **Pages and notes:** Create pages and subpages, write in Markdown, make daily notes, add tags and aliases, search your content, and favorite important pages. Import and export Markdown files.
- **Comments and revision history:** Leave comments on notes, mark them resolved, browse previous versions, and restore an earlier version.
- **Databases:** Build collections with custom text, number, date, checkbox, select, and formula properties. Switch between table, board, and list views, search rows, and export to CSV.
- **Canvas:** Arrange idea cards freely and connect related ideas to build a visual knowledge board.
- **Calendar:** Plan events and keep their details in a local calendar.
- **Reminders:** Create one-time or repeating reminders, then receive Android notifications at the scheduled time, even when Miora is closed.
- **Automations:** Set up scheduled notification actions, choose a repeat schedule, run them immediately, or pause and resume them.
- **Forms and templates:** Create forms with your own questions and save submissions. Turn reusable templates into new pages.
- **Review notes:** Revisit older notes, write reflections, and choose when you want to review them again.
- **Your progress:** Look back on writing activity, saved versions, reflections, and personal achievements.
- **Archive and inbox:** Restore archived notes and databases, manage local notifications, and keep track of workspace activity.

## Private by design

Miora does not need an account, cloud service, or analytics. On Android, your data is stored in an encrypted local database protected by Android Keystore. Cycle data stays separate from Workspace content. The Android release does not require internet access.

Miora is designed for personal, on-device use. Cloud sync, live multi-device collaboration, remote publishing, third-party integrations, and AI features are not included.

## Development

<details>
<summary><strong>Run the web preview</strong></summary>

Requires Node.js and npm.

```sh
cd web
npm ci
npm run dev
```

Open the local URL shown in the terminal. The browser preview uses that browser's local storage and is separate from the native Android database.

</details>

<details>
<summary><strong>Build for Android</strong></summary>

Requires Android Studio, Java 17, Android SDK Platform 36, and Android NDK r30.

```sh
cd web
npm ci
npm run tauri:android:init
npm run tauri:android:build
```

The APK is generated under `web/src-tauri/gen/android/app/build/outputs/apk/`. Miora supports Android 8.0 (API 26) and newer.

</details>

<details>
<summary><strong>Run the desktop app</strong></summary>

Install the platform prerequisites from the [Tauri v2 documentation](https://v2.tauri.app/), then run:

```sh
cd web
npm ci
npm run tauri -- dev
```

</details>

## License

MIT
