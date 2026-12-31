import { invoke } from "@tauri-apps/api/core";

export interface WorkspacePageRevision {
  id: number;
  pageId: number;
  title: string;
  bodyJson: string;
  propertiesJson: string;
  createdAt: string;
}

export interface WorkspaceComment {
  id: number;
  pageId: number;
  parentId: number | null;
  authorLabel: string;
  body: string;
  isResolved: boolean;
  createdAt: string;
  updatedAt: string;
}

const REVISION_KEY = "miora.workspace.revisions.v1";
const COMMENT_KEY = "miora.workspace.comments.v1";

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

function write<T>(key: string, items: T[]): void {
  localStorage.setItem(key, JSON.stringify(items));
}

export async function listPageRevisions(pageId: number): Promise<WorkspacePageRevision[]> {
  if (runningInTauri()) return invoke<WorkspacePageRevision[]>("workspace_list_page_revisions", { pageId });
  return read<WorkspacePageRevision>(REVISION_KEY)
    .filter(item => item.pageId === pageId)
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
}

export async function restorePageRevision(pageId: number, revisionId: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_restore_page_revision", { pageId, revisionId });
    return;
  }
  const revisions = read<WorkspacePageRevision>(REVISION_KEY);
  const revision = revisions.find(item => item.id === revisionId && item.pageId === pageId);
  if (!revision) throw new Error("The selected page revision could not be found.");

  const pages = read<{id:number;title:string;bodyJson:string;propertiesJson:string;updatedAt:string} & Record<string,unknown>>(
    "miora.workspace.pages.v1",
  );
  const page = pages.find(item => item.id === pageId);
  if (!page) throw new Error("The page could not be found.");

  const now = new Date().toISOString();
  const next = [...revisions, {
    id: Date.now(),
    pageId,
    title: page.title,
    bodyJson: page.bodyJson,
    propertiesJson: page.propertiesJson,
    createdAt: now,
  }];
  write(REVISION_KEY, next);
  page.title = revision.title;
  page.bodyJson = revision.bodyJson;
  page.propertiesJson = revision.propertiesJson;
  page.updatedAt = now;
  write("miora.workspace.pages.v1", pages);
}

export async function listPageComments(pageId: number): Promise<WorkspaceComment[]> {
  if (runningInTauri()) return invoke<WorkspaceComment[]>("workspace_list_comments", { pageId });
  return read<WorkspaceComment>(COMMENT_KEY)
    .filter(item => item.pageId === pageId)
    .sort((a, b) => a.createdAt.localeCompare(b.createdAt));
}

export async function createPageComment(pageId: number, body: string): Promise<number> {
  if (runningInTauri()) {
    return invoke<number>("workspace_create_comment", {
      pageId,
      parentId: null,
      authorLabel: "You",
      body,
    });
  }
  const items = read<WorkspaceComment>(COMMENT_KEY);
  const id = items.reduce((max, item) => Math.max(max, item.id), 0) + 1;
  const now = new Date().toISOString();
  items.push({
    id, pageId, parentId: null, authorLabel: "You", body,
    isResolved: false, createdAt: now, updatedAt: now,
  });
  write(COMMENT_KEY, items);
  return id;
}

export async function setPageCommentResolved(id: number, resolved: boolean): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_set_comment_resolved", { id, resolved });
    return;
  }
  const items = read<WorkspaceComment>(COMMENT_KEY);
  const comment = items.find(item => item.id === id);
  if (!comment) throw new Error("The comment could not be found.");
  comment.isResolved = resolved;
  comment.updatedAt = new Date().toISOString();
  write(COMMENT_KEY, items);
}

export async function deletePageComment(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_comment", { id });
    return;
  }
  write(COMMENT_KEY, read<WorkspaceComment>(COMMENT_KEY).filter(item => item.id !== id));
}
