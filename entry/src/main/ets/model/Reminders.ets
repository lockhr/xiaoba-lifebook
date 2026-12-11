const DAILY_ID = 'xiaoba-daily';
const NOTE_PREFIX = 'xiaoba-note:';

export interface ScheduledReminder {
  owner: string;
  at: number;
  atStart: boolean;
}

export function reminderIdentifier(owner: string): string {
  return owner ? NOTE_PREFIX + owner : DAILY_ID;
}

export function reminderOwner(identifier: string): string | undefined {
  if (identifier === DAILY_ID) {
    return '';
  }
  const owner = identifier.startsWith(NOTE_PREFIX) ? identifier.slice(NOTE_PREFIX.length) : '';
  return /^[a-zA-Z0-9_-]{1,80}$/.test(owner) ? owner : undefined;
}

export function clockText(date: Date): string {
  return date.getHours().toString().padStart(2, '0') + ':' + date.getMinutes().toString().padStart(2, '0');
}

export function nextDailyReminder(hour: number, minute: number, now: number = Date.now()): number {
  const today = new Date(now);
  for (let offset = 0; offset < 7; offset++) {
    const next = new Date(today.getFullYear(), today.getMonth(), today.getDate() + offset, hour, minute, 0, 0);
    if (next.getTime() > now && next.getHours() === hour && next.getMinutes() === minute) {
      return next.getTime();
    }
  }
  throw new RangeError('提醒时间不可用');
}

export function onceReminderTime(day: string, hour: number, minute: number, now: number = Date.now()): number | undefined {
  if (!/^[1-9]\d{3}-\d{2}-\d{2}$/.test(day) || !Number.isInteger(hour) || hour < 0 ||
    hour > 23 || !Number.isInteger(minute) || minute < 0 || minute > 59) {
    return undefined;
  }
  const year = Number(day.slice(0, 4));
  const month = Number(day.slice(5, 7)) - 1;
  const number = Number(day.slice(8, 10));
  const at = new Date(year, month, number, hour, minute, 0, 0);
  if (at.getFullYear() !== year || at.getMonth() !== month || at.getDate() !== number ||
    at.getHours() !== hour || at.getMinutes() !== minute || at.getTime() <= now) {
    return undefined;
  }
  return at.getTime();
}
