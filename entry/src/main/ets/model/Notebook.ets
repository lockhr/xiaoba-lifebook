export const TITLE_LIMIT = 120;
export const BODY_LIMIT = 16000;
export const BACKUP_BYTE_LIMIT = 64 * 1024 * 1024;
export const PLACE_NAME_LIMIT = 60;
export const PHOTOS_PER_NOTE = 6;
export const PHOTO_BYTE_LIMIT = 256 * 1024;
export const PHOTO_EDGE_LIMIT = 1440;
export const CHECKLIST_LIMIT = 40;
export const CHECKLIST_TEXT_LIMIT = 200;
export const PROFILE_NAME_LIMIT = 24;
export const PROFILE_QUOTE_LIMIT = 180;
export const NOTEBOOK_NAME_LIMIT = 24;
const COVER_WALLPAPERS: string[] = ['lamp', 'cat', 'sunset', 'catday', 'leaves', 'beach'];
export const CUSTOM_WALLPAPER = 'custom';

export interface CoverProfile {
  name: string;
  quote: string;
  wallpaper?: string;
}

export const DEFAULT_PROFILE: CoverProfile = { name: '小八', quote: '把日子过成自己的样子，\n慢一点也没关系。' };

export interface PhotoAsset {
  id: string;
  jpeg: string;
}

export interface ChecklistItem {
  id: string;
  text: string;
  done: boolean;
}

export interface NoteContent {
  title: string;
  body: string;
  photoIds?: string[];
  items?: ChecklistItem[];
}

/** A folder of notes. Two levels only: a notebook holds notes, notebooks do not nest. */
export interface Notebook {
  id: string;
  name: string;
  createdAt: number;
}

export function validNotebookName(name: string): boolean {
  return typeof name === 'string' && name.length > 0 && name.length <= NOTEBOOK_NAME_LIMIT &&
    name.trim() === name && !/[\u0000\r\n]/.test(name);
}

export interface Place {
  name: string;
  lat: number;
  lon: number;
}

export interface Note extends Draft {
  createdAt: number;
  updatedAt: number;
  deletedAt: number;
}

export interface Draft extends NoteContent {
  id: string;
  day: string;
  place?: Place;
  /** Empty or missing means the note is not filed in a notebook. */
  notebookId?: string;
}

export interface PlaceGroup {
  key: string;
  lat: number;
  lon: number;
  notes: Note[];
}

export interface Backup {
  format: string;
  version: number;
  exportedAt: number;
  notes: Note[];
  draft: Draft | null;
  photos?: PhotoAsset[];
  profile?: CoverProfile;
  notebooks?: Notebook[];
}

export function hasNoteContent(content: NoteContent): boolean {
  return Boolean(content.title.trim() || content.body.trim() || content.photoIds?.length ||
    content.items?.some((item: ChecklistItem) => item.text.trim().length > 0));
}

export function tidyChecklist(items?: ChecklistItem[]): ChecklistItem[] {
  return (items ?? []).filter((item: ChecklistItem) => item.text.trim().length > 0)
    .map((item: ChecklistItem) => ({ id: item.id, text: item.text.trim(), done: item.done } as ChecklistItem));
}

export function dayKey(date: Date = new Date()): string {
  return date.getFullYear().toString().padStart(4, '0') + '-' +
    (date.getMonth() + 1).toString().padStart(2, '0') + '-' + date.getDate().toString().padStart(2, '0');
}

function dateAtNoon(value: string): Date {
  const date = new Date(2000, 0, 1, 12);
  date.setFullYear(Number(value.slice(0, 4)), Number(value.slice(5, 7)) - 1, Number(value.slice(8, 10)));
  return date;
}

export function validDay(value: string): boolean {
  return typeof value === 'string' && /^[1-9]\d{3}-\d{2}-\d{2}$/.test(value) && dayKey(dateAtNoon(value)) === value;
}

export function shiftMonth(value: string, amount: number): string {
  const date = dateAtNoon(value + '-01');
  date.setMonth(date.getMonth() + amount);
  return dayKey(date).slice(0, 7);
}

