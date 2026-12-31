<script lang="ts">
  import { onMount } from "svelte";
  import { Archive, ArchiveRestore, Database, RefreshCw, Search, Trash2 } from "@lucide/svelte";
  import {
    deleteWorkspacePage,
    listArchivedWorkspacePages,
    restoreWorkspacePage,
    type WorkspacePage,
  } from "$lib/workspace-api";
  import {
    deleteWorkspaceDatabase,
    listArchivedWorkspaceDatabases,
    restoreWorkspaceDatabase,
    type WorkspaceDatabase,
  } from "$lib/workspace-database-api";

  export let onOpenPage: (id: number) => void;
  export let onRestored: () => void = () => {};

  type ArchiveTab = "notes" | "databases";
  type PendingDelete = { kind: ArchiveTab; id: number; title: string };

  let tab: ArchiveTab = "notes";
  let notes: WorkspacePage[] = [];
  let databases: WorkspaceDatabase[] = [];
  let query = "";
  let loading = true;
  let busy = false;
  let error = "";
  let pendingDelete: PendingDelete | null = null;
  let requestSequence = 0;

  $: normalizedQuery = query.trim().toLocaleLowerCase();
  $: filteredNotes = notes.filter(item => item.title.toLocaleLowerCase().includes(normalizedQuery));
  $: filteredDatabases = databases.filter(item => item.title.toLocaleLowerCase().includes(normalizedQuery));

  onMount(() => {
    void load();
    return () => { requestSequence += 1; };
  });

  function dateLabel(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" })
      : value;
  }

  async function load() {
    const requestId = ++requestSequence;
    loading = true;
    error = "";
    try {
      const [nextNotes, nextDatabases] = await Promise.all([
        listArchivedWorkspacePages(),
        listArchivedWorkspaceDatabases(),
      ]);
      if (requestId !== requestSequence) return;
      notes = nextNotes;
      databases = nextDatabases;
    } catch (cause) {
      if (requestId === requestSequence) error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      if (requestId === requestSequence) loading = false;
    }
  }

  async function restoreNote(note: WorkspacePage) {
    busy = true;
    error = "";
    try {
      await restoreWorkspacePage(note.id);
      notes = notes.filter(item => item.id !== note.id);
      onRestored();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function restoreDatabase(database: WorkspaceDatabase) {
    busy = true;
    error = "";
    try {
      await restoreWorkspaceDatabase(database.id);
      databases = databases.filter(item => item.id !== database.id);
      onRestored();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function deleteArchivedItem() {
    if (!pendingDelete || busy) return;
    busy = true;
    error = "";
    try {
      if (pendingDelete.kind === "notes") {
        await deleteWorkspacePage(pendingDelete.id);
        notes = notes.filter(item => item.id !== pendingDelete!.id);
      } else {
        await deleteWorkspaceDatabase(pendingDelete.id);
        databases = databases.filter(item => item.id !== pendingDelete!.id);
      }
      pendingDelete = null;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }
</script>

<section class="workspace-feature-screen workspace-archive-screen">
  <header class="workspace-feature-heading">
    <div>
      <p class="workspace-eyebrow">OUT OF SIGHT, NOT GONE</p>
      <h2>Archive</h2>
      <p>Keep your active space tidy. Bring anything back whenever you need it.</p>
    </div>
    <button class="workspace-icon-button" type="button" onclick={() => void load()} aria-label="Refresh archive"><RefreshCw size={16}/></button>
  </header>

  <div class="workspace-archive-toolbar">
    <div class="workspace-archive-tabs" role="tablist" aria-label="Archived item type">
      <button type="button" role="tab" aria-selected={tab === "notes"} class:selected={tab === "notes"} onclick={() => { tab = "notes"; }}>Notes <small>{notes.length}</small></button>
      <button type="button" role="tab" aria-selected={tab === "databases"} class:selected={tab === "databases"} onclick={() => { tab = "databases"; }}>Databases <small>{databases.length}</small></button>
    </div>
    <label class="workspace-archive-search"><Search size={15}/><input bind:value={query} placeholder={tab === "notes" ? "Find an archived note" : "Find an archived database"} aria-label="Search archive"/></label>
  </div>

  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}

  {#if loading}
    <div class="workspace-feature-empty" role="status">Loading archived items…</div>
  {:else if tab === "notes"}
    {#if filteredNotes.length > 0}
      <div class="workspace-archive-list">
        {#each filteredNotes as note (note.id)}
          <article class="workspace-archive-row">
            <span class="workspace-archive-icon">{note.icon || "📄"}</span>
            <button class="workspace-archive-title" type="button" onclick={() => onOpenPage(note.id)}>
              <strong>{note.title || "Untitled"}</strong>
              <small>Note · updated {dateLabel(note.updatedAt)}</small>
            </button>
            <div class="workspace-archive-actions">
              <button class="workspace-secondary-button" type="button" disabled={busy} onclick={() => void restoreNote(note)}><ArchiveRestore size={14}/> Restore</button>
              <button class="workspace-icon-button workspace-danger-button" type="button" disabled={busy} aria-label={"Delete " + note.title + " permanently"} onclick={() => { pendingDelete = { kind: "notes", id: note.id, title: note.title || "Untitled" }; }}><Trash2 size={14}/></button>
            </div>
          </article>
        {/each}
      </div>
    {:else}
      <div class="workspace-feature-empty"><ArchiveRestore size={26}/><strong>{normalizedQuery ? "No matching notes" : "No archived notes"}</strong><p>Notes you archive will live here, ready to restore or remove for good.</p></div>
    {/if}
  {:else}
    {#if filteredDatabases.length > 0}
      <div class="workspace-archive-list">
        {#each filteredDatabases as database (database.id)}
          <article class="workspace-archive-row">
            <span class="workspace-archive-icon"><Database size={18}/></span>
            <div class="workspace-archive-title">
              <strong>{database.title}</strong>
              <small>Database · updated {dateLabel(database.updatedAt)}</small>
              {#if database.description}<p>{database.description}</p>{/if}
            </div>
            <div class="workspace-archive-actions">
              <button class="workspace-secondary-button" type="button" disabled={busy} onclick={() => void restoreDatabase(database)}><ArchiveRestore size={14}/> Restore</button>
              <button class="workspace-icon-button workspace-danger-button" type="button" disabled={busy} aria-label={"Delete " + database.title + " permanently"} onclick={() => { pendingDelete = { kind: "databases", id: database.id, title: database.title }; }}><Trash2 size={14}/></button>
            </div>
          </article>
        {/each}
      </div>
    {:else}
      <div class="workspace-feature-empty"><Database size={26}/><strong>{normalizedQuery ? "No matching databases" : "No archived databases"}</strong><p>Archived databases keep their rows and views until you restore or permanently delete them.</p></div>
    {/if}
  {/if}

  <p class="workspace-feature-muted workspace-archive-count">
    {tab === "notes" ? notes.length + (notes.length === 1 ? " archived note" : " archived notes") : databases.length + (databases.length === 1 ? " archived database" : " archived databases")}
  </p>

  {#if pendingDelete}
    <div class="workspace-feature-backdrop" role="presentation" onclick={(event) => { if (event.target === event.currentTarget && !busy) pendingDelete = null; }}>
      <section class="workspace-feature-dialog" role="dialog" aria-modal="true" aria-labelledby="archive-delete-title">
        <header><div><p class="workspace-eyebrow">PERMANENT ACTION</p><h3 id="archive-delete-title">Delete this {pendingDelete.kind === "notes" ? "note" : "database"} forever?</h3><p>“{pendingDelete.title}” and its related content will be permanently removed. This cannot be undone.</p></div></header>
        <footer>
          <button class="workspace-secondary-button" type="button" disabled={busy} onclick={() => { pendingDelete = null; }}>Keep it</button>
          <button class="workspace-danger-button" type="button" disabled={busy} onclick={() => void deleteArchivedItem()}><Trash2 size={14}/> {busy ? "Deleting…" : "Delete forever"}</button>
        </footer>
      </section>
    </div>
  {/if}
</section>
