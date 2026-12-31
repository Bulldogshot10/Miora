use rusqlite::{OptionalExtension, params};

use crate::storage::database::Database;

#[derive(Debug, Clone)]
pub struct WorkspacePageRecord {
    pub id: i64,
    pub title: String,
    pub icon: String,
    pub parent_id: Option<i64>,
    pub body_json: String,
    pub properties_json: String,
    pub is_favorite: bool,
    pub is_archived: bool,
    pub created_at: String,
    pub updated_at: String,
}

pub struct WorkspaceRepository {
    database: Database,
}

#[derive(Debug, Clone)]
pub struct WorkspaceNoteReviewRecord {
    pub id: i64,
    pub page_id: i64,
    pub title: String,
    pub icon: String,
    pub created_at: String,
    pub updated_at: String,
    pub last_reviewed_at: Option<String>,
    pub next_review_at: String,
    pub interval_days: i64,
    pub review_count: i64,
}
#[derive(Debug, Clone)]
pub struct WorkspaceNoteReflectionRecord {
    pub id: i64,
    pub page_id: i64,
    pub rating: String,
    pub reflection: String,
    pub created_at: String,
}
#[derive(Debug, Clone)]
pub struct WorkspaceNoteReviewStateRecord {
    pub page_id: i64,
    pub last_reviewed_at: String,
    pub next_review_at: String,
    pub interval_days: i64,
    pub review_count: i64,
}
#[derive(Debug, Clone)]
pub struct WorkspaceAchievementRecord {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub icon: String,
    pub achieved_at: String,
    pub page_id: Option<i64>,
    pub page_title: Option<String>,
    pub created_at: String,
}
#[derive(Debug, Clone)]
pub struct WorkspaceProgressEventRecord {
    pub id: i64,
    pub event_type: String,
    pub resource_id: i64,
    pub page_title: Option<String>,
    pub page_icon: Option<String>,
    pub created_at: String,
    pub edit_count: i64,
}
#[derive(Debug, Clone)]
pub struct WorkspaceProgressStatsRecord {
    pub notes: i64,
    pub writing_sessions: i64,
    pub writing_days: i64,
    pub reflections: i64,
    pub revisions: i64,
    pub achievements: i64,
}
#[derive(Debug, Clone)]
pub struct WorkspaceProgressRecord {
    pub events: Vec<WorkspaceProgressEventRecord>,
    pub achievements: Vec<WorkspaceAchievementRecord>,
    pub stats: WorkspaceProgressStatsRecord,
}

impl WorkspaceRepository {
    pub fn open(path: &std::path::Path, key: &[u8]) -> Result<Self, Box<dyn std::error::Error>> {
        Ok(Self {
            database: Database::open(path, key)?,
        })
    }