export function monthCells(month: string): string[] {
  const date = dateAtNoon(month + '-01');
  date.setDate(1 - (date.getDay() + 6) % 7);
  const cells: string[] = [];
  for (let index = 0; index < 42; index++) {
    cells.push(dayKey(date));
    date.setDate(date.getDate() + 1);
  }
  return cells;
}

export interface HomeSections {
  today: Note[];
  recent: Note[];
  earlier: Note[];
}

export function groupHomeNotes(notes: Note[], date: Date): HomeSections {
  const today = dayKey(date);
  const recent = dayKey(new Date(date.getFullYear(), date.getMonth(), date.getDate() - 2, 12));
  const earlier = dayKey(new Date(date.getFullYear(), date.getMonth(), date.getDate() - 7, 12));
  const groups: HomeSections = { today: [], recent: [], earlier: [] };
  for (const note of notes) {
    if (note.deletedAt || note.day > today || note.day < earlier) {
      continue;
    }
    if (note.day === today) {
      groups.today.push(note);
    } else if (note.day >= recent) {
      groups.recent.push(note);
    } else {
      groups.earlier.push(note);
    }
  }
  return groups;
}

export function searchNotes(notes: Note[], query: string): Note[] {
  const term = query.trim().toLowerCase();
  return notes.filter((note: Note) => note.deletedAt === 0 &&
    (note.title.toLowerCase().includes(term) || note.body.toLowerCase().includes(term) ||
      Boolean(note.place?.name.toLowerCase().includes(term)) ||
      Boolean(note.items?.some((item: ChecklistItem) => item.text.toLowerCase().includes(term)))));
}

export function pinAt(x: number, y: number): Place {
  return {
    name: '',
    lat: Math.round((90 - Math.min(1, Math.max(0, y)) * 180) * 10000) / 10000,
    lon: Math.round((Math.min(1, Math.max(0, x)) * 360 - 180) * 10000) / 10000
  };
}

export function placeLabel(place: Place): string {
  return place.name.trim() || (place.lat.toFixed(2) + '°, ' + place.lon.toFixed(2) + '°');
}

export function placeGroups(notes: Note[], street: boolean = false): PlaceGroup[] {
  const groups = new Map<string, PlaceGroup>();
  for (const note of notes) {
    if (!note.place || note.deletedAt > 0) {
      continue;
    }
    const place = note.place;
    const key = street ? place.lon.toFixed(4) + ':' + place.lat.toFixed(4) :
      Math.round(place.lon / 32).toString() + ':' + Math.round(place.lat / 29).toString();
    const group = groups.get(key);
    if (group) {
      const count = group.notes.length;
      group.lat = (group.lat * count + place.lat) / (count + 1);
      group.lon = (group.lon * count + place.lon) / (count + 1);
      group.notes.push(note);
    } else {
      groups.set(key, { key: key, lat: place.lat, lon: place.lon, notes: [note] });
    }
  }
  return Array.from(groups.values());
}

export function encodeBackup(notes: Note[], draft: Draft | null, now: number = Date.now(),
  photos: PhotoAsset[] = [], profile?: CoverProfile, notebooks: Notebook[] = []): string {
  const backup: Backup = {
    format: 'xiaoba-notebook', version: notebooks.length > 0 ? 5 : profile ? 4 : 3, exportedAt: now, notes: notes,
    draft: draft, photos: photos, profile: profile
  };
  if (notebooks.length > 0) {
    backup.notebooks = notebooks;
  }
  return JSON.stringify(backup);
}

function validProfile(profile: CoverProfile | undefined): boolean {
  return Boolean(profile && typeof profile.name === 'string' && profile.name.length > 0 &&
    profile.name.length <= PROFILE_NAME_LIMIT && profile.name.trim() === profile.name &&
    !/[\u0000\r\n]/.test(profile.name) && typeof profile.quote === 'string' &&
    profile.quote.length <= PROFILE_QUOTE_LIMIT && !profile.quote.includes('\u0000') &&
    (profile.wallpaper === undefined || profile.wallpaper === CUSTOM_WALLPAPER ||
      COVER_WALLPAPERS.includes(profile.wallpaper)));
}

