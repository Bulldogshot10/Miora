# Miora Superapp: local Pairspace migration

## Product direction

Miora is a modular, offline-first Android application. The existing Cycle module remains a local health-data feature. Pairspace becomes the Workspace module inside the same application.

This migration is **local-only**. The Miora APK must not depend on Cloudflare Workers, Cloudflare Access, D1, remote authentication, remote APIs, or a hosted collaboration service.

## Device architecture

- **Application shell:** Miora Svelte 5 + Tauri v2.
- **Domain and persistence:** Rust.
- **Storage:** the existing SQLCipher-encrypted SQLite database, with its key protected by Android Keystore on Android.
- **Workspace UI:** local Svelte screens and components. Pairspace React components may be ported incrementally, but no remote JavaScript or web-hosted application is loaded.
- **Cycle module:** existing Rust prediction and cycle repositories remain separate from Workspace queries.
- **AI:** future integration is limited to a local inference runtime and local model files. No prompt, note, document, or attachment is sent to a provider over the network.
- **Release networking:** retain Miora's current no-INTERNET Android release policy.

## Feature migration map

| Pairspace capability | Miora local implementation |
|---|---|
| Pages and nested pages | SQLCipher-backed workspace pages with parent relationships |
| Rich text editor | Local Tiptap-compatible document model, then native Svelte editor interactions |
| Revision history | Local page revision snapshots |
| Comments and annotations | Local comments attached to pages |
| Properties, tags, aliases | Local JSON properties and searchable metadata |
| Markdown Vault and daily notes | Local Markdown import/export and date-keyed notes |
| Wiki links, backlinks, graph | Local link index derived from page content |
| Databases and typed properties | Local collections, rows, schemas, and saved views |
| Formulas, relations, rollups | Local deterministic evaluator and transactional recalculation |
| Canvas | Local nodes, edges, positions, and page references |
| Calendar and reminders | Local event/reminder records and Android notifications |
| Inbox | Local notification/event inbox |
| Automations | Local trigger/action engine with an allowlisted set of on-device actions |
| Forms | Local form definitions and submissions |
| Templates | Local template records and page/database generation |
| Attachments | Files stored as encrypted SQLite BLOBs initially; external file storage can be evaluated later |
| Workspace backup | A separate encrypted full-workspace export/import format |
| AI Q&A and editing | Local model only, with explicit user-selected local model and context scope |

## Features that change under a local-only model

Pairspace was designed as a shared workspace for multiple Cloudflare Access identities. That server-backed model is deliberately not carried into Miora.

- The app has a local owner profile and local workspace data. It does not perform remote account sign-in.
- Live multi-device collaboration and remote presence are not available in the offline architecture. Local revisions and user-controlled export/import preserve the useful individual workflows.
- Published public pages and Access-protected links are removed from the local-only build.
- Webhooks and third-party integrations are not executed by local automations. Local automations are limited to explicit on-device actions.
- Remote AI providers are removed. AI features remain unavailable until a local inference runtime is connected.
- Existing Pairspace data needs a one-time export from the old deployment and an explicit local import path. No silent background migration is performed.

## Privacy boundaries

- Cycle tables remain owned by the existing Cycle repository and are never queried by Workspace commands.
- Workspace search searches only Workspace tables.
- Local AI context retrieval must be scoped to Workspace unless the user explicitly selects another source in a future feature.
- Android release must continue to omit the INTERNET permission.
- Browser preview may use localStorage as a development fallback, matching the existing Miora preview model. Native Android and desktop builds use the encrypted SQLite store.

## Current implementation slice

- Schema version 3 adds local tables for pages, revisions, comments, databases/rows/views, Canvas nodes/edges, events, reminders, notifications, automations/runs, forms/submissions, templates, attachments, activity, and settings.
- Rust WorkspaceRepository implements page list/get/create/save/search/favorite/archive/delete.
- Tauri exposes local commands for those page operations.
- The Svelte shell now has Cycle and Workspace modules.
- WorkspaceScreen implements local page list, search, text editing, saving, favorites, archive, and delete.

This is the foundation, not feature parity. Each remaining feature must be wired end-to-end to the encrypted local store and covered by tests before it is called implemented.

## Next milestones

1. Complete local page editor: block operations, properties, Markdown conversion, links, Vault, revisions, comments, attachments.
2. Implement local database engine: property types, safe formulas, relations, rollups, filters, and views.
3. Implement Canvas, graph, calendar, reminders, inbox, local automations, forms, and templates.
4. Add encrypted Workspace backup/import and a one-time Pairspace export importer.
5. Connect optional on-device AI and evaluate Android model/runtime constraints.
6. Run Rust tests, Svelte checks, desktop build, Android build, and device-level offline tests.
