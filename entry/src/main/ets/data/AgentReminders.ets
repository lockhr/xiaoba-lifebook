import { common } from '@kit.AbilityKit';
import { reminderAgentManager } from '@kit.BackgroundTasksKit';
import { notificationManager } from '@kit.NotificationKit';
import { reminderIdentifier, reminderOwner, ScheduledReminder } from '../model/Reminders';

/**
 * `getValidReminders()` returns objects that also carry `reminderId`, but the
 * public typings omit it, and `cancelReminder()` needs it.
 */
interface PublishedReminder extends reminderAgentManager.ReminderRequest {
  reminderId: number;
}

/** The agent reports publish failures as error codes. */
interface ReminderErrorCode {
  code: number;
}

/** ArkTS only allows throwing Error instances, so keep the code on one. */
class ReminderPublishError extends Error {
  code: number;

  constructor(code: number) {
    super('提醒发布失败');
    this.code = code;
  }
}

/**
 * Reminders published through the system reminder agent: the OS fires the
 * notification itself, so it still arrives when the app is closed and it does
 * not need the Calendar app. The user must allow notifications once; we ask
 * the system for that consent before the first publish.
 *
 * The note id travels in `groupId`, which is never shown to the user, so the
 * notification keeps a friendly title.
 */

const ABILITY_NAME = 'EntryAbility';

export class AgentReminders {
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  /** The reminder permission is system-granted; notification consent is asked before publishing. */
  hasPermission(): boolean {
    return true;
  }

  async requestPermission(): Promise<boolean> {
    return true;
  }

  async requestPermissionInSettings(): Promise<boolean> {
    return true;
  }

  async list(): Promise<ScheduledReminder[]> {
    const published = await reminderAgentManager.getValidReminders();
    const results: ScheduledReminder[] = [];
    for (const reminder of published) {
      const owner = reminderOwner(reminder.groupId ?? '');
      if (owner === undefined) {
        continue;
      }
      const at = this.nextAt(reminder);
      if (at > 0) {
        results.push({ owner: owner, at: at, atStart: true });
      }
    }
    return results.sort((left: ScheduledReminder, right: ScheduledReminder) => left.at - right.at);
  }

  private nextAt(reminder: reminderAgentManager.ReminderRequest): number {
    if (reminder.reminderType === reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR) {
      const calendar = reminder as reminderAgentManager.ReminderRequestCalendar;
      const when = calendar.dateTime;
      if (!when || !Number.isFinite(when.year) || !Number.isFinite(when.month)) {
        return 0;
      }
      return new Date(when.year, when.month - 1, when.day, when.hour, when.minute, 0, 0).getTime();
    }
    const alarm = reminder as reminderAgentManager.ReminderRequestAlarm;
    if (!Number.isFinite(alarm.hour) || !Number.isFinite(alarm.minute)) {
      return 0;
    }
    const now = new Date();
    const next = new Date(now.getFullYear(), now.getMonth(), now.getDate(), alarm.hour, alarm.minute, 0, 0);
    if (next.getTime() <= now.getTime()) {
      next.setDate(next.getDate() + 1);
    }
    return next.getTime();
  }

  /**
   * Without notification consent the agent reports 1700002 ("quota exceeded")
   * with a limit of zero, so reminders can never be published. Ask once up front.
   */
  private async ensureNotificationEnabled(): Promise<void> {
    let enabled = await notificationManager.isNotificationEnabled();
    if (enabled) {
      return;
    }
    try {
      await notificationManager.requestEnableNotification(this.context);
    } catch {
      throw new ReminderPublishError(1700001);
    }
    enabled = await notificationManager.isNotificationEnabled();
    if (!enabled) {
      throw new ReminderPublishError(1700001);
    }
  }

  private async publish(request: reminderAgentManager.ReminderRequest): Promise<void> {
    try {
      await reminderAgentManager.publishReminder(request);
    } catch (err) {
      const info = err as ReminderErrorCode;
      throw new ReminderPublishError(info.code);
    }
  }

  private notificationId(owner: string): number {
    let hash = 7;
    for (let index = 0; index < owner.length; index++) {
      hash = (hash * 31 + owner.charCodeAt(index)) % 90000;
    }
    return 1000 + hash;
  }

  async schedule(owner: string, at: number): Promise<void> {
    if (at <= Date.now()) {
      throw new Error('提醒时间已过去');
    }
    await this.ensureNotificationEnabled();
    await this.cancel(owner);
    const when = new Date(at);
    const key = reminderIdentifier(owner);
    if (!owner) {
      const daily: reminderAgentManager.ReminderRequestAlarm = {
        reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_ALARM,
        hour: when.getHours(),
        minute: when.getMinutes(),
        daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
        groupId: key,
        title: '小八的生活本',
        content: '今天还没记呢，写一句吧。',
        notificationId: this.notificationId(key),
        wantAgent: { pkgName: this.context.abilityInfo.bundleName, abilityName: ABILITY_NAME },
        ringDuration: 3,
        snoozeTimes: 0
      };
      await this.publish(daily);
      return;
    }
    const once: reminderAgentManager.ReminderRequestCalendar = {
      reminderType: reminderAgentManager.ReminderType.REMINDER_TYPE_CALENDAR,
      dateTime: {
        year: when.getFullYear(),
        month: when.getMonth() + 1,
        day: when.getDate(),
        hour: when.getHours(),
        minute: when.getMinutes(),
        second: 0
      },
      groupId: key,
      title: '小八的生活本',
      content: '你设的这条提醒到点了。',
      notificationId: this.notificationId(key),
      wantAgent: { pkgName: this.context.abilityInfo.bundleName, abilityName: ABILITY_NAME },
      ringDuration: 3,
      snoozeTimes: 0
    };
    await this.publish(once);
  }

  async cancel(owner: string): Promise<void> {
    const key = reminderIdentifier(owner);
    const published = await reminderAgentManager.getValidReminders();
    for (const reminder of published) {
      if (reminder.groupId === key) {
        await reminderAgentManager.cancelReminder((reminder as PublishedReminder).reminderId);
      }
    }
  }

  /** Sends a plain notification from this app, used to check the notification channel. */
  async publishTestNotification(): Promise<void> {
    const request: notificationManager.NotificationRequest = {
      id: 9527,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: '小八的生活本',
          text: '通知已经打开，到点会提醒你。',
          additionalText: ''
        }
      }
    };
    await notificationManager.publish(request);
  }
}
