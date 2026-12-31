<script lang="ts">
  import { Check, History, MessageSquare, RotateCcw, Send, Trash2 } from "@lucide/svelte";
  import {
    createPageComment,
    deletePageComment,
    listPageComments,
    listPageRevisions,
    restorePageRevision,
    setPageCommentResolved,
    type WorkspaceComment,
    type WorkspacePageRevision,
  } from "$lib/workspace-extras-api";

  export let pageId: number;
  export let onRestored: () => void = () => {};

  let comments: WorkspaceComment[] = [];
  let revisions: WorkspacePageRevision[] = [];
  let draft = "";
  let loading = true;
  let savingComment = false;
  let error = "";
  let message = "";
  let refreshSequence = 0;
  let lastRequestedPageId: number | null = null;

  $: if (pageId) void refresh();

  function prettyDate(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleString([], { dateStyle: "medium", timeStyle: "short" })
      : value;
  }

  async function refresh() {
    const requestId = ++refreshSequence;
    const requestedPageId = pageId;
    if (lastRequestedPageId !== requestedPageId) {
      lastRequestedPageId = requestedPageId;
      draft = "";
      message = "";
      comments = [];
      revisions = [];
    }
    loading = true;
    error = "";

    try {
      const [nextComments, nextRevisions] = await Promise.all([
        listPageComments(requestedPageId),
        listPageRevisions(requestedPageId),
      ]);
      if (requestId !== refreshSequence || requestedPageId !== pageId) return;
      comments = nextComments;
      revisions = nextRevisions;
    } catch (cause) {
      if (requestId !== refreshSequence || requestedPageId !== pageId) return;
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      if (requestId === refreshSequence && requestedPageId === pageId) loading = false;
    }
  }

  async function addComment() {
    if (!draft.trim() || savingComment) return;
    savingComment = true;
    error = "";
    const requestedPageId = pageId;
    try {
      await createPageComment(requestedPageId, draft.trim());
      if (requestedPageId !== pageId) return;
      draft = "";
      const nextComments = await listPageComments(requestedPageId);
      if (requestedPageId !== pageId) return;
      comments = nextComments;
      message = "Comment saved locally.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      savingComment = false;
    }
  }

  async function toggleResolved(comment: WorkspaceComment) {
    const requestedPageId = pageId;
    try {
      await setPageCommentResolved(comment.id, !comment.isResolved);
      const nextComments = await listPageComments(requestedPageId);
      if (requestedPageId !== pageId) return;
      comments = nextComments;
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function removeComment(comment: WorkspaceComment) {
    const requestedPageId = pageId;
    try {
      await deletePageComment(comment.id);
      if (requestedPageId !== pageId) return;
      comments = comments.filter(item => item.id !== comment.id);
      message = "Comment deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function restore(revision: WorkspacePageRevision) {
    if (!window.confirm("Restore this version? The current page will be kept in history.")) return;
    error = "";
    const requestedPageId = pageId;
    try {
      await restorePageRevision(requestedPageId, revision.id);
      if (requestedPageId !== pageId) return;
      await onRestored();
      await refresh();
      message = "Previous version restored.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }
</script>

<section class="workspace-page-extras">
  <div class="workspace-extra-panel">
    <header class="workspace-extra-heading">
      <h3><MessageSquare size={17} /> Comments</h3>
      <span>{comments.length}</span>
    </header>

    <form class="workspace-comment-form" onsubmit={(event) => { event.preventDefault(); void addComment(); }}>
      <textarea bind:value={draft} rows="3" maxlength="4000" placeholder="Add a note or comment about this page..."></textarea>
      <button class="workspace-primary-button" type="submit" disabled={savingComment || !draft.trim()}>
        <Send size={15} />
        {savingComment ? "Saving..." : "Add comment"}
      </button>
    </form>

    {#if loading}
      <p class="workspace-extras-empty">Loading comments...</p>
    {:else if comments.length === 0}
      <p class="workspace-extras-empty">No comments on this page yet.</p>
    {:else}
      <div class="workspace-comment-list">
        {#each comments as comment (comment.id)}
          <article class:resolved={comment.isResolved} class="workspace-comment">
            <div class="workspace-comment-top">
              <strong>{comment.authorLabel}</strong>
              <small>{prettyDate(comment.createdAt)}</small>
            </div>
            <p>{comment.body}</p>
            <div class="workspace-comment-actions">
              <button type="button" onclick={() => toggleResolved(comment)}>
                <Check size={13} />
                {comment.isResolved ? "Reopen" : "Resolve"}
              </button>
              <button type="button" class="workspace-comment-delete" onclick={() => removeComment(comment)}>
                <Trash2 size={13} />
                Delete
              </button>
              {#if comment.isResolved}<span>Resolved</span>{/if}
            </div>
          </article>
        {/each}
      </div>
    {/if}
  </div>

  <div class="workspace-extra-panel">
    <header class="workspace-extra-heading">
      <h3><History size={17} /> Revision history</h3>
      <span>{revisions.length}</span>
    </header>
    {#if loading}
      <p class="workspace-extras-empty">Loading revisions...</p>
    {:else if revisions.length === 0}
      <p class="workspace-extras-empty">Your previous versions will appear here after the page is edited and saved.</p>
    {:else}
      <div class="workspace-revision-list">
        {#each revisions as revision (revision.id)}
          <article class="workspace-revision">
            <div class="workspace-revision-copy">
              <strong>{revision.title}</strong>
              <small>{prettyDate(revision.createdAt)}</small>
            </div>
            <button class="workspace-secondary-button" type="button" onclick={() => restore(revision)}>
              <RotateCcw size={14} />
              Restore
            </button>
          </article>
        {/each}
      </div>
    {/if}
  </div>

  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}
  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
</section>
