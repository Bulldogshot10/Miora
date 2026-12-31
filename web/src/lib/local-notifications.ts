import { invoke } from "@tauri-apps/api/core";
import {
  cancel,
  createChannel,
  Importance,
  isPermissionGranted,
  pending,
  requestPermission,
  Schedule,
  sendNotification,
  Visibility,
} from "@tauri-apps/plugin-notification";
import {
  listWorkspaceAutomations,
  listWorkspaceReminders,
  setWorkspaceAutomationNotification,
  setWorkspaceReminderNotificationId,
} from "$lib/workspace-tools-api";

export type RepeatFrequency = "none" | "daily" | "weekly" | "monthly";

export interface ScheduledWorkspaceItem {
  id: number;
  title: string;
  body: string;
  dueAt: string;
  repeat: RepeatFrequency;
}

const CHANNEL_ID = "miora-workspace";
const REMINDER_ID_OFFSET = 1_000_000_000;
const AUTOMATION_ID_OFFSET = 1_500_000_000;
let channelReady = false;

function isTauriApp(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

export function supportsScheduledNotifications(): boolean {
  return isTauriApp() && typeof navigator !== "undefined" && /Android/i.test(navigator.userAgent);
}

export async function isNotificationPermissionGranted(): Promise<boolean> {
  if (!isTauriApp()) {
    return typeof Notification !== "undefined" && Notification.permission === "granted";
  }
  return isPermissionGranted();
}

function notificationId(offset: number, recordId: number): number {
  const value = offset + recordId;
  if (!Number.isSafeInteger(value) || value <= 0 || value > 2_147_483_647) {
    throw new Error("The notification identifier is outside the supported range.");
  }
  return value;
}

export function reminderNotificationId(id: number): number {
  return notificationId(REMINDER_ID_OFFSET, id);
}

export function automationNotificationId(id: number): number {
  return notificationId(AUTOMATION_ID_OFFSET, id);
}

export async function ensureNotificationPermission(): Promise<boolean> {
  if (!isTauriApp()) {
    if (typeof Notification === "undefined") return false;
    if (Notification.permission === "granted") return true;
    return (await Notification.requestPermission()) === "granted";
  }

  let granted = await isPermissionGranted();
  if (!granted) granted = (await requestPermission()) === "granted";
  if (!granted) return false;

  if (supportsScheduledNotifications() && !channelReady) {
    await createChannel({
      id: CHANNEL_ID,
      name: "Miora reminders",
      description: "Reminders and scheduled workspace automations",
      importance: Importance.High,
      vibration: true,
      lights: true,
      visibility: Visibility.Private,
    });
    channelReady = true;
  }
  return true;
}

function makeSchedule(dueAt: string, repeat: RepeatFrequency) {
  const date = new Date(dueAt);
  if (!Number.isFinite(date.getTime())) throw new Error("The scheduled date is invalid.");

  if (repeat === "none") {
    if (date.getTime() <= Date.now()) throw new Error("The scheduled time must be in the future.");
    return Schedule.at(date, false, true);
  }
  if (repeat === "daily") {
    return Schedule.interval({ hour: date.getHours(), minute: date.getMinutes() }, true);
  }
  if (repeat === "weekly") {
    return Schedule.interval({
      weekday: date.getDay() + 1,
      hour: date.getHours(),
      minute: date.getMinutes(),
    }, true);
  }
  if (repeat === "monthly") {
    return Schedule.interval({
      day: date.getDate(),
      hour: date.getHours(),
      minute: date.getMinutes(),
    }, true);
  }
  return Schedule.at(date, false, true);
}

export async function scheduleWorkspaceNotification(
  kind: "reminder" | "automation",
  item: ScheduledWorkspaceItem,
): Promise<number | null> {
  if (!supportsScheduledNotifications()) return null;
  if (!(await ensureNotificationPermission())) {
    throw new Error("Notification permission is not granted.");
  }

  const id = kind === "reminder"
    ? reminderNotificationId(item.id)
    : automationNotificationId(item.id);

  await cancel([id]);

  // The single-notification "show" command schedules an AlarmManager entry but
  // does not persist it in the Android plugin's notification store. "batch"
  // does both, allowing pending() and BOOT_COMPLETED restoration to work.
  await invoke("plugin:notification|batch", {
    notifications: [{
      id,
      title: item.title,
      body: item.body,
      schedule: makeSchedule(item.dueAt, item.repeat),
      channelId: CHANNEL_ID,
      autoCancel: true,
      group: "miora-workspace",
    }],
  });

  const scheduled = await pending();
  if (!scheduled.some(notification => notification.id === id)) {
    throw new Error("Android did not retain the scheduled notification.");
  }
  return id;
}

function parseRepeatFrequency(json: string): RepeatFrequency {
  try {
    const value = JSON.parse(json) as { frequency?: RepeatFrequency };
    return value.frequency || "none";
  } catch {
    return "none";
  }
}

/**
 * Restore scheduled notifications at app startup. This also migrates schedules
 * created by older builds that used the non-persistent single-notification API.
 */
let workspaceResyncInFlight: Promise<void> | null = null;

export function resyncWorkspaceSchedules(): Promise<void> {
  if (workspaceResyncInFlight) return workspaceResyncInFlight;
  workspaceResyncInFlight = resyncWorkspaceSchedulesInternal().finally(() => {
    workspaceResyncInFlight = null;
  });
  return workspaceResyncInFlight;
}

async function resyncWorkspaceSchedulesInternal(): Promise<void> {
  if (!supportsScheduledNotifications() || !(await isNotificationPermissionGranted())) return;

  const [reminders, automations] = await Promise.all([
    listWorkspaceReminders(false),
    listWorkspaceAutomations(),
  ]);
  const pendingIds = await pendingWorkspaceNotificationIds();

  for (const reminder of reminders) {
    if (reminder.completedAt) continue;
    const repeat = parseRepeatFrequency(reminder.repeatRuleJson);
    if (repeat === "none" && new Date(reminder.dueAt).getTime() <= Date.now()) continue;

    const expectedId = reminderNotificationId(reminder.id);
    try {
      if (pendingIds.has(expectedId)) {
        // The native alarm may have been created before the DB metadata write
        // failed. Reconcile the stored id instead of leaving a false UI status.
        if (reminder.notificationId !== expectedId) {
          await setWorkspaceReminderNotificationId(reminder.id, expectedId);
        }
        continue;
      }

      const id = await scheduleWorkspaceNotification("reminder", {
        id: reminder.id,
        title: "Miora reminder: " + reminder.title,
        body: reminder.body || "Your reminder is due.",
        dueAt: reminder.dueAt,
        repeat,
      });
      if (id !== null) {
        await setWorkspaceReminderNotificationId(reminder.id, id);
        pendingIds.add(id);
      }
    } catch (cause) {
      console.error("Could not restore Miora reminder notification:", cause);
    }
  }

  for (const automation of automations) {
    if (!automation.enabled) continue;
    const expectedId = automationNotificationId(automation.id);

    try {
      const trigger = JSON.parse(automation.triggerJson) as { at?: string; repeat?: RepeatFrequency };
      const repeat = trigger.repeat || "none";
      const actions = JSON.parse(automation.actionsJson) as Array<{ type?: string; title?: string; body?: string }>;
      const notify = actions.find(action => action.type === "notify");
      if (!trigger.at || !notify) continue;

      if (pendingIds.has(expectedId)) {
        if (automation.notificationId !== expectedId || automation.nextRunAt !== trigger.at) {
          await setWorkspaceAutomationNotification(automation.id, expectedId, trigger.at);
        }
        continue;
      }

      if (repeat === "none" && new Date(trigger.at).getTime() <= Date.now()) continue;

      const id = await scheduleWorkspaceNotification("automation", {
        id: automation.id,
        title: notify.title || automation.name,
        body: notify.body || "A scheduled Miora automation ran.",
        dueAt: trigger.at,
        repeat,
      });
      if (id !== null) {
        await setWorkspaceAutomationNotification(automation.id, id, trigger.at);
        pendingIds.add(id);
      }
    } catch (cause) {
      console.error("Could not restore Miora automation notification:", cause);
    }
  }
}

export async function cancelWorkspaceNotification(id: number | null | undefined): Promise<void> {
  if (!id || !supportsScheduledNotifications()) return;
  await cancel([id]);
}

export async function showWorkspaceNotification(title: string, body: string): Promise<void> {
  if (!(await ensureNotificationPermission())) {
    throw new Error("Notification permission is not granted.");
  }
  if (!isTauriApp()) {
    new Notification(title, { body });
    return;
  }
  sendNotification({ title, body, autoCancel: true, group: "miora-workspace" });
}

export async function pendingWorkspaceNotificationIds(): Promise<Set<number>> {
  if (!supportsScheduledNotifications()) return new Set();
  const items = await pending();
  return new Set(items.map(item => item.id));
}
