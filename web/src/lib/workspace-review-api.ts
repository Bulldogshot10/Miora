import { invoke } from "@tauri-apps/api/core";
import { listWorkspacePages } from "./workspace-api";

export type ReviewRating = "again" | "hard" | "good" | "easy";

export interface WorkspaceNoteReview {
  id: number;
  pageId: number;
  title: string;
  icon: string;
  createdAt: string;
  updatedAt: string;
  lastReviewedAt: string | null;
  nextReviewAt: string;
  intervalDays: number;
  reviewCount: number;
}

export interface WorkspaceNoteReflection {
  id: number;
  pageId: number;
  rating: ReviewRating;
  reflection: string;
  createdAt: string;
}

export interface WorkspaceNoteReviewState {
  pageId: number;
  lastReviewedAt: string;
  nextReviewAt: string;
  intervalDays: number;
  reviewCount: number;
}

const REVIEW_STATE_KEY = "miora.workspace.note-review-state.v1";
const REFLECTIONS_KEY = "miora.workspace.note-reflections.v1";
const ACTIVITY_KEY = "miora.workspace.activity.v1";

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
function recordReflectionActivity(pageId: number): void {
  const events = read<Record<string, unknown>>(ACTIVITY_KEY);
  events.push({
    id: Date.now() + Math.floor(Math.random() * 1000),
    eventType: "page.reflected",
    entityType: "page",
    resourceId: pageId,
    createdAt: new Date().toISOString(),
  });
  write(ACTIVITY_KEY, events.slice(-1000));
}
const intervals: Record<ReviewRating, number> = { again: 1, hard: 3, good: 7, easy: 30 };

export async function listDueWorkspaceReviews(): Promise<WorkspaceNoteReview[]> {
  if (runningInTauri()) return invoke<WorkspaceNoteReview[]>("workspace_list_due_note_reviews");
  const pages = await listWorkspacePages();
  const states = read<WorkspaceNoteReviewState>(REVIEW_STATE_KEY);
  const now = Date.now();
  return pages.map(page => {
    const state = states.find(item => item.pageId === page.id);
    const firstDue = Date.parse(page.createdAt) + 7 * 86400000;
    const nextReviewAt = state?.nextReviewAt || new Date(firstDue).toISOString();
    return {
      id: page.id,
      pageId: page.id,
      title: page.title,
      icon: page.icon,
      createdAt: page.createdAt,
      updatedAt: page.updatedAt,
      lastReviewedAt: state?.lastReviewedAt || null,
      nextReviewAt,
      intervalDays: state?.intervalDays || 7,
      reviewCount: state?.reviewCount || 0,
    };
  }).filter(item => Number.isFinite(Date.parse(item.nextReviewAt)) && Date.parse(item.nextReviewAt) <= now)
    .sort((a, b) => a.nextReviewAt.localeCompare(b.nextReviewAt))
    .slice(0, 100);
}

export async function listWorkspaceNoteReflections(pageId: number): Promise<WorkspaceNoteReflection[]> {
  if (runningInTauri()) return invoke<WorkspaceNoteReflection[]>("workspace_list_note_reflections", { pageId });
  return read<WorkspaceNoteReflection>(REFLECTIONS_KEY)
    .filter(item => item.pageId === pageId)
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt))
    .slice(0, 100);
}

export async function saveWorkspaceNoteReflection(
  pageId: number,
  rating: ReviewRating,
  reflection: string,
): Promise<WorkspaceNoteReviewState> {
  const body = reflection.trim();
  if (!body || body.length > 5000) throw new Error("Reflection must contain 1 to 5,000 characters.");
  if (runningInTauri()) {
    return invoke<WorkspaceNoteReviewState>("workspace_save_note_reflection", { pageId, rating, reflection: body });
  }
  const now = new Date();
  const intervalDays = intervals[rating];
  const state: WorkspaceNoteReviewState = {
    pageId,
    lastReviewedAt: now.toISOString(),
    nextReviewAt: new Date(now.getTime() + intervalDays * 86400000).toISOString(),
    intervalDays,
    reviewCount: 1,
  };
  const states = read<WorkspaceNoteReviewState>(REVIEW_STATE_KEY);
  const previous = states.find(item => item.pageId === pageId);
  state.reviewCount = (previous?.reviewCount || 0) + 1;
  write(REVIEW_STATE_KEY, [...states.filter(item => item.pageId !== pageId), state]);
  const reflections = read<WorkspaceNoteReflection>(REFLECTIONS_KEY);
  reflections.push({
    id: Date.now() + Math.floor(Math.random() * 1000),
    pageId,
    rating,
    reflection: body,
    createdAt: now.toISOString(),
  });
  write(REFLECTIONS_KEY, reflections);
  recordReflectionActivity(pageId);
  return state;
}
