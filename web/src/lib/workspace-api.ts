import { invoke } from "@tauri-apps/api/core";

export interface WorkspacePage {
  id: number;
  title: string;
  icon: string;
  parentId: number | null;
  bodyJson: string;
  propertiesJson: string;
  isFavorite: boolean;
  isArchived: boolean;
  createdAt: string;
  updatedAt: string;
}

const STORAGE_KEY = "miora.workspace.pages.v1";

function runningInTauri(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

function readBrowserPages(): WorkspacePage[] {
  try {
    const parsed: unknown = JSON.parse(localStorage.getItem(STORAGE_KEY) || "[]");
    return Array.isArray(parsed) ? parsed as WorkspacePage[] : [];
  } catch {
    return [];
  }
}

function writeBrowserPages(pages: WorkspacePage[]): void {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(pages));
}

function recordBrowserActivity(eventType: string, pageId: number): void {
  try {
    const key = "miora.workspace.activity.v1";
    const raw: unknown = JSON.parse(localStorage.getItem(key) || "[]");
    const events = Array.isArray(raw) ? raw as Array<Record<string, unknown>> : [];
    events.push({
      id: Date.now() + Math.floor(Math.random() * 1000),
      eventType,
      entityType: "page",
      resourceId: pageId,
      createdAt: new Date().toISOString(),
    });
    localStorage.setItem(key, JSON.stringify(events.slice(-1000)));
  } catch {
    // Local activity is optional metadata; page writes remain authoritative.
  }
}

export async function listWorkspacePages(): Promise<WorkspacePage[]> {
  if (runningInTauri()) return invoke<WorkspacePage[]>("workspace_list_pages");
  return readBrowserPages()
    .filter(page => !page.isArchived)
    .sort((a, b) => Number(b.isFavorite) - Number(a.isFavorite) || b.updatedAt.localeCompare(a.updatedAt));
}

export async function getWorkspacePage(id: number): Promise<WorkspacePage | null> {
  if (runningInTauri()) return invoke<WorkspacePage | null>("workspace_get_page", { id });
  return readBrowserPages().find(page => page.id === id) || null;
}

export async function createWorkspacePage(title: string, parentId: number | null = null): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_page", { title, parentId });
  const pages = readBrowserPages();
  const id = pages.reduce((max, page) => Math.max(max, page.id), 0) + 1;
  const now = new Date().toISOString();
  pages.push({
    id, title, icon: "📄", parentId,
    bodyJson: JSON.stringify({ type: "doc", content: [{ type: "paragraph" }] }),
    propertiesJson: "{}", isFavorite: false, isArchived: false,
    createdAt: now, updatedAt: now,
  });
  writeBrowserPages(pages);
  recordBrowserActivity("page.created", id);
  return id;
}

export async function saveWorkspacePage(
  id: number,
  title: string,
  icon: string,
  bodyJson: string,
  propertiesJson = "{}",
): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_save_page", { id, title, icon, bodyJson, propertiesJson });
    return;
  }
  const pages = readBrowserPages();
  const index = pages.findIndex(page => page.id === id);
  if (index < 0) throw new Error("The page could not be found.");
  const previous = pages[index];
  if (
    previous.title !== title ||
    previous.bodyJson !== bodyJson ||
    previous.propertiesJson !== propertiesJson
  ) {
    const revisionKey = "miora.workspace.revisions.v1";
    let revisions: Array<{
      id: number; pageId: number; title: string; bodyJson: string;
      propertiesJson: string; createdAt: string;
    }> = [];
    try {
      const parsed: unknown = JSON.parse(localStorage.getItem(revisionKey) || "[]");
      if (Array.isArray(parsed)) revisions = parsed as typeof revisions;
    } catch {
      revisions = [];
    }
    revisions.push({
      id: Date.now(),
      pageId: id,
      title: previous.title,
      bodyJson: previous.bodyJson,
      propertiesJson: previous.propertiesJson,
      createdAt: new Date().toISOString(),
    });
    const pageRevisions = revisions.filter(item => item.pageId === id);
    const keep = new Set(
      pageRevisions
        .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
        .slice(0, 50)
        .map(item => item.id),
    );
    revisions = revisions.filter(item => item.pageId !== id || keep.has(item.id));
    localStorage.setItem(revisionKey, JSON.stringify(revisions));
  }
  pages[index] = { ...previous, title, icon, bodyJson, propertiesJson, updatedAt: new Date().toISOString() };
  writeBrowserPages(pages);
  if (
    previous.title !== title ||
    previous.bodyJson !== bodyJson ||
    previous.propertiesJson !== propertiesJson
  ) recordBrowserActivity("page.updated", id);
}

export async function setWorkspaceFavorite(id: number, favorite: boolean): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_set_favorite", { id, favorite });
    return;
  }
  const pages = readBrowserPages();
  const page = pages.find(item => item.id === id);
  if (!page) throw new Error("The page could not be found.");
  page.isFavorite = favorite;
  page.updatedAt = new Date().toISOString();
  writeBrowserPages(pages);
}

export async function archiveWorkspacePage(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_archive_page", { id });
    return;
  }
  const pages = readBrowserPages();
  const page = pages.find(item => item.id === id);
  if (!page) throw new Error("The page could not be found.");
  page.isArchived = true;
  page.updatedAt = new Date().toISOString();
  writeBrowserPages(pages);
  recordBrowserActivity("page.archived", id);
}


export async function listArchivedWorkspacePages(): Promise<WorkspacePage[]> {
  if (runningInTauri()) return invoke<WorkspacePage[]>("workspace_list_archived_pages");
  return readBrowserPages().filter(page => page.isArchived)
    .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
}

export async function restoreWorkspacePage(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_restore_page", { id });
    return;
  }
  const pages = readBrowserPages();
  const page = pages.find(item => item.id === id);
  if (!page) throw new Error("The archived page could not be found.");
  page.isArchived = false;
  page.updatedAt = new Date().toISOString();
  writeBrowserPages(pages);
  recordBrowserActivity("page.restored", id);
}

export async function deleteWorkspacePage(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_page", { id });
    return;
  }
  writeBrowserPages(readBrowserPages().filter(page => page.id !== id));
  for (const key of ["miora.workspace.revisions.v1", "miora.workspace.comments.v1"]) {
    try {
      const value: unknown = JSON.parse(localStorage.getItem(key) || "[]");
      if (Array.isArray(value)) {
        localStorage.setItem(key, JSON.stringify(value.filter(item => item && typeof item === "object" && (item as { pageId?: number }).pageId !== id)));
      }
    } catch {
      localStorage.removeItem(key);
    }
  }
}

export async function searchWorkspacePages(query: string): Promise<WorkspacePage[]> {
  if (runningInTauri()) return invoke<WorkspacePage[]>("workspace_search_pages", { query });
  const value = query.trim().toLocaleLowerCase();
  if (!value) return listWorkspacePages();
  return (await listWorkspacePages()).filter(page =>
    page.title.toLocaleLowerCase().includes(value) || page.bodyJson.toLocaleLowerCase().includes(value),
  );
}
