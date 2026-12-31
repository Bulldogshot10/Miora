<script lang="ts">
  import { onMount, tick } from "svelte";
  import {
    ArrowRight, FilePlus2, Link2, Save, Trash2, X,
  } from "@lucide/svelte";
  import {
    createCanvasEdge,
    createCanvasNode,
    deleteCanvasEdge,
    deleteCanvasNode,
    listCanvasEdges,
    listCanvasNodes,
    saveCanvasNode,
    type WorkspaceCanvasEdge,
    type WorkspaceCanvasNode,
  } from "$lib/workspace-canvas-api";

  const COLORS = ["default", "rose", "blue", "green", "amber", "violet"];
  let nodes: WorkspaceCanvasNode[] = [];
  let edges: WorkspaceCanvasEdge[] = [];
  let selectedId: number | null = null;
  let linkFromId: number | null = null;
  let titleDraft = "";
  let bodyDraft = "";
  let colorDraft = "default";
  let error = "";
  let message = "";
  let loading = true;
  let saving = false;
  let boardElement: HTMLDivElement | undefined;
  let editorElement: HTMLElement | undefined;
  let titleInput: HTMLInputElement | undefined;
  let dragOffset = { x: 0, y: 0 };

  $: selectedNode = nodes.find(node => node.id === selectedId) ?? null;

  onMount(() => {
    void refresh();
  });

  async function refresh() {
    loading = true;
    error = "";
    try {
      const [nextNodes, nextEdges] = await Promise.all([listCanvasNodes(), listCanvasEdges()]);
      nodes = nextNodes;
      edges = nextEdges;
      if (selectedId !== null && !nodes.some(node => node.id === selectedId)) selectedId = null;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      loading = false;
    }
  }

  function openNode(node: WorkspaceCanvasNode) {
    selectedId = node.id;
    titleDraft = node.title;
    bodyDraft = node.body;
    colorDraft = node.color;
  }

  async function addNode() {
    error = "";
    try {
      const id = await createCanvasNode({
        pageId: null,
        title: "New idea",
        body: "",
        x: 34 + (nodes.length % 4) * 310,
        y: 34 + Math.floor(nodes.length / 4) * 220,
        color: "default",
      });
      const now = new Date().toISOString();
      const node: WorkspaceCanvasNode = {
        id,
        pageId: null,
        title: "New idea",
        body: "",
        x: 34 + (nodes.length % 4) * 310,
        y: 34 + Math.floor(nodes.length / 4) * 220,
        width: 280,
        height: 180,
        color: "default",
        createdAt: now,
        updatedAt: now,
      };
      nodes = [...nodes, node];
      openNode(node);
      message = "Canvas card created. Add a title and content, then save.";
      await tick();
      editorElement?.scrollIntoView({ behavior: "smooth", block: "nearest" });
      titleInput?.focus();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function saveSelected() {
    if (!selectedNode || saving) return;
    saving = true;
    error = "";
    try {
      const title = titleDraft.trim() || "Untitled";
      await saveCanvasNode({
        id: selectedNode.id,
        title,
        body: bodyDraft,
        x: selectedNode.x,
        y: selectedNode.y,
        color: colorDraft,
      });
      const updated: WorkspaceCanvasNode = {
        ...selectedNode,
        title,
        body: bodyDraft,
        color: colorDraft,
        updatedAt: new Date().toISOString(),
      };
      nodes = nodes.map(node => node.id === updated.id ? updated : node);
      openNode(updated);
      message = "Canvas card saved locally.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      saving = false;
    }
  }

  async function removeSelected() {
    if (!selectedNode || !window.confirm("Delete this Canvas card and its connections?")) return;
    try {
      await deleteCanvasNode(selectedNode.id);
      selectedId = null;
      titleDraft = "";
      bodyDraft = "";
      await refresh();
      message = "Canvas card deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function startDrag(event: DragEvent, node: WorkspaceCanvasNode) {
    const card = event.currentTarget as HTMLElement;
    const bounds = card.getBoundingClientRect();
    dragOffset = {
      x: event.clientX - bounds.left,
      y: event.clientY - bounds.top,
    };
    if (event.dataTransfer) {
      event.dataTransfer.effectAllowed = "move";
      event.dataTransfer.setData("text/plain", String(node.id));
    }
  }

  function allowDrop(event: DragEvent) {
    event.preventDefault();
    if (event.dataTransfer) event.dataTransfer.dropEffect = "move";
  }

  async function dropNode(event: DragEvent) {
    event.preventDefault();
    if (!boardElement || !event.dataTransfer) return;
    const id = Number(event.dataTransfer.getData("text/plain"));
    const node = nodes.find(item => item.id === id);
    if (!node) return;
    const bounds = boardElement.getBoundingClientRect();
    const nextX = Math.max(8, event.clientX - bounds.left + boardElement.scrollLeft - dragOffset.x);
    const nextY = Math.max(8, event.clientY - bounds.top + boardElement.scrollTop - dragOffset.y);
    try {
      await saveCanvasNode({
        id,
        title: node.title,
        body: node.body,
        x: nextX,
        y: nextY,
        color: node.color,
      });
      nodes = nodes.map(item => item.id === id ? { ...item, x: nextX, y: nextY } : item);
      if (selectedId === id) openNode(nodes.find(item => item.id === id)!);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function connectTo(node: WorkspaceCanvasNode) {
    if (linkFromId === null) {
      linkFromId = node.id;
      message = "Choose another card to connect.";
      return;
    }
    if (linkFromId === node.id) {
      linkFromId = null;
      message = "Connection cancelled.";
      return;
    }
    try {
      await createCanvasEdge(linkFromId, node.id);
      linkFromId = null;
      edges = await listCanvasEdges();
      message = "Connection created.";
      error = "";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
      linkFromId = null;
    }
  }

  async function removeEdge(edge: WorkspaceCanvasEdge) {
    try {
      await deleteCanvasEdge(edge.id);
      edges = edges.filter(item => item.id !== edge.id);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function connectedTitle(id: number): string {
    return nodes.find(node => node.id === id)?.title ?? "Deleted card";
  }
</script>

<section class="workspace-canvas-shell">
  <header class="workspace-canvas-header">
    <div>
      <p class="workspace-eyebrow">LOCAL KNOWLEDGE BOARD</p>
      <h2>Canvas</h2>
      <p>Move idea cards around and connect related pages. All positions and links are stored locally.</p>
    </div>
    <div class="workspace-canvas-actions">
      {#if linkFromId !== null}
        <button class="workspace-secondary-button" type="button" onclick={() => { linkFromId = null; }}>
          <X size={14} /> Cancel link
        </button>
      {/if}
      <button class="workspace-primary-button" type="button" onclick={addNode}>
        <FilePlus2 size={15} /> New card
      </button>
    </div>
  </header>

  {#if selectedNode}
    <section class="workspace-canvas-editor" bind:this={editorElement}>
      <div class="workspace-canvas-editor-fields">
        <label>
          <span>Card title</span>
          <input bind:this={titleInput} bind:value={titleDraft} maxlength="160" />
        </label>
        <label>
          <span>Content</span>
          <textarea bind:value={bodyDraft} rows="5" maxlength="8000" placeholder="Write your idea here..."></textarea>
        </label>
        <label>
          <span>Color</span>
          <select bind:value={colorDraft}>
            {#each COLORS as color}<option value={color}>{color}</option>{/each}
          </select>
        </label>
      </div>
      <div class="workspace-canvas-editor-actions">
        <button class="workspace-secondary-button" type="button" onclick={() => connectTo(selectedNode)}>
          <Link2 size={14} /> Connect
        </button>
        <button class="workspace-primary-button" type="button" onclick={saveSelected} disabled={saving}>
          <Save size={14} /> {saving ? "Saving..." : "Save card"}
        </button>
        <button class="workspace-icon-button workspace-danger-button" type="button" onclick={removeSelected} aria-label="Delete card">
          <Trash2 size={15} />
        </button>
      </div>
    </section>
  {/if}

  {#if loading}
    <div class="workspace-db-empty">Loading your Canvas…</div>
  {:else}
    <div class="workspace-canvas-board-wrap">
      <div
        class="workspace-canvas-board"
        role="region"
        aria-label="Canvas board. Drop cards here to move them."
        bind:this={boardElement}
        ondragover={allowDrop}
        ondrop={dropNode}
      >
        {#if nodes.length === 0}
          <div class="workspace-canvas-first">
            <h3>Start with an idea.</h3>
            <p>Create cards, drag them around and connect them to build a local knowledge board.</p>
            <button class="workspace-primary-button" type="button" onclick={addNode}>
              <FilePlus2 size={15} /> Add first card
            </button>
          </div>
        {/if}

        {#each nodes as node (node.id)}
          <button
            type="button"
            class:workspace-canvas-card-selected={selectedId === node.id}
            class:workspace-canvas-card-connecting={linkFromId === node.id}
            class={"workspace-canvas-card workspace-canvas-color-" + node.color}
            style={"left:" + node.x + "px;top:" + node.y + "px;width:" + node.width + "px;min-height:" + node.height + "px"}
            draggable="true"
            ondragstart={(event) => startDrag(event, node)}
            onclick={() => openNode(node)}
          >
            <span class="workspace-canvas-card-title">{node.title}</span>
            <span class="workspace-canvas-card-body">{node.body || "Empty card"}</span>
            <span class="workspace-canvas-card-id">#{node.id}</span>
          </button>
        {/each}
      </div>
    </div>
  {/if}

  {#if edges.length > 0}
    <section class="workspace-canvas-connections">
      <h3><Link2 size={15} /> Connections</h3>
      {#each edges as edge (edge.id)}
        <div>
          <span>{connectedTitle(edge.fromNodeId)}</span>
          <ArrowRight size={14} />
          <span>{connectedTitle(edge.toNodeId)}</span>
          <button class="workspace-icon-button workspace-danger-button" type="button" onclick={() => removeEdge(edge)} aria-label="Remove connection">
            <Trash2 size={12} />
          </button>
        </div>
      {/each}
    </section>
  {/if}

  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}
  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
</section>
