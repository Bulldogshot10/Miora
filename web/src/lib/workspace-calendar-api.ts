import { invoke } from "@tauri-apps/api/core";

export interface WorkspaceEvent {
  id: number;
  title: string;
  description: string;
  startsAt: string;
  endsAt: string | null;
  color: string;
  createdAt: string;
  updatedAt: string;
}

const KEY = "miora.workspace.events.v1";

function runningInTauri(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

function read(): WorkspaceEvent[] {
  try {
    const value: unknown = JSON.parse(localStorage.getItem(KEY) || "[]");
    return Array.isArray(value) ? value as WorkspaceEvent[] : [];
  } catch {
    return [];
  }
}

function write(items: WorkspaceEvent[]): void {
  localStorage.setItem(KEY, JSON.stringify(items));
}

export async function listWorkspaceEvents(from: string, to: string): Promise<WorkspaceEvent[]> {
  if (runningInTauri()) return invoke<WorkspaceEvent[]>("workspace_list_events", { from, to });
  return read().filter(item => item.startsAt >= from && item.startsAt <= to)
    .sort((a, b) => a.startsAt.localeCompare(b.startsAt));
}

export async function createWorkspaceEvent(input: {
  title: string;
  description: string;
  startsAt: string;
  endsAt: string | null;
  color: string;
}): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_event", input);
  const items = read();
  const id = items.reduce((max, item) => Math.max(max, item.id), 0) + 1;
  const now = new Date().toISOString();
  items.push({ id, ...input, createdAt: now, updatedAt: now });
  write(items);
  return id;
}

export async function saveWorkspaceEvent(input: {
  id: number;
  title: string;
  description: string;
  startsAt: string;
  endsAt: string | null;
  color: string;
}): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_save_event", input);
    return;
  }
  const items = read();
  const index = items.findIndex(item => item.id === input.id);
  if (index < 0) throw new Error("The event could not be found.");
  items[index] = { ...items[index], ...input, updatedAt: new Date().toISOString() };
  write(items);
}

export async function deleteWorkspaceEvent(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_event", { id });
    return;
  }
  write(read().filter(item => item.id !== id));
}
