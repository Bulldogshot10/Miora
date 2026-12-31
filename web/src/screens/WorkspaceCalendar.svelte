<script lang="ts">
  import { onMount } from "svelte";
  import {
    CalendarDays, ChevronLeft, ChevronRight, Clock3, Plus, Trash2,
  } from "@lucide/svelte";
  import {
    createWorkspaceEvent,
    deleteWorkspaceEvent,
    listWorkspaceEvents,
    type WorkspaceEvent,
  } from "$lib/workspace-calendar-api";

  let cursor = new Date();
  let selectedDate = localDateKey(new Date());
  let events: WorkspaceEvent[] = [];
  let title = "";
  let description = "";
  let time = "10:00";
  let endTime = "";
  let loading = true;
  let error = "";
  let message = "";

  type DayCell = { key: string; number: number; inMonth: boolean; today: boolean };
  $: days = buildMonthDays(cursor);
  $: monthLabel = cursor.toLocaleDateString([], { month: "long", year: "numeric" });
  $: selectedEvents = events
    .filter(event => eventOccursOnDate(event, selectedDate))
    .sort((a, b) => a.startsAt.localeCompare(b.startsAt));

  function localDateKey(date: Date): string {
    return [date.getFullYear(), String(date.getMonth() + 1).padStart(2, "0"), String(date.getDate()).padStart(2, "0")].join("-");
  }

  function eventOccursOnDate(event: WorkspaceEvent, dateKey: string): boolean {
    const dayStart = new Date(dateKey + "T00:00:00").getTime();
    const dayEnd = new Date(dateKey + "T23:59:59.999").getTime();
    const startsAt = Date.parse(event.startsAt);
    const endsAt = Date.parse(event.endsAt || event.startsAt);
    return Number.isFinite(startsAt) &&
      Number.isFinite(endsAt) &&
      startsAt <= dayEnd &&
      endsAt >= dayStart;
  }

  function buildMonthDays(date: Date): DayCell[] {
    const first = new Date(date.getFullYear(), date.getMonth(), 1);
    const start = new Date(first);
    start.setDate(1 - first.getDay());
    const today = localDateKey(new Date());
    return Array.from({ length: 42 }, (_, index) => {
      const current = new Date(start);
      current.setDate(start.getDate() + index);
      return {
        key: localDateKey(current),
        number: current.getDate(),
        inMonth: current.getMonth() === date.getMonth(),
        today: localDateKey(current) === today,
      };
    });
  }

  function isoFromLocal(date: string, clock: string): string {
    const value = new Date(date + "T" + clock + ":00");
    if (!Number.isFinite(value.getTime())) throw new Error("Choose a valid date and time.");
    return value.toISOString();
  }

  function formatTime(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
      : "";
  }

  function formatDate(value: string): string {
    const date = new Date(value + "T12:00:00");
    return date.toLocaleDateString([], { weekday: "long", month: "long", day: "numeric" });
  }

  async function refresh() {
    loading = true;
    error = "";
    try {
      const first = new Date(cursor.getFullYear(), cursor.getMonth(), 1);
      first.setDate(1 - first.getDay());
      const last = new Date(first);
      last.setDate(first.getDate() + 41);
      events = await listWorkspaceEvents(
        new Date(first.getFullYear(), first.getMonth(), first.getDate()).toISOString(),
        new Date(last.getFullYear(), last.getMonth(), last.getDate(), 23, 59, 59).toISOString(),
      );
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      loading = false;
    }
  }

  function changeMonth(amount: number) {
    cursor = new Date(cursor.getFullYear(), cursor.getMonth() + amount, 1);
    selectedDate = localDateKey(new Date(cursor.getFullYear(), cursor.getMonth(), 1));
    void refresh();
  }

  function selectDay(day: DayCell) {
    selectedDate = day.key;
    if (!day.inMonth) {
      const date = new Date(day.key + "T12:00:00");
      cursor = new Date(date.getFullYear(), date.getMonth(), 1);
      void refresh();
    }
  }

  async function addEvent() {
    if (!title.trim()) return;
    error = "";
    try {
      const startsAt = isoFromLocal(selectedDate, time);
      const endsAt = endTime ? isoFromLocal(selectedDate, endTime) : null;
      if (endsAt && Date.parse(endsAt) <= Date.parse(startsAt)) {
        throw new Error("Event end must be later than its start. Overnight events are not supported yet.");
      }
      await createWorkspaceEvent({
        title: title.trim(),
        description: description.trim(),
        startsAt,
        endsAt,
        color: "default",
      });
      title = "";
      description = "";
      endTime = "";
      message = "Event saved locally.";
      await refresh();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function removeEvent(event: WorkspaceEvent) {
    try {
      await deleteWorkspaceEvent(event.id);
      events = events.filter(item => item.id !== event.id);
      message = "Event deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }
  onMount(() => { void refresh(); });
</script>

<section class="workspace-calendar-shell">
  <header class="workspace-calendar-header">
    <div>
      <p class="workspace-eyebrow">LOCAL WORKSPACE</p>
      <h2>Calendar</h2>
      <p>Plan events and agendas stored on this device.</p>
    </div>
    <div class="workspace-calendar-month-nav">
      <button class="workspace-icon-button" type="button" onclick={() => changeMonth(-1)} aria-label="Previous month"><ChevronLeft size={17} /></button>
      <strong>{monthLabel}</strong>
      <button class="workspace-icon-button" type="button" onclick={() => changeMonth(1)} aria-label="Next month"><ChevronRight size={17} /></button>
    </div>
  </header>

  <div class="workspace-calendar-layout">
    <section class="workspace-calendar-grid" aria-label="Month calendar">
      <div class="workspace-calendar-weekdays">
        {#each ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"] as day}<span>{day}</span>{/each}
      </div>
      <div class="workspace-calendar-days">
        {#each days as day (day.key)}
          <button
            type="button"
            class:outside={!day.inMonth}
            class:selected={selectedDate === day.key}
            class:today={day.today}
            class="workspace-calendar-day"
            onclick={() => selectDay(day)}
          >
            <span>{day.number}</span>
            {#if events.some(event => eventOccursOnDate(event, day.key))}
              <i></i>
            {/if}
          </button>
        {/each}
      </div>
    </section>

    <aside class="workspace-calendar-agenda">
      <div class="workspace-calendar-agenda-heading">
        <div>
          <p class="workspace-eyebrow">SELECTED DAY</p>
          <h3>{formatDate(selectedDate)}</h3>
        </div>
        <CalendarDays size={19} />
      </div>

      {#if loading}
        <p class="workspace-db-empty">Loading agenda…</p>
      {:else if selectedEvents.length === 0}
        <p class="workspace-db-empty">No events on this day yet.</p>
      {:else}
        <div class="workspace-calendar-event-list">
          {#each selectedEvents as event (event.id)}
            <article>
              <span class="workspace-calendar-event-time"><Clock3 size={12} /> {formatTime(event.startsAt)}</span>
              <strong>{event.title}</strong>
              {#if event.description}<p>{event.description}</p>{/if}
              {#if event.endsAt}<small>Until {formatTime(event.endsAt)}</small>{/if}
              <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => removeEvent(event)} aria-label="Delete event"><Trash2 size={13} /></button>
            </article>
          {/each}
        </div>
      {/if}

      <form class="workspace-calendar-form" onsubmit={(event) => { event.preventDefault(); void addEvent(); }}>
        <h4><Plus size={15} /> Add event</h4>
        <input bind:value={title} maxlength="160" required placeholder="Event title" />
        <textarea bind:value={description} rows="2" maxlength="4000" placeholder="Details (optional)"></textarea>
        <label><span>Starts</span><input type="time" bind:value={time} required /></label>
        <label><span>Ends (optional)</span><input type="time" bind:value={endTime} /></label>
        <button class="workspace-primary-button" type="submit" disabled={!title.trim()}><Plus size={14} /> Save event</button>
      </form>
    </aside>
  </div>
  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}
  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
</section>
