import { invoke } from "@tauri-apps/api/core";

export interface WorkspaceDatabase {
  id: number;
  title: string;
  description: string;
  schemaJson: string;
  isArchived: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface WorkspaceDatabaseRow {
  id: number;
  databaseId: number;
  valuesJson: string;
  position: number;
  createdAt: string;
  updatedAt: string;
}

export interface WorkspaceDatabaseView {
  id: number;
  databaseId: number;
  name: string;
  viewType: string;
  configJson: string;
  createdAt: string;
  updatedAt: string;
}

const DATABASES = "miora.workspace.databases.v1";
const ROWS = "miora.workspace.database-rows.v1";
const VIEWS = "miora.workspace.database-views.v1";

function runningInTauri(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

function read<T>(key: string): T[] {
  try {
    const value: unknown = JSON.parse(localStorage.getItem(key) || "[]");
    return Array.isArray(value) ? value as T[] : [];
  } catch {
    return [];
  }
}

function write<T>(key: string, value: T[]): void {
  localStorage.setItem(key, JSON.stringify(value));
}

function nextId(items: Array<{id: number}>): number {
  return items.reduce((max, item) => Math.max(max, item.id), 0) + 1;
}

export async function listWorkspaceDatabases(): Promise<WorkspaceDatabase[]> {
  if (runningInTauri()) return invoke<WorkspaceDatabase[]>("workspace_list_databases");
  return read<WorkspaceDatabase>(DATABASES).filter(item => !item.isArchived);
}

export async function createWorkspaceDatabase(
  title: string,
  description: string,
  schemaJson: string,
): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_database", { title, description, schemaJson });
  const items = read<WorkspaceDatabase>(DATABASES);
  const id = nextId(items);
  const now = new Date().toISOString();
  items.push({
    id, title, description, schemaJson, isArchived: false, createdAt: now, updatedAt: now,
  });
  write(DATABASES, items);
  const views = read<WorkspaceDatabaseView>(VIEWS);
  views.push({
    id: nextId(views), databaseId: id, name: "Table", viewType: "table", configJson: "{}",
    createdAt: now, updatedAt: now,
  });
  write(VIEWS, views);
  return id;
}

export async function saveWorkspaceDatabase(
  id: number,
  title: string,
  description: string,
  schemaJson: string,
): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_save_database", { id, title, description, schemaJson });
    return;
  }
  const items = read<WorkspaceDatabase>(DATABASES);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The database could not be found.");
  item.title = title;
  item.description = description;
  item.schemaJson = schemaJson;
  item.updatedAt = new Date().toISOString();
  write(DATABASES, items);
}

export async function archiveWorkspaceDatabase(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_archive_database", { id });
    return;
  }
  const items = read<WorkspaceDatabase>(DATABASES);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The database could not be found.");
  item.isArchived = true;
  item.updatedAt = new Date().toISOString();
  write(DATABASES, items);
}


export async function listArchivedWorkspaceDatabases(): Promise<WorkspaceDatabase[]> {
  if (runningInTauri()) return invoke<WorkspaceDatabase[]>("workspace_list_archived_databases");
  return read<WorkspaceDatabase>(DATABASES).filter(item => item.isArchived)
    .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
}

export async function restoreWorkspaceDatabase(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_restore_database", { id });
    return;
  }
  const items = read<WorkspaceDatabase>(DATABASES);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The archived database could not be found.");
  item.isArchived = false;
  item.updatedAt = new Date().toISOString();
  write(DATABASES, items);
}

export async function deleteWorkspaceDatabase(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_database", { id });
    return;
  }
  write(DATABASES, read<WorkspaceDatabase>(DATABASES).filter(item => item.id !== id));
  write(ROWS, read<WorkspaceDatabaseRow>(ROWS).filter(item => item.databaseId !== id));
  write(VIEWS, read<WorkspaceDatabaseView>(VIEWS).filter(item => item.databaseId !== id));
}

export async function listWorkspaceDatabaseRows(databaseId: number): Promise<WorkspaceDatabaseRow[]> {
  if (runningInTauri()) return invoke<WorkspaceDatabaseRow[]>("workspace_list_database_rows", { databaseId });
  return read<WorkspaceDatabaseRow>(ROWS)
    .filter(row => row.databaseId === databaseId)
    .sort((a, b) => a.position - b.position || a.id - b.id);
}

export async function createWorkspaceDatabaseRow(databaseId: number, valuesJson = "{}"): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_database_row", { databaseId, valuesJson });
  const rows = read<WorkspaceDatabaseRow>(ROWS);
  const id = nextId(rows);
  const now = new Date().toISOString();
  const position = rows.filter(row => row.databaseId === databaseId).reduce((max, row) => Math.max(max, row.position), -1) + 1;
  rows.push({ id, databaseId, valuesJson, position, createdAt: now, updatedAt: now });
  write(ROWS, rows);
  return id;
}

export async function saveWorkspaceDatabaseRow(id: number, valuesJson: string): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_save_database_row", { id, valuesJson });
    return;
  }
  const rows = read<WorkspaceDatabaseRow>(ROWS);
  const row = rows.find(item => item.id === id);
  if (!row) throw new Error("The database row could not be found.");
  row.valuesJson = valuesJson;
  row.updatedAt = new Date().toISOString();
  write(ROWS, rows);
}

export async function deleteWorkspaceDatabaseRow(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_database_row", { id });
    return;
  }
  write(ROWS, read<WorkspaceDatabaseRow>(ROWS).filter(item => item.id !== id));
}

export async function listWorkspaceDatabaseViews(databaseId: number): Promise<WorkspaceDatabaseView[]> {
  if (runningInTauri()) return invoke<WorkspaceDatabaseView[]>("workspace_list_database_views", { databaseId });
  return read<WorkspaceDatabaseView>(VIEWS).filter(item => item.databaseId === databaseId);
}

export async function createWorkspaceDatabaseView(
  databaseId: number,
  name: string,
  viewType: string,
  configJson = "{}",
): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_database_view", { databaseId, name, viewType, configJson });
  const views = read<WorkspaceDatabaseView>(VIEWS);
  const id = nextId(views);
  const now = new Date().toISOString();
  views.push({ id, databaseId, name, viewType, configJson, createdAt: now, updatedAt: now });
  write(VIEWS, views);
  return id;
}

export async function saveWorkspaceDatabaseView(
  id: number,
  name: string,
  viewType: string,
  configJson = "{}",
): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_save_database_view", { id, name, viewType, configJson });
    return;
  }
  const views = read<WorkspaceDatabaseView>(VIEWS);
  const view = views.find(item => item.id === id);
  if (!view) throw new Error("The database view could not be found.");
  view.name = name;
  view.viewType = viewType;
  view.configJson = configJson;
  view.updatedAt = new Date().toISOString();
  write(VIEWS, views);
}

export async function deleteWorkspaceDatabaseView(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_database_view", { id });
    return;
  }
  write(VIEWS, read<WorkspaceDatabaseView>(VIEWS).filter(item => item.id !== id));
}
