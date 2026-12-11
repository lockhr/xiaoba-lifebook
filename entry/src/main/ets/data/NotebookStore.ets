import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BACKUP_BYTE_LIMIT, Backup, ChecklistItem, CoverProfile, CUSTOM_WALLPAPER, DEFAULT_PROFILE, dayKey, Draft,
  Note, Notebook, PhotoAsset, Place, tidyChecklist, validNotebookName } from '../model/Notebook';

const COVER_LINK = 'cover-wallpaper';

export class NotebookStore {
  private readonly db: relationalStore.RdbStore;

  private constructor(db: relationalStore.RdbStore) {
    this.db = db;
  }

  static async open(context: common.UIAbilityContext): Promise<NotebookStore> {
    const config: relationalStore.StoreConfig = {
      name: 'lifebook.db', securityLevel: relationalStore.SecurityLevel.S3, encrypt: true
    };
    const db = await relationalStore.getRdbStore(context, config);
    await db.executeSql('CREATE TABLE IF NOT EXISTS notes (' +
      'id TEXT PRIMARY KEY NOT NULL, day TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL,' +
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER NOT NULL)');
    await db.executeSql('CREATE TABLE IF NOT EXISTS editor_draft (' +
      'slot INTEGER PRIMARY KEY CHECK (slot = 1), note_id TEXT NOT NULL,' +
      'day TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL)');
    await db.executeSql('CREATE TABLE IF NOT EXISTS reminder_owners (note_id TEXT PRIMARY KEY NOT NULL)');
    await db.executeSql('CREATE TABLE IF NOT EXISTS cover_profile (' +
      'slot INTEGER PRIMARY KEY CHECK (slot = 1), name TEXT NOT NULL, quote TEXT NOT NULL)');
    const store = new NotebookStore(db);
    if (db.version < 2) {
      store.transact(() => {
        db.executeSync("ALTER TABLE notes ADD COLUMN place TEXT NOT NULL DEFAULT ''");
        db.executeSync("ALTER TABLE editor_draft ADD COLUMN place TEXT NOT NULL DEFAULT ''");
        db.version = 2;
      });
    }
    if (db.version < 3) {
      store.transact(() => {
        db.executeSync("ALTER TABLE notes ADD COLUMN checklist TEXT NOT NULL DEFAULT ''");
        db.executeSync("ALTER TABLE editor_draft ADD COLUMN checklist TEXT NOT NULL DEFAULT ''");
        db.executeSync('CREATE TABLE photo_assets (id TEXT PRIMARY KEY NOT NULL, jpeg TEXT NOT NULL)');
        db.executeSync('CREATE TABLE photo_links (owner TEXT NOT NULL, position INTEGER NOT NULL, ' +
          'photo_id TEXT NOT NULL, PRIMARY KEY (owner, position))');
        db.executeSync('CREATE INDEX photo_links_asset ON photo_links (photo_id)');
        db.version = 3;
      });
    }
    if (db.version < 4) {
      store.transact(() => {
        db.executeSync("ALTER TABLE cover_profile ADD COLUMN wallpaper TEXT NOT NULL DEFAULT ''");
        db.version = 4;
      });
    }
    if (db.version < 5) {
      store.transact(() => {
        db.executeSync('CREATE TABLE IF NOT EXISTS notebooks (' +
          'id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, created_at INTEGER NOT NULL)');
        db.executeSync("ALTER TABLE notes ADD COLUMN notebook_id TEXT NOT NULL DEFAULT ''");
        db.executeSync("ALTER TABLE editor_draft ADD COLUMN notebook_id TEXT NOT NULL DEFAULT ''");
        db.version = 5;
      });
    }
    return store;
  }

  readProfile(): CoverProfile {
    return this.readSavedProfile() ?? DEFAULT_PROFILE;
  }

  readSavedProfile(): CoverProfile | undefined {
    const cursor = this.db.querySqlSync('SELECT name, quote, wallpaper FROM cover_profile WHERE slot = 1');
    try {
      if (!cursor.goToNextRow()) {
        return undefined;
      }
      return { name: cursor.getString(0), quote: cursor.getString(1), wallpaper: cursor.getString(2) || undefined };
    } finally {
      cursor.close();
    }
  }

  writeProfile(profile: CoverProfile): void {
    this.db.executeSync('INSERT OR REPLACE INTO cover_profile (slot, name, quote, wallpaper) VALUES (1, ?, ?, ?)',
      [profile.name, profile.quote, profile.wallpaper ?? '']);
  }

