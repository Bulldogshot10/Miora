<script lang="ts">
  import { onMount } from "svelte";
  import { BookOpen, Clock3, Send, Sparkles } from "@lucide/svelte";
  import {
    listWorkspaceNoteReflections,
    saveWorkspaceNoteReflection,
    type ReviewRating,
    type WorkspaceNoteReflection,
  } from "$lib/workspace-review-api";

  export let pageId: number;
  export let title = "Untitled";
  export let icon = "📄";

  const ratings: Array<{ value: ReviewRating; label: string; interval: string }> = [
    { value: "again", label: "Again", interval: "Tomorrow" },
    { value: "hard", label: "Hard", interval: "3 days" },
    { value: "good", label: "Good", interval: "1 week" },
    { value: "easy", label: "Easy", interval: "1 month" },
  ];

  let reflections: WorkspaceNoteReflection[] = [];
  let loading = true;
  let saving = false;
  let error = "";
  let message = "";
  let composerOpen = false;
  let draft = "";
  let rating: ReviewRating = "good";
  let requestSequence = 0;

  onMount(() => {
    void load();
    return () => { requestSequence += 1; };
  });

  $: if (pageId) void loadForChangedPage(pageId);

  async function loadForChangedPage(id: number) {
    if (id !== lastLoadedPageId) {
      lastLoadedPageId = id;
      composerOpen = false;
      draft = "";
      message = "";
      await load();
    }
  }

  let lastLoadedPageId = pageId;

  function dateLabel(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" })
      : value;
  }

  async function load() {
    const requestedId = pageId;
    const requestId = ++requestSequence;
    loading = true;
    error = "";
    try {
      const next = await listWorkspaceNoteReflections(requestedId);
      if (requestId === requestSequence && requestedId === pageId) reflections = next;
    } catch (cause) {
      if (requestId === requestSequence && requestedId === pageId) {
        error = cause instanceof Error ? cause.message : String(cause);
      }
    } finally {
      if (requestId === requestSequence && requestedId === pageId) loading = false;
    }
  }

  async function submit() {
    if (!draft.trim() || saving) return;
    saving = true;
    error = "";
    const requestedId = pageId;
    try {
      await saveWorkspaceNoteReflection(requestedId, rating, draft);
      if (requestedId !== pageId) return;
      draft = "";
      rating = "good";
      composerOpen = false;
      message = "Reflection saved. Your next revisit has been scheduled.";
      await load();
    } catch (cause) {
      if (requestedId === pageId) error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      saving = false;
    }
  }
</script>

<section class="workspace-note-review">
  <header class="workspace-note-review-heading">
    <div>
      <p class="workspace-eyebrow">PERSONAL REFLECTION</p>
      <h3><Sparkles size={16} /> Review this note</h3>
      <p>Capture what still feels true and what has changed since you wrote it.</p>
    </div>
    <button class="workspace-secondary-button" type="button" onclick={() => { composerOpen = !composerOpen; error = ""; }}>
      <BookOpen size={14} /> {composerOpen ? "Close" : "Reflect"}
    </button>
  </header>

  {#if composerOpen}
    <div class="workspace-note-review-composer">
      <p class="workspace-note-review-context">{icon} {title}</p>
      <label class="workspace-feature-field">
        Your reflection
        <textarea bind:value={draft} rows="4" maxlength="5000" placeholder="What still feels true? What would you add today?"></textarea>
      </label>
      <div class="workspace-review-ratings" role="group" aria-label="How familiar does this note feel?">
        {#each ratings as item}
          <button type="button" class:selected={rating === item.value} aria-pressed={rating === item.value} onclick={() => { rating = item.value; }}>
            <strong>{item.label}</strong>
            <small>{item.interval}</small>
          </button>
        {/each}
      </div>
      <div class="workspace-feature-actions">
        <button class="workspace-primary-button" type="button" disabled={saving || !draft.trim()} onclick={() => void submit()}>
          <Send size={14} /> {saving ? "Saving…" : "Save reflection"}
        </button>
      </div>
    </div>
  {/if}

  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}

  <div class="workspace-note-review-history">
    <div class="workspace-note-review-history-heading">
      <strong>Earlier reflections</strong>
      <span>{reflections.length}</span>
    </div>
    {#if loading}
      <p class="workspace-feature-muted">Loading reflection history…</p>
    {:else if reflections.length === 0}
      <p class="workspace-feature-muted">No reflections yet. Your first revisit will be saved here.</p>
    {:else}
      {#each reflections as item (item.id)}
        <article>
          <div><span class="workspace-review-rating-pill">{item.rating}</span><time><Clock3 size={12} /> {dateLabel(item.createdAt)}</time></div>
          <p>{item.reflection}</p>
        </article>
      {/each}
    {/if}
  </div>
</section>
