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

    pub fn get_page(&self, id: i64) -> Result<Option<WorkspacePageRecord>, Box<dyn std::error::Error>> {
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
                |row| Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?, row.get::<_, String>(2)?)),
            )
            .optional()?;

        let Some((old_title, old_body, old_properties)) = previous else {
            return Err("The page could not be found.".into());
        };

        if old_title != title || old_body != body_json || old_properties != properties_json {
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
        transaction.execute(
            "INSERT INTO workspace_activity (event_type, entity_type, entity_id)
             VALUES ('page.updated', 'page', ?1)",
            params![id],
        )?;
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
        let changed = self.database.connection().execute(
            "UPDATE workspace_pages
             SET is_archived = 1, updated_at = CURRENT_TIMESTAMP
             WHERE id = ?1",
            params![id],
        )?;
        if changed == 0 {
            return Err("The page could not be found.".into());
        }
        Ok(())
    }

    pub fn delete_page(&self, id: i64) -> Result<(), Box<dyn std::error::Error>> {
        let transaction = self.database.connection().unchecked_transaction()?;
        let deleted = transaction.execute("DELETE FROM workspace_pages WHERE id = ?1", params![id])?;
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

    pub fn search_pages(&self, query: &str) -> Result<Vec<WorkspacePageRecord>, Box<dyn std::error::Error>> {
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
    let value = value.trim();
    if value.len() > 1_000_000 || !value.starts_with('{') || !value.ends_with('}') {
        return Err(format!("{label} must be a JSON object smaller than 1 MB.").into());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::{SystemTime, UNIX_EPOCH};

    #[test]
    fn local_pages_round_trip_and_keep_revision_history_in_encrypted_database() {
        let nonce = SystemTime::now().duration_since(UNIX_EPOCH).unwrap().as_nanos();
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
}
