use rusqlite::{Connection, Result};

const INITIAL_SCHEMA: &str = r#"
CREATE TABLE periods (
    id              INTEGER PRIMARY KEY,
    start_date      TEXT NOT NULL UNIQUE,
    end_date        TEXT,
    flow_intensity  INTEGER CHECK (flow_intensity BETWEEN 1 AND 3),
    created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_periods_start_date ON periods(start_date);

CREATE TABLE daily_checkins (
    id              INTEGER PRIMARY KEY,
    checkin_date    TEXT NOT NULL UNIQUE,
    mood_score      INTEGER NOT NULL CHECK (mood_score BETWEEN 1 AND 5),
    energy_score    INTEGER NOT NULL CHECK (energy_score BETWEEN 1 AND 5),
    created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE symptoms (
    checkin_id      INTEGER NOT NULL REFERENCES daily_checkins(id) ON DELETE CASCADE,
    symptom_code    TEXT NOT NULL,
    severity        INTEGER NOT NULL CHECK (severity BETWEEN 1 AND 3),
    PRIMARY KEY (checkin_id, symptom_code)
);
"#;

pub fn migrate(connection: &Connection) -> Result<()> {
    const LATEST_SCHEMA_VERSION: i32 = 4;
    let version: i32 = connection.query_row("PRAGMA user_version", [], |row| row.get(0))?;

    if version > LATEST_SCHEMA_VERSION {
        return Err(rusqlite::Error::InvalidParameterName(format!(
            "Database schema version {version} is newer than the maximum supported version {LATEST_SCHEMA_VERSION}."
        )));
    }

    if version < 1 {
        let has_legacy_period_table: bool = connection.query_row(
            "SELECT EXISTS(
                SELECT 1 FROM sqlite_master
                WHERE type = 'table' AND name = 'period_starts'
            )",
            [],
            |row| row.get(0),
        )?;

        connection.execute_batch("BEGIN IMMEDIATE;")?;

        if let Err(error) = connection.execute_batch(INITIAL_SCHEMA) {
            let _ = connection.execute_batch("ROLLBACK;");
            return Err(error);
        }

        if has_legacy_period_table
            && let Err(error) = connection.execute_batch(
                "
                INSERT OR IGNORE INTO periods (start_date)
                SELECT start_date FROM period_starts;

                DROP TABLE period_starts;
                ",
            )
        {
            let _ = connection.execute_batch("ROLLBACK;");
            return Err(error);
        }

        connection.execute_batch("PRAGMA user_version = 1; COMMIT;")?;
    }

    if version < 2 {
        connection.execute_batch(
            "
            BEGIN IMMEDIATE;

            ALTER TABLE periods
                ADD COLUMN last_bleeding_observation TEXT;

            ALTER TABLE periods
                ADD COLUMN bleeding_end_confirmed INTEGER NOT NULL DEFAULT 0
                CHECK (bleeding_end_confirmed IN (0, 1));

            UPDATE periods
            SET last_bleeding_observation = end_date,
                bleeding_end_confirmed = 1
            WHERE end_date IS NOT NULL;

            PRAGMA user_version = 2;
            COMMIT;
            ",
        )?;
    }

    if version < 3 {
        connection.execute_batch(
            r#"
            BEGIN IMMEDIATE;

            CREATE TABLE workspace_pages (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                title           TEXT NOT NULL,
                icon            TEXT NOT NULL DEFAULT '📄',
                parent_id       INTEGER REFERENCES workspace_pages(id) ON DELETE SET NULL,
                body_json       TEXT NOT NULL DEFAULT '{"type":"doc","content":[{"type":"paragraph"}]}',
                properties_json TEXT NOT NULL DEFAULT '{}',
                is_favorite     INTEGER NOT NULL DEFAULT 0 CHECK (is_favorite IN (0, 1)),
                is_archived     INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_pages_parent ON workspace_pages(parent_id);
            CREATE INDEX idx_workspace_pages_updated ON workspace_pages(is_archived, updated_at DESC);

            CREATE TABLE workspace_page_revisions (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                page_id         INTEGER NOT NULL REFERENCES workspace_pages(id) ON DELETE CASCADE,
                title           TEXT NOT NULL,
                body_json       TEXT NOT NULL,
                properties_json TEXT NOT NULL,
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_revisions_page ON workspace_page_revisions(page_id, created_at DESC);

            CREATE TABLE workspace_comments (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                page_id         INTEGER NOT NULL REFERENCES workspace_pages(id) ON DELETE CASCADE,
                parent_id       INTEGER REFERENCES workspace_comments(id) ON DELETE CASCADE,
                author_label    TEXT NOT NULL DEFAULT 'You',
                body            TEXT NOT NULL,
                is_resolved     INTEGER NOT NULL DEFAULT 0 CHECK (is_resolved IN (0, 1)),
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_comments_page ON workspace_comments(page_id, created_at);

            CREATE TABLE workspace_databases (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                title           TEXT NOT NULL,
                description     TEXT NOT NULL DEFAULT '',
                schema_json     TEXT NOT NULL DEFAULT '{"properties":[]}',
                is_archived     INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_database_rows (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                database_id     INTEGER NOT NULL REFERENCES workspace_databases(id) ON DELETE CASCADE,
                values_json     TEXT NOT NULL DEFAULT '{}',
                position        REAL NOT NULL DEFAULT 0,
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_rows_database ON workspace_database_rows(database_id, position);

            CREATE TABLE workspace_database_views (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                database_id     INTEGER NOT NULL REFERENCES workspace_databases(id) ON DELETE CASCADE,
                name            TEXT NOT NULL,
                view_type       TEXT NOT NULL DEFAULT 'table',
                config_json     TEXT NOT NULL DEFAULT '{}',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_canvas_nodes (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                page_id         INTEGER REFERENCES workspace_pages(id) ON DELETE SET NULL,
                title           TEXT NOT NULL DEFAULT '',
                body            TEXT NOT NULL DEFAULT '',
                x               REAL NOT NULL DEFAULT 0,
                y               REAL NOT NULL DEFAULT 0,
                width           REAL NOT NULL DEFAULT 280,
                height          REAL NOT NULL DEFAULT 180,
                color           TEXT NOT NULL DEFAULT 'default',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_canvas_edges (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                from_node_id    INTEGER NOT NULL REFERENCES workspace_canvas_nodes(id) ON DELETE CASCADE,
                to_node_id      INTEGER NOT NULL REFERENCES workspace_canvas_nodes(id) ON DELETE CASCADE,
                label           TEXT NOT NULL DEFAULT '',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                UNIQUE(from_node_id, to_node_id)
            );

            CREATE TABLE workspace_events (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                title           TEXT NOT NULL,
                description     TEXT NOT NULL DEFAULT '',
                starts_at       TEXT NOT NULL,
                ends_at         TEXT,
                color           TEXT NOT NULL DEFAULT 'default',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_reminders (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                title           TEXT NOT NULL,
                body            TEXT NOT NULL DEFAULT '',
                due_at          TEXT NOT NULL,
                completed_at    TEXT,
                notified_at     TEXT,
                notification_id INTEGER,
                repeat_rule_json TEXT NOT NULL DEFAULT '{}',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_notifications (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                title           TEXT NOT NULL,
                body            TEXT NOT NULL DEFAULT '',
                is_read         INTEGER NOT NULL DEFAULT 0 CHECK (is_read IN (0, 1)),
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_automations (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                name            TEXT NOT NULL,
                enabled         INTEGER NOT NULL DEFAULT 0 CHECK (enabled IN (0, 1)),
                trigger_json    TEXT NOT NULL DEFAULT '{}',
                actions_json    TEXT NOT NULL DEFAULT '[]',
                notification_id INTEGER,
                last_run_at     TEXT,
                next_run_at     TEXT,
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_automation_runs (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                automation_id   INTEGER NOT NULL REFERENCES workspace_automations(id) ON DELETE CASCADE,
                status          TEXT NOT NULL,
                result_json     TEXT NOT NULL DEFAULT '[]',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_forms (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                title           TEXT NOT NULL,
                description     TEXT NOT NULL DEFAULT '',
                schema_json     TEXT NOT NULL DEFAULT '{"fields":[]}',
                is_enabled      INTEGER NOT NULL DEFAULT 1 CHECK (is_enabled IN (0, 1)),
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_form_submissions (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                form_id         INTEGER NOT NULL REFERENCES workspace_forms(id) ON DELETE CASCADE,
                values_json     TEXT NOT NULL DEFAULT '{}',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_templates (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                name            TEXT NOT NULL,
                description     TEXT NOT NULL DEFAULT '',
                template_json   TEXT NOT NULL DEFAULT '{}',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE workspace_attachments (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                page_id         INTEGER NOT NULL REFERENCES workspace_pages(id) ON DELETE CASCADE,
                filename        TEXT NOT NULL,
                mime_type       TEXT NOT NULL,
                content         BLOB NOT NULL,
                byte_length     INTEGER NOT NULL CHECK (byte_length >= 0),
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_attachments_page ON workspace_attachments(page_id);

            CREATE TABLE workspace_activity (
                id              INTEGER PRIMARY KEY AUTOINCREMENT,
                event_type      TEXT NOT NULL,
                entity_type     TEXT NOT NULL,
                entity_id       INTEGER NOT NULL,
                details_json    TEXT NOT NULL DEFAULT '{}',
                created_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_activity_created ON workspace_activity(created_at DESC);

            CREATE TABLE workspace_settings (
                setting_key     TEXT PRIMARY KEY,
                value_json      TEXT NOT NULL,
                updated_at      TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            PRAGMA user_version = 3;
            COMMIT;
            "#,
        )?;
    }


    if version < 4 {
        connection.execute_batch(
            r#"
            BEGIN IMMEDIATE;

            CREATE TABLE workspace_note_review_state (
                page_id INTEGER PRIMARY KEY REFERENCES workspace_pages(id) ON DELETE CASCADE,
                last_reviewed_at TEXT,
                next_review_at TEXT NOT NULL,
                interval_days INTEGER NOT NULL DEFAULT 7,
                review_count INTEGER NOT NULL DEFAULT 0
            );
            CREATE INDEX idx_workspace_review_due
                ON workspace_note_review_state(next_review_at);

            CREATE TABLE workspace_note_reflections (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                page_id INTEGER NOT NULL REFERENCES workspace_pages(id) ON DELETE CASCADE,
                rating TEXT NOT NULL CHECK (rating IN ('again', 'hard', 'good', 'easy')),
                reflection TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_reflections_page
                ON workspace_note_reflections(page_id, created_at DESC);

            CREATE TABLE workspace_achievements (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                description TEXT NOT NULL DEFAULT '',
                icon TEXT NOT NULL DEFAULT '🏆',
                achieved_at TEXT NOT NULL,
                page_id INTEGER REFERENCES workspace_pages(id) ON DELETE SET NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );
            CREATE INDEX idx_workspace_achievements_date
                ON workspace_achievements(achieved_at DESC, created_at DESC);
            CREATE INDEX idx_workspace_achievements_page
                ON workspace_achievements(page_id);

            PRAGMA user_version = 4;
            COMMIT;
            "#,
        )?;
    }

    Ok(())
}