  list(): Note[] {
    const links = this.readPhotoLinks();
    const cursor = this.db.querySqlSync('SELECT id, day, title, body, created_at, updated_at, deleted_at, place, checklist, ' +
      'notebook_id FROM notes ORDER BY day DESC, created_at DESC, id DESC');
    const notes: Note[] = [];
    try {
      while (cursor.goToNextRow()) {
        const id = cursor.getString(0);
        const note: Note = {
          id: id, day: cursor.getString(1), title: cursor.getString(2), body: cursor.getString(3),
          createdAt: cursor.getLong(4), updatedAt: cursor.getLong(5), deletedAt: cursor.getLong(6),
          place: this.readPlace(cursor.getString(7)), items: this.readChecklist(cursor.getString(8)),
          photoIds: links.get(id)
        };
        const notebookId = cursor.getString(9);
        if (notebookId) {
          note.notebookId = notebookId;
        }
        notes.push(note);
      }
    } finally {
      cursor.close();
    }
    return notes;
  }

  listNotebooks(): Notebook[] {
    const cursor = this.db.querySqlSync('SELECT id, name, created_at FROM notebooks ORDER BY created_at ASC, id ASC');
    const books: Notebook[] = [];
    try {
      while (cursor.goToNextRow()) {
        books.push({ id: cursor.getString(0), name: cursor.getString(1), createdAt: cursor.getLong(2) });
      }
    } finally {
      cursor.close();
    }
    return books;
  }

  createNotebook(name: string): Notebook {
    if (!validNotebookName(name)) {
      throw new Error('本子名称不正确');
    }
    const book: Notebook = { id: util.generateRandomUUID(), name: name, createdAt: Date.now() };
    this.db.executeSync('INSERT INTO notebooks (id, name, created_at) VALUES (?, ?, ?)',
      [book.id, book.name, book.createdAt]);
    return book;
  }

  renameNotebook(id: string, name: string): void {
    if (!validNotebookName(name)) {
      throw new Error('本子名称不正确');
    }
    this.db.executeSync('UPDATE notebooks SET name = ? WHERE id = ?', [name, id]);
  }

  /** Deleting a folder keeps its notes; they simply stop being filed. */
  deleteNotebook(id: string): void {
    this.transact(() => {
      this.db.executeSync("UPDATE notes SET notebook_id = '' WHERE notebook_id = ?", [id]);
      this.db.executeSync("UPDATE editor_draft SET notebook_id = '' WHERE notebook_id = ?", [id]);
      this.db.executeSync('DELETE FROM notebooks WHERE id = ?', [id]);
    });
  }

  assignNotebook(noteId: string, notebookId: string): void {
    this.db.executeSync('UPDATE notes SET notebook_id = ? WHERE id = ?', [notebookId, noteId]);
  }

  private knownNotebook(id: string | undefined): string {
    if (!id) {
      return '';
    }
    const cursor = this.db.querySqlSync('SELECT 1 FROM notebooks WHERE id = ?', [id]);
    try {
      return cursor.goToFirstRow() ? id : '';
    } finally {
      cursor.close();
    }
  }

  readDraft(): Draft | null {
    const cursor = this.db.querySqlSync('SELECT note_id, day, title, body, place, checklist, notebook_id ' +
      'FROM editor_draft WHERE slot = 1');
    let draft: Draft;
    try {
      if (!cursor.goToNextRow()) {
        return null;
      }
      draft = { id: cursor.getString(0), day: cursor.getString(1), title: cursor.getString(2),
        body: cursor.getString(3), place: this.readPlace(cursor.getString(4)),
        items: this.readChecklist(cursor.getString(5)) };
      const notebookId = cursor.getString(6);
      if (notebookId) {
        draft.notebookId = notebookId;
      }
    } finally {
      cursor.close();
    }
    draft.photoIds = this.readPhotoLinks('').get('');
    return draft;
  }

  private readPlace(text: string): Place | undefined {
    return text ? JSON.parse(text) as Place : undefined;
  }

  private readChecklist(text: string): ChecklistItem[] | undefined {
    return text ? JSON.parse(text) as ChecklistItem[] : undefined;
  }

  private readPhotoLinks(owner?: string): Map<string, string[]> {
    const cursor = owner === undefined ?
      this.db.querySqlSync('SELECT owner, photo_id FROM photo_links ORDER BY owner, position') :
      this.db.querySqlSync('SELECT owner, photo_id FROM photo_links WHERE owner = ? ORDER BY position', [owner]);
    const links = new Map<string, string[]>();
    try {
      while (cursor.goToNextRow()) {
        const key = cursor.getString(0);
        const id = cursor.getString(1);
        const items = links.get(key);
        if (items) {
          items.push(id);
        } else {
          links.set(key, [id]);
        }
      }
    } finally {
      cursor.close();
    }
    return links;
  }