    pub fn list_pages(&self) -> Result<Vec<WorkspacePageRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, icon, parent_id, body_json, properties_json,
                    is_favorite, is_archived, created_at, updated_at
             FROM workspace_pages
             WHERE is_archived = 0
             ORDER BY is_favorite DESC, updated_at DESC, id DESC
             LIMIT 500",
        )?;
        let rows = statement.query_map([], Self::map_page)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn get_page(
        &self,
        id: i64,
    ) -> Result<Option<WorkspacePageRecord>, Box<dyn std::error::Error>> {
        self.database
            .connection()
            .query_row(
                "SELECT id, title, icon, parent_id, body_json, properties_json,
                        is_favorite, is_archived, created_at, updated_at
                 FROM workspace_pages WHERE id = ?1",
                params![id],
                Self::map_page,
            )
            .optional()
            .map_err(Into::into)
    }

    pub fn create_page(
        &self,
        title: &str,
        parent_id: Option<i64>,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_title(title)?;
        let transaction = self.database.connection().unchecked_transaction()?;

        if let Some(parent_id) = parent_id {
            let parent_exists: bool = transaction.query_row(
                "SELECT EXISTS(SELECT 1 FROM workspace_pages WHERE id = ?1 AND is_archived = 0)",
                params![parent_id],
                |row| row.get(0),
            )?;
            if !parent_exists {
                return Err("The parent page does not exist.".into());
            }
        }

        transaction.execute(
            "INSERT INTO workspace_pages (title, parent_id) VALUES (?1, ?2)",
            params![title, parent_id],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('page.created', 'page', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn save_page(
        &self,
        id: i64,
        title: &str,
        icon: &str,
        body_json: &str,
        properties_json: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let title = validate_title(title)?;
        let icon = validate_icon(icon)?;
        validate_json_object(body_json, "Page content")?;
        validate_json_object(properties_json, "Page properties")?;

        let transaction = self.database.connection().unchecked_transaction()?;
        let previous = transaction
            .query_row(
                "SELECT title, body_json, properties_json
                 FROM workspace_pages WHERE id = ?1",
                params![id],
                |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                    ))
                },
            )
            .optional()?;

        let Some((old_title, old_body, old_properties)) = previous else {
            return Err("The page could not be found.".into());
        };

        let changed =
            old_title != title || old_body != body_json || old_properties != properties_json;
        if changed {
            transaction.execute(
                "INSERT INTO workspace_page_revisions
                    (page_id, title, body_json, properties_json)
                 VALUES (?1, ?2, ?3, ?4)",
                params![id, old_title, old_body, old_properties],
            )?;
            transaction.execute(
                "DELETE FROM workspace_page_revisions
                 WHERE id IN (
                    SELECT id FROM workspace_page_revisions
                    WHERE page_id = ?1
                    ORDER BY created_at DESC, id DESC
                    LIMIT -1 OFFSET 50
                 )",
                params![id],
            )?;
        }

        transaction.execute(
            "UPDATE workspace_pages
             SET title = ?1, icon = ?2, body_json = ?3, properties_json = ?4,
                 updated_at = CURRENT_TIMESTAMP
             WHERE id = ?5",
            params![title, icon, body_json, properties_json, id],
        )?;
        if changed {
            transaction.execute(
                "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
                 VALUES ('page.updated', 'page', ?1)",
                params![id],
            )?;
        }
        transaction.commit()?;
        Ok(())
    }

    pub fn set_favorite(&self, id: i64, favorite: bool) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_pages
             SET is_favorite = ?1, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?2 AND is_archived = 0",
            params![if favorite { 1_i64 } else { 0_i64 }, id],
        )?;
        if changed == 0 {
            return Err("The page could not be found.".into());
        }
        Ok(())
    }

    pub fn archive_page(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let changed = transaction.execute(
            "UPDATE workspace_pages SET is_archived = 1, updated_at = CURRENT_TIMESTAMP WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The page could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('page.archived', 'page', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn delete_page(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let deleted =
            transaction.execute("DELETE FROM workspace_pages WHERE id = ?1", params![id])?;
        if deleted == 0 {
            return Err("The page could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('page.deleted', 'page', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn list_archived_pages(
        &self,
    ) -> Result<Vec<WorkspacePageRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, icon, parent_id, body_json, properties_json, is_favorite,
                    is_archived, created_at, updated_at
             FROM workspace_pages WHERE is_archived = 1
             ORDER BY updated_at DESC, id DESC LIMIT 500",
        )?;
        let rows = statement.query_map([], Self::map_page)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn restore_page(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let changed = transaction.execute(
            "UPDATE workspace_pages SET is_archived = 0, updated_at = CURRENT_TIMESTAMP WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The archived page could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('page.restored', 'page', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn search_pages(
        &self,
        query: &str,
    ) -> Result<Vec<WorkspacePageRecord>, Box<dyn std::error::Error>> {
        let query = query.trim();
        if query.is_empty() {
            return self.list_pages();
        }
        if query.chars().count() > 120 {
            return Err("Search query is too long.".into());
        }

        let mut statement = self.database.connection().prepare(
            "SELECT id, title, icon, parent_id, body_json, properties_json,
                    is_favorite, is_archived, created_at, updated_at
             FROM workspace_pages
             WHERE is_archived = 0
               AND (instr(lower(title), lower(?1)) > 0
                 OR instr(lower(body_json), lower(?1)) > 0
                 OR instr(lower(properties_json), lower(?1)) > 0)
             ORDER BY is_favorite DESC, updated_at DESC
             LIMIT 100",
        )?;
        let rows = statement.query_map(params![query], Self::map_page)?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }
}

#[derive(Debug, Clone)]
pub struct WorkspaceFormRecord {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub schema_json: String,
    pub is_enabled: bool,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceFormSubmissionRecord {
    pub id: i64,
    pub form_id: i64,
    pub values_json: String,
    pub created_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceTemplateRecord {
    pub id: i64,
    pub name: String,
    pub description: String,
    pub template_json: String,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceEventRecord {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub starts_at: String,
    pub ends_at: Option<String>,
    pub color: String,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceCanvasNodeRecord {
    pub id: i64,
    pub page_id: Option<i64>,
    pub title: String,
    pub body: String,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    pub color: String,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceCanvasEdgeRecord {
    pub id: i64,
    pub from_node_id: i64,
    pub to_node_id: i64,
    pub label: String,
    pub created_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceDatabaseRecord {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub schema_json: String,
    pub is_archived: bool,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceDatabaseRowRecord {
    pub id: i64,
    pub database_id: i64,
    pub values_json: String,
    pub position: f64,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceDatabaseViewRecord {
    pub id: i64,
    pub database_id: i64,
    pub name: String,
    pub view_type: String,
    pub config_json: String,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspacePageRevisionRecord {
    pub id: i64,
    pub page_id: i64,
    pub title: String,
    pub body_json: String,
    pub properties_json: String,
    pub created_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceCommentRecord {
    pub id: i64,
    pub page_id: i64,
    pub parent_id: Option<i64>,
    pub author_label: String,
    pub body: String,
    pub is_resolved: bool,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceReminderRecord {
    pub id: i64,
    pub title: String,
    pub body: String,
    pub due_at: String,
    pub completed_at: Option<String>,
    pub repeat_rule_json: String,
    pub notification_id: Option<i64>,
    pub created_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceAutomationRecord {
    pub id: i64,
    pub name: String,
    pub enabled: bool,
    pub trigger_json: String,
    pub actions_json: String,
    pub notification_id: Option<i64>,
    pub last_run_at: Option<String>,
    pub next_run_at: Option<String>,
    pub created_at: String,
    pub updated_at: String,
}

#[derive(Debug, Clone)]
pub struct WorkspaceNotificationRecord {
    pub id: i64,
    pub title: String,
    pub body: String,
    pub is_read: bool,
    pub created_at: String,
}

impl WorkspaceRepository {
    pub fn list_forms(&self) -> Result<Vec<WorkspaceFormRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, description, schema_json, is_enabled, created_at, updated_at
             FROM workspace_forms ORDER BY updated_at DESC, id DESC LIMIT 200",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceFormRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                description: row.get(2)?,
                schema_json: row.get(3)?,
                is_enabled: row.get::<_, i64>(4)? != 0,
                created_at: row.get(5)?,
                updated_at: row.get(6)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_form(
        &self,
        title: &str,
        description: &str,
        schema_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Form title", 120)?;
        let description = validate_text_allow_empty(description, "Form description", 1000)?;
        validate_json_object(schema_json, "Form schema")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        transaction.execute(
            "INSERT INTO workspace_forms (title, description, schema_json)
             VALUES (?1, ?2, ?3)",
            params![title, description, schema_json],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('form.created', 'form', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn set_form_enabled(
        &self,
        id: i64,
        enabled: bool,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_forms
             SET is_enabled = ?1, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?2",
            params![if enabled { 1_i64 } else { 0_i64 }, id],
        )?;
        if changed == 0 {
            return Err("The form could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_form(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self
            .database
            .connection()
            .execute("DELETE FROM workspace_forms WHERE id = ?1", params![id])?;
        if changed == 0 {
            return Err("The form could not be found.".into());
        }
        Ok(())
    }

    pub fn submit_form(
        &self,
        form_id: i64,
        values_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        validate_json_object(values_json, "Form submission")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        let enabled: Option<i64> = transaction
            .query_row(
                "SELECT is_enabled FROM workspace_forms WHERE id = ?1",
                params![form_id],
                |row| row.get(0),
            )
            .optional()?;
        if enabled != Some(1) {
            return Err("This form is unavailable or disabled.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_form_submissions (form_id, values_json)
             VALUES (?1, ?2)",
            params![form_id, values_json],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('form.submitted', 'form_submission', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn list_form_submissions(
        &self,
        form_id: i64,
    ) -> Result<Vec<WorkspaceFormSubmissionRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, form_id, values_json, created_at
             FROM workspace_form_submissions
             WHERE form_id = ?1 ORDER BY created_at DESC, id DESC LIMIT 1000",
        )?;
        let rows = statement.query_map(params![form_id], |row| {
            Ok(WorkspaceFormSubmissionRecord {
                id: row.get(0)?,
                form_id: row.get(1)?,
                values_json: row.get(2)?,
                created_at: row.get(3)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn list_templates(
        &self,
    ) -> Result<Vec<WorkspaceTemplateRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, name, description, template_json, created_at, updated_at
             FROM workspace_templates ORDER BY updated_at DESC, id DESC LIMIT 300",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceTemplateRecord {
                id: row.get(0)?,
                name: row.get(1)?,
                description: row.get(2)?,
                template_json: row.get(3)?,
                created_at: row.get(4)?,
                updated_at: row.get(5)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_template(
        &self,
        name: &str,
        description: &str,
        template_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let name = validate_text(name, "Template name", 120)?;
        let description = validate_text_allow_empty(description, "Template description", 1000)?;
        validate_json_object(template_json, "Template data")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        transaction.execute(
            "INSERT INTO workspace_templates (name, description, template_json)
             VALUES (?1, ?2, ?3)",
            params![name, description, template_json],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('template.created', 'template', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn delete_template(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self
            .database
            .connection()
            .execute("DELETE FROM workspace_templates WHERE id = ?1", params![id])?;
        if changed == 0 {
            return Err("The template could not be found.".into());
        }
        Ok(())
    }

    pub fn list_events(
        &self,
        from: Option<&str>,
        to: Option<&str>,
    ) -> Result<Vec<WorkspaceEventRecord>, Box<dyn std::error::Error>> {
        let from = from
            .map(|value| {
                validate_timestamp(value, "Event range start")
                    .map(|timestamp| timestamp.to_string())
            })
            .transpose()?;
        let to = to
            .map(|value| {
                validate_timestamp(value, "Event range end").map(|timestamp| timestamp.to_string())
            })
            .transpose()?;
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, description, starts_at, ends_at, color, created_at, updated_at
             FROM workspace_events
             WHERE (?1 IS NULL OR julianday(COALESCE(ends_at, starts_at)) >= julianday(?1))
               AND (?2 IS NULL OR julianday(starts_at) <= julianday(?2))
             ORDER BY julianday(starts_at) ASC, id ASC
             LIMIT 2000",
        )?;
        let rows = statement.query_map(params![from, to], |row| {
            Ok(WorkspaceEventRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                description: row.get(2)?,
                starts_at: row.get(3)?,
                ends_at: row.get(4)?,
                color: row.get(5)?,
                created_at: row.get(6)?,
                updated_at: row.get(7)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_event(
        &self,
        title: &str,
        description: &str,
        starts_at: &str,
        ends_at: Option<&str>,
        color: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Event title", 160)?;
        let description = validate_text_allow_empty(description, "Event description", 4_000)?;
        let start_timestamp = validate_timestamp(starts_at, "Event start")?;
        let end_timestamp = ends_at
            .map(|value| validate_timestamp(value, "Event end"))
            .transpose()?;
        if end_timestamp
            .as_ref()
            .is_some_and(|end| end <= &start_timestamp)
        {
            return Err("Event end must be later than its start.".into());
        }
        let starts_at = start_timestamp.to_string();
        let ends_at = end_timestamp.map(|value| value.to_string());
        let color = validate_canvas_color(color)?;
        let transaction = self.database.connection().unchecked_transaction()?;
        transaction.execute(
            "INSERT INTO workspace_events (title, description, starts_at, ends_at, color)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![title, description, starts_at, ends_at, color],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('event.created', 'event', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn save_event(
        &self,
        id: i64,
        title: &str,
        description: &str,
        starts_at: &str,
        ends_at: Option<&str>,
        color: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let title = validate_text(title, "Event title", 160)?;
        let description = validate_text_allow_empty(description, "Event description", 4_000)?;
        let start_timestamp = validate_timestamp(starts_at, "Event start")?;
        let end_timestamp = ends_at
            .map(|value| validate_timestamp(value, "Event end"))
            .transpose()?;
        if end_timestamp
            .as_ref()
            .is_some_and(|end| end <= &start_timestamp)
        {
            return Err("Event end must be later than its start.".into());
        }
        let starts_at = start_timestamp.to_string();
        let ends_at = end_timestamp.map(|value| value.to_string());
        let color = validate_canvas_color(color)?;
        let changed = self.database.connection().execute(
            "UPDATE workspace_events
             SET title = ?1, description = ?2, starts_at = ?3, ends_at = ?4,
                 color = ?5, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?6",
            params![title, description, starts_at, ends_at, color, id],
        )?;
        if changed == 0 {
            return Err("The event could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_event(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self
            .database
            .connection()
            .execute("DELETE FROM workspace_events WHERE id = ?1", params![id])?;
        if changed == 0 {
            return Err("The event could not be found.".into());
        }
        Ok(())
    }

    pub fn list_canvas_nodes(
        &self,
    ) -> Result<Vec<WorkspaceCanvasNodeRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, page_id, title, body, x, y, width, height, color, created_at, updated_at
             FROM workspace_canvas_nodes ORDER BY id ASC LIMIT 2000",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceCanvasNodeRecord {
                id: row.get(0)?,
                page_id: row.get(1)?,
                title: row.get(2)?,
                body: row.get(3)?,
                x: row.get(4)?,
                y: row.get(5)?,
                width: row.get(6)?,
                height: row.get(7)?,
                color: row.get(8)?,
                created_at: row.get(9)?,
                updated_at: row.get(10)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_canvas_node(
        &self,
        page_id: Option<i64>,
        title: &str,
        body: &str,
        x: f64,
        y: f64,
        color: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Canvas card title", 160)?;
        let body = validate_text_allow_empty(body, "Canvas card body", 8_000)?;
        let color = validate_canvas_color(color)?;
        if !x.is_finite() || !y.is_finite() || x.abs() > 100_000.0 || y.abs() > 100_000.0 {
            return Err("Canvas coordinates are outside the supported range.".into());
        }
        let transaction = self.database.connection().unchecked_transaction()?;
        if let Some(page_id) = page_id {
            let page_exists: bool = transaction.query_row(
                "SELECT EXISTS(SELECT 1 FROM workspace_pages WHERE id = ?1 AND is_archived = 0)",
                params![page_id],
                |row| row.get(0),
            )?;
            if !page_exists {
                return Err("The linked page could not be found.".into());
            }
        }
        transaction.execute(
            "INSERT INTO workspace_canvas_nodes (page_id, title, body, x, y, color)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![page_id, title, body, x, y, color],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('canvas.node_created', 'canvas_node', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn save_canvas_node(
        &self,
        id: i64,
        title: &str,
        body: &str,
        x: f64,
        y: f64,
        color: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let title = validate_text(title, "Canvas card title", 160)?;
        let body = validate_text_allow_empty(body, "Canvas card body", 8_000)?;
        let color = validate_canvas_color(color)?;
        if !x.is_finite() || !y.is_finite() || x.abs() > 100_000.0 || y.abs() > 100_000.0 {
            return Err("Canvas coordinates are outside the supported range.".into());
        }
        let changed = self.database.connection().execute(
            "UPDATE workspace_canvas_nodes
             SET title = ?1, body = ?2, x = ?3, y = ?4, color = ?5,
                 updated_at = CURRENT_TIMESTAMP
             WHERE id = ?6",
            params![title, body, x, y, color, id],
        )?;
        if changed == 0 {
            return Err("The Canvas card could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_canvas_node(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "DELETE FROM workspace_canvas_nodes WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The Canvas card could not be found.".into());
        }
        Ok(())
    }

    pub fn list_canvas_edges(
        &self,
    ) -> Result<Vec<WorkspaceCanvasEdgeRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, from_node_id, to_node_id, label, created_at
             FROM workspace_canvas_edges ORDER BY id ASC LIMIT 5000",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceCanvasEdgeRecord {
                id: row.get(0)?,
                from_node_id: row.get(1)?,
                to_node_id: row.get(2)?,
                label: row.get(3)?,
                created_at: row.get(4)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_canvas_edge(
        &self,
        from_node_id: i64,
        to_node_id: i64,
        label: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        if from_node_id == to_node_id {
            return Err("A Canvas card cannot connect to itself.".into());
        }
        let label = validate_text_allow_empty(label, "Canvas connection label", 120)?;
        let transaction = self.database.connection().unchecked_transaction()?;
        let count: i64 = transaction.query_row(
            "SELECT COUNT(*) FROM workspace_canvas_nodes WHERE id IN (?1, ?2)",
            params![from_node_id, to_node_id],
            |row| row.get(0),
        )?;
        if count != 2 {
            return Err("Both Canvas cards must exist before connecting them.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_canvas_edges (from_node_id, to_node_id, label)
             VALUES (?1, ?2, ?3)",
            params![from_node_id, to_node_id, label],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.commit()?;
        Ok(id)
    }

    pub fn delete_canvas_edge(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "DELETE FROM workspace_canvas_edges WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The Canvas connection could not be found.".into());
        }
        Ok(())
    }

    pub fn list_databases(
        &self,
    ) -> Result<Vec<WorkspaceDatabaseRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, description, schema_json, is_archived, created_at, updated_at
             FROM workspace_databases
             WHERE is_archived = 0
             ORDER BY updated_at DESC, id DESC
             LIMIT 200",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceDatabaseRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                description: row.get(2)?,
                schema_json: row.get(3)?,
                is_archived: row.get::<_, i64>(4)? != 0,
                created_at: row.get(5)?,
                updated_at: row.get(6)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn list_archived_databases(
        &self,
    ) -> Result<Vec<WorkspaceDatabaseRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, description, schema_json, is_archived, created_at, updated_at
             FROM workspace_databases WHERE is_archived = 1
             ORDER BY updated_at DESC, id DESC LIMIT 200",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceDatabaseRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                description: row.get(2)?,
                schema_json: row.get(3)?,
                is_archived: row.get::<_, i64>(4)? != 0,
                created_at: row.get(5)?,
                updated_at: row.get(6)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn restore_database(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let changed = transaction.execute(
            "UPDATE workspace_databases SET is_archived = 0, updated_at = CURRENT_TIMESTAMP WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The archived database could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('database.restored', 'database', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn delete_database(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let deleted =
            transaction.execute("DELETE FROM workspace_databases WHERE id = ?1", params![id])?;
        if deleted == 0 {
            return Err("The database could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('database.deleted', 'database', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn create_database(
        &self,
        title: &str,
        description: &str,
        schema_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Database title", 120)?;
        let description = validate_text_allow_empty(description, "Database description", 1_000)?;
        validate_json_object(schema_json, "Database schema")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        transaction.execute(
            "INSERT INTO workspace_databases (title, description, schema_json)
             VALUES (?1, ?2, ?3)",
            params![title, description, schema_json],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_database_views (database_id, name, view_type, config_json)
             VALUES (?1, 'Table', 'table', '{}')",
            params![id],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('database.created', 'database', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn save_database(
        &self,
        id: i64,
        title: &str,
        description: &str,
        schema_json: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let title = validate_text(title, "Database title", 120)?;
        let description = validate_text_allow_empty(description, "Database description", 1_000)?;
        validate_json_object(schema_json, "Database schema")?;
        let changed = self.database.connection().execute(
            "UPDATE workspace_databases
             SET title = ?1, description = ?2, schema_json = ?3,
                 updated_at = CURRENT_TIMESTAMP
             WHERE id = ?4 AND is_archived = 0",
            params![title, description, schema_json, id],
        )?;
        if changed == 0 {
            return Err("The database could not be found.".into());
        }
        Ok(())
    }

    pub fn archive_database(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let changed = transaction.execute(
            "UPDATE workspace_databases SET is_archived = 1, updated_at = CURRENT_TIMESTAMP WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The database could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('database.archived', 'database', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn list_database_rows(
        &self,
        database_id: i64,
    ) -> Result<Vec<WorkspaceDatabaseRowRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, database_id, values_json, position, created_at, updated_at
             FROM workspace_database_rows
             WHERE database_id = ?1
             ORDER BY position ASC, id ASC
             LIMIT 10_000",
        )?;
        let rows = statement.query_map(params![database_id], |row| {
            Ok(WorkspaceDatabaseRowRecord {
                id: row.get(0)?,
                database_id: row.get(1)?,
                values_json: row.get(2)?,
                position: row.get(3)?,
                created_at: row.get(4)?,
                updated_at: row.get(5)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_database_row(
        &self,
        database_id: i64,
        values_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        validate_json_object(values_json, "Database row values")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        let exists: bool = transaction.query_row(
            "SELECT EXISTS(SELECT 1 FROM workspace_databases WHERE id = ?1 AND is_archived = 0)",
            params![database_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err("The database could not be found.".into());
        }
        let position: f64 = transaction.query_row(
            "SELECT COALESCE(MAX(position), -1) + 1
             FROM workspace_database_rows WHERE database_id = ?1",
            params![database_id],
            |row| row.get(0),
        )?;
        transaction.execute(
            "INSERT INTO workspace_database_rows (database_id, values_json, position)
             VALUES (?1, ?2, ?3)",
            params![database_id, values_json, position],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('database.row_created', 'database_row', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn save_database_row(
        &self,
        id: i64,
        values_json: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        validate_json_object(values_json, "Database row values")?;
        let changed = self.database.connection().execute(
            "UPDATE workspace_database_rows
             SET values_json = ?1, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?2",
            params![values_json, id],
        )?;
        if changed == 0 {
            return Err("The database row could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_database_row(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "DELETE FROM workspace_database_rows WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The database row could not be found.".into());
        }
        Ok(())
    }

    pub fn list_database_views(
        &self,
        database_id: i64,
    ) -> Result<Vec<WorkspaceDatabaseViewRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, database_id, name, view_type, config_json, created_at, updated_at
             FROM workspace_database_views
             WHERE database_id = ?1
             ORDER BY id ASC",
        )?;
        let rows = statement.query_map(params![database_id], |row| {
            Ok(WorkspaceDatabaseViewRecord {
                id: row.get(0)?,
                database_id: row.get(1)?,
                name: row.get(2)?,
                view_type: row.get(3)?,
                config_json: row.get(4)?,
                created_at: row.get(5)?,
                updated_at: row.get(6)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_database_view(
        &self,
        database_id: i64,
        name: &str,
        view_type: &str,
        config_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let name = validate_text(name, "View name", 80)?;
        let view_type = validate_view_type(view_type)?;
        validate_json_object(config_json, "Database view configuration")?;
        let changed: bool = self.database.connection().query_row(
            "SELECT EXISTS(SELECT 1 FROM workspace_databases WHERE id = ?1 AND is_archived = 0)",
            params![database_id],
            |row| row.get(0),
        )?;
        if !changed {
            return Err("The database could not be found.".into());
        }
        self.database.connection().execute(
            "INSERT INTO workspace_database_views (database_id, name, view_type, config_json)
             VALUES (?1, ?2, ?3, ?4)",
            params![database_id, name, view_type, config_json],
        )?;
        Ok(self.database.connection().last_insert_rowid())
    }

    pub fn save_database_view(
        &self,
        id: i64,
        name: &str,
        view_type: &str,
        config_json: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let name = validate_text(name, "View name", 80)?;
        let view_type = validate_view_type(view_type)?;
        validate_json_object(config_json, "Database view configuration")?;
        let changed = self.database.connection().execute(
            "UPDATE workspace_database_views
             SET name = ?1, view_type = ?2, config_json = ?3, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?4",
            params![name, view_type, config_json, id],
        )?;
        if changed == 0 {
            return Err("The database view could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_database_view(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "DELETE FROM workspace_database_views WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The database view could not be found.".into());
        }
        Ok(())
    }

    pub fn list_page_revisions(
        &self,
        page_id: i64,
    ) -> Result<Vec<WorkspacePageRevisionRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, page_id, title, body_json, properties_json, created_at
             FROM workspace_page_revisions
             WHERE page_id = ?1
             ORDER BY created_at DESC, id DESC
             LIMIT 50",
        )?;
        let rows = statement.query_map(params![page_id], |row| {
            Ok(WorkspacePageRevisionRecord {
                id: row.get(0)?,
                page_id: row.get(1)?,
                title: row.get(2)?,
                body_json: row.get(3)?,
                properties_json: row.get(4)?,
                created_at: row.get(5)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn restore_page_revision(
        &self,
        page_id: i64,
        revision_id: i64,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let current = transaction
            .query_row(
                "SELECT title, body_json, properties_json
             FROM workspace_pages WHERE id = ?1",
                params![page_id],
                |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                    ))
                },
            )
            .optional()?;
        let Some((current_title, current_body, current_properties)) = current else {
            return Err("The page could not be found.".into());
        };

        let revision = transaction
            .query_row(
                "SELECT title, body_json, properties_json
             FROM workspace_page_revisions
             WHERE id = ?1 AND page_id = ?2",
                params![revision_id, page_id],
                |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                    ))
                },
            )
            .optional()?;
        let Some((title, body_json, properties_json)) = revision else {
            return Err("The selected page revision could not be found.".into());
        };

        transaction.execute(
            "INSERT INTO workspace_page_revisions
                (page_id, title, body_json, properties_json)
             VALUES (?1, ?2, ?3, ?4)",
            params![page_id, current_title, current_body, current_properties],
        )?;
        transaction.execute(
            "UPDATE workspace_pages
             SET title = ?1, body_json = ?2, properties_json = ?3,
                 updated_at = CURRENT_TIMESTAMP
             WHERE id = ?4",
            params![title, body_json, properties_json, page_id],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id, details_json)
             VALUES ('page.revision_restored', 'page', ?1, json_object('revisionId', ?2))",
            params![page_id, revision_id],
        )?;
        transaction.execute(
            "DELETE FROM workspace_page_revisions
             WHERE page_id = ?1 AND id IN (
                SELECT id FROM workspace_page_revisions
                WHERE page_id = ?1
                ORDER BY created_at DESC, id DESC
                LIMIT -1 OFFSET 50
             )",
            params![page_id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn list_comments(
        &self,
        page_id: i64,
    ) -> Result<Vec<WorkspaceCommentRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, page_id, parent_id, author_label, body, is_resolved, created_at, updated_at
             FROM workspace_comments
             WHERE page_id = ?1
             ORDER BY created_at ASC, id ASC
             LIMIT 500",
        )?;
        let rows = statement.query_map(params![page_id], |row| {
            Ok(WorkspaceCommentRecord {
                id: row.get(0)?,
                page_id: row.get(1)?,
                parent_id: row.get(2)?,
                author_label: row.get(3)?,
                body: row.get(4)?,
                is_resolved: row.get::<_, i64>(5)? != 0,
                created_at: row.get(6)?,
                updated_at: row.get(7)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_comment(
        &self,
        page_id: i64,
        parent_id: Option<i64>,
        author_label: &str,
        body: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let author = validate_text(author_label, "Comment author", 80)?;
        let body = validate_text(body, "Comment", 4_000)?;
        let transaction = self.database.connection().unchecked_transaction()?;
        let page_exists: bool = transaction.query_row(
            "SELECT EXISTS(SELECT 1 FROM workspace_pages WHERE id = ?1 AND is_archived = 0)",
            params![page_id],
            |row| row.get(0),
        )?;
        if !page_exists {
            return Err("The page could not be found.".into());
        }
        if let Some(parent_id) = parent_id {
            let parent_exists: bool = transaction.query_row(
                "SELECT EXISTS(
                    SELECT 1 FROM workspace_comments WHERE id = ?1 AND page_id = ?2
                )",
                params![parent_id, page_id],
                |row| row.get(0),
            )?;
            if !parent_exists {
                return Err("The parent comment does not belong to this page.".into());
            }
        }
        transaction.execute(
            "INSERT INTO workspace_comments (page_id, parent_id, author_label, body)
             VALUES (?1, ?2, ?3, ?4)",
            params![page_id, parent_id, author, body],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('comment.created', 'comment', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn set_comment_resolved(
        &self,
        id: i64,
        resolved: bool,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_comments
             SET is_resolved = ?1, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?2",
            params![if resolved { 1_i64 } else { 0_i64 }, id],
        )?;
        if changed == 0 {
            return Err("The comment could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_comment(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self
            .database
            .connection()
            .execute("DELETE FROM workspace_comments WHERE id = ?1", params![id])?;
        if changed == 0 {
            return Err("The comment could not be found.".into());
        }
        Ok(())
    }

    pub fn list_due_note_reviews(
        &self,
    ) -> Result<Vec<WorkspaceNoteReviewRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT p.id, p.title, p.icon, p.created_at, p.updated_at, s.last_reviewed_at,
                    COALESCE(s.next_review_at, datetime(p.created_at, '+7 days')),
                    COALESCE(s.interval_days, 7), COALESCE(s.review_count, 0)
             FROM workspace_pages p LEFT JOIN workspace_note_review_state s ON s.page_id = p.id
             WHERE p.is_archived = 0
               AND datetime(COALESCE(s.next_review_at, datetime(p.created_at, '+7 days'))) <= datetime('now')
             ORDER BY datetime(COALESCE(s.next_review_at, datetime(p.created_at, '+7 days'))) ASC,
                      p.updated_at ASC
             LIMIT 100",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceNoteReviewRecord {
                id: row.get(0)?,
                page_id: row.get(0)?,
                title: row.get(1)?,
                icon: row.get(2)?,
                created_at: row.get(3)?,
                updated_at: row.get(4)?,
                last_reviewed_at: row.get(5)?,
                next_review_at: row.get(6)?,
                interval_days: row.get(7)?,
                review_count: row.get(8)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn list_note_reflections(
        &self,
        page_id: i64,
    ) -> Result<Vec<WorkspaceNoteReflectionRecord>, Box<dyn std::error::Error>> {
        let exists: bool = self.database.connection().query_row(
            "SELECT EXISTS(SELECT 1 FROM workspace_pages WHERE id = ?1)",
            params![page_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err("The page could not be found.".into());
        }
        let mut statement = self.database.connection().prepare(
            "SELECT id, page_id, rating, reflection, created_at FROM workspace_note_reflections
             WHERE page_id = ?1 ORDER BY created_at DESC, id DESC LIMIT 100",
        )?;
        let rows = statement.query_map(params![page_id], |row| {
            Ok(WorkspaceNoteReflectionRecord {
                id: row.get(0)?,
                page_id: row.get(1)?,
                rating: row.get(2)?,
                reflection: row.get(3)?,
                created_at: row.get(4)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn save_note_reflection(
        &self,
        page_id: i64,
        rating: &str,
        reflection: &str,
    ) -> Result<WorkspaceNoteReviewStateRecord, Box<dyn std::error::Error>> {
        let interval_days = match rating {
            "again" => 1_i64,
            "hard" => 3_i64,
            "good" => 7_i64,
            "easy" => 30_i64,
            _ => return Err("Choose a valid review rating.".into()),
        };
        let reflection = validate_text(reflection, "Reflection", 5_000)?;
        let transaction = self.database.connection().unchecked_transaction()?;
        let exists: bool = transaction.query_row(
            "SELECT EXISTS(SELECT 1 FROM workspace_pages WHERE id = ?1 AND is_archived = 0)",
            params![page_id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err("The active page could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_note_reflections (page_id, rating, reflection) VALUES (?1, ?2, ?3)",
            params![page_id, rating, reflection],
        )?;
        transaction.execute(
            "INSERT INTO workspace_note_review_state (page_id, last_reviewed_at, next_review_at, interval_days, review_count)
             VALUES (?1, datetime('now'), datetime('now', '+' || ?2 || ' days'), ?2, 1)
             ON CONFLICT(page_id) DO UPDATE SET
                last_reviewed_at = excluded.last_reviewed_at,
                next_review_at = excluded.next_review_at,
                interval_days = excluded.interval_days,
                review_count = workspace_note_review_state.review_count + 1",
            params![page_id, interval_days],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id, details_json)
             VALUES ('page.reflected', 'page', ?1, json_object('rating', ?2, 'intervalDays', ?3))",
            params![page_id, rating, interval_days],
        )?;
        let state = transaction.query_row(
            "SELECT page_id, last_reviewed_at, next_review_at, interval_days, review_count
             FROM workspace_note_review_state WHERE page_id = ?1",
            params![page_id],
            |row| {
                Ok(WorkspaceNoteReviewStateRecord {
                    page_id: row.get(0)?,
                    last_reviewed_at: row.get(1)?,
                    next_review_at: row.get(2)?,
                    interval_days: row.get(3)?,
                    review_count: row.get(4)?,
                })
            },
        )?;
        transaction.commit()?;
        Ok(state)
    }

    pub fn list_achievements(
        &self,
        range_days: Option<i64>,
    ) -> Result<Vec<WorkspaceAchievementRecord>, Box<dyn std::error::Error>> {
        validate_progress_range(range_days)?;
        let range_days = range_days.unwrap_or(0);
        let mut statement = self.database.connection().prepare(
            "SELECT a.id, a.title, a.description, a.icon, a.achieved_at, a.page_id, p.title, a.created_at
             FROM workspace_achievements a LEFT JOIN workspace_pages p ON p.id = a.page_id
             WHERE (?1 = 0 OR date(a.achieved_at) >= date('now', '-' || ?1 || ' days'))
             ORDER BY a.achieved_at DESC, a.created_at DESC LIMIT 200",
        )?;
        let rows = statement.query_map(params![range_days], |row| {
            Ok(WorkspaceAchievementRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                description: row.get(2)?,
                icon: row.get(3)?,
                achieved_at: row.get(4)?,
                page_id: row.get(5)?,
                page_title: row.get(6)?,
                created_at: row.get(7)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_achievement(
        &self,
        title: &str,
        description: &str,
        icon: &str,
        achieved_at: &str,
        page_id: Option<i64>,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Achievement title", 180)?;
        let description = validate_text_allow_empty(description, "Achievement description", 2_000)?;
        let icon = validate_text_allow_empty(icon, "Achievement icon", 12)?;
        let valid_date: bool = self.database.connection().query_row(
            "SELECT length(?1) = 10 AND date(?1) = ?1",
            params![achieved_at],
            |row| row.get(0),
        )?;
        if !valid_date {
            return Err("Choose a valid achievement date.".into());
        }
        let transaction = self.database.connection().unchecked_transaction()?;
        if let Some(page_id) = page_id {
            let exists: bool = transaction.query_row(
                "SELECT EXISTS(SELECT 1 FROM workspace_pages WHERE id = ?1 AND is_archived = 0)",
                params![page_id],
                |row| row.get(0),
            )?;
            if !exists {
                return Err("The related note could not be found.".into());
            }
        }
        transaction.execute(
            "INSERT INTO workspace_achievements (title, description, icon, achieved_at, page_id)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![
                title,
                description,
                if icon.is_empty() {
                    "🏆".to_string()
                } else {
                    icon
                },
                achieved_at,
                page_id
            ],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id, details_json)
             VALUES ('achievement.created', 'achievement', ?1, json_object('title', ?2))",
            params![id, title],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn delete_achievement(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let title = transaction
            .query_row(
                "SELECT title FROM workspace_achievements WHERE id = ?1",
                params![id],
                |row| row.get::<_, String>(0),
            )
            .optional()?;
        let Some(title) = title else {
            return Err("The achievement could not be found.".into());
        };
        transaction.execute(
            "DELETE FROM workspace_achievements WHERE id = ?1",
            params![id],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id, details_json)
             VALUES ('achievement.deleted', 'achievement', ?1, json_object('title', ?2))",
            params![id, title],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn get_workspace_progress(
        &self,
        range_days: Option<i64>,
    ) -> Result<WorkspaceProgressRecord, Box<dyn std::error::Error>> {
        validate_progress_range(range_days)?;
        let range_days = range_days.unwrap_or(0);
        let mut statement = self.database.connection().prepare(
            "SELECT a.id, a.event_type, a.entity_id, p.title, p.icon, a.created_at
             FROM workspace_activity a LEFT JOIN workspace_pages p ON p.id = a.entity_id
             WHERE a.entity_type = 'page'
               AND a.event_type IN ('page.created', 'page.updated', 'page.reflected', 'page.revision_restored')
               AND (?1 = 0 OR date(a.created_at) >= date('now', '-' || ?1 || ' days'))
             ORDER BY a.created_at DESC, a.id DESC LIMIT 1000",
        )?;
        let rows = statement.query_map(params![range_days], |row| {
            Ok(WorkspaceProgressEventRecord {
                id: row.get(0)?,
                event_type: row.get(1)?,
                resource_id: row.get(2)?,
                page_title: row.get(3)?,
                page_icon: row.get(4)?,
                created_at: row.get(5)?,
                edit_count: 1,
            })
        })?;
        let raw_events = rows.collect::<Result<Vec<_>, _>>()?;
        let mut events: Vec<WorkspaceProgressEventRecord> = Vec::new();
        for event in raw_events {
            if event.event_type == "page.updated" {
                let day = event.created_at.get(..10).unwrap_or(&event.created_at);
                if let Some(previous) = events.iter_mut().find(|item| {
                    item.event_type == "page.updated"
                        && item.resource_id == event.resource_id
                        && item.created_at.get(..10).unwrap_or(&item.created_at) == day
                }) {
                    previous.edit_count += 1;
                    continue;
                }
            }
            events.push(event);
        }
        let connection = self.database.connection();
        let stats = WorkspaceProgressStatsRecord {
            notes: connection.query_row(
                "SELECT COUNT(*) FROM workspace_pages WHERE is_archived = 0",
                [],
                |row| row.get(0),
            )?,
            writing_sessions: connection.query_row(
                "SELECT COUNT(*) FROM (
                    SELECT entity_id, date(created_at) FROM workspace_activity
                    WHERE entity_type = 'page' AND event_type = 'page.updated'
                      AND (?1 = 0 OR date(created_at) >= date('now', '-' || ?1 || ' days'))
                    GROUP BY entity_id, date(created_at)
                 )",
                params![range_days],
                |row| row.get(0),
            )?,
            writing_days: connection.query_row(
                "SELECT COUNT(DISTINCT date(created_at)) FROM workspace_activity
                 WHERE entity_type = 'page' AND event_type = 'page.updated'
                   AND (?1 = 0 OR date(created_at) >= date('now', '-' || ?1 || ' days'))",
                params![range_days],
                |row| row.get(0),
            )?,
            reflections: connection.query_row(
                "SELECT COUNT(*) FROM workspace_note_reflections
                 WHERE (?1 = 0 OR date(created_at) >= date('now', '-' || ?1 || ' days'))",
                params![range_days],
                |row| row.get(0),
            )?,
            revisions: connection.query_row(
                "SELECT COUNT(*) FROM workspace_page_revisions
                 WHERE (?1 = 0 OR date(created_at) >= date('now', '-' || ?1 || ' days'))",
                params![range_days],
                |row| row.get(0),
            )?,
            achievements: connection.query_row(
                "SELECT COUNT(*) FROM workspace_achievements
                 WHERE (?1 = 0 OR date(achieved_at) >= date('now', '-' || ?1 || ' days'))",
                params![range_days],
                |row| row.get(0),
            )?,
        };
        let achievements = self.list_achievements(Some(range_days).filter(|days| *days > 0))?;
        Ok(WorkspaceProgressRecord {
            events,
            achievements,
            stats,
        })
    }

    pub fn list_reminders(
        &self,
        include_completed: bool,
    ) -> Result<Vec<WorkspaceReminderRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, body, due_at, completed_at, repeat_rule_json, notification_id, created_at
             FROM workspace_reminders
             WHERE (?1 = 1 OR completed_at IS NULL)
             ORDER BY completed_at IS NOT NULL, due_at ASC, id DESC
             LIMIT 500",
        )?;
        let rows = statement.query_map(
            params![if include_completed { 1_i64 } else { 0_i64 }],
            |row| {
                Ok(WorkspaceReminderRecord {
                    id: row.get(0)?,
                    title: row.get(1)?,
                    body: row.get(2)?,
                    due_at: row.get(3)?,
                    completed_at: row.get(4)?,
                    repeat_rule_json: row.get(5)?,
                    notification_id: row.get(6)?,
                    created_at: row.get(7)?,
                })
            },
        )?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_reminder(
        &self,
        title: &str,
        body: &str,
        due_at: &str,
        repeat_rule_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Reminder title", 120)?;
        let body = validate_text_allow_empty(body, "Reminder body", 2_000)?;
        let due_at = due_at.trim();
        let due_timestamp: jiff::Timestamp = due_at
            .parse()
            .map_err(|_| "Choose a valid reminder date and time.")?;
        if due_timestamp <= jiff::Timestamp::now() {
            return Err("Reminder time must be in the future.".into());
        }
        validate_json_object(repeat_rule_json, "Reminder repeat rule")?;

        let transaction = self.database.connection().unchecked_transaction()?;
        transaction.execute(
            "INSERT INTO workspace_reminders (title, body, due_at, repeat_rule_json)
             VALUES (?1, ?2, ?3, ?4)",
            params![title, body, due_at, repeat_rule_json],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('reminder.created', 'reminder', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn set_reminder_notification_id(
        &self,
        id: i64,
        notification_id: Option<i64>,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_reminders
             SET notification_id = ?, updated_at = CURRENT_TIMESTAMP
             WHERE id = ? AND completed_at IS NULL",
            params![notification_id, id],
        )?;
        if changed == 0 {
            return Err("The active reminder could not be found.".into());
        }
        Ok(())
    }

    pub fn complete_reminder(&self, id: i64) -> Result<Option<i64>, Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let notification_id = transaction
            .query_row(
                "SELECT notification_id FROM workspace_reminders WHERE id = ?",
                params![id],
                |row| row.get::<_, Option<i64>>(0),
            )
            .optional()?;
        if notification_id.is_none() {
            let exists: bool = transaction.query_row(
                "SELECT EXISTS(SELECT 1 FROM workspace_reminders WHERE id = ?)",
                params![id],
                |row| row.get(0),
            )?;
            if !exists {
                return Err("The reminder could not be found.".into());
            }
        }
        transaction.execute(
            "UPDATE workspace_reminders
             SET completed_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP
             WHERE id = ? AND completed_at IS NULL",
            params![id],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('reminder.completed', 'reminder', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(notification_id.flatten())
    }

    pub fn delete_reminder(&self, id: i64) -> Result<Option<i64>, Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let notification_id = transaction
            .query_row(
                "SELECT notification_id FROM workspace_reminders WHERE id = ?",
                params![id],
                |row| row.get::<_, Option<i64>>(0),
            )
            .optional()?;
        if notification_id.is_none() {
            let exists: bool = transaction.query_row(
                "SELECT EXISTS(SELECT 1 FROM workspace_reminders WHERE id = ?)",
                params![id],
                |row| row.get(0),
            )?;
            if !exists {
                return Err("The reminder could not be found.".into());
            }
        }
        transaction.execute("DELETE FROM workspace_reminders WHERE id = ?", params![id])?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('reminder.deleted', 'reminder', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(notification_id.flatten())
    }

    pub fn list_automations(
        &self,
    ) -> Result<Vec<WorkspaceAutomationRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, name, enabled, trigger_json, actions_json, notification_id,
                    last_run_at, next_run_at, created_at, updated_at
             FROM workspace_automations
             ORDER BY updated_at DESC, id DESC
             LIMIT 200",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceAutomationRecord {
                id: row.get(0)?,
                name: row.get(1)?,
                enabled: row.get::<_, i64>(2)? != 0,
                trigger_json: row.get(3)?,
                actions_json: row.get(4)?,
                notification_id: row.get(5)?,
                last_run_at: row.get(6)?,
                next_run_at: row.get(7)?,
                created_at: row.get(8)?,
                updated_at: row.get(9)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn create_automation(
        &self,
        name: &str,
        enabled: bool,
        trigger_json: &str,
        actions_json: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let name = validate_text(name, "Automation name", 120)?;
        validate_json_object(trigger_json, "Automation trigger")?;
        validate_json_array(actions_json, "Automation actions")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        transaction.execute(
            "INSERT INTO workspace_automations (name, enabled, trigger_json, actions_json)
             VALUES (?1, ?2, ?3, ?4)",
            params![
                name,
                if enabled { 1_i64 } else { 0_i64 },
                trigger_json,
                actions_json
            ],
        )?;
        let id = transaction.last_insert_rowid();
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('automation.created', 'automation', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(id)
    }

    pub fn set_automation_enabled(
        &self,
        id: i64,
        enabled: bool,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_automations
             SET enabled = ?1, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?2",
            params![if enabled { 1_i64 } else { 0_i64 }, id],
        )?;
        if changed == 0 {
            return Err("The automation could not be found.".into());
        }
        Ok(())
    }

    pub fn set_automation_notification_id(
        &self,
        id: i64,
        notification_id: Option<i64>,
        next_run_at: Option<&str>,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_automations
             SET notification_id = ?1, next_run_at = ?2, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?3",
            params![notification_id, next_run_at, id],
        )?;
        if changed == 0 {
            return Err("The automation could not be found.".into());
        }
        Ok(())
    }

    pub fn record_automation_run(
        &self,
        id: i64,
        status: &str,
        result_json: &str,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let status = validate_text(status, "Automation run status", 32)?;
        validate_json_array(result_json, "Automation run result")?;
        let transaction = self.database.connection().unchecked_transaction()?;
        let exists: bool = transaction.query_row(
            "SELECT EXISTS(SELECT 1 FROM workspace_automations WHERE id = ?)",
            params![id],
            |row| row.get(0),
        )?;
        if !exists {
            return Err("The automation could not be found.".into());
        }
        transaction.execute(
            "INSERT INTO workspace_automation_runs (automation_id, status, result_json)
             VALUES (?1, ?2, ?3)",
            params![id, status, result_json],
        )?;
        transaction.execute(
            "UPDATE workspace_automations
             SET last_run_at = CURRENT_TIMESTAMP, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?",
            params![id],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('automation.ran', 'automation', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(())
    }

    pub fn delete_automation(&self, id: i64) -> Result<Option<i64>, Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let notification_id = transaction
            .query_row(
                "SELECT notification_id FROM workspace_automations WHERE id = ?",
                params![id],
                |row| row.get::<_, Option<i64>>(0),
            )
            .optional()?;
        if notification_id.is_none() {
            let exists: bool = transaction.query_row(
                "SELECT EXISTS(SELECT 1 FROM workspace_automations WHERE id = ?)",
                params![id],
                |row| row.get(0),
            )?;
            if !exists {
                return Err("The automation could not be found.".into());
            }
        }
        transaction.execute(
            "DELETE FROM workspace_automations WHERE id = ?",
            params![id],
        )?;
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('automation.deleted', 'automation', ?1)",
            params![id],
        )?;
        transaction.commit()?;
        Ok(notification_id.flatten())
    }

    pub fn list_notifications(
        &self,
    ) -> Result<Vec<WorkspaceNotificationRecord>, Box<dyn std::error::Error>> {
        let mut statement = self.database.connection().prepare(
            "SELECT id, title, body, is_read, created_at
             FROM workspace_notifications
             ORDER BY is_read ASC, created_at DESC
             LIMIT 200",
        )?;
        let rows = statement.query_map([], |row| {
            Ok(WorkspaceNotificationRecord {
                id: row.get(0)?,
                title: row.get(1)?,
                body: row.get(2)?,
                is_read: row.get::<_, i64>(3)? != 0,
                created_at: row.get(4)?,
            })
        })?;
        rows.collect::<Result<Vec<_>, _>>().map_err(Into::into)
    }

    pub fn add_notification(
        &self,
        title: &str,
        body: &str,
    ) -> Result<i64, Box<dyn std::error::Error>> {
        let title = validate_text(title, "Notification title", 120)?;
        let body = validate_text_allow_empty(body, "Notification body", 2_000)?;
        self.database.connection().execute(
            "INSERT INTO workspace_notifications (title, body) VALUES (?1, ?2)",
            params![title, body],
        )?;
        Ok(self.database.connection().last_insert_rowid())
    }

    pub fn mark_notification_read(
        &self,
        id: i64,
        is_read: bool,
    ) -> Result<(), Box<dyn std::error::Error>> {
        let changed = self.database.connection().execute(
            "UPDATE workspace_notifications SET is_read = ?1 WHERE id = ?2",
            params![if is_read { 1_i64 } else { 0_i64 }, id],
        )?;
        if changed == 0 {
            return Err("The notification could not be found.".into());
        }
        Ok(())
    }

    fn map_page(row: &rusqlite::Row<'_>) -> rusqlite::Result<WorkspacePageRecord> {
        Ok(WorkspacePageRecord {
            id: row.get(0)?,
            title: row.get(1)?,
            icon: row.get(2)?,
            parent_id: row.get(3)?,
            body_json: row.get(4)?,
            properties_json: row.get(5)?,
            is_favorite: row.get::<_, i64>(6)? != 0,
            is_archived: row.get::<_, i64>(7)? != 0,
            created_at: row.get(8)?,
            updated_at: row.get(9)?,
        })
    }
}

fn validate_progress_range(range_days: Option<i64>) -> Result<(), Box<dyn std::error::Error>> {
    if !matches!(range_days, None | Some(30) | Some(365)) {
        return Err("Progress range must be all time, 30 days, or 12 months.".into());
    }
    Ok(())
}

fn validate_text(
    value: &str,
    label: &str,
    max_chars: usize,
) -> Result<String, Box<dyn std::error::Error>> {
    let value = value.trim();
    if value.is_empty() || value.chars().count() > max_chars {
        return Err(format!("{label} must contain between 1 and {max_chars} characters.").into());
    }
    Ok(value.to_string())
}

fn validate_text_allow_empty(
    value: &str,
    label: &str,
    max_chars: usize,
) -> Result<String, Box<dyn std::error::Error>> {
    let value = value.trim();
    if value.chars().count() > max_chars {
        return Err(format!("{label} must be no longer than {max_chars} characters.").into());
    }
    Ok(value.to_string())
}

fn validate_timestamp(
    value: &str,
    label: &str,
) -> Result<jiff::Timestamp, Box<dyn std::error::Error>> {
    value
        .trim()
        .parse::<jiff::Timestamp>()
        .map_err(|_| format!("{label} must be a valid ISO-8601 timestamp.").into())
}

fn validate_canvas_color(value: &str) -> Result<&'static str, Box<dyn std::error::Error>> {
    match value {
        "default" => Ok("default"),
        "rose" => Ok("rose"),
        "blue" => Ok("blue"),
        "green" => Ok("green"),
        "amber" => Ok("amber"),
        "violet" => Ok("violet"),
        _ => Err("The Canvas card color is not supported.".into()),
    }
}

fn validate_view_type(value: &str) -> Result<&'static str, Box<dyn std::error::Error>> {
    match value {
        "table" => Ok("table"),
        "board" => Ok("board"),
        "list" => Ok("list"),
        "gallery" => Ok("gallery"),
        "calendar" => Ok("calendar"),
        "timeline" => Ok("timeline"),
        "chart" => Ok("chart"),
        "dashboard" => Ok("dashboard"),
        _ => Err("The database view type is not supported.".into()),
    }
}

fn validate_json_container(
    value: &str,
    label: &str,
    max_bytes: usize,
    expected_type: &str,
) -> Result<(), Box<dyn std::error::Error>> {
    let value = value.trim();
    if value.len() > max_bytes {
        return Err(format!("{label} exceeds the {max_bytes}-byte limit.").into());
    }

    // SQLite's JSON parser validates the entire document and its top-level
    // type. Prefix/suffix checks alone allow malformed JSON into persisted data.
    let connection = rusqlite::Connection::open_in_memory()?;
    let actual_type = connection.query_row("SELECT json_type(?1)", params![value], |row| {
        row.get::<_, String>(0)
    });
    match actual_type {
        Ok(actual_type) if actual_type == expected_type => Ok(()),
        _ => Err(format!("{label} must be a valid JSON {expected_type}.").into()),
    }
}

fn validate_json_array(value: &str, label: &str) -> Result<(), Box<dyn std::error::Error>> {
    validate_json_container(value, label, 64_000, "array")
}

fn validate_title(value: &str) -> Result<String, Box<dyn std::error::Error>> {
    let value = value.trim();
    if value.is_empty() || value.chars().count() > 160 {
        return Err("Page titles must contain between 1 and 160 characters.".into());
    }
    Ok(value.to_string())
}

fn validate_icon(value: &str) -> Result<String, Box<dyn std::error::Error>> {
    let value = value.trim();
    if value.is_empty() || value.chars().count() > 16 {
        return Err("Page icons must contain between 1 and 16 characters.".into());
    }
    Ok(value.to_string())
}

fn validate_json_object(value: &str, label: &str) -> Result<(), Box<dyn std::error::Error>> {
    validate_json_container(value, label, 1_000_000, "object")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn local_reminders_automations_and_inbox_persist_in_encrypted_database() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("miora-workspace-tools-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xB6; 32]).unwrap();

        let reminder_id = store
            .create_reminder(
                "Water the plants",
                "Check the balcony pots",
                "2099-12-31T09:30:00Z",
                r#"{"frequency":"weekly"}"#,
            )
            .unwrap();
        store
            .set_reminder_notification_id(reminder_id, Some(1_000_000_123))
            .unwrap();
        let reminders = store.list_reminders(false).unwrap();
        assert_eq!(reminders.len(), 1);
        assert_eq!(reminders[0].title, "Water the plants");
        assert_eq!(reminders[0].notification_id, Some(1_000_000_123));
        assert!(reminders[0].repeat_rule_json.contains("weekly"));

        let completed_notification = store.complete_reminder(reminder_id).unwrap();
        assert_eq!(completed_notification, Some(1_000_000_123));
        assert!(store.list_reminders(false).unwrap().is_empty());
        assert_eq!(store.list_reminders(true).unwrap().len(), 1);

        let automation_id = store
            .create_automation(
                "Weekly review",
                true,
                r#"{"kind":"schedule","at":"2099-12-31T10:00:00Z","repeat":"weekly"}"#,
                r#"[{"type":"notify","title":"Weekly review","body":"Review your notes"}]"#,
            )
            .unwrap();
        store
            .set_automation_notification_id(
                automation_id,
                Some(1_500_000_456),
                Some("2099-12-31T10:00:00Z"),
            )
            .unwrap();
        store
            .record_automation_run(
                automation_id,
                "completed",
                r#"[{"type":"notify","status":"sent"}]"#,
            )
            .unwrap();
        let automations = store.list_automations().unwrap();
        assert_eq!(automations.len(), 1);
        assert!(automations[0].enabled);
        assert_eq!(automations[0].notification_id, Some(1_500_000_456));
        assert!(automations[0].last_run_at.is_some());

        let notification_id = store
            .add_notification("Weekly review", "Review your notes")
            .unwrap();
        let notifications = store.list_notifications().unwrap();
        assert_eq!(notifications.len(), 1);
        assert_eq!(notifications[0].id, notification_id);
        assert!(!notifications[0].is_read);
        store.mark_notification_read(notification_id, true).unwrap();
        assert!(store.list_notifications().unwrap()[0].is_read);

        assert_eq!(
            store.delete_automation(automation_id).unwrap(),
            Some(1_500_000_456)
        );
        assert_eq!(
            store.delete_reminder(reminder_id).unwrap(),
            Some(1_000_000_123)
        );

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }

    #[test]
    fn local_canvas_and_calendar_events_persist_and_validate_links() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path =
            std::env::temp_dir().join(format!("miora-workspace-canvas-events-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xC9; 32]).unwrap();

        let first = store
            .create_canvas_node(None, "Idea one", "Research local apps", 30.0, 40.0, "blue")
            .unwrap();
        let second = store
            .create_canvas_node(
                None,
                "Idea two",
                "Build the prototype",
                380.0,
                60.0,
                "amber",
            )
            .unwrap();
        let edge = store.create_canvas_edge(first, second, "leads to").unwrap();
        assert_eq!(store.list_canvas_nodes().unwrap().len(), 2);
        assert_eq!(store.list_canvas_edges().unwrap().len(), 1);
        assert_eq!(store.list_canvas_edges().unwrap()[0].id, edge);
        store
            .save_canvas_node(
                first,
                "Updated idea",
                "Research offline apps",
                80.0,
                90.0,
                "green",
            )
            .unwrap();
        assert_eq!(store.list_canvas_nodes().unwrap()[0].title, "Updated idea");
        store.delete_canvas_node(first).unwrap();
        assert!(store.list_canvas_edges().unwrap().is_empty());

        let event_id = store
            .create_event(
                "Planning session",
                "Local superapp architecture",
                "2099-12-31T10:00:00Z",
                Some("2099-12-31T11:00:00Z"),
                "violet",
            )
            .unwrap();
        let events = store.list_events(None, None).unwrap();
        assert_eq!(events.len(), 1);
        assert_eq!(events[0].id, event_id);
        assert!(
            store
                .create_event(
                    "Invalid",
                    "",
                    "2099-12-31T11:00:00Z",
                    Some("2099-12-31T10:00:00Z"),
                    "default",
                )
                .is_err()
        );
        store.delete_event(event_id).unwrap();
        assert!(store.list_events(None, None).unwrap().is_empty());

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }

    #[test]
    fn local_forms_keep_submissions_and_templates_in_sqlcipher() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("miora-workspace-forms-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xC8; 32]).unwrap();

        let form_id = store
            .create_form(
                "Reading log",
                "Track books you read",
                r#"{"fields":[{"id":"book","label":"Book","type":"text","required":true}]}"#,
            )
            .unwrap();
        assert_eq!(store.list_forms().unwrap().len(), 1);
        let submission_id = store.submit_form(form_id, r#"{"book":"Dune"}"#).unwrap();
        let submissions = store.list_form_submissions(form_id).unwrap();
        assert_eq!(submissions.len(), 1);
        assert_eq!(submissions[0].id, submission_id);
        assert!(submissions[0].values_json.contains("Dune"));

        store.set_form_enabled(form_id, false).unwrap();
        assert!(
            store
                .submit_form(form_id, r#"{"book":"Foundation"}"#)
                .is_err()
        );
        store.set_form_enabled(form_id, true).unwrap();

        let template_id = store
            .create_template(
                "Meeting notes",
                "A simple meeting page",
                r##"{"title":"Meeting notes","body":"# Agenda\\n\\n## Notes\\n\\n## Actions"}"##,
            )
            .unwrap();
        assert_eq!(store.list_templates().unwrap().len(), 1);
        store.delete_template(template_id).unwrap();
        assert!(store.list_templates().unwrap().is_empty());
        store.delete_form(form_id).unwrap();
        assert!(store.list_forms().unwrap().is_empty());

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }

    #[test]
    fn local_databases_store_typed_rows_and_saved_views() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("miora-workspace-databases-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xC7; 32]).unwrap();

        let schema = r#"{"properties":[
            {"id":"name","name":"Name","type":"text"},
            {"id":"priority","name":"Priority","type":"number"},
            {"id":"done","name":"Done","type":"checkbox"}
        ]}"#;
        let database_id = store
            .create_database("Tasks", "Local tasks", schema)
            .unwrap();
        let databases = store.list_databases().unwrap();
        assert_eq!(databases.len(), 1);
        assert_eq!(databases[0].title, "Tasks");

        let row_id = store
            .create_database_row(
                database_id,
                r#"{"name":"Write tests","priority":2,"done":false}"#,
            )
            .unwrap();
        let rows = store.list_database_rows(database_id).unwrap();
        assert_eq!(rows.len(), 1);
        assert!(rows[0].values_json.contains("Write tests"));

        store
            .save_database_row(
                row_id,
                r#"{"name":"Write all tests","priority":3,"done":true}"#,
            )
            .unwrap();
        assert!(
            store.list_database_rows(database_id).unwrap()[0]
                .values_json
                .contains("Write all tests")
        );

        let view_id = store
            .create_database_view(database_id, "Board", "board", r#"{"groupBy":"done"}"#)
            .unwrap();
        let views = store.list_database_views(database_id).unwrap();
        assert_eq!(views.len(), 2);
        assert!(
            views
                .iter()
                .any(|view| view.id == view_id && view.view_type == "board")
        );

        store
            .save_database_view(view_id, "Kanban", "board", r#"{"groupBy":"done"}"#)
            .unwrap();
        assert!(
            store
                .list_database_views(database_id)
                .unwrap()
                .iter()
                .any(|view| view.name == "Kanban")
        );

        store.delete_database_row(row_id).unwrap();
        assert!(store.list_database_rows(database_id).unwrap().is_empty());

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }

    #[test]
    fn page_revisions_can_be_restored_and_comments_can_be_resolved() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("miora-workspace-revisions-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xA6; 32]).unwrap();

        let page_id = store.create_page("Version one", None).unwrap();
        store.save_page(
            page_id,
            "Version two",
            "📝",
            r#"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"second"}]}]}"#,
            r#"{"tags":["draft"]}"#,
        ).unwrap();
        let revisions = store.list_page_revisions(page_id).unwrap();
        assert_eq!(revisions.len(), 1);
        assert_eq!(revisions[0].title, "Version one");

        store
            .restore_page_revision(page_id, revisions[0].id)
            .unwrap();
        let restored = store.get_page(page_id).unwrap().unwrap();
        assert_eq!(restored.title, "Version one");
        assert_eq!(store.list_page_revisions(page_id).unwrap().len(), 2);

        let comment_id = store
            .create_comment(page_id, None, "You", "Review this paragraph.")
            .unwrap();
        assert_eq!(store.list_comments(page_id).unwrap().len(), 1);
        store.set_comment_resolved(comment_id, true).unwrap();
        assert!(store.list_comments(page_id).unwrap()[0].is_resolved);
        store.delete_comment(comment_id).unwrap();
        assert!(store.list_comments(page_id).unwrap().is_empty());

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }

    #[test]
    fn local_pages_round_trip_and_keep_revision_history_in_encrypted_database() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("miora-workspace-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xA5; 32]).unwrap();

        let page_id = store.create_page("Local workspace", None).unwrap();
        let initial = store.get_page(page_id).unwrap().unwrap();
        assert_eq!(initial.title, "Local workspace");

        store.save_page(
            page_id,
            "Updated workspace",
            "📝",
            r#"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"hello"}]}]}"#,
            "{}",
        ).unwrap();

        let updated = store.get_page(page_id).unwrap().unwrap();
        assert_eq!(updated.title, "Updated workspace");
        assert_eq!(updated.icon, "📝");
        assert!(updated.body_json.contains("hello"));
        assert_eq!(store.search_pages("hello").unwrap().len(), 1);

        store.set_favorite(page_id, true).unwrap();
        assert!(store.get_page(page_id).unwrap().unwrap().is_favorite);
        store.delete_page(page_id).unwrap();
        assert!(store.get_page(page_id).unwrap().is_none());

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }
    #[test]
    fn workspace_json_validation_checks_syntax_and_top_level_type() {
        assert!(validate_json_object(r#"{"title":"valid"}"#, "Page properties").is_ok());
        assert!(validate_json_array(r#"[{"type":"notify"}]"#, "Automation actions").is_ok());

        assert!(validate_json_object(r#"{invalid}"#, "Page properties").is_err());
        assert!(validate_json_object(r#"[1,2,3]"#, "Page properties").is_err());
        assert!(validate_json_array(r#"[{"type":]"#, "Automation actions").is_err());
        assert!(validate_json_array(r#"{"type":"notify"}"#, "Automation actions").is_err());
    }

    #[test]
    fn event_end_and_range_order_use_instants_not_timezone_string_order() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("miora-workspace-event-time-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xC7; 32]).unwrap();

        let event_id = store
            .create_event(
                "Offset event",
                "",
                "2099-12-31T09:00:00+02:00",
                Some("2099-12-31T08:00:00Z"),
                "default",
            )
            .unwrap();
        store
            .create_event("Earlier event", "", "2099-12-31T06:30:00Z", None, "default")
            .unwrap();

        store
            .create_event(
                "Overnight event",
                "",
                "2099-12-31T04:00:00Z",
                Some("2099-12-31T07:30:00Z"),
                "default",
            )
            .unwrap();

        let events = store
            .list_events(Some("2099-12-31T07:00:00Z"), Some("2099-12-31T09:00:00Z"))
            .unwrap();
        assert_eq!(events.len(), 2);
        assert_eq!(events[0].title, "Overnight event");
        assert_eq!(events[1].title, "Offset event");
        assert_eq!(events[1].id, event_id);

        let actual_start = events[1].starts_at.parse::<jiff::Timestamp>().unwrap();
        let actual_end = events[1]
            .ends_at
            .as_deref()
            .unwrap()
            .parse::<jiff::Timestamp>()
            .unwrap();
        assert_eq!(
            actual_start,
            "2099-12-31T07:00:00Z".parse::<jiff::Timestamp>().unwrap()
        );
        assert_eq!(
            actual_end,
            "2099-12-31T08:00:00Z".parse::<jiff::Timestamp>().unwrap()
        );

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }

    #[test]
    fn workspace_creation_rolls_back_when_activity_record_fails() {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path =
            std::env::temp_dir().join(format!("miora-workspace-atomic-create-{nonce}.sqlite3"));
        let store = WorkspaceRepository::open(&path, &[0xD8; 32]).unwrap();

        store
            .database
            .connection()
            .execute_batch(
                "CREATE TRIGGER fail_workspace_activity
             BEFORE INSERT ON workspace_activity
             BEGIN
                SELECT RAISE(ABORT, 'simulated activity log failure');
             END;",
            )
            .unwrap();

        assert!(
            store
                .create_event("Atomic event", "", "2099-12-31T09:00:00Z", None, "default",)
                .is_err()
        );
        assert!(
            store
                .create_reminder("Atomic reminder", "", "2099-12-31T10:00:00Z", "{}",)
                .is_err()
        );
        assert!(
            store
                .create_automation("Atomic automation", true, "{}", "[]")
                .is_err()
        );
        assert!(
            store
                .create_form("Atomic form", "", r#"{"fields":[]}"#)
                .is_err()
        );
        assert!(
            store
                .create_template("Atomic template", "", r#"{"title":"Template"}"#)
                .is_err()
        );

        for table in [
            "workspace_events",
            "workspace_reminders",
            "workspace_automations",
            "workspace_forms",
            "workspace_templates",
        ] {
            let count: i64 = store
                .database
                .connection()
                .query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |row| {
                    row.get(0)
                })
                .unwrap();
            assert_eq!(count, 0, "{table} kept a partially created record");
        }

        drop(store);
        let _ = std::fs::remove_file(&path);
        for suffix in ["-wal", "-shm"] {
            let mut sidecar = path.as_os_str().to_os_string();
            sidecar.push(suffix);
            let _ = std::fs::remove_file(std::path::PathBuf::from(sidecar));
        }
    }
}
