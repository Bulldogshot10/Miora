import { invoke } from "@tauri-apps/api/core";

export interface WorkspaceForm {
  id: number;
  title: string;
  description: string;
  schemaJson: string;
  isEnabled: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface WorkspaceFormSubmission {
  id: number;
  formId: number;
  valuesJson: string;
  createdAt: string;
}

export interface WorkspaceTemplate {
  id: number;
  name: string;
  description: string;
  templateJson: string;
  createdAt: string;
  updatedAt: string;
}

const FORMS = "miora.workspace.forms.v1";
const SUBMISSIONS = "miora.workspace.form-submissions.v1";
const TEMPLATES = "miora.workspace.templates.v1";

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

export async function listWorkspaceForms(): Promise<WorkspaceForm[]> {
  if (runningInTauri()) return invoke<WorkspaceForm[]>("workspace_list_forms");
  return read<WorkspaceForm>(FORMS).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
}

export async function createWorkspaceForm(
  title: string,
  description: string,
  schemaJson: string,
): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_form", { title, description, schemaJson });
  const items = read<WorkspaceForm>(FORMS);
  const id = nextId(items);
  const now = new Date().toISOString();
  items.push({ id, title, description, schemaJson, isEnabled: true, createdAt: now, updatedAt: now });
  write(FORMS, items);
  return id;
}

export async function setWorkspaceFormEnabled(id: number, enabled: boolean): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_set_form_enabled", { id, enabled });
    return;
  }
  const items = read<WorkspaceForm>(FORMS);
  const item = items.find(form => form.id === id);
  if (!item) throw new Error("The form could not be found.");
  item.isEnabled = enabled;
  item.updatedAt = new Date().toISOString();
  write(FORMS, items);
}

export async function deleteWorkspaceForm(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_form", { id });
    return;
  }
  write(FORMS, read<WorkspaceForm>(FORMS).filter(item => item.id !== id));
}

export async function submitWorkspaceForm(formId: number, valuesJson: string): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_submit_form", { formId, valuesJson });
  const form = read<WorkspaceForm>(FORMS).find(item => item.id === formId);
  if (!form?.isEnabled) throw new Error("This form is disabled.");
  const items = read<WorkspaceFormSubmission>(SUBMISSIONS);
  const id = nextId(items);
  items.push({ id, formId, valuesJson, createdAt: new Date().toISOString() });
  write(SUBMISSIONS, items);
  return id;
}

export async function listWorkspaceFormSubmissions(formId: number): Promise<WorkspaceFormSubmission[]> {
  if (runningInTauri()) return invoke<WorkspaceFormSubmission[]>("workspace_list_form_submissions", { formId });
  return read<WorkspaceFormSubmission>(SUBMISSIONS)
    .filter(item => item.formId === formId)
    .sort((a, b) => b.createdAt.localeCompare(a.createdAt));
}

export async function listWorkspaceTemplates(): Promise<WorkspaceTemplate[]> {
  if (runningInTauri()) return invoke<WorkspaceTemplate[]>("workspace_list_templates");
  return read<WorkspaceTemplate>(TEMPLATES).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt));
}

export async function createWorkspaceTemplate(
  name: string,
  description: string,
  templateJson: string,
): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_template", { name, description, templateJson });
  const items = read<WorkspaceTemplate>(TEMPLATES);
  const id = nextId(items);
  const now = new Date().toISOString();
  items.push({ id, name, description, templateJson, createdAt: now, updatedAt: now });
  write(TEMPLATES, items);
  return id;
}

export async function deleteWorkspaceTemplate(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_template", { id });
    return;
  }
  write(TEMPLATES, read<WorkspaceTemplate>(TEMPLATES).filter(item => item.id !== id));
}
