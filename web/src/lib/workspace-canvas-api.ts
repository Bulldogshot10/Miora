import { invoke } from "@tauri-apps/api/core";

export interface WorkspaceCanvasNode {
  id: number;
  pageId: number | null;
  title: string;
  body: string;
  x: number;
  y: number;
  width: number;
  height: number;
  color: string;
  createdAt: string;
  updatedAt: string;
}

export interface WorkspaceCanvasEdge {
  id: number;
  fromNodeId: number;
  toNodeId: number;
  label: string;
  createdAt: string;
}

const NODE_KEY = "miora.workspace.canvas.nodes.v1";
const EDGE_KEY = "miora.workspace.canvas.edges.v1";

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

function nextId(items: Array<{id:number}>): number {
  return items.reduce((max, item) => Math.max(max, item.id), 0) + 1;
}

export async function listCanvasNodes(): Promise<WorkspaceCanvasNode[]> {
  if (runningInTauri()) return invoke<WorkspaceCanvasNode[]>("workspace_list_canvas_nodes");
  return read<WorkspaceCanvasNode>(NODE_KEY);
}

export async function createCanvasNode(input: {
  pageId: number | null;
  title: string;
  body: string;
  x: number;
  y: number;
  color: string;
}): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_canvas_node", input);
  const nodes = read<WorkspaceCanvasNode>(NODE_KEY);
  const id = nextId(nodes);
  const now = new Date().toISOString();
  nodes.push({ id, ...input, width: 280, height: 180, createdAt: now, updatedAt: now });
  write(NODE_KEY, nodes);
  return id;
}

export async function saveCanvasNode(input: {
  id: number;
  title: string;
  body: string;
  x: number;
  y: number;
  color: string;
}): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_save_canvas_node", input);
    return;
  }
  const nodes = read<WorkspaceCanvasNode>(NODE_KEY);
  const node = nodes.find(item => item.id === input.id);
  if (!node) throw new Error("The Canvas card could not be found.");
  Object.assign(node, input, { updatedAt: new Date().toISOString() });
  write(NODE_KEY, nodes);
}

export async function deleteCanvasNode(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_canvas_node", { id });
    return;
  }
  write(NODE_KEY, read<WorkspaceCanvasNode>(NODE_KEY).filter(item => item.id !== id));
  write(EDGE_KEY, read<WorkspaceCanvasEdge>(EDGE_KEY).filter(item => item.fromNodeId !== id && item.toNodeId !== id));
}

export async function listCanvasEdges(): Promise<WorkspaceCanvasEdge[]> {
  if (runningInTauri()) return invoke<WorkspaceCanvasEdge[]>("workspace_list_canvas_edges");
  return read<WorkspaceCanvasEdge>(EDGE_KEY);
}

export async function createCanvasEdge(fromNodeId: number, toNodeId: number, label = ""): Promise<number> {
  if (runningInTauri()) return invoke<number>("workspace_create_canvas_edge", { fromNodeId, toNodeId, label });
  if (fromNodeId === toNodeId) throw new Error("A Canvas card cannot connect to itself.");
  const edges = read<WorkspaceCanvasEdge>(EDGE_KEY);
  if (edges.some(item => item.fromNodeId === fromNodeId && item.toNodeId === toNodeId)) {
    throw new Error("These cards are already connected.");
  }
  const id = nextId(edges);
  edges.push({ id, fromNodeId, toNodeId, label, createdAt: new Date().toISOString() });
  write(EDGE_KEY, edges);
  return id;
}

export async function deleteCanvasEdge(id: number): Promise<void> {
  if (runningInTauri()) {
    await invoke("workspace_delete_canvas_edge", { id });
    return;
  }
  write(EDGE_KEY, read<WorkspaceCanvasEdge>(EDGE_KEY).filter(item => item.id !== id));
}
