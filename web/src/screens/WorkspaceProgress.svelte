<script lang="ts">
  import { onMount } from "svelte";
  import {
    ArrowUpRight, BookOpen, CalendarDays, Clock3, History, NotebookPen,
    Plus, RefreshCw, Sparkles, Trash2, Trophy, X
  } from "@lucide/svelte";
  import { listWorkspacePages, type WorkspacePage } from "$lib/workspace-api";
  import { listPageRevisions, type WorkspacePageRevision } from "$lib/workspace-extras-api";
  import {
    createWorkspaceAchievement,
    deleteWorkspaceAchievement,
    getWorkspaceProgress,
    type WorkspaceAchievement,
    type WorkspaceProgress,
    type WorkspaceProgressEvent,
    type WorkspaceProgressRange,
  } from "$lib/workspace-progress-api";

  export let onOpenPage: (id: number) => void;

  let data: WorkspaceProgress | null = null;
  let pages: WorkspacePage[] = [];
  let range: WorkspaceProgressRange = "all";
  let loading = true;
  let saving = false;
  let error = "";
  let composerOpen = false;
  let title = "";
  let description = "";
  let icon = "🏆";
  let achievedAt = new Date().toISOString().slice(0, 10);
  let relatedPageId = "";
  let requestSequence = 0;
  let historyPage: WorkspaceProgressEvent | null = null;
  let revisions: WorkspacePageRevision[] = [];
  let historyLoading = false;
  let selectedRevision: WorkspacePageRevision | null = null;
  let historySequence = 0;

  onMount(() => {
    void load();
    return () => { requestSequence += 1; historySequence += 1; };
  });

  function dateLabel(value?: string | null): string {
    if (!value) return "Date not set";
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" })
      : value;
  }

  function dateTimeLabel(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleString(undefined, { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" })
      : value;
  }

  function monthGroups(events: WorkspaceProgressEvent[]) {
    const groups = new Map<string, WorkspaceProgressEvent[]>();
    for (const event of events) {
      const key = event.createdAt.slice(0, 7);
      const list = groups.get(key) || [];
      list.push(event);
      groups.set(key, list);
    }
    return Array.from(groups.entries());
  }

  $: groups = monthGroups(data?.events || []);

  function eventTitle(event: WorkspaceProgressEvent): string {
    if (event.eventType === "page.created") return "Started a new note";
    if (event.eventType === "page.reflected") return "Returned to an old idea";
    if (event.eventType === "page.revision_restored") return "Restored an earlier version";
    return "Writing session";
  }

  function eventDescription(event: WorkspaceProgressEvent): string {
    if (event.eventType === "page.created") return "A new page entered your workspace.";
    if (event.eventType === "page.reflected") return "A reflection was added to this note.";
    if (event.eventType === "page.revision_restored") return "An earlier version became the current page.";
    return event.editCount > 1 ? event.editCount + " saved updates on this note." : "You made progress on this note.";
  }

  async function load() {
    const requestId = ++requestSequence;
    loading = true;
    error = "";
    try {
      const [nextData, nextPages] = await Promise.all([
        getWorkspaceProgress(range),
        listWorkspacePages(),
      ]);
      if (requestId !== requestSequence) return;
      data = nextData;
      pages = nextPages;
    } catch (cause) {
      if (requestId === requestSequence) error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      if (requestId === requestSequence) loading = false;
    }
  }

  async function saveAchievement() {
    if (!title.trim() || !achievedAt || saving) return;
    saving = true;
    error = "";
    try {
      await createWorkspaceAchievement({
        title,
        description,
        icon,
        achievedAt,
        pageId: relatedPageId ? Number(relatedPageId) : null,
      });
      title = "";
      description = "";
      icon = "🏆";
      achievedAt = new Date().toISOString().slice(0, 10);
      relatedPageId = "";
      composerOpen = false;
      await load();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      saving = false;
    }
  }

  async function removeAchievement(item: WorkspaceAchievement) {
    if (!window.confirm("Remove this achievement?")) return;
    try {
      await deleteWorkspaceAchievement(item.id);
      data = data ? { ...data, achievements: data.achievements.filter(entry => entry.id !== item.id), stats: { ...data.stats, achievements: Math.max(0, data.stats.achievements - 1) } } : data;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function openHistory(event: WorkspaceProgressEvent) {
    const requestId = ++historySequence;
    historyPage = event;
    selectedRevision = null;
    historyLoading = true;
    try {
      const next = await listPageRevisions(event.resourceId);
      if (requestId === historySequence) revisions = next;
    } catch (cause) {
      if (requestId === historySequence) {
        error = cause instanceof Error ? cause.message : String(cause);
        historyPage = null;
      }
    } finally {
      if (requestId === historySequence) historyLoading = false;
    }
  }

  function closeHistory() {
    historySequence += 1;
    historyPage = null;
    revisions = [];
    selectedRevision = null;
    historyLoading = false;
  }

  function revisionText(raw: string): string {
    try {
      const parsed = JSON.parse(raw) as unknown;
      const walk = (value: unknown): string => {
        if (!value || typeof value !== "object") return "";
        const node = value as Record<string, unknown>;
        if (node.type === "text") return typeof node.text === "string" ? node.text : "";
        const children = Array.isArray(node.content) ? node.content.map(walk).join("") : "";
        return ["paragraph", "heading", "blockquote", "listItem", "codeBlock"].includes(String(node.type))
          ? children + "\n" : children;
      };
      return walk(parsed).trim();
    } catch {
      return "";
    }
  }
</script>

<section class="workspace-feature-screen workspace-progress-screen">
  <header class="workspace-feature-heading">
    <div>
      <p class="workspace-eyebrow">YOUR STORY, IN MOTION</p>
      <h2>Your progress</h2>
      <p>A record of the notes you created, ideas you revisited, and milestones worth keeping.</p>
    </div>
    <div class="workspace-progress-heading-actions">
      <select class="workspace-feature-select" aria-label="Activity period" value={range} onchange={(event) => { range = event.currentTarget.value as WorkspaceProgressRange; void load(); }}>
        <option value="all">All time</option>
        <option value="30d">Last 30 days</option>
        <option value="12m">Last 12 months</option>
      </select>
      <button class="workspace-icon-button" type="button" onclick={() => void load()} aria-label="Refresh progress"><RefreshCw size={16} /></button>
    </div>
  </header>

  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}

  {#if loading && !data}
    <div class="workspace-feature-empty" role="status">Gathering your progress…</div>
  {:else if data}
    <div class="workspace-progress-stats">
      <article><span><NotebookPen size={16}/></span><strong>{data.stats.notes}</strong><small>Active notes</small></article>
      <article><span><History size={16}/></span><strong>{data.stats.writingSessions}</strong><small>Writing sessions</small></article>
      <article><span><CalendarDays size={16}/></span><strong>{data.stats.writingDays}</strong><small>Days spent writing</small></article>
      <article><span><Sparkles size={16}/></span><strong>{data.stats.reflections}</strong><small>Reflections</small></article>
      <article><span><BookOpen size={16}/></span><strong>{data.stats.revisions}</strong><small>Saved versions</small></article>
      <article><span><Trophy size={16}/></span><strong>{data.stats.achievements}</strong><small>Achievements</small></article>
    </div>

    <div class="workspace-progress-columns">
      <section class="workspace-progress-timeline">
        <header class="workspace-feature-section-heading">
          <div><p class="workspace-eyebrow">THE JOURNEY</p><h3>Writing timeline</h3></div>
          <span>{data.events.length} moments</span>
        </header>
        {#if groups.length > 0}
          {#each groups as group (group[0])}
            <section class="workspace-progress-month">
              <h4>{new Date(group[0] + "-01T12:00:00").toLocaleDateString(undefined, { month: "long", year: "numeric" })}</h4>
              {#each group[1] as event (event.id)}
                <article class="workspace-progress-event">
                  <span class="workspace-progress-event-mark" class:created={event.eventType === "page.created"} class:reflected={event.eventType === "page.reflected"}>
                    {#if event.eventType === "page.created"}<Plus size={14}/>{:else if event.eventType === "page.reflected"}<Sparkles size={14}/>{:else if event.eventType === "page.revision_restored"}<History size={14}/>{:else}<NotebookPen size={14}/>{/if}
                  </span>
                  <div class="workspace-progress-event-body">
                    <div class="workspace-progress-event-meta"><strong>{eventTitle(event)}</strong><time>{dateTimeLabel(event.createdAt)}</time></div>
                    <button class="workspace-progress-note-link" type="button" onclick={() => onOpenPage(event.resourceId)}>
                      <span>{event.pageIcon || "📄"}</span><strong>{event.pageTitle || "Untitled note"}</strong><ArrowUpRight size={13}/>
                    </button>
                    <p>{eventDescription(event)}</p>
                    <div class="workspace-feature-actions">
                      <button class="workspace-feature-text-button" type="button" onclick={() => onOpenPage(event.resourceId)}>Open note</button>
                      {#if event.eventType === "page.updated"}
                        <button class="workspace-feature-text-button" type="button" onclick={() => void openHistory(event)}><History size={12}/> Saved versions</button>
                      {/if}
                    </div>
                  </div>
                </article>
              {/each}
            </section>
          {/each}
        {:else}
          <div class="workspace-feature-empty compact"><History size={24}/><strong>Your story starts here</strong><p>As you create notes and revisit old ideas, your writing timeline will grow here.</p></div>
        {/if}
      </section>

      <aside class="workspace-achievement-panel">
        <header class="workspace-feature-section-heading">
          <div><p class="workspace-eyebrow">MOMENTS THAT MATTER</p><h3>Achievements</h3></div>
          <button class="workspace-feature-text-button" type="button" onclick={() => { composerOpen = !composerOpen; }}><Plus size={13}/> Add</button>
        </header>
        <p class="workspace-feature-muted">Keep the small wins, finished projects, decisions, and memories you don't want to lose.</p>

        {#if composerOpen}
          <form class="workspace-achievement-form" onsubmit={(event) => { event.preventDefault(); void saveAchievement(); }}>
            <label class="workspace-feature-field">Achievement title
              <input bind:value={title} maxlength="180" required placeholder="Finished the first version" />
            </label>
            <div class="workspace-achievement-form-row">
              <label class="workspace-feature-field">Icon
                <input bind:value={icon} maxlength="12" aria-label="Achievement icon" />
              </label>
              <label class="workspace-feature-field">Date
                <input type="date" bind:value={achievedAt} required />
              </label>
            </div>
            <label class="workspace-feature-field">A little context
              <textarea bind:value={description} rows="3" maxlength="2000" placeholder="What made this moment meaningful?"></textarea>
            </label>
            <label class="workspace-feature-field">Related note
              <select class="workspace-feature-select" bind:value={relatedPageId}>
                <option value="">No related note</option>
                {#each pages as page (page.id)}
                  <option value={String(page.id)}>{page.icon} {page.title}</option>
                {/each}
              </select>
            </label>
            <div class="workspace-feature-actions">
              <button class="workspace-secondary-button" type="button" disabled={saving} onclick={() => { composerOpen = false; }}>Cancel</button>
              <button class="workspace-primary-button" type="submit" disabled={saving || !title.trim() || !achievedAt}>{saving ? "Saving…" : "Save achievement"}</button>
            </div>
          </form>
        {/if}

        {#if data.achievements.length > 0}
          <div class="workspace-achievement-list">
            {#each data.achievements as item (item.id)}
              <article class="workspace-achievement">
                <span class="workspace-achievement-icon">{item.icon || "🏆"}</span>
                <div>
                  <time>{dateLabel(item.achievedAt)}</time>
                  <strong>{item.title}</strong>
                  {#if item.description}<p>{item.description}</p>{/if}
                  {#if item.pageId}
                    <button class="workspace-feature-text-button" type="button" onclick={() => onOpenPage(item.pageId!)}>{item.pageTitle || "Open related note"} <ArrowUpRight size={12}/></button>
                  {/if}
                </div>
                <button class="workspace-icon-button workspace-danger-button" type="button" aria-label={"Remove " + item.title} onclick={() => void removeAchievement(item)}><Trash2 size={14}/></button>
              </article>
            {/each}
          </div>
        {:else if !composerOpen}
          <div class="workspace-feature-empty compact"><Trophy size={24}/><strong>Save a moment worth remembering</strong><p>Record something you achieved, big or small.</p><button class="workspace-secondary-button" type="button" onclick={() => { composerOpen = true; }}><Plus size={13}/> Add your first achievement</button></div>
        {/if}
      </aside>
    </div>
  {/if}

  {#if historyPage}
    <div class="workspace-feature-backdrop" role="presentation" onclick={(event) => { if (event.target === event.currentTarget) closeHistory(); }}>
      <section class="workspace-feature-dialog workspace-progress-history-dialog" role="dialog" aria-modal="true" aria-labelledby="progress-history-title">
        <header>
          <div><p class="workspace-eyebrow">A NOTE THROUGH TIME</p><h3 id="progress-history-title">{historyPage.pageIcon || "📄"} {historyPage.pageTitle || "Untitled note"}</h3><p>Saved versions captured as your writing changed.</p></div>
          <button class="workspace-icon-button" type="button" aria-label="Close history" onclick={closeHistory}><X size={16}/></button>
        </header>
        {#if historyLoading}
          <p class="workspace-feature-muted">Finding earlier versions…</p>
        {:else if revisions.length > 0}
          <div class="workspace-progress-version-list">
            {#each revisions as revision (revision.id)}
              <article>
                <div><strong>{dateTimeLabel(revision.createdAt)}</strong><p>{revisionText(revision.bodyJson).slice(0, 220) || "This version has no readable text preview."}</p></div>
                <button class="workspace-secondary-button" type="button" onclick={() => { selectedRevision = revision; }}>Read version</button>
              </article>
            {/each}
          </div>
        {:else}
          <div class="workspace-feature-empty compact"><History size={22}/><strong>No saved versions yet</strong><p>Older versions appear as you save changes to this note.</p></div>
        {/if}
        {#if selectedRevision}
          <div class="workspace-progress-version-preview">
            <div><strong>Saved {dateTimeLabel(selectedRevision.createdAt)}</strong><button class="workspace-feature-text-button" type="button" onclick={() => { selectedRevision = null; }}>Back to versions</button></div>
            <pre>{revisionText(selectedRevision.bodyJson) || "No readable text in this snapshot."}</pre>
          </div>
        {/if}
        <footer><button class="workspace-secondary-button" type="button" onclick={() => onOpenPage(historyPage!.resourceId)}>Open current note</button><button class="workspace-primary-button" type="button" onclick={closeHistory}>Done</button></footer>
      </section>
    </div>
  {/if}
</section>
