<script lang="ts">
  import {
    AlarmClock,
    Bell,
    BellOff,
    CalendarClock,
    Check,
    Clock3,
    Play,
    Plus,
    RefreshCw,
    Trash2,
    Workflow,
  } from "@lucide/svelte";
  import {
    addWorkspaceNotification,
    completeWorkspaceReminder,
    createWorkspaceAutomation,
    createWorkspaceReminder,
    deleteWorkspaceAutomation,
    deleteWorkspaceReminder,
    listWorkspaceAutomations,
    listWorkspaceNotifications,
    listWorkspaceReminders,
    markWorkspaceNotificationRead,
    recordWorkspaceAutomationRun,
    setWorkspaceAutomationEnabled,
    setWorkspaceAutomationNotification,
    setWorkspaceReminderNotificationId,
    type WorkspaceAutomation,
    type WorkspaceNotification,
    type WorkspaceReminder,
  } from "$lib/workspace-tools-api";
  import {
    reminderNotificationId,
    automationNotificationId,
    cancelWorkspaceNotification,
    ensureNotificationPermission,
    isNotificationPermissionGranted,
    pendingWorkspaceNotificationIds,
    scheduleWorkspaceNotification,
    showWorkspaceNotification,
    supportsScheduledNotifications,
    type RepeatFrequency,
  } from "$lib/local-notifications";

  export let section: "reminders" | "automations" | "inbox";

  let reminders: WorkspaceReminder[] = [];
  let automations: WorkspaceAutomation[] = [];
  let notifications: WorkspaceNotification[] = [];
  let loading = true;
  let busy = false;
  let error = "";
  let message = "";

  let reminderTitle = "";
  let reminderBody = "";
  let reminderDateTime = defaultDateTime();
  let reminderRepeat: RepeatFrequency = "none";

  let automationName = "";
  let automationTitle = "";
  let automationBody = "";
  let automationDateTime = defaultDateTime();
  let automationRepeat: RepeatFrequency = "none";

  $: if (section) void refresh();

  function defaultDateTime(): string {
    const date = new Date(Date.now() + 60 * 60 * 1000);
    const local = new Date(date.getTime() - date.getTimezoneOffset() * 60_000);
    return local.toISOString().slice(0, 16);
  }

  function toIso(value: string): string {
    const parsed = new Date(value);
    if (!Number.isFinite(parsed.getTime())) throw new Error("Choose a valid date and time.");
    if (parsed.getTime() <= Date.now()) throw new Error("Choose a time in the future.");
    return parsed.toISOString();
  }

  function parseFrequency(json: string): RepeatFrequency {
    try {
      const value = JSON.parse(json) as { frequency?: RepeatFrequency };
      return value.frequency || "none";
    } catch {
      return "none";
    }
  }

  function prettyDate(value: string): string {
    const date = new Date(value);
    return Number.isFinite(date.getTime())
      ? date.toLocaleString([], { dateStyle: "medium", timeStyle: "short" })
      : value;
  }

  async function refresh() {
    loading = true;
    error = "";
    try {
      if (section === "reminders") {
        reminders = await listWorkspaceReminders(false);
        await resyncReminderSchedules();
      } else if (section === "automations") {
        automations = await listWorkspaceAutomations();
        await resyncAutomationSchedules();
      } else {
        notifications = await listWorkspaceNotifications();
      }
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      loading = false;
    }
  }

  async function resyncReminderSchedules() {
    if (!supportsScheduledNotifications() || !(await isNotificationPermissionGranted())) return;
    const pending = await pendingWorkspaceNotificationIds();
    for (const reminder of reminders) {
      if (reminder.completedAt || new Date(reminder.dueAt).getTime() <= Date.now()) continue;
      const frequency = parseFrequency(reminder.repeatRuleJson);
      const expectedId = reminderNotificationId(reminder.id);
      if (!pending.has(expectedId)) {
        const notificationId = await scheduleWorkspaceNotification("reminder", {
          id: reminder.id,
          title: "Miora reminder: " + reminder.title,
          body: reminder.body || "Your reminder is due.",
          dueAt: reminder.dueAt,
          repeat: frequency,
        });
        if (notificationId !== null && notificationId !== reminder.notificationId) {
          await setWorkspaceReminderNotificationId(reminder.id, notificationId);
        }
      }
    }
  }

  async function resyncAutomationSchedules() {
    if (!supportsScheduledNotifications() || !(await isNotificationPermissionGranted())) return;
    const pending = await pendingWorkspaceNotificationIds();
    for (const automation of automations) {
      if (!automation.enabled) continue;
      const expectedId = automationNotificationId(automation.id);
      if (pending.has(expectedId)) continue;
      try {
        const trigger = JSON.parse(automation.triggerJson) as { at?: string; repeat?: RepeatFrequency };
        const actions = JSON.parse(automation.actionsJson) as Array<{ type?: string; title?: string; body?: string }>;
        const notify = actions.find(action => action.type === "notify");
        if (!trigger.at || !notify || new Date(trigger.at).getTime() <= Date.now()) continue;
        const id = await scheduleWorkspaceNotification("automation", {
          id: automation.id,
          title: notify.title || automation.name,
          body: notify.body || "A scheduled Miora automation ran.",
          dueAt: trigger.at,
          repeat: trigger.repeat || "none",
        });
        if (id !== null && id !== automation.notificationId) {
          await setWorkspaceAutomationNotification(automation.id, id, trigger.at);
        }
      } catch {
        // Keep malformed legacy rules visible so they can be edited or deleted.
      }
    }
  }

  async function saveReminder() {
    if (busy) return;
    busy = true;
    error = "";
    message = "";
    try {
      const dueAt = toIso(reminderDateTime);
      const rule = {
        frequency: reminderRepeat,
        localTime: reminderDateTime.slice(11, 16),
        localDate: reminderDateTime.slice(0, 10),
      };
      const id = await createWorkspaceReminder({
        title: reminderTitle.trim(),
        body: reminderBody.trim(),
        dueAt,
        repeatRuleJson: JSON.stringify(rule),
      });
      const notificationId = await scheduleWorkspaceNotification("reminder", {
        id,
        title: "Miora reminder: " + reminderTitle.trim(),
        body: reminderBody.trim() || "Your reminder is due.",
        dueAt,
        repeat: reminderRepeat,
      });
      if (notificationId !== null) {
        await setWorkspaceReminderNotificationId(id, notificationId);
        message = "Reminder saved and Android notification scheduled.";
      } else {
        message = "Reminder saved locally. Scheduled system notifications are available in the Android app.";
      }
      reminderTitle = "";
      reminderBody = "";
      reminderDateTime = defaultDateTime();
      reminderRepeat = "none";
      reminders = await listWorkspaceReminders(false);
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function finishReminder(reminder: WorkspaceReminder) {
    try {
      await cancelWorkspaceNotification(reminder.notificationId);
      await completeWorkspaceReminder(reminder.id);
      reminders = reminders.filter(item => item.id !== reminder.id);
      message = "Reminder completed.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function removeReminder(reminder: WorkspaceReminder) {
    try {
      await cancelWorkspaceNotification(reminder.notificationId);
      await deleteWorkspaceReminder(reminder.id);
      reminders = reminders.filter(item => item.id !== reminder.id);
      message = "Reminder deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function saveAutomation() {
    if (busy) return;
    busy = true;
    error = "";
    message = "";
    try {
      const dueAt = toIso(automationDateTime);
      const notificationTitle = automationTitle.trim() || automationName.trim();
      const notificationBody = automationBody.trim() || "Your scheduled Miora automation ran.";
      const triggerJson = JSON.stringify({
        kind: "schedule",
        at: dueAt,
        repeat: automationRepeat,
      });
      const actionsJson = JSON.stringify([{
        type: "notify",
        title: notificationTitle,
        body: notificationBody,
      }]);
      const id = await createWorkspaceAutomation({
        name: automationName.trim(),
        enabled: true,
        triggerJson,
        actionsJson,
      });
      const notificationId = await scheduleWorkspaceNotification("automation", {
        id,
        title: notificationTitle,
        body: notificationBody,
        dueAt,
        repeat: automationRepeat,
      });
      if (notificationId !== null) {
        await setWorkspaceAutomationNotification(id, notificationId, dueAt);
        message = "Automation saved. Its notification is scheduled by Android.";
      } else {
        message = "Automation saved locally. Scheduled system notifications require Android.";
      }
      automationName = "";
      automationTitle = "";
      automationBody = "";
      automationDateTime = defaultDateTime();
      automationRepeat = "none";
      automations = await listWorkspaceAutomations();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    } finally {
      busy = false;
    }
  }

  async function toggleAutomation(item: WorkspaceAutomation) {
    error = "";
    try {
      if (item.enabled) {
        await cancelWorkspaceNotification(item.notificationId);
        await setWorkspaceAutomationEnabled(item.id, false);
        await setWorkspaceAutomationNotification(item.id, null, null);
      } else {
        const trigger = JSON.parse(item.triggerJson) as { at?: string; repeat?: RepeatFrequency };
        const action = (JSON.parse(item.actionsJson) as Array<{type?: string; title?: string; body?: string}>)
          .find(candidate => candidate.type === "notify");
        if (!trigger.at || !action) throw new Error("This automation has no valid notification schedule.");
        const notificationId = await scheduleWorkspaceNotification("automation", {
          id: item.id,
          title: action.title || item.name,
          body: action.body || "A scheduled Miora automation ran.",
          dueAt: trigger.at,
          repeat: trigger.repeat || "none",
        });
        await setWorkspaceAutomationEnabled(item.id, true);
        await setWorkspaceAutomationNotification(item.id, notificationId, trigger.at);
      }
      automations = await listWorkspaceAutomations();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function deleteAutomation(item: WorkspaceAutomation) {
    try {
      await cancelWorkspaceNotification(item.notificationId);
      await deleteWorkspaceAutomation(item.id);
      automations = automations.filter(entry => entry.id !== item.id);
      message = "Automation deleted.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function runAutomationNow(item: WorkspaceAutomation) {
    try {
      const action = (JSON.parse(item.actionsJson) as Array<{type?: string; title?: string; body?: string}>)
        .find(candidate => candidate.type === "notify");
      if (!action) throw new Error("This automation has no notification action.");
      await showWorkspaceNotification(action.title || item.name, action.body || "Your automation ran.");
      await addWorkspaceNotification(action.title || item.name, action.body || "Your automation ran.");
      await recordWorkspaceAutomationRun(item.id, "completed", JSON.stringify([{type:"notify",status:"sent"}]));
      notifications = await listWorkspaceNotifications();
      message = "Automation ran and sent a notification.";
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  async function readNotification(item: WorkspaceNotification) {
    await markWorkspaceNotificationRead(item.id, !item.isRead);
    notifications = notifications.map(entry => entry.id === item.id ? {...entry, isRead: !item.isRead} : entry);
  }

  async function requestNotifications() {
    error = "";
    try {
      const granted = await ensureNotificationPermission();
      message = granted ? "Notifications are enabled." : "Notification permission was not granted.";
      if (granted) await refresh();
    } catch (cause) {
      error = cause instanceof Error ? cause.message : String(cause);
    }
  }

  function repeatLabel(frequency: RepeatFrequency): string {
    return frequency === "none" ? "One time" : frequency[0].toUpperCase() + frequency.slice(1);
  }
</script>

<section class="planner-shell">
  <header class="planner-header">
    <div class="planner-heading">
      <p class="workspace-eyebrow">LOCAL WORKSPACE</p>
      <h2>{section === "reminders" ? "Reminders" : section === "automations" ? "Automations" : "Inbox"}</h2>
      <p>
        {#if section === "reminders"}
          Schedule reminders that can notify you when Miora is closed.
        {:else if section === "automations"}
          Build simple local automations with scheduled notification actions.
        {:else}
          Notifications and activity from your local workspace.
        {/if}
      </p>
    </div>
    <button class="workspace-secondary-button" type="button" onclick={requestNotifications}>
      <Bell size={16} />
      Enable notifications
    </button>
  </header>

  {#if loading}
    <div class="planner-empty">Loading your local workspace…</div>
  {:else if section === "reminders"}
    <div class="planner-grid">
      <form class="planner-form" onsubmit={(event) => { event.preventDefault(); void saveReminder(); }}>
        <h3><AlarmClock size={18} /> New reminder</h3>
        <label>
          <span>Title</span>
          <input bind:value={reminderTitle} maxlength="120" required placeholder="Pay rent, water plants..." />
        </label>
        <label>
          <span>Details</span>
          <textarea bind:value={reminderBody} rows="3" maxlength="2000" placeholder="Optional note"></textarea>
        </label>
        <label>
          <span>Date and time</span>
          <input bind:value={reminderDateTime} type="datetime-local" required />
        </label>
        <label>
          <span>Repeat</span>
          <select bind:value={reminderRepeat}>
            <option value="none">One time</option>
            <option value="daily">Every day</option>
            <option value="weekly">Every week</option>
            <option value="monthly">Every month</option>
          </select>
        </label>
        <button class="workspace-primary-button" type="submit" disabled={busy || !reminderTitle.trim()}>
          <Plus size={16} />
          {busy ? "Saving..." : "Save reminder"}
        </button>
      </form>

      <div class="planner-list">
        <div class="planner-list-heading">
          <h3>Upcoming reminders</h3>
          <span>{reminders.length}</span>
        </div>
        {#if reminders.length === 0}
          <div class="planner-empty">No upcoming reminders. Add one and Miora will schedule its notification.</div>
        {:else}
          {#each reminders as item (item.id)}
            <article class="planner-item">
              <div class="planner-item-icon"><AlarmClock size={18} /></div>
              <div class="planner-item-copy">
                <strong>{item.title}</strong>
                {#if item.body}<p>{item.body}</p>{/if}
                <small><Clock3 size={13} /> {prettyDate(item.dueAt)} · {repeatLabel(parseFrequency(item.repeatRuleJson))}</small>
                <small class="planner-notification-status">
                  {#if item.notificationId && supportsScheduledNotifications()}
                    <Bell size={12} /> Android notification scheduled
                  {:else}
                    <BellOff size={12} /> Local reminder only
                  {/if}
                </small>
              </div>
              <div class="planner-item-actions">
                <button type="button" class="workspace-icon-button" onclick={() => finishReminder(item)} aria-label="Complete reminder" title="Complete">
                  <Check size={16} />
                </button>
                <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => removeReminder(item)} aria-label="Delete reminder" title="Delete">
                  <Trash2 size={16} />
                </button>
              </div>
            </article>
          {/each}
        {/if}
      </div>
    </div>
  {:else if section === "automations"}
    <div class="planner-grid">
      <form class="planner-form" onsubmit={(event) => { event.preventDefault(); void saveAutomation(); }}>
        <h3><Workflow size={18} /> New automation</h3>
        <label>
          <span>Automation name</span>
          <input bind:value={automationName} maxlength="120" required placeholder="Weekly planning nudge" />
        </label>
        <label>
          <span>Notification title</span>
          <input bind:value={automationTitle} maxlength="120" placeholder="Time to plan your week" />
        </label>
        <label>
          <span>Notification message</span>
          <textarea bind:value={automationBody} rows="3" maxlength="2000" placeholder="Review your notes and prepare for Monday."></textarea>
        </label>
        <label>
          <span>First run</span>
          <input bind:value={automationDateTime} type="datetime-local" required />
        </label>
        <label>
          <span>Repeat</span>
          <select bind:value={automationRepeat}>
            <option value="none">One time</option>
            <option value="daily">Every day</option>
            <option value="weekly">Every week</option>
            <option value="monthly">Every month</option>
          </select>
        </label>
        <button class="workspace-primary-button" type="submit" disabled={busy || !automationName.trim()}>
          <Plus size={16} />
          {busy ? "Saving..." : "Create automation"}
        </button>
      </form>

      <div class="planner-list">
        <div class="planner-list-heading">
          <h3>Scheduled automations</h3>
          <span>{automations.length}</span>
        </div>
        {#if automations.length === 0}
          <div class="planner-empty">No automations yet. Create one to schedule a local notification.</div>
        {:else}
          {#each automations as item (item.id)}
            <article class="planner-item">
              <div class="planner-item-icon"><Workflow size={18} /></div>
              <div class="planner-item-copy">
                <strong>{item.name}</strong>
                {#if item.nextRunAt}<small><Clock3 size={13} /> Next: {prettyDate(item.nextRunAt)}</small>{/if}
                <small class="planner-notification-status">
                  {#if item.notificationId && item.enabled && supportsScheduledNotifications()}
                    <Bell size={12} /> Android notification scheduled
                  {:else if item.enabled}
                    <BellOff size={12} /> Enabled, but no Android schedule
                  {:else}
                    <BellOff size={12} /> Paused
                  {/if}
                </small>
                {#if item.lastRunAt}<small>Last run: {prettyDate(item.lastRunAt)}</small>{/if}
              </div>
              <div class="planner-item-actions planner-item-actions-vertical">
                <button type="button" class="workspace-icon-button" onclick={() => runAutomationNow(item)} aria-label="Run now" title="Run now">
                  <Play size={15} />
                </button>
                <button type="button" class="workspace-icon-button" onclick={() => toggleAutomation(item)} aria-label={item.enabled ? "Pause automation" : "Enable automation"} title={item.enabled ? "Pause" : "Enable"}>
                  {#if item.enabled}<BellOff size={15} />{:else}<Bell size={15} />{/if}
                </button>
                <button type="button" class="workspace-icon-button workspace-danger-button" onclick={() => deleteAutomation(item)} aria-label="Delete automation" title="Delete">
                  <Trash2 size={15} />
                </button>
              </div>
            </article>
          {/each}
        {/if}
      </div>
    </div>
    <p class="planner-help">Current action support: scheduled notification. One-time, daily, weekly and monthly schedules are stored locally and handed to Android's notification scheduler.</p>
  {:else}
    <div class="planner-list planner-inbox">
      <div class="planner-list-heading">
        <h3>Workspace inbox</h3>
        <button type="button" class="workspace-secondary-button" onclick={refresh}><RefreshCw size={14} /> Refresh</button>
      </div>
      {#if notifications.length === 0}
        <div class="planner-empty">Your local workspace notifications will appear here.</div>
      {:else}
        {#each notifications as item (item.id)}
          <button type="button" class:unread={!item.isRead} class="planner-inbox-item" onclick={() => readNotification(item)}>
            <span class="planner-inbox-dot"></span>
            <span class="planner-inbox-copy">
              <strong>{item.title}</strong>
              <span>{item.body}</span>
              <small>{prettyDate(item.createdAt)}</small>
            </span>
            {#if item.isRead}<span class="planner-read-label">Read</span>{:else}<span class="planner-read-label">Mark read</span>{/if}
          </button>
        {/each}
      {/if}
    </div>
  {/if}

  {#if message}<p class="workspace-status" role="status">{message}</p>{/if}
  {#if error}<p class="workspace-error" role="alert">{error}</p>{/if}
</section>
