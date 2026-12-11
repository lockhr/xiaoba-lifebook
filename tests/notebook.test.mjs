import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const source = readFileSync(new URL('../entry/src/main/ets/model/Notebook.ets', import.meta.url), 'utf8');
const { monthCells, shiftMonth, validDay, encodeBackup, decodeBackup, searchNotes, placeGroups, pinAt, hasNoteContent,
  tidyChecklist, groupHomeNotes } =
  await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));

const note = {
  id: 'example-1', day: '2024-02-29', title: '', body: '在图书馆记一下',
  createdAt: 1709210000000, updatedAt: 1709210001000, deletedAt: 0
};

test('home groups active records by local calendar days across months without overlap', () => {
  const entry = (id, day, deletedAt = 0) => ({ ...note, id, day, deletedAt });
  const sections = groupHomeNotes([
    entry('future', '2024-03-03'), entry('today', '2024-03-02'), entry('trashed', '2024-03-02', 1),
    entry('yesterday', '2024-03-01'), entry('leap-day', '2024-02-29'),
    entry('earlier', '2024-02-28'), entry('week-boundary', '2024-02-24'), entry('older', '2024-02-23')
  ], new Date(2024, 2, 2, 1));
  assert.deepEqual(sections.today.map(entry => entry.id), ['today']);
  assert.deepEqual(sections.recent.map(entry => entry.id), ['yesterday', 'leap-day']);
  assert.deepEqual(sections.earlier.map(entry => entry.id), ['earlier', 'week-boundary']);
});

test('calendar uses a Monday-first, 42-cell month with stable local dates', () => {
  assert.equal(validDay('2024-02-29'), true);
  assert.equal(validDay('2025-02-29'), false);
  assert.equal(validDay('2024-02-31'), false);
  assert.equal(validDay('2024-2-09'), false);
  const cells = monthCells('2024-02');
  assert.equal(cells.length, 42);
  assert.deepEqual(cells.slice(0, 4), ['2024-01-29', '2024-01-30', '2024-01-31', '2024-02-01']);
  assert.equal(cells[31], '2024-02-29');
  assert.equal(shiftMonth('2024-12', 1), '2025-01');
  assert.equal(shiftMonth('2025-01', -1), '2024-12');
});

test('backup round-trips active records, trash and unfinished drafts', () => {
  const notes = [note, { ...note, id: 'old', deletedAt: note.updatedAt }];
  const draft = { id: note.id, day: note.day, title: '草稿', body: '还没保存' };
  assert.deepEqual(decodeBackup(encodeBackup(notes, draft, note.updatedAt)),
    { format: 'xiaoba-notebook', version: 3, exportedAt: note.updatedAt, notes, draft, photos: [] });
});

test('version 4 carries the local cover profile with the notes and validates the profile', () => {
  const profile = { name: '小白', quote: '认真吃饭。\n慢慢写。' };
  const backup = decodeBackup(encodeBackup([note], null, note.updatedAt, [], profile));
  assert.equal(backup.version, 4);
  assert.deepEqual(backup.profile, profile);
  assert.deepEqual(backup.notes, [note]);
  assert.equal(decodeBackup(encodeBackup([note], null, note.updatedAt)).profile, undefined);
  assert.throws(() => decodeBackup(JSON.stringify({ ...backup, profile: { ...profile, name: 'x'.repeat(25) } })));
  assert.throws(() => decodeBackup(JSON.stringify({ ...backup, profile: { ...profile, quote: 'a\x00b' } })));
});

test('a selected built-in cover wallpaper travels with the profile and rejects unknown assets', () => {
  const profile = { name: '小张', quote: '', wallpaper: 'beach' };
  const backup = decodeBackup(encodeBackup([note], null, note.updatedAt, [], profile));
  assert.deepEqual(backup.profile, profile);
  assert.throws(() => decodeBackup(JSON.stringify({ ...backup, profile: { ...profile, wallpaper: 'outside.jpg' } })));
});

