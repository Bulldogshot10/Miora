import { invoke } from "@tauri-apps/api/core";

export interface WorkspaceReminder {
  id: number;
  title: string;
  body: string;
  dueAt: string;
  completedAt: string | null;
  repeatRuleJson: string;
  notificationId: number | null;
  createdAt: string;
}

export interface WorkspaceAutomation {
  id: number;
  name: string;
  enabled: boolean;
  triggerJson: string;
  actionsJson: string;
  notificationId: number | null;
  lastRunAt: string | null;
  nextRunAt: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface WorkspaceNotification {
  id: number;
  title: string;
  body: string;
  isRead: boolean;
  createdAt: string;
}

const KEYS = {
  reminders: "miora.workspace.reminders.v1",
  automations: "miora.workspace.automations.v1",
  notifications: "miora.workspace.notifications.v1",
};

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

function nextId(items: Array<{id: number}>): number {
  return items.reduce((max, item) => Math.max(max, item.id), 0) + 1;
}

export async function listWorkspaceReminders(includeCompleted = false): Promise<WorkspaceReminder[]> {
  if (runningInTauri()) return invoke<WorkspaceReminder[]>("workspace_list_reminders", { includeCompleted });
  return read<WorkspaceReminder>(KEYS.reminders)
    .filter(item => includeCompleted || !item.completedAt)
    .sort((a, b) => a.dueAt.localeCompare(b.dueAt));
}

export async function createWorkspaceReminder(input: {
  title: string;
  body: string;
  dueAt: string;
  repeatRuleJson: string;
}): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_reminder", input);
  const items = read<WorkspaceReminder>(KEYS.reminders);
  const id = nextId(items);
  items.push({
    id, ...input, completedAt: null, notificationId: null, createdAt: new Date().toISOString(),
  });
  write(KEYS.reminders, items);
  return id;
}

export async function setWorkspaceReminderNotificationId(id: number, notificationId: number | null): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_set_reminder_notification_id", { id, notificationId });
    return;
  }
  const items = read<WorkspaceReminder>(KEYS.reminders);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The reminder could not be found.");
  item.notificationId = notificationId;
  write(KEYS.reminders, items);
}

export async function completeWorkspaceReminder(id: number): Promise<number | null> {
  if (runningInTauri()) return invoke<number | null>("workspace_complete_reminder", { id });
  const items = read<WorkspaceReminder>(KEYS.reminders);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The reminder could not be found.");
  item.completedAt = new Date().toISOString();
  write(KEYS.reminders, items);
  return item.notificationId;
}

export async function deleteWorkspaceReminder(id: number): Promise<number | null> {
  if (runningInTauri()) return invoke<number | null>("workspace_delete_reminder", { id });
  const items = read<WorkspaceReminder>(KEYS.reminders);
  const item = items.find(entry => entry.id === id);
  write(KEYS.reminders, items.filter(entry => entry.id !== id));
  return item?.notificationId ?? null;
}

export async function listWorkspaceAutomations(): Promise<WorkspaceAutomation[]> {
  if (runningInTauri()) return invoke<WorkspaceAutomation[]>("workspace_list_automations");
  return read<WorkspaceAutomation>(KEYS.automations)
    .sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
}

export async function createWorkspaceAutomation(input: {
  name: string;
  enabled: boolean;
  triggerJson: string;
  actionsJson: string;
}): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_automation", input);
  const items = read<WorkspaceAutomation>(KEYS.automations);
  const id = nextId(items);
  const now = new Date().toISOString();
  items.push({
    id, ...input, notificationId: null, lastRunAt: null, nextRunAt: null, createdAt: now, updatedAt: now,
  });
  write(KEYS.automations, items);
  return id;
}

export async function setWorkspaceAutomationEnabled(id: number, enabled: boolean): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_set_automation_enabled", { id, enabled });
    return;
  }
  const items = read<WorkspaceAutomation>(KEYS.automations);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The automation could not be found.");
  item.enabled = enabled;
  item.updatedAt = new Date().toISOString();
  write(KEYS.automations, items);
}

export async function setWorkspaceAutomationNotification(
  id: number,
  notificationId: number | null,
  nextRunAt: string | null,
): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_set_automation_notification", { id, notificationId, nextRunAt });
    return;
  }
  const items = read<WorkspaceAutomation>(KEYS.automations);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The automation could not be found.");
  item.notificationId = notificationId;
  item.nextRunAt = nextRunAt;
  item.updatedAt = new Date().toISOString();
  write(KEYS.automations, items);
}

export async function deleteWorkspaceAutomation(id: number): Promise<number | null> {
  if (runningInTauri()) return invoke<number | null>("workspace_delete_automation", { id });
  const items = read<WorkspaceAutomation>(KEYS.automations);
  const item = items.find(entry => entry.id === id);
  write(KEYS.automations, items.filter(entry => entry.id !== id));
  return item?.notificationId ?? null;
}

export async function recordWorkspaceAutomationRun(
  id: number,
  status: string,
  resultJson: string,
): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_record_automation_run", { id, status, resultJson });
    return;
  }
  const items = read<WorkspaceAutomation>(KEYS.automations);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The automation could not be found.");
  item.lastRunAt = new Date().toISOString();
  write(KEYS.automations, items);
}

export async function listWorkspaceNotifications(): Promise<WorkspaceNotification[]> {
  if (runningInTauri()) return invoke<WorkspaceNotification[]>("workspace_list_notifications");
  return read<WorkspaceNotification>(KEYS.notifications)
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
}

export async function addWorkspaceNotification(title: string, body: string): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_add_notification", { title, body });
    return;
  }
  const items = read<WorkspaceNotification>(KEYS.notifications);
  items.push({ id: nextId(items), title, body, isRead: false, createdAt: new Date().toISOString() });
  write(KEYS.notifications, items);
}

export async function markWorkspaceNotificationRead(id: number, isRead = true): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_mark_notification_read", { id, isRead });
    return;
  }
  const items = read<WorkspaceNotification>(KEYS.notifications);
  const item = items.find(entry => entry.id === id);
  if (!item) throw new Error("The notification could not be found.");
  item.isRead = isRead;
  write(KEYS.notifications, items);
}
