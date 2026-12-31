<script lang="ts">
  import { onMount } from "svelte";
  import { BookOpen, CheckCircle2, Clock3, RefreshCw, Sparkles } from "@lucide/svelte";
  import {
    listDueWorkspaceReviews,
    saveWorkspaceNoteReflection,
    type ReviewRating,
    type WorkspaceNoteReview,
  } from "$lib/workspace-review-api";

  export let onOpenPage: (id: number) => void;

  const ratings: Array<{ value: ReviewRating; label: string; interval: string }> = [
    { value: "again", label: "Again", interval: "Tomorrow" },
    { value: "hard", label: "Hard", interval: "3 days" },
    { value: "good", label: "Good", interval: "1 week" },
    { value: "easy", label: "Easy", interval: "1 month" },
  ];

  let reviews: WorkspaceNoteReview[] = [];
  let busy = true;
  let saving = false;
  let error = "";
  let message = "";
  let active: WorkspaceNoteReview | null = null;
  let reflection = "";
  let rating: ReviewRating = "good";
  let requestSequence = 0;

  onMount(() => {
    void load();
    return () => { requestSequence += 1; };
  });

  function dateLabel(value?: string | null): string {
    if (!value) return "Not reviewed yet";
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleDateString(undefined, { day: "numeric", month: "short", year: "numeric" })
      : value;
  }

  async function load() {
    const requestId = ++requestSequence;
    busy = true;
    error = "";
    try {
      const next = await listDueWorkspaceReviews();
      if (requestId === requestSequence) reviews = next;
    } catch (cause) {
      if (requestId === requestSequence) error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      if (requestId === requestSequence) busy = false;
    }
  }

  async function submitReview() {
    if (!active || !reflection.trim() || saving) return;
    saving = true;
    error = "";
    try {
      const reviewedPageId = active.pageId;
      const state = await saveWorkspaceNoteReflection(reviewedPageId, rating, reflection);
      reviews = reviews.filter(item => item.pageId !== reviewedPageId);
      message = "Reflection saved. Next revisit: " + dateLabel(state.nextReviewAt) + ".";
      active = null;
      reflection = "";
      rating = "good";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      saving = false;
    }
  }
</script>

<section class="workspace-feature-screen">
  <header class="workspace-feature-heading">
    <div>
      <p class="workspace-eyebrow">MAKE SPACE TO REMEMBER</p>
      <h2>Review notes</h2>
      <p>Return to an older note, see what still holds true, and record what changed.</p>
    </div>
    <button class="workspace-icon-button" type="button" onclick={() => void load()} aria-label="Refresh review queue">
      <RefreshCw size={16} />
    </button>
  </header>

  <div class="workspace-feature-callout">
    <Sparkles size={18} />
    <p>Each review moves the next revisit based on how familiar the note feels now.</p>
  </div>

  {#if error}
    <p class="workspace-error" role="alert">{error}</p>
  {/if}
  {#if message}
    <p class="workspace-status" role="status">{message}</p>
  {/if}

  {#if busy}
    <div class="workspace-feature-empty" role="status">Preparing your notes…</div>
  {:else if reviews.length > 0}
    <div class="workspace-review-list">
      {#each reviews as note (note.pageId)}
        <article class="workspace-feature-card workspace-review-card">
          <div class="workspace-review-card-top">
            <span class="workspace-review-icon">{note.icon || "📄"}</span>
            <span class="workspace-review-due"><Clock3 size={13} /> Due {dateLabel(note.nextReviewAt)}</span>
          </div>
          <h3>{note.title || "Untitled"}</h3>
          <p>{note.reviewCount ? note.reviewCount + " previous reviews" : "First revisit"} · Last saved {dateLabel(note.updatedAt)}</p>
          <div class="workspace-feature-actions">
            <button class="workspace-secondary-button" type="button" onclick={() => onOpenPage(note.pageId)}>
              <BookOpen size={14} /> Open note
            </button>
            <button class="workspace-primary-button" type="button" onclick={() => { active = note; reflection = ""; rating = "good"; }}>
              <Sparkles size={14} /> Reflect now
            </button>
          </div>
        </article>
      {/each}
    </div>
  {:else}
    <div class="workspace-feature-empty">
      <CheckCircle2 size={28} />
      <strong>You're caught up</strong>
      <p>Your next notes will appear here when their revisit date arrives. New notes enter the queue after seven days.</p>
    </div>
  {/if}

  {#if active}
    <div class="workspace-feature-backdrop" role="presentation" onclick={(event) => { if (event.target === event.currentTarget && !saving) active = null; }}>
      <section class="workspace-feature-dialog" role="dialog" aria-modal="true" aria-labelledby="review-dialog-title">
        <header>
          <div>
            <p class="workspace-eyebrow">NOTE REVIEW</p>
            <h3 id="review-dialog-title">{active.icon || "📄"} {active.title || "Untitled"}</h3>
            <p>What do you think about this note now?</p>
          </div>
          <button class="workspace-icon-button" type="button" aria-label="Close" disabled={saving} onclick={() => { active = null; }}>
            <span aria-hidden="true">×</span>
          </button>
        </header>
        <button class="workspace-feature-text-button" type="button" onclick={() => { if (active) onOpenPage(active.pageId); }}>
          Open full note
        </button>
        <label class="workspace-feature-field">
          Your reflection
          <textarea bind:value={reflection} rows="5" maxlength="5000" placeholder="What still feels true? What changed? What new connection do you see?"></textarea>
        </label>
        <div class="workspace-review-ratings" role="group" aria-label="How familiar does this note feel?">
          {#each ratings as item}
            <button type="button" class:selected={rating === item.value} aria-pressed={rating === item.value} onclick={() => { rating = item.value; }}>
              <strong>{item.label}</strong>
              <small>{item.interval}</small>
            </button>
          {/each}
        </div>
        <footer>
          <button class="workspace-secondary-button" type="button" disabled={saving} onclick={() => { active = null; }}>Cancel</button>
          <button class="workspace-primary-button" type="button" disabled={saving || !reflection.trim()} onclick={() => void submitReview()}>
            {saving ? "Saving…" : "Save reflection"}
          </button>
        </footer>
      </section>
    </div>
  {/if}
</section>
