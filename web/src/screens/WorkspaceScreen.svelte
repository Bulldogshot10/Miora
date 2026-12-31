<script lang="ts">
  import { onMount } from "svelte";
  import {
    Archive, CalendarClock, CalendarDays, ClipboardList, Database, FilePlus2, FolderPlus, Heart, Inbox, Search, Save, PanelsTopLeft, BookOpen,
    History, Sparkles, Trash2, Workflow,
  } from "@lucide/svelte";
  import {
    archiveWorkspacePage,
    createWorkspacePage,
    deleteWorkspacePage,
    getWorkspacePage,
    listWorkspacePages,
    restoreWorkspacePage,
    saveWorkspacePage,
    searchWorkspacePages,
    setWorkspaceFavorite,
    type WorkspacePage,
  } from "$lib/workspace-api";
  import WorkspacePlanner from "./WorkspacePlanner.svelte";
  import WorkspacePageExtras from "./WorkspacePageExtras.svelte";
  import WorkspaceDatabase from "./WorkspaceDatabase.svelte";
  import WorkspaceCanvas from "./WorkspaceCanvas.svelte";
  import WorkspaceCalendar from "./WorkspaceCalendar.svelte";
  import WorkspaceStudio from "./WorkspaceStudio.svelte";
  import WorkspaceReviewQueue from "./WorkspaceReviewQueue.svelte";
  import WorkspaceNoteReview from "./WorkspaceNoteReview.svelte";
  import WorkspaceProgress from "./WorkspaceProgress.svelte";
  import WorkspaceArchive from "./WorkspaceArchive.svelte";
  import { markdownToTiptapDocument, tiptapDocumentToMarkdown } from "$lib/workspace-markdown";

  type Section = "pages" | "databases" | "canvas" | "calendar" | "forms" | "templates" | "reminders" | "automations" | "inbox" | "review" | "progress" | "archive";

  let pages: WorkspacePage[] = [];
  let selectedId: number | null = null;
  let title = "";
  let bodyText = "";
  let search = "";
  let busy = false;
  let message = "";
  let error = "";
  let activeSection: Section = "pages";
  let tagsText = "";
  let aliasesText = "";
  let importInput: HTMLInputElement | undefined;
  let searchTimeout: number | undefined;
  let searchSequence = 0;
  let openPageSequence = 0;

  $: visiblePages = pages;
  $: searchLabel = search.trim() ? "Search results" : "Your pages";

  onMount(() => {
    void refresh();
    return () => {
      if (searchTimeout !== undefined) window.clearTimeout(searchTimeout);
      searchSequence += 1;
      openPageSequence += 1;
    };
  });

  function documentToText(value: string): string {
    try {
      return tiptapDocumentToMarkdown(JSON.parse(value));
    } catch {
      return "";
    }
  }

  function textToDocument(value: string): string {
    return JSON.stringify(markdownToTiptapDocument(value));
  }

  function parseList(value: string): string[] {
    return [...new Set(value.split(",").map(part => part.trim()).filter(Boolean))];
  }

  function readPageProperties(value: string): { tags: string[]; aliases: string[] } {
    try {
      const parsed = JSON.parse(value) as { tags?: unknown; aliases?: unknown };
      return {
        tags: Array.isArray(parsed.tags) ? parsed.tags.filter((item): item is string => typeof item === "string") : [],
        aliases: Array.isArray(parsed.aliases) ? parsed.aliases.filter((item): item is string => typeof item === "string") : [],
      };
    } catch {
      return { tags: [], aliases: [] };
    }
  }

  function appendMarkdown(prefix: string, suffix = "") {
    const content = prefix + suffix;
    bodyText = bodyText ? bodyText.replace(/\s*$/, "") + "\n\n" + content : content;
  }

  function exportMarkdown() {
    if (selectedId === null) return;
    const properties = {
      tags: parseList(tagsText),
      aliases: parseList(aliasesText),
    };
    const frontmatter = [
      "---",
      "title: " + JSON.stringify(title.trim() || "Untitled"),
      "tags: [" + properties.tags.map(value => JSON.stringify(value)).join(", ") + "]",
      "aliases: [" + properties.aliases.map(value => JSON.stringify(value)).join(", ") + "]",
      "---",
      "",
    ].join("\n");
    const blob = new Blob([frontmatter, bodyText, "\n"], { type: "text/markdown;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement("a");
    anchor.href = url;
    anchor.download = (title.trim() || "untitled").replace(/[^a-z0-9-_ ]/gi, "").trim().replace(/\s+/g, "-") + ".md";
    anchor.click();
    URL.revokeObjectURL(url);
  }

  async function importMarkdown(event: Event) {
    const input = event.currentTarget as HTMLInputElement;
    const file = input.files?.[0];
    if (!file) return;
    try {
      const markdown = await file.text();
      const match = markdown.match(/^---\s*\n([\s\S]*?)\n---\s*\n?/);
      let body = markdown;
      if (match) {
        body = markdown.slice(match[0].length);
        const titleMatch = match[1].match(/^title:\s*(.+)$/m);
        const tagsMatch = match[1].match(/^tags:\s*\[(.*?)\]\s*$/m);
        const aliasesMatch = match[1].match(/^aliases:\s*\[(.*?)\]\s*$/m);
        if (titleMatch) {
          try { title = String(JSON.parse(titleMatch[1])); } catch { title = titleMatch[1].trim(); }
        } else if (!title.trim()) {
          title = file.name.replace(/\.md$/i, "");
        }
        const parseYamlList = (value: string | undefined) => {
          if (!value) return [];
          try { return JSON.parse("[" + value + "]") as string[]; }
          catch { return value.split(",").map(item => item.trim().replace(/^["']|["']$/g, "")).filter(Boolean); }
        };
        tagsText = parseYamlList(tagsMatch?.[1]).join(", ");
        aliasesText = parseYamlList(aliasesMatch?.[1]).join(", ");
      } else if (!title.trim()) {
        title = file.name.replace(/\.md$/i, "");
      }
      bodyText = body;
      message = "Markdown imported. Save the page to keep the changes.";
      error = "";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      input.value = "";
    }
  }

  async function createDailyNote() {
    const now = new Date();
    const date = [
      now.getFullYear(),
      String(now.getMonth() + 1).padStart(2, "0"),
      String(now.getDate()).padStart(2, "0"),
    ].join("-");
    const existing = pages.find(page => page.title === date);
    if (existing) {
      await openPage(existing.id);
      return;
    }
    const id = await createWorkspacePage(date);
    await refresh();
    await openPage(id);
    bodyText = "# " + date + "\n\n";
  }


  function queueSearch() {
    if (searchTimeout !== undefined) window.clearTimeout(searchTimeout);
    searchTimeout = window.setTimeout(() => {
      searchTimeout = undefined;
      void refresh();
    }, 180);
  }

  async function refresh() {
    if (searchTimeout !== undefined) {
      window.clearTimeout(searchTimeout);
      searchTimeout = undefined;
    }

    const requestId = ++searchSequence;
    const query = search.trim();
    error = "";

    try {
      const results = query ? await searchWorkspacePages(query) : await listWorkspacePages();
      if (requestId !== searchSequence) return;
      pages = results;
      if (selectedId !== null && !pages.some(page => page.id === selectedId)) {
        openPageSequence += 1;
        selectedId = null;
        title = "";
        bodyText = "";
      }
    } catch (cause) {
      if (requestId !== searchSequence) return;
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function navigate(section: Section) {
    openPageSequence += 1;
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

  async function openPageFromFeature(id: number) {
    openPageSequence += 1;
    activeSection = "pages";
    error = "";
    message = "";
    search = "";
    selectedId = null;
    title = "";
    bodyText = "";
    tagsText = "";
    aliasesText = "";
    try {
      const page = await getWorkspacePage(id);
      if (!page) {
        error = "Page not found.";
        return;
      }
      if (page.isArchived) {
        await restoreWorkspacePage(id);
        message = "Restored from Archive";
      }
      await refresh();
      await openPage(id);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function openPage(id: number) {
    const requestId = ++openPageSequence;
    error = "";
    try {
      const page = await getWorkspacePage(id);
      if (requestId !== openPageSequence) return;
      if (!page) throw new Error("Page not found.");
      selectedId = page.id;
      title = page.title;
      bodyText = documentToText(page.bodyJson);
      const properties = readPageProperties(page.propertiesJson);
      tagsText = properties.tags.join(", ");
      aliasesText = properties.aliases.join(", ");
      message = "";
    } catch (cause) {
      if (requestId !== openPageSequence) return;
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function createPage(parentId: number | null = null) {
    busy = true;
    error = "";
    try {
      const id = await createWorkspacePage("Untitled", parentId);
      await refresh();
      await openPage(id);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function createSubPage() {
    if (selectedId === null) return;
    await createPage(selectedId);
  }

  async function savePage() {
    if (selectedId === null) return;
    busy = true;
    error = "";
    message = "";
    try {
      const propertiesJson = JSON.stringify({
        tags: parseList(tagsText),
        aliases: parseList(aliasesText),
      });
      await saveWorkspacePage(selectedId, title.trim() || "Untitled", "📄", textToDocument(bodyText), propertiesJson);
      await refresh();
      message = "Saved locally";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function refreshSelectedPage() {
    if (selectedId === null) return;
    await openPage(selectedId);
    await refresh();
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
      tagsText = "";
      aliasesText = "";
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
      tagsText = "";
      aliasesText = "";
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
        <button class="workspace-icon-button" type="button" onclick={() => void createPage()} disabled={busy} aria-label="Create page" title="Create page">
          <FilePlus2 size={19} />
        </button>
      {/if}
    </div>

    <nav class="workspace-section-nav" aria-label="Workspace sections">
      <button class:active={activeSection === "pages"} aria-current={activeSection === "pages" ? "page" : undefined} type="button" onclick={() => navigate("pages")}>
        <FilePlus2 size={16} />
        <span>Pages</span>
      </button>
      <button class:active={activeSection === "databases"} aria-current={activeSection === "databases" ? "page" : undefined} type="button" onclick={() => navigate("databases")}>
        <Database size={16} />
        <span>Databases</span>
      </button>
      <button class:active={activeSection === "canvas"} aria-current={activeSection === "canvas" ? "page" : undefined} type="button" onclick={() => navigate("canvas")}>
        <PanelsTopLeft size={16} />
        <span>Canvas</span>
      </button>
      <button class:active={activeSection === "calendar"} aria-current={activeSection === "calendar" ? "page" : undefined} type="button" onclick={() => navigate("calendar")}>
        <CalendarDays size={16} />
        <span>Calendar</span>
      </button>
      <button class:active={activeSection === "forms"} aria-current={activeSection === "forms" ? "page" : undefined} type="button" onclick={() => navigate("forms")}>
        <ClipboardList size={16} />
        <span>Forms</span>
      </button>
      <button class:active={activeSection === "templates"} aria-current={activeSection === "templates" ? "page" : undefined} type="button" onclick={() => navigate("templates")}>
        <BookOpen size={16} />
        <span>Templates</span>
      </button>
      <button class:active={activeSection === "reminders"} aria-current={activeSection === "reminders" ? "page" : undefined} type="button" onclick={() => navigate("reminders")}>
        <CalendarClock size={16} />
        <span>Reminders</span>
      </button>
      <button class:active={activeSection === "automations"} aria-current={activeSection === "automations" ? "page" : undefined} type="button" onclick={() => navigate("automations")}>
        <Workflow size={16} />
        <span>Automations</span>
      </button>
      <button class:active={activeSection === "inbox"} aria-current={activeSection === "inbox" ? "page" : undefined} type="button" onclick={() => navigate("inbox")}>
        <Inbox size={16} />
        <span>Inbox</span>
      </button>
      <button class:active={activeSection === "review"} aria-current={activeSection === "review" ? "page" : undefined} type="button" onclick={() => navigate("review")}>
        <Sparkles size={16} />
        <span>Review notes</span>
      </button>
      <button class:active={activeSection === "progress"} aria-current={activeSection === "progress" ? "page" : undefined} type="button" onclick={() => navigate("progress")}>
        <History size={16} />
        <span>Your progress</span>
      </button>
      <button class:active={activeSection === "archive"} aria-current={activeSection === "archive" ? "page" : undefined} type="button" onclick={() => navigate("archive")}>
        <Archive size={16} />
        <span>Archive</span>
      </button>
    </nav>

    {#if activeSection === "pages"}
      <label class="workspace-search">
        <Search size={17} />
        <input bind:value={search} oninput={queueSearch} placeholder="Search your pages" aria-label="Search pages" />
      </label>

      <div class="workspace-page-list">
        <p class="workspace-list-label">{searchLabel}</p>
        {#if visiblePages.length === 0}
          <p class="workspace-empty-list">No pages yet. Create one to start your workspace.</p>
        {:else}
          {#each visiblePages as page (page.id)}
            <div class:chosen={selectedId === page.id} class="workspace-page-item">
              <button class="workspace-page-open" type="button" onclick={() => openPage(page.id)}>
                <span class="workspace-page-icon">{page.parentId ? "↳" : page.icon}</span>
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
          <button class="workspace-primary-button" type="button" onclick={() => void createPage()} disabled={busy}>
            <FilePlus2 size={17} />
            Create your first page
          </button>
        </div>
      {:else}
        <div class="workspace-editor-toolbar">
          <span class="workspace-editor-location">Workspace <span>/</span> Page</span>
          <div class="workspace-editor-actions">
            <button type="button" class="workspace-icon-button" onclick={createSubPage} aria-label="Create subpage" title="Create subpage">
              <FolderPlus size={17} />
            </button>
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

          <div class="workspace-markdown-properties">
            <label>
              <span>Tags</span>
              <input bind:value={tagsText} placeholder="work, research, ideas" aria-label="Page tags" />
            </label>
            <label>
              <span>Aliases</span>
              <input bind:value={aliasesText} placeholder="Alternative page names" aria-label="Page aliases" />
            </label>
          </div>

          <div class="workspace-markdown-toolbar" aria-label="Markdown shortcuts">
            <button type="button" onclick={() => appendMarkdown("# ")}>H1</button>
            <button type="button" onclick={() => appendMarkdown("## ")}>H2</button>
            <button type="button" onclick={() => appendMarkdown("**bold**")}>Bold</button>
            <button type="button" onclick={() => appendMarkdown("*italic*")}>Italic</button>
            <button type="button" onclick={() => appendMarkdown("- [ ] ")}>Task</button>
            <button type="button" onclick={() => appendMarkdown("> ")}>Quote</button>
            <button type="button" onclick={() => appendMarkdown("```\n", "\n```")}>Code</button>
            <button type="button" onclick={() => appendMarkdown("[link](https://example.com)")}>Link</button>
            <button type="button" onclick={() => appendMarkdown("| Column 1 | Column 2 |\n| --- | --- |\n| Value | Value |")}>Table</button>
          </div>

          <div class="workspace-document-actions">
            <button class="workspace-secondary-button" type="button" onclick={createDailyNote}>Daily note</button>
            <button class="workspace-secondary-button" type="button" onclick={() => importInput?.click()}>Import .md</button>
            <button class="workspace-secondary-button" type="button" onclick={exportMarkdown}>Export .md</button>
            <input bind:this={importInput} type="file" accept=".md,text/markdown,text/plain" hidden onchange={importMarkdown} />
          </div>

          <textarea class="workspace-body-input" bind:value={bodyText} rows="18" spellcheck placeholder="Write in Markdown...\n\n# Heading\n\nUse **bold**, *italic*, - [ ] tasks, links, tables, callouts and code fences."></textarea>
          <div class="workspace-document-footer">
            <span>{bodyText.length.toLocaleString()} characters</span>
            <button class="workspace-primary-button" type="button" onclick={savePage} disabled={busy}>
              <Save size={16} />
              {busy ? "Saving..." : "Save"}
            </button>
          </div>
        </div>
        <WorkspaceNoteReview pageId={selectedId} {title} icon="📄" />
        <WorkspacePageExtras pageId={selectedId} onRestored={refreshSelectedPage} />
      {/if}
    {:else}
      {#if activeSection === "databases"}
        <WorkspaceDatabase />
      {:else if activeSection === "canvas"}
        <WorkspaceCanvas />
      {:else if activeSection === "calendar"}
        <WorkspaceCalendar />
      {:else if activeSection === "forms" || activeSection === "templates"}
        <WorkspaceStudio section={activeSection} onOpenPage={openPageFromFeature} />
      {:else if activeSection === "review"}
        <WorkspaceReviewQueue onOpenPage={openPageFromFeature} />
      {:else if activeSection === "progress"}
        <WorkspaceProgress onOpenPage={openPageFromFeature} />
      {:else if activeSection === "archive"}
        <WorkspaceArchive onOpenPage={openPageFromFeature} onRestored={() => void refresh()} />
      {:else}
        <WorkspacePlanner section={activeSection as "reminders" | "automations" | "inbox"} />
      {/if}
    {/if}

    {#if message}
      <p class="workspace-status" role="status">{message}</p>
    {/if}
    {#if error}
      <p class="workspace-error" role="alert">{error}</p>
    {/if}
  </div>
</section>
