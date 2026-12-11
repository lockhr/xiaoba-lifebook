import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { calendarManager } from '@kit.CalendarKit';
import { reminderIdentifier, reminderOwner, ScheduledReminder } from '../model/Reminders';

const ACCOUNT: calendarManager.CalendarAccount = {
  name: 'com.xiaoba.lifebook.reminders',
  type: calendarManager.CalendarType.LOCAL,
  displayName: '小八的生活本提醒'
};
const PERMISSIONS: Permissions[] = ['ohos.permission.READ_CALENDAR', 'ohos.permission.WRITE_CALENDAR'];
const TITLE_PREFIX = '小八的生活本';

export class CalendarReminders {
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  hasPermission(): boolean {
    const manager = abilityAccessCtrl.createAtManager();
    const token = this.context.applicationInfo.accessTokenId;
    return PERMISSIONS.every((permission: Permissions) =>
      manager.checkAccessTokenSync(token, permission) === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED);
  }

  async requestPermission(): Promise<boolean> {
    await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(this.context, PERMISSIONS);
    return this.hasPermission();
  }

  async requestPermissionInSettings(): Promise<boolean> {
    await abilityAccessCtrl.createAtManager().requestPermissionOnSetting(this.context, PERMISSIONS);
    return this.hasPermission();
  }

  private async calendar(create: boolean): Promise<calendarManager.Calendar | undefined> {
    const manager = calendarManager.getCalendarManager(this.context);
    const calendars = await manager.getAllCalendars();
    const owned = calendars.find((calendar: calendarManager.Calendar) => {
      const account = calendar.getAccount();
      return account.name === ACCOUNT.name && account.type === ACCOUNT.type;
    });
    if (owned || !create) {
      return owned;
    }
    const created = await manager.createCalendar(ACCOUNT);
    if (created.id <= 0) {
      throw new Error('无法创建本地提醒日历');
    }
    return created;
  }

  private async events(calendar: calendarManager.Calendar): Promise<calendarManager.Event[]> {
    const base = await calendar.getEvents();
    const ids: number[] = [];
    for (const event of base) {
      if (event.id !== undefined) {
        ids.push(event.id);
      }
    }
    if (ids.length === 0) {
      return [];
    }
    return calendar.getEvents(calendarManager.EventFilter.filterById(ids), ['id', 'identifier', 'startTime', 'reminderTime']);
  }

  async list(): Promise<ScheduledReminder[]> {
    const calendar = await this.calendar(false);
    if (!calendar) {
      return [];
    }
    const results: ScheduledReminder[] = [];
    for (const event of await this.events(calendar)) {
      const owner = reminderOwner(event.identifier ?? '');
      if (owner !== undefined) {
        results.push({ owner: owner, at: event.startTime, atStart: event.reminderTime?.includes(0) ?? false });
      }
    }
    return results.sort((left: ScheduledReminder, right: ScheduledReminder) => left.at - right.at);
  }

  async schedule(owner: string, at: number): Promise<void> {
    if (at <= Date.now()) {
      throw new Error('提醒时间已过去');
    }
    const calendar = await this.calendar(true);
    if (!calendar) {
      throw new Error('无法读取提醒日历');
    }
    const identifier = reminderIdentifier(owner);
    const old = (await this.events(calendar)).find((event: calendarManager.Event) => event.identifier === identifier);
    const event: calendarManager.Event = {
      identifier: identifier,
      title: TITLE_PREFIX + (owner ? ' · 笔记提醒' : ' · 每天记一下'),
      type: calendarManager.EventType.NORMAL,
      startTime: at,
      endTime: at + 5 * 60 * 1000,
      reminderTime: [0]
    };
    if (!owner) {
      event.recurrenceRule = { recurrenceFrequency: calendarManager.RecurrenceFrequency.DAILY, interval: 1 };
    }
    if (old?.id !== undefined) {
      event.id = old.id;
      await calendar.updateEvent(event);
    } else {
      const id = await calendar.addEvent(event);
      if (id <= 0) {
        throw new Error('系统未保存提醒');
      }
    }
  }

  async cancel(owner: string): Promise<void> {
    const calendar = await this.calendar(false);
    if (!calendar) {
      return;
    }
    const identifier = reminderIdentifier(owner);
    const ids: number[] = [];
    for (const event of await this.events(calendar)) {
      if (event.identifier === identifier && event.id !== undefined) {
        ids.push(event.id);
      }
    }
    if (ids.length > 0) {
      await calendar.deleteEvents(ids);
      if ((await this.events(calendar)).some((event: calendarManager.Event) => event.identifier === identifier)) {
        throw new Error('系统日历仍保留提醒');
      }
    }
  }
}