function validTime(value: number): boolean {
  return Number.isSafeInteger(value) && value > 0 && value <= 8640000000000000;
}

function validText(title: string, body: string): boolean {
  return typeof title === 'string' && title.length <= TITLE_LIMIT && !title.includes('\u0000') &&
    typeof body === 'string' && body.length <= BODY_LIMIT && !body.includes('\u0000');
}

function validId(id: string): boolean {
  return typeof id === 'string' && /^[a-zA-Z0-9_-]{1,80}$/.test(id);
}

function validPlace(place: Place | undefined): boolean {
  return place === undefined || Boolean(place && typeof place.name === 'string' &&
    place.name.length <= PLACE_NAME_LIMIT && Number.isFinite(place.lat) && Math.abs(place.lat) <= 90 &&
    Number.isFinite(place.lon) && Math.abs(place.lon) <= 180);
}

function validChecklist(items: ChecklistItem[] | undefined, allowEmpty: boolean): boolean {
  if (items === undefined) {
    return true;
  }
  if (!Array.isArray(items) || items.length > CHECKLIST_LIMIT) {
    return false;
  }
  const ids = new Set<string>();
  for (const item of items) {
    if (!item || !validId(item.id) || ids.has(item.id) || typeof item.text !== 'string' ||
      item.text.length > CHECKLIST_TEXT_LIMIT || (!allowEmpty && item.text.trim().length === 0) ||
      typeof item.done !== 'boolean') {
      return false;
    }
    ids.add(item.id);
  }
  return true;
}

function validJpeg(value: string): boolean {
  if (typeof value !== 'string' || value.length < 16 || !value.startsWith('/9j/') || value.length % 4 !== 0 ||
    value.length > 4 * Math.ceil(PHOTO_BYTE_LIMIT / 3)) {
    return false;
  }
  const padding = value.endsWith('==') ? 2 : value.endsWith('=') ? 1 : 0;
  return value.length / 4 * 3 - padding <= PHOTO_BYTE_LIMIT &&
    !/[^A-Za-z0-9+/]/.test(value.slice(0, value.length - padding));
}

function readPhotoReferences(ids: string[] | undefined, all: Set<string>, used: Set<string>): boolean {
  if (ids === undefined) {
    return true;
  }
  if (!Array.isArray(ids) || ids.length > PHOTOS_PER_NOTE || new Set<string>(ids).size !== ids.length) {
    return false;
  }
  for (const id of ids) {
    if (!all.has(id)) {
      return false;
    }
    used.add(id);
  }
  return true;
}

function copyContent(target: Draft, source: Draft): void {
  if (source.place !== undefined) {
    target.place = { name: source.place.name, lat: source.place.lat, lon: source.place.lon };
  }
  if (source.items !== undefined) {
    target.items = source.items.map((item: ChecklistItem): ChecklistItem =>
      ({ id: item.id, text: item.text, done: item.done }));
  }
  if (source.photoIds !== undefined) {
    target.photoIds = source.photoIds;
  }
}

