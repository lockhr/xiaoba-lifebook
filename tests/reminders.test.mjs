import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const source = readFileSync(new URL('../entry/src/main/ets/model/Reminders.ets', import.meta.url), 'utf8');
const { nextDailyReminder, reminderIdentifier, reminderOwner, onceReminderTime, clockText } =
  await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));

test('daily reminder uses the next occurrence in local wall-clock time', () => {
  const now = new Date(2026, 0, 31, 8, 30, 15).getTime();
  assert.equal(nextDailyReminder(8, 31, now), new Date(2026, 0, 31, 8, 31).getTime());
  assert.equal(nextDailyReminder(8, 30, now), new Date(2026, 1, 1, 8, 30).getTime());
  assert.equal(clockText(new Date(nextDailyReminder(4, 5, now))), '04:05');
});

test('daily reminder keeps the selected wall-clock time across a skipped DST hour', () => {
  const zone = process.env.TZ;
  process.env.TZ = 'America/New_York';
  try {
    const now = new Date(2026, 2, 7, 4).getTime();
    assert.equal(nextDailyReminder(2, 30, now), new Date(2026, 2, 9, 2, 30).getTime());
  } finally {
    if (zone === undefined) delete process.env.TZ;
    else process.env.TZ = zone;
  }
});

test('one-time reminders reject past times, invalid dates and invalid clock values', () => {
  const now = new Date(2026, 5, 5, 9, 10, 23).getTime();
  assert.equal(onceReminderTime('2026-06-05', 9, 10, now), undefined);
  assert.equal(onceReminderTime('2026-06-05', 9, 11, now), new Date(2026, 5, 5, 9, 11).getTime());
  assert.equal(onceReminderTime('2026-06-31', 11, 5, now), undefined);
  assert.equal(onceReminderTime('2026-12-06', 24, 0, now), undefined);
});

test('blank owner and saved note owners use disjoint, validated calendar identifiers', () => {
  assert.notEqual(reminderIdentifier(''), reminderIdentifier('daily'));
  assert.equal(reminderOwner(reminderIdentifier('')), '');
  assert.equal(reminderOwner(reminderIdentifier('a-b_1')), 'a-b_1');
  assert.equal(reminderOwner('xiaoba-note:bad id'), undefined);
  assert.equal(reminderOwner('unrelated'), undefined);
});
