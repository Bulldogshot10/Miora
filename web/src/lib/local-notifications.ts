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
  if (date.getTime() <= Date.now()) throw new Error("The scheduled time must be in the future.");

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

  await cancel([id]).catch(() => undefined);
  await sendNotification({
    id,
    title: item.title,
    body: item.body,
    schedule: makeSchedule(item.dueAt, item.repeat),
    channelId: CHANNEL_ID,
    autoCancel: true,
    group: "miora-workspace",
  });
  return id;
}

export async function cancelWorkspaceNotification(id: number | null | undefined): Promise<void> {
  if (!id || !supportsScheduledNotifications()) return;
  await cancel([id]).catch(() => undefined);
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