export function decodeBackup(text: string): Backup {
  const backup = JSON.parse(text) as Backup | null;
  if (!backup || backup.format !== 'xiaoba-notebook' || ![1, 2, 3, 4, 5].includes(backup.version) ||
    !validTime(backup.exportedAt) || !Array.isArray(backup.notes) ||
    (backup.version === 4 && !validProfile(backup.profile)) ||
    (backup.version === 5 && backup.profile !== undefined && !validProfile(backup.profile)) ||
    (backup.version === 5 && !Array.isArray(backup.notebooks))) {
    throw new Error('备份格式不正确或版本暂不支持');
  }
  const notebookIds = new Set<string>();
  const notebooks: Notebook[] = backup.version === 5 ? backup.notebooks as Notebook[] : [];
  for (const book of notebooks) {
    if (!book || !validId(book.id) || notebookIds.has(book.id) || !validNotebookName(book.name) ||
      !validTime(book.createdAt)) {
      throw new Error('备份中有损坏或重复的本子');
    }
    notebookIds.add(book.id);
  }
  const validNotebookRef = (value: string | undefined): boolean =>
    value === undefined || (backup.version === 5 && (value === '' || notebookIds.has(value)));
  const photoIds = new Set<string>();
  const usedPhotos = new Set<string>();
  const photos = backup.photos === undefined && backup.version < 3 ? [] : backup.photos;
  if (!Array.isArray(photos)) {
    throw new Error('备份缺少照片数据');
  }
  for (const photo of photos) {
    if (!photo || !validId(photo.id) || photoIds.has(photo.id) || !validJpeg(photo.jpeg)) {
      throw new Error('备份中有损坏或重复的照片');
    }
    photoIds.add(photo.id);
  }
  const ids = new Set<string>();
  const activeIds = new Set<string>();
  for (const note of backup.notes) {
    if (!note || !validId(note.id) || ids.has(note.id) || !validDay(note.day) ||
      !validText(note.title, note.body) || !validPlace(note.place) || !validChecklist(note.items, false) ||
      !validNotebookRef(note.notebookId) ||
      !readPhotoReferences(note.photoIds, photoIds, usedPhotos) || !hasNoteContent(note) ||
      !validTime(note.createdAt) || !validTime(note.updatedAt) || (note.deletedAt !== 0 && !validTime(note.deletedAt))) {
      throw new Error('备份中有损坏或重复的记录');
    }
    ids.add(note.id);
    if (note.deletedAt === 0) {
      activeIds.add(note.id);
    }
  }
  const draft = backup.draft;
  if (draft !== null && (!draft || (draft.id !== '' && !activeIds.has(draft.id)) ||
    !validDay(draft.day) || !validText(draft.title, draft.body) || !validPlace(draft.place) ||
    !validNotebookRef(draft.notebookId) ||
    !validChecklist(draft.items, true) || !readPhotoReferences(draft.photoIds, photoIds, usedPhotos))) {
    throw new Error('备份中的草稿无法恢复');
  }
  if (usedPhotos.size !== photoIds.size) {
    throw new Error('备份含有找不到所属记录的照片');
  }
  const cleanNotes = backup.notes.map((note: Note): Note => {
    const clean: Note = { id: note.id, day: note.day, title: note.title, body: note.body,
      createdAt: note.createdAt, updatedAt: note.updatedAt, deletedAt: note.deletedAt };
    copyContent(clean, note);
    if (note.notebookId !== undefined) {
      clean.notebookId = note.notebookId;
    }
    return clean;
  });
  let cleanDraft: Draft | null = null;
  if (draft) {
    cleanDraft = { id: draft.id, day: draft.day, title: draft.title, body: draft.body };
    copyContent(cleanDraft, draft);
    if (draft.notebookId !== undefined) {
      cleanDraft.notebookId = draft.notebookId;
    }
  }
  const clean: Backup = { format: backup.format, version: backup.version, exportedAt: backup.exportedAt,
    notes: cleanNotes, draft: cleanDraft };
  if (backup.photos !== undefined) {
    clean.photos = photos.map((photo: PhotoAsset): PhotoAsset => ({ id: photo.id, jpeg: photo.jpeg }));
  }
  if ((backup.version === 4 || backup.version === 5) && backup.profile) {
    clean.profile = { name: backup.profile.name, quote: backup.profile.quote };
    if (backup.profile.wallpaper !== undefined) {
      clean.profile.wallpaper = backup.profile.wallpaper;
    }
  }
  if (backup.version === 5) {
    clean.notebooks = notebooks.map((book: Notebook): Notebook =>
      ({ id: book.id, name: book.name, createdAt: book.createdAt }));
  }
  return clean;
}