test('version 5 carries notebooks and only accepts notes filed in a known notebook', () => {
  const books = [{ id: 'book-1', name: '旅行', createdAt: note.createdAt }];
  const filed = { ...note, notebookId: 'book-1' };
  const loose = { ...note, id: 'loose' };
  const backup = decodeBackup(encodeBackup([filed, loose], null, note.updatedAt, [], undefined, books));
  assert.equal(backup.version, 5);
  assert.deepEqual(backup.notebooks, books);
  assert.deepEqual(backup.notes, [filed, loose]);
  assert.equal(encodeBackup([note], null, note.updatedAt).includes('notebooks'), false);
  const known = JSON.parse(encodeBackup([filed], null, note.updatedAt, [], undefined, books));
  for (const invalid of [
    { ...known, notebooks: [{ ...books[0], name: '' }] },
    { ...known, notebooks: [{ ...books[0], name: ' x ' }] },
    { ...known, notebooks: [books[0], books[0]] },
    { ...known, notebooks: [{ ...books[0], createdAt: 0 }] },
    { ...known, notes: [{ ...filed, notebookId: 'missing' }] }
  ]) {
    assert.throws(() => decodeBackup(JSON.stringify(invalid)), JSON.stringify(invalid.notebooks));
  }
  const stripped = decodeBackup(JSON.stringify({ ...known, notes: [{ ...filed, extra: 'ignored' }] }));
  assert.deepEqual(stripped.notes, [filed]);
  assert.throws(() => decodeBackup(JSON.stringify({ ...known, version: 3 })));
});

test('invalid versions, duplicates, broken dates and invalid draft references are rejected', () => {
  const valid = JSON.parse(encodeBackup([note], null, note.updatedAt));
  for (const invalid of [
    { ...valid, version: 4 },
    { ...valid, notes: [note, note] },
    { ...valid, notes: [{ ...note, day: '2024-04-31' }] },
    { ...valid, notes: [{ ...note, id: 'bad id' }] },
    { ...valid, draft: { id: 'lost', day: note.day, title: '', body: '' } },
    { ...valid, notes: [{ ...note, title: '', body: '   ' }] },
  ]) {
    assert.throws(() => decodeBackup(JSON.stringify(invalid)));
  }
  assert.throws(() => decodeBackup('{'));
});

test('restores only defined backup fields and rejects NUL in text before storage', () => {
  const place = { name: '图书馆', lat: 39.9, lon: 116.4 };
  const item = { id: 'task-1', text: '借书', done: true };
  const expected = { ...note, place, items: [item] };
  const draft = { id: note.id, day: note.day, title: '草稿', body: '', place, items: [item] };
  const known = JSON.parse(encodeBackup([expected], draft, note.updatedAt));
  const untrusted = { ...known, extra: 'ignored',
    notes: [{ ...expected, extra: 'ignored', place: { ...place, extra: { nested: true } },
      items: [{ ...item, extra: ['ignored'] }] }],
    draft: { ...draft, place: { ...place, extra: 'ignored' }, items: [{ ...item, extra: 'ignored' }] }
  };
  assert.deepEqual(decodeBackup(JSON.stringify(untrusted)), known);
  assert.throws(() => decodeBackup(encodeBackup([{ ...note, title: '\x00不可见前缀', body: '' }],
    null, note.updatedAt)));
  assert.throws(() => decodeBackup(encodeBackup([note], { ...draft, body: '正文\x00后半段' }, note.updatedAt)));
});