  readPhoto(id: string): PhotoAsset {
    const cursor = this.db.querySqlSync('SELECT jpeg FROM photo_assets WHERE id = ?', [id]);
    try {
      if (!cursor.goToNextRow()) {
        throw new Error('找不到照片副本');
      }
      return { id: id, jpeg: cursor.getString(0) };
    } finally {
      cursor.close();
    }
  }

  saveCoverWallpaper(asset: PhotoAsset): void {
    this.db.executeSync('INSERT OR REPLACE INTO photo_assets (id, jpeg) VALUES (?, ?)', [asset.id, asset.jpeg]);
    this.db.executeSync('DELETE FROM photo_links WHERE owner = ?', [COVER_LINK]);
    this.db.executeSync('INSERT INTO photo_links (owner, position, photo_id) VALUES (?, 0, ?)',
      [COVER_LINK, asset.id]);
  }

  hasCoverWallpaper(): boolean {
    const cursor = this.db.querySqlSync('SELECT 1 FROM photo_assets WHERE id = ?', [CUSTOM_WALLPAPER]);
    try {
      return cursor.goToNextRow();
    } finally {
      cursor.close();
    }
  }

  backupPhotos(): PhotoAsset[] {
    const bytes = this.db.querySqlSync('SELECT COALESCE(SUM(length(jpeg)), 0) FROM photo_assets');
    try {
      if (bytes.goToFirstRow() && bytes.getLong(0) > BACKUP_BYTE_LIMIT) {
        throw new Error('备份文件超过 64 MB');
      }
    } finally {
      bytes.close();
    }
    const photos: PhotoAsset[] = [];
    const cursor = this.db.querySqlSync('SELECT id, jpeg FROM photo_assets ORDER BY id');
    try {
      while (cursor.goToNextRow()) {
        photos.push({ id: cursor.getString(0), jpeg: cursor.getString(1) });
      }
    } finally {
      cursor.close();
    }
    return photos;
  }

  private writePhotoLinks(owner: string, ids: string[]): void {
    this.db.executeSync('DELETE FROM photo_links WHERE owner = ?', [owner]);
    ids.forEach((id: string, position: number) =>
      this.db.executeSync('INSERT INTO photo_links (owner, position, photo_id) VALUES (?, ?, ?)', [owner, position, id]));
  }

  private writePhotoAssets(photos: PhotoAsset[]): void {
    for (const photo of photos) {
      this.db.executeSync('INSERT INTO photo_assets (id, jpeg) VALUES (?, ?)', [photo.id, photo.jpeg]);
    }
  }

  private collectUnlinkedPhotos(): void {
    this.db.executeSync('DELETE FROM photo_assets WHERE NOT EXISTS ' +
      '(SELECT 1 FROM photo_links WHERE photo_id = photo_assets.id)');
  }

  reminderOwners(): string[] {
    const cursor = this.db.querySqlSync('SELECT note_id FROM reminder_owners');
    const ids: string[] = [];
    try {
      while (cursor.goToNextRow()) {
        ids.push(cursor.getString(0));
      }
    } finally {
      cursor.close();
    }
    return ids;
  }

  trackReminder(noteId: string): void {
    this.db.executeSync('INSERT OR IGNORE INTO reminder_owners (note_id) VALUES (?)', [noteId]);
  }

  forgetReminder(noteId: string): void {
    this.db.executeSync('DELETE FROM reminder_owners WHERE note_id = ?', [noteId]);
  }

  writeDraft(draft: Draft | null, photos: PhotoAsset[] = []): void {
    const previous = this.readPhotoLinks('').get('') ?? [];
    const next = draft?.photoIds ?? [];
    if (photos.length === 0 && previous.length === next.length &&
      previous.every((id: string, index: number) => id === next[index])) {
      this.writeDraftRow(draft);
      return;
    }
    this.transact(() => {
      this.writePhotoAssets(photos);
      this.writeDraftRow(draft);
      this.writePhotoLinks('', next);
      this.collectUnlinkedPhotos();
    });
  }

