import { invoke } from "@tauri-apps/api/core";
import { listWorkspacePages } from "./workspace-api";
import { listWorkspaceNoteReflections, type WorkspaceNoteReflection } from "./workspace-review-api";

export type WorkspaceProgressRange = "all" | "30d" | "12m";

export interface WorkspaceProgressEvent {
  id: number;
  eventType: string;
  resourceId: number;
  pageTitle: string | null;
  pageIcon: string | null;
  createdAt: string;
  editCount: number;
  entityType?: string;
}
export interface WorkspaceAchievement {
  id: number;
  title: string;
  description: string;
  icon: string;
  achievedAt: string;
  pageId: number | null;
  pageTitle: string | null;
  createdAt: string;
}
export interface WorkspaceProgressStats {
  notes: number;
  writingSessions: number;
  writingDays: number;
  reflections: number;
  revisions: number;
  achievements: number;
}
export interface WorkspaceProgress {
  events: WorkspaceProgressEvent[];
  achievements: WorkspaceAchievement[];
  stats: WorkspaceProgressStats;
}

const ACHIEVEMENTS_KEY = "miora.workspace.achievements.v1";
const ACTIVITY_KEY = "miora.workspace.activity.v1";
const REVISIONS_KEY = "miora.workspace.revisions.v1";
const REFLECTIONS_KEY = "miora.workspace.note-reflections.v1";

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
function rangeDays(range: WorkspaceProgressRange): number | null {
  return range === "30d" ? 30 : range === "12m" ? 365 : null;
}
function dateStart(days: number | null): number {
  return days === null ? 0 : Date.now() - days * 86400000;
}

export async function createWorkspaceAchievement(input: {
  title: string;
  description: string;
  icon: string;
  achievedAt: string;
  pageId?: number | null;
}): Promise<WorkspaceAchievement> {
  const title = input.title.trim();
  if (!title || title.length > 180) throw new Error("Achievement title must contain 1 to 180 characters.");
  if (runningInTauri()) {
    return invoke<WorkspaceAchievement>("workspace_create_achievement", {
      title,
      description: input.description.trim(),
      icon: input.icon.trim() || "🏆",
      achievedAt: input.achievedAt,
      pageId: input.pageId ?? null,
    });
  }
  const all = read<WorkspaceAchievement>(ACHIEVEMENTS_KEY);
  const item: WorkspaceAchievement = {
    id: Date.now() + Math.floor(Math.random() * 1000),
    title,
    description: input.description.trim(),
    icon: input.icon.trim() || "🏆",
    achievedAt: input.achievedAt,
    pageId: input.pageId ?? null,
    pageTitle: null,
    createdAt: new Date().toISOString(),
  };
  if (item.pageId !== null) {
    const pages = await listWorkspacePages();
    item.pageTitle = pages.find(page => page.id === item.pageId)?.title || null;
  }
  all.push(item);
  write(ACHIEVEMENTS_KEY, all);
  return item;
}

export async function deleteWorkspaceAchievement(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_achievement", { id });
    return;
  }
  write(ACHIEVEMENTS_KEY, read<WorkspaceAchievement>(ACHIEVEMENTS_KEY).filter(item => item.id !== id));
}

export async function getWorkspaceProgress(range: WorkspaceProgressRange = "all"): Promise<WorkspaceProgress> {
  const days = rangeDays(range);
  if (runningInTauri()) {
    return invoke<WorkspaceProgress>("workspace_get_progress", { rangeDays: days });
  }
  const allEvents = read<WorkspaceProgressEvent>(ACTIVITY_KEY);
  const start = dateStart(days);
  const pages = await listWorkspacePages();
  const pageMap = new Map(pages.map(page => [page.id, page]));
  const filtered = allEvents.filter(item => Date.parse(item.createdAt) >= start && item.entityType === "page")
    .map(item => ({
      id: item.id,
      eventType: item.eventType,
      resourceId: item.resourceId,
      pageTitle: pageMap.get(item.resourceId)?.title || null,
      pageIcon: pageMap.get(item.resourceId)?.icon || null,
      createdAt: item.createdAt,
      editCount: 1,
    }))
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
  const events: WorkspaceProgressEvent[] = [];
  for (const event of filtered) {
    if (event.eventType === "page.updated") {
      const day = event.createdAt.slice(0, 10);
      const previous = events.find(item => item.eventType === "page.updated" && item.resourceId === event.resourceId && item.createdAt.slice(0, 10) === day);
      if (previous) {
        previous.editCount += 1;
        continue;
      }
    }
    events.push(event);
  }
  const allAchievements = read<WorkspaceAchievement>(ACHIEVEMENTS_KEY);
  const achievements = allAchievements.filter(item => Date.parse(item.achievedAt + "T00:00:00") >= start)
    .sort((a, b) => b.achievedAt.localeCompare(a.achievedAt));
  const rangeEvents = allEvents.filter(item => item.entityType === "page" && Date.parse(item.createdAt) >= start);
  const sessions = new Set(rangeEvents.filter(item => item.eventType === "page.updated")
    .map(item => item.resourceId + ":" + item.createdAt.slice(0, 10)));
  const writingDays = new Set(rangeEvents.filter(item => item.eventType === "page.updated")
    .map(item => item.createdAt.slice(0, 10)));
  const reflections: WorkspaceNoteReflection[] = read<WorkspaceNoteReflection>(REFLECTIONS_KEY)
    .filter(item => Date.parse(item.createdAt) >= start);
  const revisions = read<{id:number;pageId:number;createdAt?:string}>(REVISIONS_KEY)
    .filter(item => !item.createdAt || Date.parse(item.createdAt) >= start);
  return {
    events,
    achievements,
    stats: {
      notes: pages.length,
      writingSessions: sessions.size,
      writingDays: writingDays.size,
      reflections: reflections.length,
      revisions: revisions.length,
      achievements: achievements.length,
    },
  };
}
