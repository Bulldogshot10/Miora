<script lang="ts">
  import { onMount } from "svelte";
  import {
    Archive, Bell, CalendarClock, FilePlus2, Heart, Inbox, Search, Save,
    Trash2, Workflow,
  } from "@lucide/svelte";
  import {
    archiveWorkspacePage,
    createWorkspacePage,
    deleteWorkspacePage,
    getWorkspacePage,
    listWorkspacePages,
    saveWorkspacePage,
    searchWorkspacePages,
    setWorkspaceFavorite,
    type WorkspacePage,
  } from "$lib/workspace-api";
  import WorkspacePlanner from "./WorkspacePlanner.svelte";

  type Section = "pages" | "reminders" | "automations" | "inbox";

  let pages: WorkspacePage[] = [];
  let selectedId: number | null = null;
  let title = "";
  let bodyText = "";
  let search = "";
  let busy = false;
  let message = "";
  let error = "";
  let activeSection: Section = "pages";

  $: visiblePages = pages;
  $: searchLabel = search.trim() ? "Search results" : "Your pages";

  onMount(() => {
    void refresh();
  });

  function documentToText(value: string): string {
    try {
      const document = JSON.parse(value) as { content?: Array<{type?: string; attrs?: {level?: number}; content?: Array<{text?: string}>}> };
      return (document.content || []).map(block => {
        const text = (block.content || []).map(node => node.text || "").join("");
        if (block.type === "heading") return "#".repeat(Math.max(1, Math.min(6, block.attrs?.level || 1))) + " " + text;
        return text;
      }).join("\n\n");
    } catch {
      return "";
    }
  }

  function textToDocument(value: string): string {
    const paragraphs = value.split(/\n{2,}/).map(part => {
      const heading = part.match(/^(#{1,6})\s+(.+)$/);
      if (heading) {
        return { type: "heading", attrs: { level: heading[1].length }, content: [{ type: "text", text: heading[2] }] };
      }
      return part
        ? { type: "paragraph", content: [{ type: "text", text: part.replace(/\n/g, " ") }] }
        : { type: "paragraph" };
    });
    return JSON.stringify({ type: "doc", content: paragraphs.length ? paragraphs : [{ type: "paragraph" }] });
  }

  async function refresh() {
    error = "";
    try {
      pages = search.trim() ? await searchWorkspacePages(search) : await listWorkspacePages();
      if (selectedId !== null && !pages.some(page => page.id === selectedId)) {
        selectedId = null;
        title = "";
        bodyText = "";
      }
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function navigate(section: Section) {
    activeSection = section;
    error = "";
    message = "";
    if (section !== "pages") {
      selectedId = null;
      title = "";
      bodyText = "";
    } else {
      void refresh();
    }
  }

  async function openPage(id: number) {
    error = "";
    try {
      const page = await getWorkspacePage(id);
      if (!page) throw new Error("Page not found.");
      selectedId = page.id;
      title = page.title;
      bodyText = documentToText(page.bodyJson);
      message = "";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function createPage() {
    busy = true;
    error = "";
    try {
      const id = await createWorkspacePage("Untitled");
      await refresh();
      await openPage(id);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function savePage() {
    if (selectedId === null) return;
    busy = true;
    error = "";
    message = "";
    try {
      await saveWorkspacePage(selectedId, title.trim() || "Untitled", "📄", textToDocument(bodyText));
      await refresh();
      message = "Saved locally";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function toggleFavorite(page: WorkspacePage) {
    try {
      await setWorkspaceFavorite(page.id, !page.isFavorite);
      await refresh();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function archivePage() {
    if (selectedId === null) return;
    const id = selectedId;
    try {
      await archiveWorkspacePage(id);
      selectedId = null;
      title = "";
      bodyText = "";
      await refresh();
      message = "Page archived";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function removePage() {
    if (selectedId === null || !window.confirm("Delete this page permanently?")) return;
    const id = selectedId;
    try {
      await deleteWorkspacePage(id);
      selectedId = null;
      title = "";
      bodyText = "";
      await refresh();
      message = "Page deleted";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }
</script>

<section class="workspace-shell" aria-label="Local workspace">
  <aside class="workspace-sidebar">
    <div class="workspace-sidebar-head">
      <div>
        <p class="workspace-eyebrow">MIORA / LOCAL</p>
        <h1>Workspace</h1>
      </div>
      {#if activeSection === "pages"}
        <button class="workspace-icon-button" type="button" onclick={createPage} disabled={busy} aria-label="Create page" title="Create page">
          <FilePlus2 size={19} />
        </button>
      {/if}
    </div>

    <nav class="workspace-section-nav" aria-label="Workspace sections">
      <button class:active={activeSection === "pages"} type="button" onclick={() => navigate("pages")}>
        <FilePlus2 size={16} />
        <span>Pages</span>
      </button>
      <button class:active={activeSection === "reminders"} type="button" onclick={() => navigate("reminders")}>
        <CalendarClock size={16} />
        <span>Reminders</span>
      </button>
      <button class:active={activeSection === "automations"} type="button" onclick={() => navigate("automations")}>
        <Workflow size={16} />
        <span>Automations</span>
      </button>
      <button class:active={activeSection === "inbox"} type="button" onclick={() => navigate("inbox")}>
        <Inbox size={16} />
        <span>Inbox</span>
      </button>
    </nav>

    {#if activeSection === "pages"}
      <label class="workspace-search">
        <Search size={17} />
        <input bind:value={search} oninput={refresh} placeholder="Search your pages" aria-label="Search pages" />
      </label>

      <div class="workspace-page-list">
        <p class="workspace-list-label">{searchLabel}</p>
        {#if visiblePages.length === 0}
          <p class="workspace-empty-list">No pages yet. Create one to start your workspace.</p>
        {:else}
          {#each visiblePages as page (page.id)}
            <div class:chosen={selectedId === page.id} class="workspace-page-item">
              <button class="workspace-page-open" type="button" onclick={() => openPage(page.id)}>
                <span class="workspace-page-icon">{page.icon}</span>
                <span class="workspace-page-title">{page.title}</span>
              </button>
              <button class="workspace-favorite-button" type="button" onclick={() => toggleFavorite(page)} aria-label={page.isFavorite ? "Remove favorite" : "Add favorite"}>
                <Heart size={15} fill={page.isFavorite ? "currentColor" : "none"} />
              </button>
            </div>
          {/each}
        {/if}
      </div>
      <div class="workspace-storage-note">
        <span class="workspace-storage-dot"></span>
        <span>Stored on this device</span>
      </div>
    {:else}
      <div class="workspace-storage-note">
        <span class="workspace-storage-dot"></span>
        <span>Stored on this device</span>
      </div>
    {/if}
  </aside>

  <div class="workspace-editor">
    {#if activeSection === "pages"}
      {#if selectedId === null}
        <div class="workspace-welcome">
          <div class="workspace-welcome-mark">M</div>
          <p class="workspace-eyebrow">YOUR PRIVATE SPACE</p>
          <h2>A place for everything.</h2>
          <p>Create notes, manage reminders, and build local automations. Everything stays on this device.</p>
          <button class="workspace-primary-button" type="button" onclick={createPage} disabled={busy}>
            <FilePlus2 size={17} />
            Create your first page
          </button>
        </div>
      {:else}
        <div class="workspace-editor-toolbar">
          <span class="workspace-editor-location">Workspace <span>/</span> Page</span>
          <div class="workspace-editor-actions">
            <button type="button" class="workspace-icon-button" onclick={savePage} disabled={busy} aria-label="Save page" title="Save page">
              <Save size={17} />
            </button>
            <button type="button" class="workspace-icon-button" onclick={archivePage} disabled={busy} aria-label="Archive page" title="Archive page">
              <Archive size={17} />
            </button>
            <button type="button" class="workspace-icon-button workspace-danger-button" onclick={removePage} disabled={busy} aria-label="Delete page" title="Delete page">
              <Trash2 size={17} />
            </button>
          </div>
        </div>
        <div class="workspace-document">
          <div class="workspace-document-icon">📄</div>
          <input class="workspace-title-input" bind:value={title} aria-label="Page title" placeholder="Untitled" />
          <textarea class="workspace-body-input" bind:value={bodyText} rows="18" placeholder="Start writing...&#10;&#10;Use blank lines to start a new paragraph. Start a line with # for a heading."></textarea>
          <div class="workspace-document-footer">
            <span>{bodyText.length.toLocaleString()} characters</span>
            <button class="workspace-primary-button" type="button" onclick={savePage} disabled={busy}>
              <Save size={16} />
              {busy ? "Saving..." : "Save"}
            </button>
          </div>
        </div>
      {/if}
    {:else}
      <WorkspacePlanner section={activeSection} />
    {/if}

    {#if message}
      <p class="workspace-status" role="status">{message}</p>
    {/if}
    {#if error}
      <p class="workspace-error" role="alert">{error}</p>
    {/if}
  </div>
</section>