  private writeDraftRow(draft: Draft | null): void {
    if (draft === null) {
      this.db.executeSync('DELETE FROM editor_draft WHERE slot = 1');
    } else {
      this.db.executeSync('INSERT OR REPLACE INTO editor_draft (slot, note_id, day, title, body, place, checklist, ' +
        'notebook_id) VALUES (1, ?, ?, ?, ?, ?, ?, ?)', [draft.id, draft.day, draft.title, draft.body,
          draft.place ? JSON.stringify(draft.place) : '', draft.items?.length ? JSON.stringify(draft.items) : '',
          draft.notebookId ?? '']);
    }
  }

  private writeNote(note: Note): void {
    this.db.executeSync('INSERT OR REPLACE INTO notes ' +
      '(id, day, title, body, created_at, updated_at, deleted_at, place, checklist, notebook_id) ' +
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [note.id, note.day, note.title, note.body, note.createdAt, note.updatedAt, note.deletedAt,
        note.place ? JSON.stringify(note.place) : '', note.items?.length ? JSON.stringify(note.items) : '',
        note.notebookId ?? '']);
    this.writePhotoLinks(note.id, note.photoIds ?? []);
  }

  private transact(action: () => void): void {
    this.db.beginTransaction();
    try {
      action();
      this.db.commit();
    } catch {
      try {
        this.db.rollBack();
      } catch {
        // Preserve the original error for the caller.
      }
      throw new Error('数据库事务未完成');
    }
  }

  save(draft: Draft, original: Note | undefined): Note {
    const now = Date.now();
    const note: Note = {
      id: original?.id ?? util.generateRandomUUID(), day: draft.day, title: draft.title.trim(), body: draft.body.trim(),
      createdAt: original?.createdAt ?? now, updatedAt: now, deletedAt: 0, place: draft.place,
      photoIds: draft.photoIds, items: tidyChecklist(draft.items)
    };
    const notebookId = this.knownNotebook(draft.notebookId ?? original?.notebookId);
    if (notebookId) {
      note.notebookId = notebookId;
    }
    this.transact(() => {
      this.writeNote(note);
      this.writeDraftRow(null);
      this.writePhotoLinks('', []);
      this.collectUnlinkedPhotos();
    });
    return note;
  }

  setDeleted(note: Note, deleted: boolean): void {
    this.transact(() => {
      this.db.executeSync('UPDATE notes SET deleted_at = ? WHERE id = ?', [deleted ? Date.now() : 0, note.id]);
      if (deleted && this.readDraft()?.id === note.id) {
        this.writeDraftRow(null);
        this.writePhotoLinks('', []);
        this.collectUnlinkedPhotos();
      }
    });
  }

  remove(note: Note): void {
    this.transact(() => {
      this.db.executeSync('DELETE FROM notes WHERE id = ? AND deleted_at > 0', [note.id]);
      this.db.executeSync('DELETE FROM photo_links WHERE owner = ? AND NOT EXISTS ' +
        '(SELECT 1 FROM notes WHERE id = ?)', [note.id, note.id]);
      this.collectUnlinkedPhotos();
    });
  }

  restore(backup: Backup): void {
    this.transact(() => {
      this.db.executeSync('DELETE FROM notes');
      this.db.executeSync('DELETE FROM photo_links');
      this.db.executeSync('DELETE FROM photo_assets');
      this.db.executeSync('DELETE FROM notebooks');
      for (const book of backup.notebooks ?? []) {
        this.db.executeSync('INSERT INTO notebooks (id, name, created_at) VALUES (?, ?, ?)',
          [book.id, book.name, book.createdAt]);
      }
      this.writePhotoAssets(backup.photos ?? []);
      for (const note of backup.notes) {
        const clean: Note = { id: note.id, day: note.day, title: note.title, body: note.body,
          createdAt: note.createdAt, updatedAt: note.updatedAt, deletedAt: note.deletedAt,
          place: note.place, photoIds: note.photoIds, items: note.items };
        const notebookId = this.knownNotebook(note.notebookId);
        if (notebookId) {
          clean.notebookId = notebookId;
        }
        this.writeNote(clean);
      }
      this.writeDraftRow(backup.draft);
      this.writePhotoLinks('', backup.draft?.photoIds ?? []);
      if (backup.profile) {
        this.writeProfile(backup.profile);
        if (backup.profile.wallpaper === CUSTOM_WALLPAPER) {
          this.db.executeSync('DELETE FROM photo_links WHERE owner = ?', [COVER_LINK]);
          this.db.executeSync('INSERT INTO photo_links (owner, position, photo_id) VALUES (?, 0, ?)',
            [COVER_LINK, CUSTOM_WALLPAPER]);
        }
      }
    });
  }
}