test('version 1 files remain readable and version 2 validates coordinates and labels', () => {
  const old = JSON.parse(encodeBackup([note], null, note.updatedAt));
  assert.deepEqual(decodeBackup(JSON.stringify({ ...old, version: 1 })).notes, [note]);
  assert.deepEqual(decodeBackup(JSON.stringify({ ...old, version: 2 })).notes, [note]);
  const place = pinAt(0.75, 0.25);
  assert.deepEqual(place, { name: '', lat: 45, lon: 90 });
  const located = { ...note, place: { ...place, name: '图书馆' } };
  assert.deepEqual(decodeBackup(encodeBackup([located], null, note.updatedAt)).notes, [located]);
  assert.throws(() => decodeBackup(encodeBackup([{ ...located, place: { ...place, lat: 91 } }], null, note.updatedAt)));
  assert.deepEqual(searchNotes([{ ...located, body: '9 点到' }], '图书馆').map(entry => entry.id), [note.id]);
  const nearby = { ...located, id: 'second', place: { ...place, lon: 91 } };
  const trashed = { ...located, id: 'removed', deletedAt: note.updatedAt };
  const groups = placeGroups([located, nearby, trashed, note]);
  assert.equal(groups.length, 1);
  assert.deepEqual(groups[0].notes.map(entry => entry.id), [note.id, nearby.id]);
  assert.equal(placeGroups([located, nearby, trashed], true).length, 2);
});

test('photos and checklist progress round-trip for notes, trash and current draft', () => {
  const jpeg = readFileSync(new URL('../entry/src/main/resources/base/media/wall_cat.jpg', import.meta.url)).toString('base64');
  const photos = [{ id: 'pic-1', jpeg }];
  const items = [{ id: 'step-1', text: '带钥匙', done: true }, { id: 'step-2', text: '买饮料', done: false }];
  const active = { ...note, photoIds: ['pic-1'], items };
  const trash = { ...note, id: 'trashed', deletedAt: note.updatedAt, photoIds: ['pic-1'] };
  const draft = { id: note.id, day: note.day, title: '', body: '', photoIds: ['pic-1'],
    items: [{ ...items[0], text: '' }] };
  const backup = decodeBackup(encodeBackup([active, trash], draft, note.updatedAt, photos));
  assert.deepEqual(backup.notes, [active, trash]);
  assert.deepEqual(backup.draft, draft);
  assert.deepEqual(backup.photos, photos);
  assert.deepEqual(searchNotes([active], '钥匙'), [active]);
});

test('photo-only and checklist-only notes count as content, blank rows do not', () => {
  const empty = { id: '', day: note.day, title: '', body: '' };
  assert.equal(hasNoteContent(empty), false);
  assert.equal(hasNoteContent({ ...empty, photoIds: ['a'] }), true);
  const items = [{ id: 'a', text: '    ', done: false }, { id: 'b', text: ' 招呼 ', done: true }];
  assert.equal(hasNoteContent({ ...empty, items }), true);
  assert.equal(hasNoteContent({ ...empty, items: items.slice(0, 1) }), false);
  assert.deepEqual(tidyChecklist(items), [{ id: 'b', text: '招呼', done: true }]);
});

test('backup rejects bad attachments and checklist entries before storage can change', () => {
  const jpeg = readFileSync(new URL('../entry/src/main/resources/base/media/wall_cat.jpg', import.meta.url)).toString('base64');
  const photo = { id: 'one', jpeg };
  const withPhoto = { ...note, photoIds: ['one'] };
  const candidates = [
    encodeBackup([withPhoto], null, note.updatedAt, []),
    encodeBackup([withPhoto], null, note.updatedAt, [photo, photo]),
    encodeBackup([note], null, note.updatedAt, [photo]),
    encodeBackup([withPhoto], null, note.updatedAt, [{ ...photo, jpeg: '<svg />' }]),
    encodeBackup([{ ...withPhoto, photoIds: ['one', 'one'] }], null, note.updatedAt, [photo]),
    encodeBackup([{ ...note, items: [{ id: 'one', text: '确认', done: 'yes' }] }], null, note.updatedAt),
    encodeBackup([{ ...note, items: [{ id: 'one', text: ' ', done: false }] }], null, note.updatedAt),
  ];
  for (const text of candidates) assert.throws(() => decodeBackup(text));
});

test('search trims input, handles Chinese and excludes trash', () => {
  assert.deepEqual(searchNotes([note, { ...note, id: 'trash', deletedAt: note.updatedAt }], '  图书馆 '), [note]);
  assert.deepEqual(searchNotes([{ ...note, title: 'ARKUI' }], 'arkui').map(entry => entry.id), [note.id]);
  assert.deepEqual(searchNotes([note], '不存在'), []);
});
