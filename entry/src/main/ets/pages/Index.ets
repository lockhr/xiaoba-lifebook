import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { preferences } from '@kit.ArkData';
import { KeyboardAvoidMode as PageKeyboardAvoidMode, window } from '@kit.ArkUI';
import { NotebookStore } from '../data/NotebookStore';
import { PRIVACY_EMAIL, PRIVACY_POLICY_VERSION, PRIVACY_SECTIONS, PUBLISHER_NAME, PrivacySection } from '../model/Privacy';
import { exportFile, importFile } from '../data/BackupFiles';
import { currentPlace } from '../data/CurrentPlace';
import { CalendarReminders } from '../data/CalendarReminders';
import { capturePhoto, photoSource, selectPhotos, SelectedPhotos } from '../data/PhotoCopies';
import { clampZoom, MapView, MIN_ZOOM, MAX_ZOOM, panBy, pointAt, project, screenAt, unproject, worldWidth }
  from '../data/FootprintMap';
import { AppearanceMode, AppearancePreferences, darkAppearance, nextWallpaper, readAppearance } from '../model/Appearance';
import { clockText, nextDailyReminder, onceReminderTime, ScheduledReminder } from '../model/Reminders';
import {
  Backup, BODY_LIMIT, ChecklistItem, CHECKLIST_LIMIT, CHECKLIST_TEXT_LIMIT, CoverProfile, CUSTOM_WALLPAPER, dayKey,
  DEFAULT_PROFILE, Draft, encodeBackup,
  groupHomeNotes, hasNoteContent, HomeSections, monthCells, Note, Notebook, NOTEBOOK_NAME_LIMIT, PhotoAsset, PHOTOS_PER_NOTE, Place, PlaceGroup, placeGroups,
  placeLabel, PLACE_NAME_LIMIT, PROFILE_NAME_LIMIT, PROFILE_QUOTE_LIMIT, searchNotes, shiftMonth, TITLE_LIMIT,
  validNotebookName
} from '../model/Notebook';

interface Palette {
  paper: string;
  sheet: string;
  ink: string;
  muted: string;
  line: string;
  accent: string;
  onAccent: string;
  tint: string;
  field: string;
  editor: string;
  dim: string;
  statusInk: string;
  textShadow: string;
  dock: string;
  elevated: string;
  fieldSheet: string;
  dockActive: string;
  danger: string;
}

const DARK: Palette = {
  paper: '#000000', sheet: '#1C1C1E', ink: '#FFFFFF', muted: '#8E8E93', line: '#2C2C2E',
  accent: '#0A84FF', onAccent: '#FFFFFF', tint: '#0D2A44', field: '#1C1C1E',
  editor: '#161618', dim: '#99000000', statusInk: '#FFFFFF',
  textShadow: '#CC000000', dock: '#C71C1C1E', elevated: '#2C2C2E', fieldSheet: '#2C2C2E',
  dockActive: '#3A3A3D', danger: '#FF453A'
};
const LIGHT: Palette = {
  paper: '#F2F2F7', sheet: '#FFFFFF', ink: '#1C1C1E', muted: '#8A8A8E', line: '#E5E5EA',
  accent: '#007AFF', onAccent: '#FFFFFF', tint: '#E8F1FF', field: '#FFFFFF',
  editor: '#FFFFFF', dim: '#4D000000', statusInk: '#1C1C1E',
  textShadow: '#B3FFFFFF', dock: '#E6FFFFFF', elevated: '#FFFFFF', fieldSheet: '#F2F2F7',
  dockActive: '#E8E8EE', danger: '#FF3B30'
};

const RADIUS_CARD = 22;
const RADIUS_GROUP = 14;
const RADIUS_FIELD = 12;
const TAP_TARGET = 44;
const DOCK_BLUR = BlurStyle.COMPONENT_THICK;
const DOCK_HEIGHT = 52;
const DOCK_INSET = 16;
// 导航图标用系统符号（SymbolGlyph），字号跟正文阶梯对齐：说明文字 13、图标 24。
const DOCK_ICON = 24;
const DOCK_LABEL = 13;
const FAB_SIZE = 52;

interface Wallpaper {
  id: string;
  name: string;
  photo: Resource | string;
  dark: boolean;
}

interface ReminderFailure {
  code: number;
}

const DARK_WALLPAPERS: Wallpaper[] = [
  { id: 'lamp', name: '雨夜街灯', photo: $r('app.media.lamp'), dark: true },
  { id: 'cat', name: '窗边的猫', photo: $r('app.media.wall_cat'), dark: true },
  { id: 'sunset', name: '日落海岸', photo: $r('app.media.wall_sunset'), dark: true }
];
const LIGHT_WALLPAPERS: Wallpaper[] = [
  { id: 'catday', name: '白昼的猫', photo: $r('app.media.wall_catday'), dark: false },
  { id: 'leaves', name: '透光的树叶', photo: $r('app.media.wall_leaves'), dark: false },
  { id: 'beach', name: '海边晴日', photo: $r('app.media.wall_beach'), dark: false }
];
const COVER_WALLPAPERS: Wallpaper[] = DARK_WALLPAPERS.concat(LIGHT_WALLPAPERS);

const WEEKDAYS: string[] = ['一', '二', '三', '四', '五', '六', '日'];
const ROWS: number[] = [0, 1, 2, 3, 4, 5];
const HOME_PREVIEW = 4;
const PRIVACY_STORE = 'lifebook_privacy';
const ACCEPTED_POLICY = 'accepted_policy_version';

@Entry
@Component
struct Index {
  @StorageProp('lifebookTopInset') topInset: number = 0;
  @StorageProp('lifebookBottomInset') bottomInset: number = 0;
  @StorageProp('lifebookLeftInset') leftInset: number = 0;
  @StorageProp('lifebookRightInset') rightInset: number = 0;
  @StorageProp('lifebookSystemDark') @Watch('onSystemThemeChanged') systemDark: boolean = false;
  @State appearance: AppearancePreferences = readAppearance('');
  @State @Watch('updateSystemBars') coverVisible: boolean = true;
  @State @Watch('updateSystemBars') profile: CoverProfile = DEFAULT_PROFILE;
  @State @Watch('updateSystemBars') profileConfigured: boolean = false;
  @State @Watch('updateSystemBars') editingProfile: boolean = false;
  @State @Watch('updateSystemBars') choosingWallpaper: boolean = false;
  @State wallpaperError: string = '';
  @State @Watch('updateSystemBars') readingPrivacy: boolean = false;
  @State @Watch('updateSystemBars') privacyAccepted: boolean = false;
  @State savingPrivacy: boolean = false;
  @State privacyError: string = '';
  @State reminderBackPage: string = 'today';
  @State profileName: string = '';
  @State profileQuote: string = '';
  @State profileError: string = '';
  @State liveClock: string = clockText(new Date());
  @State liveHour: number = new Date().getHours();
  @State page: string = 'today';
  @State notebooks: Notebook[] = [];
  @State currentNotebook: string = '';
  @State creatingNotebook: boolean = false;
  @State notebookName: string = '';
  @State notebookError: string = '';
  @State renamingNotebook: boolean = false;
  @State movingNoteId: string = '';
  @State sheetExpanded: boolean = false;
  @State editorTool: string = '';
  @State today: string = dayKey();
  @State selectedDay: string = dayKey();
  @State month: string = dayKey().slice(0, 7);
  @State notes: Note[] = [];
  @State homeNotes: HomeSections = { today: [], recent: [], earlier: [] };
  @State savedDraft: Draft | null = null;
  @State @Watch('updateSystemBars') editing: boolean = false;
  @State draft: Draft = { id: '', title: '', body: '', day: dayKey() };
  @State query: string = '';
  @State @Watch('updateSystemBars') loading: boolean = true;
  @State busy: boolean = false;
  @State @Watch('updateSystemBars') storageError: boolean = false;
  @State notice: string = '';
  @State editorError: string = '';
  @State editorPhotos: PhotoAsset[] = [];
  @State @Watch('updateSystemBars') previewPhoto: string = '';
  @State @Watch('updateSystemBars') pickingPlace: boolean = false;
  @State pinpoint: Place | undefined = undefined;
  @State locationStatus: string = '';
  @State locating: boolean = false;
  @State activeGroup: string = '';
  @State schedules: ScheduledReminder[] = [];
  @State calendarAllowed: boolean = false;
  @State reminderError: string = '';
  @State @Watch('updateSystemBars') configuringReminder: boolean = false;
  @State reminderOwner: string = '';
  @State reminderDay: string = '';
  @State reminderHour: number = 0;
  @State reminderMinute: number = 0;
  @State calendarDenied: boolean = false;
  @State mapZoom: number = 5;
  @State mapCenterLat: number = 35.0;
  @State mapCenterLon: number = 104.0;
  @State mapWidth: number = 0;
  @State mapHeight: number = 0;
  private mapDragFrom: MapView = { zoom: 5, centerLat: 35.0, centerLon: 104.0 };
  private locationRequest: number = 0;
  private initialDraftDay: string = '';
  private store: NotebookStore | undefined;
  private appearanceStore: preferences.Preferences | undefined;
  private clockTimer = -1;
  private pageScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.getUIContext().setKeyboardAvoidMode(PageKeyboardAvoidMode.RESIZE);
    this.loadAppearance();
    try {
      const consent = preferences.getPreferencesSync(this.context(), { name: PRIVACY_STORE });
      this.privacyAccepted = consent.getSync(ACCEPTED_POLICY, 0) === PRIVACY_POLICY_VERSION;
    } catch {
      this.privacyError = '暂时无法读取同意记录，请重新选择。';
    }
    this.openStore();
  }

  onPageShow(): void {
    this.updateClock();
    if (this.clockTimer < 0) {
      this.clockTimer = setInterval(() => this.updateClock(), 1000);
    }
    if (this.page === 'reminders' && !this.busy && !this.configuringReminder) {
      this.refreshReminders();
    }
  }

  onPageHide(): void {
    this.stopClock();
  }

  aboutToDisappear(): void {
    this.stopClock();
  }

  onBackPress(): boolean {
    if (this.readingPrivacy) {
      this.readingPrivacy = false;
      return true;
    }
    if (!this.privacyAccepted) {
      return this.savingPrivacy;
    }
    if (this.choosingWallpaper) {
      this.animateChange(170, () => this.choosingWallpaper = false);
      return true;
    }
    if (this.editingProfile) {
      this.closeProfile();
      return true;
    }
    if (this.coverVisible) {
      return false;
    }
    if (this.busy) {
      return true;
    }
    if (this.previewPhoto) {
      this.closePhotoPreview();
      return true;
    }
    if (this.configuringReminder) {
      this.closeReminder();
      return true;
    }
    if (this.pickingPlace) {
      this.closePlacePicker();
      return true;
    }
    if (this.editing) {
      this.closeEditor();
      return true;
    }
    if (this.page === 'reminders' || this.page === 'trash') {
      this.navigate(this.page === 'reminders' ? this.reminderBackPage : 'data');
      return true;
    }
    if (this.page === 'search') {
      this.navigate('book');
      return true;
    }
    if (this.page === 'notebook') {
      this.navigate('book');
      return true;
    }
    if (this.page !== 'today') {
      this.navigate('today');
      return true;
    }
    return false;
  }

  private isDark(): boolean {
    return darkAppearance(this.appearance.mode, this.systemDark);
  }

  private tone(): Palette {
    return this.isDark() ? DARK : LIGHT;
  }

  private wallpaper(): Wallpaper {
    const fixed = this.profile.wallpaper;
    if (fixed === CUSTOM_WALLPAPER) {
      const asset = this.readCoverWallpaper();
      if (asset) {
        return { id: CUSTOM_WALLPAPER, name: '相册照片', photo: photoSource(asset), dark: true };
      }
    }
    if (fixed) {
      const selected = COVER_WALLPAPERS.find((item: Wallpaper) => item.id === fixed);
      if (selected) {
        return selected;
      }
    }
    return this.isDark() ? DARK_WALLPAPERS[this.appearance.darkWallpaper] : LIGHT_WALLPAPERS[this.appearance.lightWallpaper];
  }

  private readCoverWallpaper(): PhotoAsset | undefined {
    try {
      return this.store?.readPhoto(CUSTOM_WALLPAPER);
    } catch {
      return undefined;
    }
  }

  private wallpaperTone(): Palette {
    return this.wallpaper().dark ? DARK : LIGHT;
  }

  private loadAppearance(): void {
    try {
      this.appearanceStore = preferences.getPreferencesSync(this.context(), { name: 'lifebook_appearance' });
      const saved = this.appearanceStore.getSync('appearance', '') as string;
      this.appearance = readAppearance(saved);
      if (!saved || this.appearance.automatic) {
        this.setAppearance(saved ? nextWallpaper(this.appearance, this.isDark()) : this.appearance);
      }
    } catch {
      this.notice = '外观偏好暂时无法读取。';
    }
    this.updateSystemBars();
  }

  private setAppearance(value: AppearancePreferences): void {
    const changedTheme = darkAppearance(value.mode, this.systemDark) !== this.isDark();
    this.appearance = value;
    if (changedTheme) {
      this.updateSystemBars();
    }
    try {
      const store = this.appearanceStore;
      if (store) {
        store.putSync('appearance', JSON.stringify(value));
        store.flush().catch(() => this.notice = '外观偏好暂时无法保存。');
      }
    } catch {
      this.notice = '外观偏好暂时无法保存。';
    }
  }

  private changeAppearance(mode: AppearanceMode, automatic: boolean, reduceMotion: boolean): void {
    if (this.appearance.mode === mode && this.appearance.automatic === automatic &&
      this.appearance.reduceMotion === reduceMotion) {
      return;
    }
    const settings: AppearancePreferences = { mode: mode, automatic: automatic, reduceMotion: reduceMotion,
      darkWallpaper: this.appearance.darkWallpaper, lightWallpaper: this.appearance.lightWallpaper };
    const dark = darkAppearance(mode, this.systemDark);
    this.setAppearance(settings.automatic && this.isDark() !== dark ? nextWallpaper(settings, dark) : settings);
  }

  private onSystemThemeChanged(): void {
    if (this.appearance.mode === 'system') {
      if (this.appearance.automatic) {
        this.setAppearance(nextWallpaper(this.appearance, this.isDark()));
      }
      this.updateSystemBars();
    }
  }

  private updateSystemBars(): void {
    const win = AppStorage.get<window.Window>('lifebookMainWindow');
    const onCover = this.privacyAccepted && this.coverVisible && this.profileConfigured && !this.editingProfile &&
      !this.choosingWallpaper && !this.readingPrivacy && !this.loading && !this.storageError;
    const ink = onCover ? this.wallpaperTone().statusInk : this.tone().statusInk;
    const navigationBackground = this.editing && !this.hasSecondaryPanel() ? this.tone().editor : this.tone().paper;
    win?.setWindowSystemBarProperties({ statusBarColor: '#00000000',
      navigationBarColor: onCover ? '#00000000' : navigationBackground,
      statusBarContentColor: ink, navigationBarContentColor: ink }).catch(() => {});
  }

  private updateClock(): void {
    const now = new Date();
    const time = clockText(now);
    if (this.liveClock !== time) {
      this.liveClock = time;
      this.liveHour = now.getHours();
    }
    const today = dayKey(now);
    if (this.today !== today) {
      this.today = today;
      this.homeNotes = groupHomeNotes(this.notes, now);
      if (this.appearance.automatic) {
        this.setAppearance(nextWallpaper(this.appearance, this.isDark()));
      }
    }
  }

  private stopClock(): void {
    if (this.clockTimer >= 0) {
      clearInterval(this.clockTimer);
      this.clockTimer = -1;
    }
  }

  private animateChange(duration: number, change: () => void): void {
    if (this.appearance.reduceMotion) {
      change();
      return;
    }
    this.getUIContext().animateTo({ duration: duration, curve: Curve.EaseOut }, change);
  }

  private reveal(offset: number): TransitionEffect {
    return this.appearance.reduceMotion ? TransitionEffect.IDENTITY : TransitionEffect.asymmetric(
      TransitionEffect.opacity(0).combine(TransitionEffect.translate({ y: offset })), TransitionEffect.IDENTITY);
  }

  private enterNotebook(): void {
    if (this.coverVisible && this.profileConfigured && !this.editingProfile) {
      this.animateChange(300, () => this.coverVisible = false);
    }
  }

  private openProfile(): void {
    if (!this.store || this.loading || this.storageError || this.busy) {
      return;
    }
    this.profileName = this.profile.name;
    this.profileQuote = this.profile.quote;
    this.profileError = '';
    this.animateChange(180, () => this.editingProfile = true);
  }

  private closeProfile(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.animateChange(170, () => this.editingProfile = false);
  }

  private saveProfile(): void {
    const store = this.store;
    const name = this.profileName.trim();
    if (!store || !name || name.length > PROFILE_NAME_LIMIT || /[\u0000\r\n]/.test(name) ||
      this.profileQuote.length > PROFILE_QUOTE_LIMIT || this.profileQuote.includes('\u0000')) {
      this.profileError = '请填写称呼，并检查寄语里的特殊字符。';
      return;
    }
    const profile: CoverProfile = { name: name, quote: this.profileQuote.trim(), wallpaper: this.profile.wallpaper };
    if (this.persistProfile(profile)) {
      this.closeProfile();
    } else {
      this.profileError = '暂时无法保存封面，请重试。';
    }
  }

  private persistProfile(profile: CoverProfile): boolean {
    const store = this.store;
    if (!store) {
      return false;
    }
    try {
      store.writeProfile(profile);
      this.profile = profile;
      this.profileConfigured = true;
      return true;
    } catch {
      return false;
    }
  }

  private chooseWallpaper(id?: string): boolean {
    if (!this.persistProfile({ name: this.profile.name, quote: this.profile.quote, wallpaper: id })) {
      this.wallpaperError = '暂时无法保存壁纸，请重试。';
      return false;
    }
    this.wallpaperError = '';
    return true;
  }

  private pickCoverWallpaper(): void {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.wallpaperError = '';
    selectPhotos(1).then((picked: SelectedPhotos) => {
      const asset = picked.assets[0];
      if (!asset) {
        this.wallpaperError = picked.skipped > 0 ? '这张照片暂时无法使用，换一张试试。' : '';
        this.busy = false;
        return;
      }
      const store = this.store;
      if (!store) {
        this.wallpaperError = '暂时无法保存壁纸，请重试。';
        this.busy = false;
        return;
      }
      try {
        store.saveCoverWallpaper({ id: CUSTOM_WALLPAPER, jpeg: asset.jpeg });
        if (!this.chooseWallpaper(CUSTOM_WALLPAPER)) {
          this.wallpaperError = '暂时无法保存壁纸，请重试。';
        }
      } catch {
        this.wallpaperError = '暂时无法保存壁纸，请重试。';
      }
      this.busy = false;
    }).catch(() => {
      this.wallpaperError = '暂时无法读取相册，请重试。';
      this.busy = false;
    });
  }

  private toggleWallpaperRotation(enabled: boolean): void {
    if (enabled && this.profile.wallpaper && !this.chooseWallpaper()) {
      this.notice = this.wallpaperError;
      return;
    }
    this.changeAppearance(this.appearance.mode, enabled, this.appearance.reduceMotion);
  }

  private mainPage(): string {
    return this.page;
  }

  private hasSecondaryPanel(): boolean {
    return Boolean(this.previewPhoto) || this.pickingPlace || this.configuringReminder;
  }

  private closePhotoPreview(): void {
    this.animateChange(160, () => this.previewPhoto = '');
  }

  private finishEditing(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.animateChange(210, () => this.editing = false);
    this.editorPhotos = [];
  }

  private context(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async setPrivacyConsent(accepted: boolean): Promise<void> {
    if (this.savingPrivacy) {
      return;
    }
    this.savingPrivacy = true;
    this.privacyError = '';
    try {
      const consent = preferences.getPreferencesSync(this.context(), { name: PRIVACY_STORE });
      const previous = consent.getSync(ACCEPTED_POLICY, 0);
      consent.putSync(ACCEPTED_POLICY, accepted ? PRIVACY_POLICY_VERSION : 0);
      try {
        await consent.flush();
      } catch {
        consent.putSync(ACCEPTED_POLICY, previous);
        throw new Error('Failed to save the privacy decision');
      }
      this.privacyAccepted = accepted;
      if (accepted) {
        this.openStore();
      } else {
        this.readingPrivacy = false;
        this.store = undefined;
        this.coverVisible = true;
        this.page = 'today';
        await this.context().terminateSelf();
      }
    } catch {
      this.privacyError = !accepted && !this.privacyAccepted ? '已撤回同意。你可以按返回键退出。' :
        '暂时无法保存你的选择，请重试。';
    } finally {
      this.savingPrivacy = false;
    }
  }

  private async openStore(): Promise<void> {
    if (!this.privacyAccepted) {
      return;
    }
    this.loading = true;
    this.storageError = false;
    try {
      this.store = await NotebookStore.open(this.context());
      this.refreshNotes();
    } catch {
      this.storageError = true;
    } finally {
      this.loading = false;
    }
  }

  private refreshNotes(): void {
    const store = this.store;
    if (store) {
      this.notes = store.list();
      this.notebooks = store.listNotebooks();
      this.homeNotes = groupHomeNotes(this.notes, new Date());
      this.savedDraft = store.readDraft();
      const savedProfile = store.readSavedProfile();
      this.profile = savedProfile ?? DEFAULT_PROFILE;
      this.profileConfigured = savedProfile !== undefined;
    }
  }

  private navigate(page: string): void {
    if (this.busy) {
      return;
    }
    this.notice = '';
    if (this.page !== page) {
      this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
      this.animateChange(180, () => this.page = page);
    }
    if (page === 'reminders') {
      this.refreshReminders();
    }
  }

  private openNotebook(id: string): void {
    this.currentNotebook = id;
    this.renamingNotebook = false;
    this.movingNoteId = '';
    this.notebookName = '';
    this.navigate('notebook');
  }

  private notesIn(notebookId: string): Note[] {
    return this.notes.filter((note: Note) => note.deletedAt === 0 && (note.notebookId ?? '') === notebookId);
  }

  private notebookTitle(id: string): string {
    if (!id) {
      return '未归本子';
    }
    return this.notebooks.find((book: Notebook) => book.id === id)?.name ?? '未归本子';
  }

  private createNotebook(): void {
    const store = this.store;
    const name = this.notebookName.trim();
    if (!store || this.busy) {
      return;
    }
    if (!validNotebookName(name)) {
      this.notebookError = '名字要 1 到 ' + NOTEBOOK_NAME_LIMIT.toString() + ' 个字，不能有换行。';
      return;
    }
    if (this.notebooks.some((book: Notebook) => book.name === name)) {
      this.notebookError = '已经有同名的本子了。';
      return;
    }
    try {
      store.createNotebook(name);
    } catch {
      this.notebookError = '暂时无法新建本子，请重试。';
      return;
    }
    this.notebookName = '';
    this.notebookError = '';
    this.creatingNotebook = false;
    this.readAfterWrite();
  }

  private renameNotebook(id: string, name: string): void {
    const store = this.store;
    if (!store || this.busy) {
      return;
    }
    const trimmed = name.trim();
    if (!validNotebookName(trimmed) || this.notebooks.some((book: Notebook) => book.name === trimmed && book.id !== id)) {
      this.notice = '这个名字用不了，换一个试试。';
      return;
    }
    try {
      store.renameNotebook(id, trimmed);
      this.notice = '本子已改名。';
    } catch {
      this.notice = '暂时无法改名，请重试。';
    }
    this.readAfterWrite();
  }

  private askDeleteNotebook(id: string): void {
    const count = this.notesIn(id).length;
    this.getUIContext().showAlertDialog({
      title: '删除「' + this.notebookTitle(id) + '」？',
      message: '里面的 ' + count.toString() + ' 条记录会保留，变成「未归本子」。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除本子', action: () => this.deleteNotebook(id) }
    });
  }

  private deleteNotebook(id: string): void {
    const store = this.store;
    if (!store || this.busy) {
      return;
    }
    try {
      store.deleteNotebook(id);
      this.notice = '本子已删除，记录都还在。';
    } catch {
      this.notice = '暂时无法删除，请重试。';
    }
    this.currentNotebook = '';
    this.navigate('book');
    this.readAfterWrite();
  }

  private moveNote(note: Note, notebookId: string): void {
    const store = this.store;
    if (!store || this.busy) {
      return;
    }
    try {
      store.assignNotebook(note.id, notebookId);
    } catch {
      this.notice = '暂时无法移动，请重试。';
      return;
    }
    this.notice = notebookId ? '已放进「' + this.notebookTitle(notebookId) + '」。' : '已移出本子。';
    this.readAfterWrite();
  }

  private async refreshReminders(): Promise<void> {
    if (this.busy) {
      return;
    }
    const calendar = new CalendarReminders(this.context());
    this.reminderError = '';
    this.schedules = [];
    this.calendarAllowed = false;
    this.busy = true;
    try {
      this.calendarAllowed = calendar.hasPermission();
      if (this.calendarAllowed) {
        this.schedules = await calendar.list();
      }
    } catch {
      this.reminderError = '暂时无法读取已设的提醒。';
    } finally {
      this.busy = false;
    }
  }

  private openReminders(from: string): void {
    this.reminderBackPage = from;
    this.navigate('reminders');
  }

  private async editReminder(owner: string): Promise<void> {
    if (this.busy) {
      return;
    }
    this.reminderOwner = owner;
    this.reminderError = '';
    this.calendarDenied = false;
    const date = new Date(Date.now() + 2 * 60 * 1000);
    if (!owner) {
      date.setHours(21, 0, 0, 0);
    }
    this.setReminderTime(date);
    this.animateChange(180, () => this.configuringReminder = true);
    await this.refreshReminders();
    this.loadExistingReminderTime();
  }

  private loadExistingReminderTime(): void {
    const item = this.schedules.find((entry: ScheduledReminder) => entry.owner === this.reminderOwner);
    if (item && (!this.reminderOwner || item.at > Date.now())) {
      this.setReminderTime(new Date(item.at));
    }
  }

  private setReminderTime(date: Date): void {
    this.reminderDay = dayKey(date);
    this.reminderHour = date.getHours();
    this.reminderMinute = date.getMinutes();
  }

  private closeReminder(): void {
    this.animateChange(160, () => this.configuringReminder = false);
    this.reminderError = '';
  }

  private async authorizeCalendar(settings: boolean): Promise<boolean> {
    const calendar = new CalendarReminders(this.context());
    try {
      if (calendar.hasPermission()) {
        return true;
      }
      const granted = settings ? await calendar.requestPermissionInSettings() : await calendar.requestPermission();
      this.calendarAllowed = granted;
      this.calendarDenied = !granted;
      this.reminderError = granted ? '' : '请允许本应用管理自己的日历提醒。';
      return granted;
    } catch {
      this.calendarDenied = true;
      this.reminderError = '暂时无法获取日历权限。请在系统设置里检查日历权限。';
      return false;
    }
  }

  private async openReminderPermissions(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    const allowed = await this.authorizeCalendar(this.calendarDenied);
    this.busy = false;
    if (allowed) {
      await this.refreshReminders();
      if (this.configuringReminder) {
        this.loadExistingReminderTime();
      }
    }
  }

  private configureNoteReminder(): void {
    if (this.draft.id) {
      this.editReminder(this.draft.id);
      return;
    }
    const note = this.saveNote();
    if (note) {
      this.editReminder(note.id);
    }
  }

  private chooseReminderDay(): void {
    const date = new Date(this.reminderDay + 'T12:00:00');
    this.getUIContext().showDatePickerDialog({
      start: new Date(),
      end: new Date(2099, 11, 31),
      selected: date,
      onDateAccept: (selected: Date) => {
        this.reminderDay = dayKey(selected);
        this.reminderError = '';
      }
    });
  }

  private chooseReminderClock(): void {
    const date = new Date();
    date.setHours(this.reminderHour, this.reminderMinute, 0, 0);
    this.getUIContext().showTimePickerDialog({
      selected: date,
      useMilitaryTime: true,
      onAccept: (selected: TimePickerResult) => {
        this.reminderHour = selected.hour;
        this.reminderMinute = selected.minute;
        this.reminderError = '';
      }
    });
  }

  private async saveReminder(): Promise<void> {
    const store = this.store;
    if (this.busy || !store) {
      return;
    }
    const owner = this.reminderOwner;
    const at = owner ? onceReminderTime(this.reminderDay, this.reminderHour, this.reminderMinute) :
      nextDailyReminder(this.reminderHour, this.reminderMinute);
    if (at === undefined) {
      this.reminderError = '请选择还没到的日期和时间。';
      return;
    }
    this.busy = true;
    this.reminderError = '';
    try {
      if (!(await this.authorizeCalendar(false))) {
        return;
      }
      if (owner) {
        store.trackReminder(owner);
      }
      const calendar = new CalendarReminders(this.context());
      await calendar.schedule(owner, at);
      this.schedules = await calendar.list();
      if (!this.schedules.some((entry: ScheduledReminder) => entry.owner === owner && entry.at === at && entry.atStart)) {
        this.reminderError = '暂时无法确认提醒已经设好，请稍后再看。';
        return;
      }
      this.closeReminder();
      this.notice = '已保存到系统日历。请开启「日历」的通知，到点就能收到提醒。';
    } catch (err) {
      const info = err as ReminderFailure;
      console.warn('Calendar reminder save failed, code=' + info.code);
      this.reminderError = info.code === 801 ? '这台设备的系统日历暂不支持创建提醒。' : '系统日历没能保存提醒，请检查日历权限后重试。';
    } finally {
      this.busy = false;
    }
  }

  private async cancelReminder(): Promise<void> {
    const done = await this.cancelReminderFor(this.reminderOwner);
    if (done) {
      this.closeReminder();
    }
  }

  private async cancelReminderFor(owner: string): Promise<boolean> {
    if (this.busy) {
      return false;
    }
    this.busy = true;
    try {
      if (!(await this.authorizeCalendar(false))) {
        return false;
      }
      const calendar = new CalendarReminders(this.context());
      await calendar.cancel(owner);
      if (owner) {
        this.store?.forgetReminder(owner);
      }
      this.schedules = await calendar.list();
      this.notice = owner ? '已取消这条提醒。' : '已关闭每天提醒。';
      return true;
    } catch {
      this.reminderError = '取消失败，请稍后重试。';
      return false;
    } finally {
      this.busy = false;
    }
  }

  private reminderWhen(at: number): string {
    const target = new Date(at);
    const time = clockText(target);
    const today = dayKey(new Date());
    if (dayKey(target) === today) {
      return '今天 ' + time;
    }
    if (dayKey(target) === dayKey(new Date(Date.now() + 86400000))) {
      return '明天 ' + time;
    }
    if (at <= Date.now()) {
      return dayKey(target) + ' ' + time + ' · 已过时间';
    }
    return dayKey(target) + ' ' + time;
  }

  private async cleanNoteReminders(ids: string[]): Promise<boolean> {
    if (ids.length === 0) {
      return true;
    }
    const calendar = new CalendarReminders(this.context());
    try {
      if (!calendar.hasPermission()) {
        return false;
      }
      for (const id of ids) {
        await calendar.cancel(id);
        this.store?.forgetReminder(id);
      }
      return true;
    } catch {
      return false;
    }
  }

  private reminderName(owner: string): string {
    if (!owner) {
      return '每天提醒';
    }
    const note = this.notes.find((entry: Note) => entry.id === owner && entry.deletedAt === 0);
    return note ? this.titleFor(note) : '原笔记已移除';
  }

  private startEditor(note?: Note): void {
    if (!this.store || this.busy || this.editing) {
      return;
    }
    const existing = this.savedDraft;
    if (existing && existing.id !== (note?.id ?? '')) {
      this.getUIContext().showAlertDialog({
        title: '还有一份草稿',
        message: '可以继续上次编辑，或放弃那份草稿后打开这条记录。',
        primaryButton: { value: '继续草稿', action: () => this.showEditor(existing) },
        secondaryButton: { value: '放弃并打开', action: () => this.replaceDraft(note) }
      });
      return;
    }
    if (existing) {
      this.showEditor(existing);
      return;
    }
    this.replaceDraft(note);
  }

  private replaceDraft(note?: Note): void {
    try {
      if (this.savedDraft) {
        this.store?.writeDraft(null);
        this.savedDraft = null;
      }
      this.showEditor({
        id: note?.id ?? '',
        day: note?.day ?? dayKey(),
        title: note?.title ?? '',
        body: note?.body ?? '',
        place: note?.place,
        photoIds: note?.photoIds,
        items: note?.items,
        notebookId: note?.notebookId ?? (this.page === 'notebook' ? this.currentNotebook : undefined)
      });
    } catch {
      this.notice = '草稿处理失败，请重试。';
    }
  }

  private showEditor(draft: Draft): void {
    this.getUIContext().getFocusController().clearFocus();
    this.notice = '';
    this.editorError = '';
    this.editorPhotos = [];
    this.previewPhoto = '';
    this.editorTool = draft.photoIds?.length ? 'photos' : draft.items?.length ? 'checklist' : '';
    this.initialDraftDay = this.savedDraft ? '' : draft.day;
    this.draft = draft;
    const store = this.store;
    if (store) {
      const photos: PhotoAsset[] = [];
      for (const id of draft.photoIds ?? []) {
        try {
          photos.push(store.readPhoto(id));
        } catch {
          this.editorError = '有照片暂时无法读取。';
        }
      }
      this.editorPhotos = photos;
    }
    this.animateChange(235, () => this.editing = true);
  }

  private changeDraft(day: string, title: string, body: string): void {
    this.draft = { id: this.draft.id, day: day, title: title.replace(/\u0000/g, ''), body: body.replace(/\u0000/g, ''),
      place: this.draft.place,
      photoIds: this.draft.photoIds, items: this.draft.items, notebookId: this.draft.notebookId };
    this.persistDraft();
  }

  private changeDraftNotebook(notebookId: string): void {
    this.draft = { id: this.draft.id, day: this.draft.day, title: this.draft.title, body: this.draft.body,
      place: this.draft.place, photoIds: this.draft.photoIds, items: this.draft.items,
      notebookId: notebookId || undefined };
    this.persistDraft();
  }

  private persistDraft(): boolean {
    return this.writeEditorDraft(this.draft);
  }

  private writeEditorDraft(draft: Draft, photos: PhotoAsset[] = []): boolean {
    const store = this.store;
    if (!store) {
      return false;
    }
    try {
      const note = this.notes.find((entry: Note) => entry.id === draft.id);
      const changed = note ? note.day !== draft.day || note.title !== draft.title || note.body !== draft.body ||
        JSON.stringify(note.place) !== JSON.stringify(draft.place) ||
        (note.notebookId ?? '') !== (draft.notebookId ?? '') ||
        JSON.stringify(note.photoIds ?? []) !== JSON.stringify(draft.photoIds ?? []) ||
        JSON.stringify(note.items ?? []) !== JSON.stringify(draft.items ?? []) :
        draft.title.length > 0 || draft.body.length > 0 || draft.place !== undefined ||
          draft.day !== this.initialDraftDay || Boolean(draft.photoIds?.length || draft.items?.length);
      store.writeDraft(changed ? draft : null, photos);
      this.savedDraft = changed ? draft : null;
      this.editorError = '';
      return true;
    } catch {
      this.editorError = '草稿暂未存好，请留在此页重试。';
      return false;
    }
  }

  private openPlacePicker(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.pinpoint = this.draft.place;
    this.locationStatus = '';
    this.animateChange(180, () => this.pickingPlace = true);
  }

  private closePlacePicker(): void {
    this.locationRequest++;
    this.locating = false;
    this.animateChange(160, () => this.pickingPlace = false);
  }

  private commitPlace(place: Place | undefined): void {
    this.draft = {
      id: this.draft.id, day: this.draft.day, title: this.draft.title, body: this.draft.body, place: place,
      photoIds: this.draft.photoIds, items: this.draft.items, notebookId: this.draft.notebookId
    };
    this.persistDraft();
    this.closePlacePicker();
  }

  private async useLocation(): Promise<void> {
    if (this.locating) {
      return;
    }
    const request = ++this.locationRequest;
    this.locating = true;
    this.locationStatus = '正在请求当前位置…';
    try {
      const place = await currentPlace(this.context());
      if (request !== this.locationRequest) {
        return;
      }
      if (place) {
        this.pinpoint = { name: this.pinpoint?.name ?? '', lat: place.lat, lon: place.lon };
        this.locationStatus = '已取得大致位置，可填写地点名称。';
      } else {
        this.locationStatus = '定位权限未开启，可以在地图上手动选点。';
      }
    } catch {
      if (request === this.locationRequest) {
        this.locationStatus = '暂时无法定位，可以在地图上手动选点。';
      }
    } finally {
      if (request === this.locationRequest) {
        this.locating = false;
      }
    }
  }

  private closeEditor(): void {
    if (this.busy || !this.editing) {
      return;
    }
    if (this.persistDraft()) {
      this.finishEditing();
      this.notice = this.savedDraft ? '草稿已存到本机。' : '';
    }
  }

  private discardDraft(): void {
    if (this.busy) {
      return;
    }
    try {
      this.store?.writeDraft(null);
      this.savedDraft = null;
      this.finishEditing();
      this.notice = '已放弃草稿。';
    } catch {
      this.editorError = '草稿处理失败，请重试。';
    }
  }

  private async addPhotos(useCamera: boolean, attachLocation: boolean = false): Promise<void> {
    const remaining = PHOTOS_PER_NOTE - (this.draft.photoIds?.length ?? 0);
    if (remaining <= 0 || this.busy || !this.editing) {
      return;
    }
    this.busy = true;
    this.editorError = '';
    try {
      let assets: PhotoAsset[] = [];
      let skipped = 0;
      if (useCamera) {
        const captured = await capturePhoto(this.context());
        if (captured) {
          assets = [captured];
        }
      } else {
        const selected = await selectPhotos(remaining);
        assets = selected.assets;
        skipped = selected.skipped;
      }
      if (assets.length > 0) {
        let position: Place | undefined;
        if (attachLocation) {
          try {
            position = (await currentPlace(this.context(), true)) ?? undefined;
          } catch {
            // A captured photo remains usable when device location is unavailable.
          }
        }
        const ids = (this.draft.photoIds ?? []).concat(assets.map((asset: PhotoAsset) => asset.id));
        const draft = this.draftWithPhotos(ids, position ?? this.draft.place);
        if (!this.writeEditorDraft(draft, assets)) {
          return;
        }
        this.draft = draft;
        this.editorPhotos = this.editorPhotos.concat(assets);
        if (attachLocation) {
          this.editorError = position ? '照片已加到草稿，地点已记录。保存后可从地图回看。' :
            '照片已加到草稿，当前位置不可用。可从「地点」手动添加。';
        }
      }
      if (skipped > 0) {
        this.editorError = skipped + ' 张照片无法读取或压缩。已保留能添加的照片。';
      }
    } catch {
      this.editorError = useCamera ? '暂时无法拍照。可以从相册选照片。' : '暂时无法读取相册，请重试。';
    } finally {
      this.busy = false;
    }
  }

  private draftWithPhotos(ids: string[], place: Place | undefined = this.draft.place): Draft {
    return {
      id: this.draft.id, day: this.draft.day, title: this.draft.title, body: this.draft.body, place: place,
      items: this.draft.items, photoIds: ids, notebookId: this.draft.notebookId
    };
  }

  private removePhoto(id: string): void {
    const draft = this.draftWithPhotos((this.draft.photoIds ?? []).filter((entry: string) => entry !== id));
    if (this.writeEditorDraft(draft)) {
      this.draft = draft;
      this.editorPhotos = this.editorPhotos.filter((entry: PhotoAsset) => entry.id !== id);
      this.closePhotoPreview();
    }
  }

  private confirmRemovePhoto(id: string): void {
    this.getUIContext().showAlertDialog({
      title: '移除这张照片？',
      message: '会从这条笔记的编辑内容移除照片。',
      primaryButton: { value: '保留照片', action: () => {} },
      secondaryButton: { value: '移除照片', action: () => this.removePhoto(id) }
    });
  }

  private changeChecklist(items: ChecklistItem[]): void {
    this.draft = { id: this.draft.id, day: this.draft.day, title: this.draft.title, body: this.draft.body,
      place: this.draft.place, photoIds: this.draft.photoIds, items: items, notebookId: this.draft.notebookId };
    this.persistDraft();
  }

  private addChecklistItem(): void {
    const items = this.draft.items ?? [];
    if (items.length < CHECKLIST_LIMIT) {
      const item: ChecklistItem = { id: util.generateRandomUUID(), text: '', done: false };
      this.changeChecklist(items.concat([item]));
    }
  }

  private updateChecklistItem(id: string, text?: string, done?: boolean): void {
    const current = (this.draft.items ?? []).find((item: ChecklistItem) => item.id === id);
    if (!current || ((text ?? current.text) === current.text && (done ?? current.done) === current.done)) {
      return;
    }
    this.changeChecklist((this.draft.items ?? []).map((item: ChecklistItem): ChecklistItem =>
      item.id === id ? { id: id, text: text ?? item.text, done: done ?? item.done } : item));
  }

  private pickDay(): void {
    const value = this.draft.day.split('-').map((part: string) => Number(part));
    const selected = new Date(value[0], value[1] - 1, value[2], 12);
    this.getUIContext().showDatePickerDialog({
      start: new Date(1970, 0, 1),
      end: new Date(2099, 11, 31),
      selected: selected,
      onDateAccept: (date: Date) => this.changeDraft(dayKey(date), this.draft.title, this.draft.body)
    });
  }

  private saveNote(): Note | undefined {
    if (!this.store || this.busy || !hasNoteContent(this.draft)) {
      return undefined;
    }
    const original = this.notes.find((entry: Note) => entry.id === this.draft.id && entry.deletedAt === 0);
    let note: Note;
    try {
      note = this.store.save(this.draft, original);
    } catch {
      this.editorError = '保存失败，当前内容仍在编辑器中。';
      return undefined;
    }
    this.finishEditing();
    this.savedDraft = null;
    this.notice = '已保存到本机。';
    if (this.page === 'today' && note.day !== this.today) {
      this.selectDay(note.day);
    }
    this.readAfterWrite();
    return note;
  }

  private readAfterWrite(): void {
    try {
      this.refreshNotes();
    } catch {
      this.storageError = true;
    }
  }

  private askDelete(note: Note): void {
    const message = this.savedDraft?.id === note.id ?
      '将移入已保存的版本，并丢弃本次未保存的编辑。之后可以在「设置 → 回收站」找回这条记录。' :
      '以后可以在「设置 → 回收站」找回这条记录。';
    this.getUIContext().showAlertDialog({
      title: '移入回收站？', message: message,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '移入回收站', action: () => this.changeTrash(note, 'delete') }
    });
  }

  private async changeTrash(note: Note, action: string): Promise<void> {
    const store = this.store;
    if (!store || this.busy) {
      return;
    }
    this.busy = true;
    try {
      if (action === 'purge') {
        store.remove(note);
        this.notice = '已彻底删除。';
      } else {
        store.setDeleted(note, action === 'delete');
        this.notice = action === 'delete' ? '已移入回收站。' : '已恢复到原来的日期。';
      }
      if (this.editing) {
        this.finishEditing();
      }
      this.readAfterWrite();
      if (action !== 'restore' && store.reminderOwners().includes(note.id) &&
        !(await this.cleanNoteReminders([note.id]))) {
        this.notice += ' 这条笔记的系统提醒仍需在「提醒」中取消。';
      }
    } catch {
      this.notice = '回收站操作失败，请重试。';
      if (this.editing) {
        this.editorError = this.notice;
      }
    } finally {
      this.busy = false;
    }
  }

  private async saveBackup(): Promise<void> {
    const store = this.store;
    if (!store || this.busy) {
      return;
    }
    this.busy = true;
    this.notice = '';
    try {
      const content = encodeBackup(store.list(), store.readDraft(), Date.now(), store.backupPhotos(), store.readProfile(),
        store.listNotebooks());
      if (await exportFile(this.context(), content)) {
        this.showBackupResult('备份文件已保存。');
      }
    } catch (error) {
      this.showBackupResult((error as Error).message === '备份文件超过 64 MB' ?
        '备份超过单个文件的 64 MB 上限。' : '备份导出失败，请检查剩余空间后重试。');
    } finally {
      this.busy = false;
    }
  }

  private async chooseBackup(): Promise<void> {
    if (!this.store || this.busy) {
      return;
    }
    this.busy = true;
    this.notice = '';
    try {
      const backup = await importFile(this.context());
      if (backup) {
        this.previewBackup(backup);
      }
    } catch {
      this.showBackupResult('无法读取这份备份。请检查文件是否完整、版本是否受支持。');
    } finally {
      this.busy = false;
    }
  }

  private showBackupResult(message: string): void {
    this.notice = message;
    this.pageScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: !this.appearance.reduceMotion });
  }

  private previewBackup(backup: Backup): void {
    const active = backup.notes.filter((note: Note) => note.deletedAt === 0).length;
    this.getUIContext().showAlertDialog({
      title: '用备份恢复本子？',
      message: dayKey(new Date(backup.exportedAt)) + ' 导出的备份，包含 ' + active + ' 条记录、' +
        (backup.notes.length - active) + ' 条回收记录、' + (backup.draft ? '1' : '0') +
        ' 份草稿、' + (backup.photos?.length ?? 0).toString() + ' 张照片和 ' +
        (backup.notebooks?.length ?? 0).toString() + ' 个本子。' +
        (backup.profile ? (backup.profile.wallpaper ? '称呼、寄语和固定壁纸也会恢复。' : '封面称呼和寄语也会恢复。') :
          '此备份只恢复笔记数据。') +
        '恢复会替换本机现有内容。如需保留，请先取消并导出备份。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '替换并恢复', action: () => this.restoreBackup(backup) }
    });
  }

  private async restoreBackup(backup: Backup): Promise<void> {
    const store = this.store;
    if (!store || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const owners = store.reminderOwners();
      store.restore(backup);
      this.showBackupResult('已从备份恢复。');
      this.readAfterWrite();
      const active = new Set<string>(backup.notes.filter((note: Note) => note.deletedAt === 0)
        .map((note: Note) => note.id));
      if (!(await this.cleanNoteReminders(owners.filter((owner: string) => !active.has(owner))))) {
        this.notice += ' 被替换笔记的系统提醒仍需在「提醒」中取消。';
      }
    } catch {
      this.showBackupResult('恢复失败，原本子仍保留。');
    } finally {
      this.busy = false;
    }
  }

  private notesFor(day: string): Note[] {
    return this.notes.filter((note: Note) => note.deletedAt === 0 && note.day === day);
  }

  private selectDay(day: string): void {
    this.selectedDay = day;
    this.month = day.slice(0, 7);
  }

  private titleFor(note: Note): string {
    return note.title || note.body.split('\n')[0] || note.items?.[0]?.text || '照片笔记';
  }

  private noteSnippet(note: Note): string {
    if (!note.body || !note.title) {
      return '';
    }
    return note.body;
  }

  private shortDate(value: string): string {
    return Number(value.slice(5, 7)).toString() + ' 月 ' + Number(value.slice(8, 10)).toString() + ' 日';
  }

  private dateCaption(value: string): string {
    const date = new Date(value + 'T12:00:00');
    return (date.getMonth() + 1).toString() + '月' + date.getDate().toString() + '日星期' +
      WEEKDAYS[(date.getDay() + 6) % 7];
  }

  private coverDate(): string {
    const weekday = WEEKDAYS[(new Date(this.today + 'T12:00:00').getDay() + 6) % 7];
    const period = this.liveHour < 6 ? '夜里' : this.liveHour < 11 ? '早晨' : this.liveHour < 14 ? '中午' :
      this.liveHour < 18 ? '下午' : '晚上';
    return this.shortDate(this.today) + ' · 星期' + weekday + ' · ' + period;
  }

  private greeting(): string {
    return (this.liveHour < 6 ? '夜深了' : this.liveHour < 11 ? '早上好' : this.liveHour < 14 ? '中午好' :
      this.liveHour < 18 ? '下午好' : '晚上好') + '，' + this.profile.name;
  }

  private sectionNotes(section: string): Note[] {
    return section === 'today' ? this.homeNotes.today : section === 'recent' ? this.homeNotes.recent : this.homeNotes.earlier;
  }

  private noteCover(note: Note): string {
    try {
      const id = note.photoIds?.[0];
      const asset = id ? this.store?.readPhoto(id) : undefined;
      return asset ? photoSource(asset) : '';
    } catch {
      return '';
    }
  }

  @Builder button(label: string, action: () => void, filled: boolean = false) {
    Button(label, { type: ButtonType.Capsule })
      .fontSize(filled ? 16 : 14)
      .fontWeight(FontWeight.Medium)
      .fontColor(filled ? this.tone().onAccent : this.tone().accent)
      .backgroundColor(filled ? this.tone().accent : this.tone().tint)
      .constraintSize({ minHeight: filled ? 46 : TAP_TARGET })
      .padding({ left: filled ? 22 : 16, right: filled ? 22 : 16 })
      .onClick(action)
  }

  @Builder dangerButton(label: string, action: () => void) {
    Button(label, { type: ButtonType.Capsule })
      .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tone().danger)
      .backgroundColor(Color.Transparent).constraintSize({ minHeight: TAP_TARGET })
      .padding({ left: 16, right: 16 }).onClick(action)
  }

  @Builder iconButton(label: string, action: () => void, caption: string = '') {
    Button(label, { type: ButtonType.Circle })
      .width(40).height(40).padding(0)
      .fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.tone().accent)
      .backgroundColor(this.tone().tint)
      .accessibilityText(caption || label)
      .onClick(action)
  }

  @Builder backButton(label: string, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 3 }) {
        Text('‹').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.tone().accent).margin({ top: -1 })
        Text(label).fontSize(15).fontColor(this.tone().accent)
      }.height(36).padding({ left: 11, right: 14 }).justifyContent(FlexAlign.Center)
        .borderRadius(18).backgroundColor(this.tone().tint)
    }.height(TAP_TARGET).padding(0).backgroundColor(Color.Transparent)
      .accessibilityText('返回' + label).onClick(action)
  }

  @Builder heading(title: string, caption: string) {
    Column({ space: 5 }) {
      Text(title).fontSize(34).fontWeight(800).fontColor(this.tone().ink).letterSpacing(-0.6)
      Text(caption).fontSize(15).fontColor(this.tone().muted).lineHeight(21)
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 2, bottom: 2 })
  }

  @Builder coverHeading(notebook: boolean) {
    Column({ space: 3 }) {
      Text(!notebook ? this.dateCaption(this.today) : this.page === 'notebook' ? '这个本子里的记录' : '按本子整理记录')
        .fontSize(12).fontColor(this.tone().muted).letterSpacing(0.6)
      Row({ space: 10 }) {
        Text(notebook ? '本子' : this.greeting()).fontSize(34).fontWeight(800).fontColor(this.tone().ink)
          .letterSpacing(-0.7)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (!notebook) {
          Button('提醒', { type: ButtonType.Capsule }).id('header-reminders').height(TAP_TARGET).fontSize(14)
            .fontWeight(FontWeight.Medium).padding({ left: 15, right: 15 }).fontColor(this.tone().accent)
            .backgroundColor(this.tone().tint).enabled(!this.busy)
            .onClick(() => this.openReminders('today'))
        } else {
          Button({ type: ButtonType.Circle }) {
            Image(this.isDark() ? $r('app.media.nav_search') : $r('app.media.nav_search_light'))
              .width(18).height(18).objectFit(ImageFit.Contain).accessibilityLevel('no')
          }.id('header-search').width(TAP_TARGET).height(TAP_TARGET).padding(0)
            .backgroundColor(this.tone().tint).borderRadius(TAP_TARGET / 2)
            .accessibilityText('搜索').onClick(() => this.navigate('search'))
        }
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder introPage() {
    Column() {
      Scroll() {
        Column() {
          Text(this.liveClock).id('cover-clock').fontFamily('serif').fontSize(68).fontColor(this.wallpaperTone().ink)
            .letterSpacing(-3.5).textShadow({ radius: 16, color: this.wallpaperTone().textShadow, offsetX: 0, offsetY: 1 })
          Text(this.coverDate()).fontSize(13).fontColor(this.wallpaperTone().ink).letterSpacing(1.3).margin({ top: 9 })
            .textShadow({ radius: 9, color: this.wallpaperTone().textShadow, offsetX: 0, offsetY: 1 })
          if (this.profile.quote) {
            Text('「' + this.profile.quote + '」').id('cover-quote').fontFamily('serif').fontSize(19).fontColor(this.wallpaperTone().ink)
              .lineHeight(31).margin({ top: 27 })
              .textShadow({ radius: 8, color: this.wallpaperTone().textShadow, offsetX: 0, offsetY: 1 })
          }
          Text('写给 ' + this.profile.name).id('cover-name').fontSize(13).fontColor(this.wallpaperTone().ink)
            .letterSpacing(0.6).margin({ top: 13 })
            .textShadow({ radius: 9, color: this.wallpaperTone().textShadow, offsetX: 0, offsetY: 1 })
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 2, bottom: 14 })
      }.width('100%').layoutWeight(1).align(Alignment.TopStart).scrollBar(BarState.Off)

      Column({ space: 8 }) {
        Text('今天 · ' + this.homeNotes.today.length.toString() + ' 条记录').fontSize(13)
          .fontColor(this.tone().muted).letterSpacing(1.2)
        if (this.homeNotes.today.length === 0) {
          Text('今天还没有记录').fontSize(15).fontColor(this.tone().ink)
        } else {
          ForEach(this.homeNotes.today.slice(0, 3), (note: Note) => {
            Row({ space: 9 }) {
              Column().width(5).height(5).borderRadius(3).backgroundColor(this.tone().accent)
              Text(this.titleFor(note)).fontSize(15).fontColor(this.tone().ink).maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            }.width('100%')
          }, (note: Note) => note.id + '-' + note.updatedAt.toString())
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
        .backgroundColor(this.tone().sheet).borderRadius(18)

      Button({ type: ButtonType.Normal }) {
        Column({ space: 2 }) {
          Text('轻点进入').fontSize(14).fontColor(this.wallpaperTone().ink).letterSpacing(2.4)
            .textShadow({ radius: 9, color: this.wallpaperTone().textShadow, offsetX: 0, offsetY: 1 })
          Text('⌄').fontSize(22).fontColor(this.wallpaperTone().ink)
            .textShadow({ radius: 9, color: this.wallpaperTone().textShadow, offsetX: 0, offsetY: 1 })
            .accessibilityLevel('no')
        }
      }.id('cover-enter').width('100%').height(61).backgroundColor(Color.Transparent).margin({ top: 7 })
        .accessibilityText('轻点进入').onClick(() => this.enterNotebook())
    }.id('notebook-cover').width('100%').height('100%').constraintSize({ maxWidth: 520 })
      .padding({ left: this.getUIContext().px2vp(this.leftInset) + 27,
        right: this.getUIContext().px2vp(this.rightInset) + 27, top: this.getUIContext().px2vp(this.topInset) + 48,
        bottom: this.getUIContext().px2vp(this.bottomInset) + 7 })
      .onClick(() => this.enterNotebook())
  }

  @Builder profilePanel(firstRun: boolean) {
    Column() {
      Scroll() {
        Column({ space: 14 }) {
          if (!firstRun) {
            this.backButton('设置', () => this.closeProfile())
          }
          this.heading(firstRun ? '进入本子' : '个人资料与封面', firstRun ?
            '给自己留个称呼。资料保存在本机，无需注册。' : '称呼和寄语会显示在封面，并随备份迁移。')
          Text('称呼').fontSize(13).fontColor(this.tone().muted).letterSpacing(0.5)
          TextInput({ text: this.profileName, placeholder: '怎么称呼你？' }).id('profile-name').height(48)
            .fontSize(17).maxLength(PROFILE_NAME_LIMIT).fontColor(this.tone().ink).placeholderColor(this.tone().muted)
            .backgroundColor(this.tone().field).borderRadius(RADIUS_FIELD).padding({ left: 14, right: 14 })
            .onChange((value: string) => this.profileName = value)
          Text('封面寄语').fontSize(13).fontColor(this.tone().muted).letterSpacing(0.5)
          TextArea({ text: this.profileQuote, placeholder: '写一句给自己的话，留空则隐藏。' }).id('profile-quote')
            .constraintSize({ minHeight: 110 }).maxLength(PROFILE_QUOTE_LIMIT).fontSize(17)
            .fontColor(this.tone().ink).placeholderColor(this.tone().muted).backgroundColor(this.tone().field)
            .borderRadius(RADIUS_FIELD).padding(14)
            .onChange((value: string) => this.profileQuote = value)
          if (this.profileError) {
            Text(this.profileError).fontSize(14).fontColor(this.tone().accent)
          }
        }.width('100%').constraintSize({ maxWidth: 540 }).padding(22).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
      Button(firstRun ? '保存并看封面' : '保存封面', { type: ButtonType.Capsule }).id('profile-save')
        .width('100%').constraintSize({ maxWidth: 496 })
        .height(48).fontColor(this.tone().onAccent).backgroundColor(this.tone().accent)
        .onClick(() => this.saveProfile())
      if (firstRun) {
        Button('先用默认封面', { type: ButtonType.Capsule }).id('profile-default').height(44)
          .fontColor(this.tone().muted).backgroundColor(Color.Transparent).onClick(() => {
            if (this.persistProfile(DEFAULT_PROFILE)) {
              this.closeProfile();
            } else {
              this.profileError = '暂时无法保存封面，请重试。';
            }
          })
      }
    }.width('100%').height('100%').backgroundColor(this.tone().paper)
      .padding({ top: this.getUIContext().px2vp(this.topInset), bottom: this.getUIContext().px2vp(this.bottomInset) + 10,
        left: this.getUIContext().px2vp(this.leftInset) + 16, right: this.getUIContext().px2vp(this.rightInset) + 16 })
      .transition(this.reveal(10))
  }

  @Builder empty(title: string, body: string) {
    Column({ space: 5 }) {
      Text(title).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.tone().ink)
      Text(body).fontSize(15).lineHeight(21).fontColor(this.tone().muted)
    }
    .alignItems(HorizontalAlign.Start).width('100%').padding(20)
    .backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
  }

  @Builder noteCard(note: Note, showCover: boolean = false) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text(this.titleFor(note)).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.tone().ink)
            .lineHeight(23).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.noteSnippet(note)) {
            Text(this.noteSnippet(note)).fontSize(15).fontColor(this.tone().muted).lineHeight(21)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (showCover && note.photoIds?.length) {
            Image(this.noteCover(note)).width('100%').height(120).objectFit(ImageFit.Cover)
              .borderRadius(RADIUS_FIELD).accessibilityText('笔记照片').margin({ top: 4 })
          }
          if (note.place) {
            Text(placeLabel(note.place)).fontSize(13).fontColor(this.tone().accent)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (note.photoIds?.length || note.items?.length) {
            Row({ space: 10 }) {
              if (note.photoIds?.length) {
                Text(note.photoIds.length.toString() + ' 张照片').fontSize(13).fontColor(this.tone().accent)
              }
              if (note.items?.length) {
                Text('清单 ' + note.items.filter((item: ChecklistItem) => item.done).length.toString() + '/' +
                  note.items.length.toString()).fontSize(13).fontColor(this.tone().accent)
              }
            }.margin({ top: 2 })
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (!showCover) {
          Text(this.shortDate(note.day)).fontSize(13).fontColor(this.tone().muted).margin({ top: 2 })
        }
      }.width('100%').padding(16)
    }
    .width('100%').constraintSize({ minHeight: 68 }).padding(0).backgroundColor(this.tone().sheet)
    .borderRadius(RADIUS_CARD).onClick(() => this.startEditor(note))
  }

  @Builder todayPage() {
    this.coverHeading(false)
    if (this.savedDraft) {
      Row({ space: 10 }) {
        Text('还有一份没写完的记录').fontSize(14).fontColor(this.tone().muted).layoutWeight(1)
        this.button('继续写', () => {
          if (this.savedDraft) {
            this.showEditor(this.savedDraft);
          }
        })
      }.width('100%').padding(14).backgroundColor(this.tone().sheet)
        .borderRadius(RADIUS_CARD)
    }
    this.homeSection('今天', 'today')
    this.homeSection('最近', 'recent')
    Text('日历').id('home-calendar').fontSize(22).fontWeight(700).fontColor(this.tone().ink)
      .letterSpacing(-0.4).width('100%').constraintSize({ minHeight: 36 })
    this.calendarPage()
  }

  @Builder homeSection(label: string, section: string) {
    Column({ space: 13 }) {
      Row({ space: 8 }) {
        Text(label).id('home-' + section).fontSize(22).fontWeight(700).fontColor(this.tone().ink)
          .letterSpacing(-0.4)
        if (this.sectionNotes(section).length > 0) {
          Text(this.sectionNotes(section).length.toString()).fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor(this.tone().muted).borderRadius(9).backgroundColor(this.tone().tint)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
        }
        Blank()
      }.width('100%').constraintSize({ minHeight: 36 })
      if (this.sectionNotes(section).length > 0) {
        ForEach(this.sectionNotes(section).slice(0, HOME_PREVIEW), (note: Note) => this.noteCard(note),
          (note: Note) => note.id + '-' + note.updatedAt.toString())
      } else if (section === 'today') {
        this.empty('今天还没有记录', '点右下角的笔，记下刚发生的小事。')
      } else {
        Text(section === 'recent' ? '最近两天没有记录' : '这几天没有记录').fontSize(15).fontColor(this.tone().muted)
          .width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
          .backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder notebookRow(id: string, name: string, count: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        SymbolGlyph(id ? $r('sys.symbol.folder_fill') : $r('sys.symbol.folder')).fontSize(24)
          .fontColor([id ? this.tone().accent : this.tone().muted]).accessibilityLevel('no')
        Column({ space: 3 }) {
          Text(name).fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.tone().ink)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(count.toString() + ' 条记录').fontSize(13).fontColor(this.tone().muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Text('›').fontSize(20).fontColor(this.tone().muted)
      }.width('100%').padding(16)
    }
    .id('notebook-' + (id || 'loose')).width('100%').padding(0).backgroundColor(this.tone().sheet)
    .borderRadius(RADIUS_CARD).accessibilityText(name + '，' + count.toString() + ' 条记录')
    .onClick(() => this.openNotebook(id))
  }

  @Builder notebookPage() {
    this.coverHeading(true)
    if (this.creatingNotebook) {
      Column({ space: 10 }) {
        TextInput({ text: this.notebookName, placeholder: '本子名字，比如「旅行」' })
          .id('notebook-name').height(48).fontSize(17).maxLength(NOTEBOOK_NAME_LIMIT)
          .fontColor(this.tone().ink).placeholderColor(this.tone().muted)
          .backgroundColor(this.tone().fieldSheet).borderRadius(RADIUS_FIELD).padding({ left: 14, right: 14 })
          .onChange((value: string) => this.notebookName = value)
        if (this.notebookError) {
          Text(this.notebookError).fontSize(14).fontColor(this.tone().accent)
        }
        Row({ space: 8 }) {
          this.button('取消', () => {
            this.creatingNotebook = false;
            this.notebookError = '';
            this.notebookName = '';
          })
          this.button('新建', () => this.createNotebook(), true)
        }.width('100%')
      }.width('100%').padding(16).backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
    } else {
      this.button('新建本子', () => {
        this.notebookName = '';
        this.notebookError = '';
        this.creatingNotebook = true;
      }, true)
    }
    Text('我的本子').fontSize(20).fontWeight(700).fontColor(this.tone().ink).letterSpacing(-0.3)
    if (this.notebooks.length === 0) {
      this.empty('还没有本子', '新建一个本子，把同一类的事放在一起，比如旅行、读书、做饭。')
    }
    ForEach(this.notebooks, (book: Notebook) => {
      this.notebookRow(book.id, book.name, this.notesIn(book.id).length)
    }, (book: Notebook) => book.id + '-' + book.name + '-' + this.notesIn(book.id).length.toString())
    this.notebookRow('', '未归本子', this.notesIn('').length)
  }

  @Builder notebookDetail() {
    Row({ space: 8 }) {
      this.backButton('本子', () => this.navigate('book'))
      Blank()
      if (this.currentNotebook) {
        this.button('改名', () => {
          this.notebookName = this.notebookTitle(this.currentNotebook);
          this.notebookError = '';
          this.renamingNotebook = true;
        })
        this.dangerButton('删除本子', () => this.askDeleteNotebook(this.currentNotebook))
      }
    }.width('100%')
    if (this.renamingNotebook) {
      Column({ space: 10 }) {
        TextInput({ text: this.notebookName, placeholder: '新的本子名字' })
          .id('notebook-rename').height(48).fontSize(17).maxLength(NOTEBOOK_NAME_LIMIT)
          .fontColor(this.tone().ink).placeholderColor(this.tone().muted)
          .backgroundColor(this.tone().fieldSheet).borderRadius(RADIUS_FIELD).padding({ left: 14, right: 14 })
          .onChange((value: string) => this.notebookName = value)
        Row({ space: 8 }) {
          this.button('取消', () => {
            this.renamingNotebook = false;
            this.notebookName = '';
          })
          this.button('保存', () => {
            this.renameNotebook(this.currentNotebook, this.notebookName);
            this.renamingNotebook = false;
            this.notebookName = '';
          }, true)
        }.width('100%')
      }.width('100%').padding(16).backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
    }
    if (this.movingNoteId) {
      Column({ space: 8 }) {
        Text('放进哪个本子？').fontSize(15).fontColor(this.tone().muted)
        ForEach(this.notebooks, (book: Notebook) => {
          this.button(book.name, () => {
            const note = this.notes.find((entry: Note) => entry.id === this.movingNoteId);
            this.movingNoteId = '';
            if (note) {
              this.moveNote(note, book.id);
            }
          })
        }, (book: Notebook) => book.id)
        this.button('取消', () => this.movingNoteId = '')
      }.width('100%').padding(16).backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
    }
    Column({ space: 5 }) {
      Text(this.notebookTitle(this.currentNotebook)).fontSize(34).fontWeight(800).fontColor(this.tone().ink)
        .letterSpacing(-0.6)
      Text(this.notesIn(this.currentNotebook).length.toString() + ' 条记录').fontSize(15)
        .fontColor(this.tone().muted).lineHeight(21)
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 2, bottom: 2 })
    if (this.currentNotebook) {
      this.button('在这个本子里记一条', () => this.startEditor(), true)
    }
    if (this.notesIn(this.currentNotebook).length === 0) {
      this.empty(this.currentNotebook ? '这个本子还是空的' : '没有未归本子的记录',
        this.currentNotebook ? '写记录时在「本子」里选它，或者在「未归本子」里把记录放进来。' : '所有记录都已经放进本子了。')
    }
    ForEach(this.notesIn(this.currentNotebook), (note: Note) => {
      Row({ space: 8 }) {
        Column() {
          this.noteCard(note)
        }.layoutWeight(1)
        Button(this.currentNotebook ? '移出' : '归入', { type: ButtonType.Capsule })
          .fontSize(13).height(36).fontColor(this.tone().accent).backgroundColor(this.tone().tint)
          .accessibilityText((this.currentNotebook ? '把《' : '把《') + this.titleFor(note) + '》' +
            (this.currentNotebook ? '移出本子' : '放进本子'))
          .onClick(() => {
            if (this.currentNotebook) {
              this.moveNote(note, '');
            } else {
              this.movingNoteId = note.id;
            }
          })
      }.width('100%').alignItems(VerticalAlign.Top)
    }, (note: Note) => note.id + '-' + note.updatedAt.toString() + '-' + (note.notebookId ?? ''))
  }

  @Builder dayCell(day: string) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 2 }) {
        Text(Number(day.slice(8, 10)).toString()).fontSize(16)
          .fontWeight(day === this.selectedDay || day === this.today ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(day === this.selectedDay ? this.tone().onAccent : day === this.today ? this.tone().accent : this.tone().ink)
        Column().width(4).height(4).borderRadius(2)
          .backgroundColor(this.notesFor(day).length > 0 ? day === this.selectedDay ? this.tone().onAccent : this.tone().accent : Color.Transparent)
      }.justifyContent(FlexAlign.Center)
    }
    .layoutWeight(1).height(TAP_TARGET).padding(0)
    .border({ width: day === this.today && day !== this.selectedDay ? 1.5 : 0, color: this.tone().accent, radius: 50 })
    .backgroundColor(day === this.selectedDay ? this.tone().accent : Color.Transparent)
    .accessibilityText(day + (this.notesFor(day).length > 0 ? '，有记录' : ''))
    .onClick(() => this.selectDay(day))
  }

  @Builder calendarPage() {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        this.iconButton('‹', () => this.selectDay(shiftMonth(this.month, -1) + '-01'), '上个月')
        Text(this.month.slice(0, 4) + ' 年 ' + Number(this.month.slice(5)).toString() + ' 月')
          .fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.tone().ink).layoutWeight(1).textAlign(TextAlign.Center)
        this.iconButton('›', () => this.selectDay(shiftMonth(this.month, 1) + '-01'), '下个月')
      }.width('100%')
      Row() {
        ForEach(WEEKDAYS, (day: string) => {
          Text(day).layoutWeight(1).textAlign(TextAlign.Center).fontSize(12).fontWeight(FontWeight.Medium)
            .height(28).fontColor(this.tone().muted)
        }, (day: string) => day)
      }.width('100%')
      ForEach(ROWS, (row: number) => {
        if (monthCells(this.month)[row * 7].slice(0, 7) <= this.month) {
          Row() {
            ForEach(monthCells(this.month).slice(row * 7, row * 7 + 7), (day: string) => {
              if (day.slice(0, 7) === this.month) {
                this.dayCell(day)
              } else {
                Blank().layoutWeight(1).height(TAP_TARGET)
              }
            }, (day: string) => day)
          }.width('100%')
        }
      }, (row: number) => row.toString())
    }.padding({ left: 10, right: 10, top: 14, bottom: 14 }).width('100%').backgroundColor(this.tone().sheet)
      .borderRadius(RADIUS_CARD)
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(this.dateCaption(this.selectedDay)).fontSize(20).fontWeight(700).fontColor(this.tone().ink)
          .letterSpacing(-0.3)
        Text(this.notesFor(this.selectedDay).length.toString() + ' 条记录').fontSize(15).fontColor(this.tone().muted)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      this.button('回到今天', () => this.selectDay(this.today))
    }.width('100%').padding({ top: 4, bottom: 2 })
    if (this.notesFor(this.selectedDay).length === 0) {
      this.empty('这一天还没有记录', '可以补记一条，也可以往前翻翻。')
    } else {
      ForEach(this.notesFor(this.selectedDay), (note: Note) => this.noteCard(note, true),
        (note: Note) => note.id + '-' + note.updatedAt.toString())
    }
  }

  @Builder searchPage() {
    this.backButton('本子', () => this.navigate('book'))
    this.heading('搜索', '用文字、清单内容或地点找回记录。')
    TextInput({ text: this.query, placeholder: '输入关键词' }).fontColor(this.tone().ink).placeholderColor(this.tone().muted)
      .fontSize(17).height(44).backgroundColor(this.tone().sheet).borderRadius(RADIUS_FIELD)
      .padding({ left: 14, right: 14 })
      .onChange((value: string) => this.query = value)
    if (searchNotes(this.notes, this.query).length === 0) {
      if (this.query.trim()) {
        this.empty('没有找到这条记录', '换一个关键词再试试。')
      } else {
        this.empty('本子还是空的', '保存第一条记录后就能在这里找到它。')
      }
    } else {
      ForEach(searchNotes(this.notes, this.query), (note: Note) => this.noteCard(note),
        (note: Note) => note.id + '-' + note.updatedAt.toString())
    }
  }

  private mapView(): MapView {
    return { zoom: this.mapZoom, centerLat: this.mapCenterLat, centerLon: this.mapCenterLon };
  }

  private focusMap(lat: number, lon: number, zoom: number): void {
    this.mapCenterLat = lat;
    this.mapCenterLon = lon;
    this.mapZoom = clampZoom(zoom);
  }

  private fitMap(): void {
    const places: Place[] = [];
    for (const note of this.notes) {
      if (note.deletedAt === 0 && note.place) {
        places.push(note.place);
      }
    }
    if (places.length === 0) {
      return;
    }
    // Notes saved by the retired world-map image carry coordinates scattered
    // across the globe. Fit the view to the cluster most places share instead.
    const lons = places.map((place: Place) => place.lon).sort((a: number, b: number) => a - b);
    const lats = places.map((place: Place) => place.lat).sort((a: number, b: number) => a - b);
    const midLon = lons[Math.floor(lons.length / 2)];
    const midLat = lats[Math.floor(lats.length / 2)];
    const near = places.filter((place: Place) =>
      Math.abs(place.lon - midLon) <= 30 && Math.abs(place.lat - midLat) <= 25);
    const focus = near.length > 0 ? near : places;
    // Fit both axes with room for markers on the edge of the viewport.
    const width = this.mapWidth > 0 ? this.mapWidth : 555;
    const height = this.mapHeight > 0 ? this.mapHeight : 308;
    const base = 10;
    const first = project(focus[0].lon, focus[0].lat, base);
    let minX = first.lon;
    let maxX = first.lon;
    let minY = first.lat;
    let maxY = first.lat;
    for (const place of focus) {
      const point = project(place.lon, place.lat, base);
      minX = Math.min(minX, point.lon);
      maxX = Math.max(maxX, point.lon);
      minY = Math.min(minY, point.lat);
      maxY = Math.max(maxY, point.lat);
    }
    const center = unproject((minX + maxX) / 2, (minY + maxY) / 2, base);
    const spanX = Math.max(1, maxX - minX);
    const spanY = Math.max(1, maxY - minY);
    const zoomX = base + Math.log(width * 0.82 / spanX) / Math.LN2;
    const zoomY = base + Math.log(height * 0.82 / spanY) / Math.LN2;
    let zoom = clampZoom(Math.min(zoomX, zoomY));
    // The estimate can be off when the surface has not been measured yet, so
    // keep stepping out until every pin is comfortably inside the viewport.
    const marginX = width * 0.06;
    const marginY = height * 0.06;
    while (zoom > MIN_ZOOM) {
      const view: MapView = { zoom: zoom, centerLat: center.lat, centerLon: center.lon };
      let fits = true;
      for (const place of focus) {
        const position = screenAt(view, width, height, place.lat, place.lon);
        if (position.lon < marginX || position.lon > width - marginX ||
          position.lat < marginY || position.lat > height - marginY) {
          fits = false;
          break;
        }
      }
      if (fits) {
        break;
      }
      zoom = zoom - 1;
    }
    this.mapCenterLat = center.lat;
    this.mapCenterLon = center.lon;
    this.mapZoom = zoom;
  }

  @Builder mapZoomButton(label: string, caption: string, action: () => void) {
    Button(label, { type: ButtonType.Circle })
      .width(32).height(32).padding(0).fontSize(17).fontWeight(FontWeight.Medium)
      .fontColor(this.tone().ink).backgroundColor(this.tone().sheet)
      .border({ width: 0.5, color: this.tone().line })
      .accessibilityText(caption).onClick(action)
  }

  @Builder mapCanvas(picker: boolean) {
    Stack({ alignContent: Alignment.TopStart }) {
        Image(this.isDark() ? $r('app.media.footprint_map') : $r('app.media.footprint_map_light'))
          .width(720).height(360).objectFit(ImageFit.Fill)
          .scale({ x: worldWidth(this.mapZoom) / 720, y: worldWidth(this.mapZoom) / 720, centerX: 0, centerY: 0 })
          .position({ x: screenAt(this.mapView(), this.mapWidth, this.mapHeight, 90, -180).lon,
            y: screenAt(this.mapView(), this.mapWidth, this.mapHeight, 90, -180).lat })
          .accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
        if (picker && this.pinpoint) {
          Column().width(18).height(18).borderRadius(9).backgroundColor(this.tone().accent)
            .border({ width: 2, color: this.tone().sheet }).hitTestBehavior(HitTestMode.None)
            .position({ x: screenAt(this.mapView(), this.mapWidth, this.mapHeight,
              this.pinpoint.lat, this.pinpoint.lon).lon, y: screenAt(this.mapView(), this.mapWidth,
              this.mapHeight, this.pinpoint.lat, this.pinpoint.lon).lat })
            .translate({ x: -9, y: -9 })
        }
        if (!picker) {
          ForEach(placeGroups(this.notes, true), (group: PlaceGroup) => {
            Button(group.notes.length.toString(), { type: ButtonType.Circle })
              .width(34).height(34).padding(0).fontSize(13).fontColor(this.tone().onAccent)
              .backgroundColor(this.tone().accent).border({ width: 2,
                color: this.activeGroup === group.key ? this.tone().ink : this.tone().onAccent })
              .accessibilityText(group.notes.length.toString() + ' 条记录，' + group.notes.map((note: Note) =>
                note.place ? placeLabel(note.place) : '').join('、'))
              .position({ x: screenAt(this.mapView(), this.mapWidth, this.mapHeight, group.lat, group.lon).lon,
                y: screenAt(this.mapView(), this.mapWidth, this.mapHeight, group.lat, group.lon).lat })
              .translate({ x: -17, y: -17 })
              .onClick(() => this.activeGroup = this.activeGroup === group.key ? '' : group.key)
          }, (group: PlaceGroup) => group.key + '-' + group.notes.map((note: Note) => note.id +
            note.updatedAt.toString()).join('-'))
        }
    }.width('100%').height('100%').clip(true)
      .onClick((event: ClickEvent) => {
        if (picker && this.mapWidth > 0 && this.mapHeight > 0) {
          this.locationRequest++;
          this.locating = false;
          const point = pointAt(this.mapView(), this.mapWidth, this.mapHeight, event.x, event.y);
          this.pinpoint = { name: this.pinpoint?.name ?? '', lat: point.lat, lon: point.lon };
          this.locationStatus = '已在地图上选点，可以填写地点名称。';
        }
      })
      .gesture(PanGesture({ fingers: 1, distance: 3 })
        .onActionStart(() => {
          this.mapDragFrom = this.mapView();
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.mapWidth <= 0 || this.mapHeight <= 0) {
            return;
          }
          const next = panBy(this.mapDragFrom, event.offsetX, event.offsetY);
          this.mapCenterLat = next.centerLat;
          this.mapCenterLon = next.centerLon;
        }))
  }

  /** Card-sized map used by the place picker. */
  @Builder mapSurface(picker: boolean) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      this.mapCanvas(picker)
      Column({ space: 8 }) {
        this.mapZoomButton('+', '放大', () => this.mapZoom = clampZoom(this.mapZoom + 1))
        this.mapZoomButton('−', '缩小', () => this.mapZoom = clampZoom(this.mapZoom - 1))
      }.margin({ right: 10, bottom: 10 })
    }.width('100%').aspectRatio(1.8).backgroundColor(this.tone().paper)
      .borderRadius(RADIUS_FIELD).clip(true)
      .onAreaChange((_previous: Area, area: Area) => {
        this.mapWidth = parseFloat(area.width.toString());
        this.mapHeight = parseFloat(area.height.toString());
      })
  }

  /** Full-bleed map behind the footprints sheet. */
  @Builder mapFullSurface() {
    Stack() {
      this.mapCanvas(false)
    }.width('100%').height('100%').backgroundColor(this.tone().paper)
      .onAreaChange((_previous: Area, area: Area) => {
        const width = parseFloat(area.width.toString());
        const height = parseFloat(area.height.toString());
        const changed = width !== this.mapWidth || height !== this.mapHeight;
        this.mapWidth = width;
        this.mapHeight = height;
        if (changed && this.page === 'footprints' && width > 0 && height > 0) {
          this.fitMap();
        }
      })
  }

  private visibleFootprints(): Note[] {
    if (!this.activeGroup) {
      return this.notes.filter((note: Note) => note.deletedAt === 0 && note.place !== undefined);
    }
    return placeGroups(this.notes, true).find((group: PlaceGroup) => group.key === this.activeGroup)?.notes ?? [];
  }

  @Builder footprintsPage() {
    Stack({ alignContent: Alignment.Bottom }) {
      this.mapFullSurface()
      Stack({ alignContent: Alignment.TopEnd }) {
        Column({ space: 8 }) {
          this.mapZoomButton('+', '放大', () => this.mapZoom = clampZoom(this.mapZoom + 1))
          this.mapZoomButton('−', '缩小', () => this.mapZoom = clampZoom(this.mapZoom - 1))
        }.margin({ right: 12, top: this.getUIContext().px2vp(this.topInset) + 12 })
      }.width('100%').height('100%').hitTestBehavior(HitTestMode.Transparent)

      Column() {
        Column().width(38).height(4).borderRadius(2).backgroundColor(this.tone().line)
          .margin({ top: 8, bottom: 8 })
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('我的足迹').fontSize(20).fontWeight(700).fontColor(this.tone().ink).letterSpacing(-0.3)
            Text(placeGroups(this.notes, true).length.toString() + ' 个地点 · ' +
              this.visibleFootprints().length.toString() + ' 条记录')
              .fontSize(13).fontColor(this.tone().muted)
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          if (this.activeGroup) {
            this.button('所有地点', () => this.activeGroup = '')
          }
          this.iconButton(this.sheetExpanded ? '⌄' : '⌃', () => {
            this.animateChange(200, () => this.sheetExpanded = !this.sheetExpanded);
          }, this.sheetExpanded ? '收起记录' : '展开记录')
        }.width('100%').padding({ left: 16, right: 12 })
        if (this.sheetExpanded) {
          Scroll() {
            Column({ space: 10 }) {
              if (this.visibleFootprints().length === 0) {
                this.empty('这里还没有地点记录', '写记录时点「地点」，就能在这里找到它。')
              }
              ForEach(this.visibleFootprints(), (note: Note) => this.noteCard(note, true),
                (note: Note) => note.id + '-' + note.updatedAt.toString())
            }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 16 })
          }.width('100%').constraintSize({ maxHeight: 340 }).scrollBar(BarState.Off).align(Alignment.Top)
        }
        Text('离线地理示意图 · 陆地轮廓来自 Natural Earth')
          .fontSize(12).fontColor(this.tone().muted).width('100%').padding({ left: 16, right: 16, top: 8, bottom: 12 })
      }
      .width('100%').backgroundColor(this.tone().sheet)
      .borderRadius({ topLeft: 22, topRight: 22 }).clip(true)
      .onAppear(() => this.fitMap())
    }.width('100%').height('100%')
  }

  @Builder placePickerPage() {
    Row({ space: 8 }) {
      this.backButton('返回', () => this.closePlacePicker())
      Text('地点').fontSize(20).fontWeight(700).fontColor(this.tone().ink).layoutWeight(1).letterSpacing(-0.3)
      Button('使用此地点', { type: ButtonType.Capsule })
        .fontColor(this.tone().onAccent).fontSize(15).height(TAP_TARGET).backgroundColor(this.tone().accent)
        .enabled(this.pinpoint !== undefined).onClick(() => this.commitPlace(this.pinpoint))
    }.width('100%').padding({ left: 12, right: 16, top: 4, bottom: 4 })
    Scroll() {
      Column({ space: 13 }) {
        Text('在地图上点一个大致位置，或添加设备当前的位置。').fontSize(14).fontColor(this.tone().muted).lineHeight(22)
        this.mapSurface(true)
        Text('离线地理示意图 · 拖动查看，轻点选点').fontSize(12).fontColor(this.tone().muted)
        this.button('使用当前位置', () => this.useLocation())
        if (this.locationStatus) {
          Text(this.locationStatus).fontSize(14).fontColor(this.tone().accent).lineHeight(22)
        }
        if (this.pinpoint) {
          Text(this.pinpoint.lat.toFixed(2) + '°, ' + this.pinpoint.lon.toFixed(2) + '°')
            .fontSize(14).fontColor(this.tone().muted)
          TextInput({ text: this.pinpoint.name, placeholder: '地点名称（选填）' })
            .fontColor(this.tone().ink).placeholderColor(this.tone().muted).fontSize(17).height(44).maxLength(PLACE_NAME_LIMIT)
            .backgroundColor(this.tone().sheet).borderRadius(RADIUS_FIELD).padding({ left: 14, right: 14 })
            .onChange((value: string) => {
              if (this.pinpoint) {
                this.pinpoint = { name: value, lat: this.pinpoint.lat, lon: this.pinpoint.lon };
              }
            })
        }
        if (this.draft.place) {
          this.button('移除地点', () => this.commitPlace(undefined))
        }
      }.width('100%').constraintSize({ maxWidth: 620 }).alignItems(HorizontalAlign.Start).padding(16)
    }.width('100%').layoutWeight(1).align(Alignment.Top)
      .onAppear(() => {
        if (this.pinpoint) {
          this.focusMap(this.pinpoint.lat, this.pinpoint.lon, MAX_ZOOM);
        }
      })
  }

  @Builder settingsRow(label: string, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row() {
        Text(label).fontSize(17).fontColor(this.tone().ink).layoutWeight(1)
        Text('›').fontSize(18).fontColor(this.tone().muted).margin({ top: -1 })
      }.width('100%').padding({ left: 16, right: 16, top: 13, bottom: 13 })
    }.width('100%').constraintSize({ minHeight: 50 }).padding(0).backgroundColor(Color.Transparent)
      .enabled(!this.busy).onClick(action)
  }

  @Builder sectionLabel(text: string) {
    Text(text).fontSize(13).fontColor(this.tone().muted).letterSpacing(0.5)
      .width('100%').padding({ left: 4, top: 6 })
  }

  @Builder dataPage() {
    this.backButton('今天', () => this.navigate('today'))
    this.heading('设置', '小八的生活本')
    Row({ space: 12 }) {
      Image($r('app.media.app_icon_splash')).width(40).height(40).accessibilityLevel('no')
      Text('本应用包含 AI 生成的图片素材。').id('ai-image-disclosure').fontSize(14)
        .fontColor(this.tone().ink).lineHeight(22).layoutWeight(1)
    }.width('100%').padding(12).backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP)
    Column() {
      this.settingsRow('通知提醒', () => this.openReminders('data'))
      Divider().color(this.tone().line).strokeWidth(0.5).margin({ left: 16, right: 16 })
      this.settingsRow('个人资料与封面', () => this.openProfile())
      Divider().color(this.tone().line).strokeWidth(0.5).margin({ left: 16, right: 16 })
      this.settingsRow('隐私政策', () => this.openPrivacy())
    }.width('100%').backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP).clip(true)
    this.sectionLabel('外观')
    this.appearancePanel()
    this.sectionLabel('数据')
    Column() {
      this.settingsRow('导出备份', () => this.saveBackup())
      Divider().color(this.tone().line).strokeWidth(0.5).margin({ left: 16, right: 16 })
      this.settingsRow('从备份恢复', () => this.chooseBackup())
      Divider().color(this.tone().line).strokeWidth(0.5).margin({ left: 16, right: 16 })
      this.settingsRow('回收站', () => this.navigate('trash'))
    }.width('100%').backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP).clip(true)
    this.empty('备份文件可直接打开', '导出的是明文 JSON，包含封面资料、固定壁纸、记录、照片、清单、地点、回收站和草稿。请妥善保管。')
    if (this.busy) {
      Text('正在处理文件…').fontSize(14).fontColor(this.tone().muted)
    }
  }

  private openPrivacy(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.readingPrivacy = true;
  }

  @Builder privacyPrompt() {
    Scroll() {
      Column({ space: 16 }) {
        Text('隐私政策').fontSize(25).fontWeight(FontWeight.Bold).fontColor(this.tone().ink)
        Text('使用小八的生活本前，请阅读隐私政策。封面资料、笔记、照片和足迹保存在本机。定位只在主动添加当前位置时使用。')
          .fontSize(16).lineHeight(25).fontColor(this.tone().muted)
        Button('查看完整隐私政策', { type: ButtonType.Capsule }).id('privacy-read')
          .fontSize(16).fontColor(this.tone().accent).backgroundColor(this.tone().tint)
          .constraintSize({ minHeight: TAP_TARGET }).onClick(() => this.openPrivacy())
        if (this.privacyError) {
          Text(this.privacyError).fontSize(14).fontColor(this.tone().danger)
        }
        Row({ space: 12 }) {
          Button('不同意', { type: ButtonType.Capsule }).id('privacy-decline')
            .layoutWeight(1).constraintSize({ minHeight: 48 }).fontSize(16)
            .fontColor(this.tone().ink).backgroundColor(this.tone().tint).enabled(!this.savingPrivacy)
            .onClick(() => {
              this.context().terminateSelf().catch(() => this.privacyError = '你可以按返回键退出。');
            })
          Button('同意', { type: ButtonType.Capsule }).id('privacy-accept')
            .layoutWeight(1).constraintSize({ minHeight: 48 }).fontSize(16)
            .fontColor(this.tone().onAccent).backgroundColor(this.tone().accent).enabled(!this.savingPrivacy)
            .onClick(() => this.setPrivacyConsent(true))
        }.width('100%')
      }.id('privacy-prompt').width('100%').constraintSize({ maxWidth: 440 }).alignItems(HorizontalAlign.Start)
        .backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP).padding(24)
    }.width('100%').height('100%').align(Alignment.Center)
      .padding({ left: this.getUIContext().px2vp(this.leftInset) + 20,
        right: this.getUIContext().px2vp(this.rightInset) + 20,
        top: this.getUIContext().px2vp(this.topInset) + 12, bottom: this.getUIContext().px2vp(this.bottomInset) + 12 })
  }

  @Builder privacyPage() {
    Scroll() {
      Column({ space: 12 }) {
        this.backButton('返回', () => this.readingPrivacy = false)
        this.heading('隐私政策', '小八的生活本')
        if (PUBLISHER_NAME && PRIVACY_EMAIL) {
          this.empty('运营者与联系方式', PUBLISHER_NAME + '\n' + PRIVACY_EMAIL)
        }
        ForEach(PRIVACY_SECTIONS, (section: PrivacySection) => {
          this.empty(section.title, section.text)
        }, (section: PrivacySection) => section.title)
        if (this.privacyAccepted) {
          Button('撤回同意', { type: ButtonType.Capsule }).id('privacy-withdraw')
            .fontSize(15).fontColor(this.tone().danger).backgroundColor(this.tone().tint)
            .constraintSize({ minHeight: TAP_TARGET }).enabled(!this.savingPrivacy)
            .onClick(() => {
              this.getUIContext().showAlertDialog({
                title: '撤回对隐私政策的同意？',
                message: '应用会退出，已保存的本机记录会保留。',
                primaryButton: { value: '取消', action: () => {} },
                secondaryButton: { value: '撤回同意', action: () => this.setPrivacyConsent(false) }
              });
            })
          if (this.privacyError) {
            Text(this.privacyError).fontSize(14).fontColor(this.tone().danger)
          }
        }
      }.width('100%').constraintSize({ maxWidth: 540 }).padding(18).alignItems(HorizontalAlign.Start)
    }.width('100%').height('100%').align(Alignment.Top).backgroundColor(this.tone().paper)
      .padding({ top: this.getUIContext().px2vp(this.topInset), bottom: this.getUIContext().px2vp(this.bottomInset) })
  }

  @Builder appearanceChoice(label: string, mode: AppearanceMode) {
    Button(label, { type: ButtonType.Normal }).id('appearance-' + mode)
      .height(34).layoutWeight(1).padding({ left: 3, right: 3 }).fontSize(13)
      .fontWeight(this.appearance.mode === mode ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.appearance.mode === mode ? this.tone().ink : this.tone().muted)
      .backgroundColor(this.appearance.mode === mode ? this.tone().elevated : Color.Transparent)
      .borderRadius(8)
      .onClick(() => this.changeAppearance(mode, this.appearance.automatic, this.appearance.reduceMotion))
  }

  @Builder appearancePanel() {
    Column({ space: 12 }) {
      Text('深浅模式').fontSize(17).fontColor(this.tone().ink)
      Row({ space: 0 }) {
        this.appearanceChoice('深色', 'dark')
        this.appearanceChoice('浅色', 'light')
        this.appearanceChoice('跟随系统', 'system')
      }.width('100%').height(40).padding(3).backgroundColor(this.tone().tint).borderRadius(RADIUS_GROUP)
      Divider().color(this.tone().line).strokeWidth(0.5)
      Row({ space: 12 }) {
        Image(this.wallpaper().photo).width(46).height(50).objectFit(ImageFit.Cover).borderRadius(8)
          .accessibilityLevel('no')
        Column({ space: 3 }) {
          Text('壁纸').fontSize(17).fontColor(this.tone().ink)
          Text(this.wallpaper().name).id('appearance-wallpaper-name').fontSize(13).fontColor(this.tone().muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        this.button('挑壁纸', () => {
          this.wallpaperError = '';
          this.animateChange(180, () => this.choosingWallpaper = true);
        })
      }.width('100%')
      Divider().color(this.tone().line).strokeWidth(0.5)
      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Text('壁纸自动切换').fontSize(17).fontColor(this.tone().ink)
          Text(this.profile.wallpaper ? '当前使用固定壁纸' : '下次启动或跨天时换一张').fontSize(13).fontColor(this.tone().muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.appearance.automatic && !this.profile.wallpaper }).id('appearance-automatic')
          .selectedColor(this.tone().accent).accessibilityText('壁纸自动切换')
          .onChange((enabled: boolean) => this.toggleWallpaperRotation(enabled))
      }.width('100%').constraintSize({ minHeight: TAP_TARGET })
      Divider().color(this.tone().line).strokeWidth(0.5)
      Row({ space: 12 }) {
        Text('减少动效').fontSize(17).fontColor(this.tone().ink).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.appearance.reduceMotion }).id('appearance-reduce-motion')
          .selectedColor(this.tone().accent).accessibilityText('减少动效')
          .onChange((enabled: boolean) => this.changeAppearance(this.appearance.mode, this.appearance.automatic, enabled))
      }.width('100%').constraintSize({ minHeight: TAP_TARGET })
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
      .backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP)
  }

  @Builder wallpaperRow(items: Wallpaper[]) {
    Row({ space: 9 }) {
      ForEach(items, (item: Wallpaper) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 8 }) {
            Image(item.photo).width('100%').height(125).objectFit(ImageFit.Cover).borderRadius(8)
              .accessibilityLevel('no')
            Text(item.name).fontSize(13).fontColor(this.tone().ink).maxLines(1)
            Text(this.wallpaper().id === item.id ? (this.profile.wallpaper ? '已固定' : '当前使用') : '选用')
              .fontSize(12).fontColor(this.wallpaper().id === item.id ? this.tone().accent : this.tone().muted)
          }.width('100%').padding(7)
        }.id('wallpaper-' + item.id).layoutWeight(1).padding(0)
          .backgroundColor(this.wallpaper().id === item.id ? this.tone().tint : this.tone().sheet)
          .borderRadius(RADIUS_GROUP)
          .accessibilityText(item.name + (this.profile.wallpaper === item.id ? '，已固定' : ''))
          .onClick(() => this.chooseWallpaper(item.id))
      }, (item: Wallpaper) => item.id)
    }.width('100%')
  }

  @Builder wallpaperPanel() {
    Scroll() {
      Column({ space: 14 }) {
        this.backButton('设置', () => this.animateChange(170, () => this.choosingWallpaper = false))
        this.heading('挑一张壁纸', '用手机里的照片，或者从下面挑一张内置的。')
        if (this.readCoverWallpaper()) {
          Row({ space: 12 }) {
            Image(this.wallpaper().photo).width(58).height(88).objectFit(ImageFit.Cover)
              .borderRadius(RADIUS_FIELD).accessibilityLevel('no')
            Column({ space: 4 }) {
              Text(this.profile.wallpaper === CUSTOM_WALLPAPER ? '正在使用' : '相册照片').fontSize(17)
                .fontColor(this.tone().ink)
              Text(this.profile.wallpaper === CUSTOM_WALLPAPER ? '封面用的是这张' : '点下方按钮换回这张')
                .fontSize(13).fontColor(this.tone().muted)
              Row({ space: 8 }) {
                if (this.profile.wallpaper !== CUSTOM_WALLPAPER) {
                  this.button('用它', () => this.chooseWallpaper(CUSTOM_WALLPAPER))
                }
              }
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%').padding(12).backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP)
        }
        this.button(this.readCoverWallpaper() ? '从相册换一张' : '从相册选一张',
          () => this.pickCoverWallpaper(), true)
        Text('内置壁纸').fontSize(13).fontColor(this.tone().muted).letterSpacing(0.5)
        this.wallpaperRow(DARK_WALLPAPERS)
        this.wallpaperRow(LIGHT_WALLPAPERS)
        if (this.wallpaperError) {
          Text(this.wallpaperError).fontSize(13).fontColor(this.tone().accent)
        }
        Row({ space: 8 }) {
          this.button('随机换一张', () => {
            if (!this.profile.wallpaper || this.chooseWallpaper()) {
              this.setAppearance(nextWallpaper(this.appearance, this.isDark()));
            }
          })
          this.button('开启自动换图', () => this.toggleWallpaperRotation(true))
        }.width('100%')
      }.width('100%').constraintSize({ maxWidth: 540 }).padding(18).alignItems(HorizontalAlign.Start)
    }.width('100%').height('100%').align(Alignment.Top).backgroundColor(this.tone().paper)
      .padding({ top: this.getUIContext().px2vp(this.topInset), bottom: this.getUIContext().px2vp(this.bottomInset),
        left: this.getUIContext().px2vp(this.leftInset), right: this.getUIContext().px2vp(this.rightInset) })
      .transition(this.reveal(10))
  }

  @Builder remindersPage() {
    this.backButton(this.reminderBackPage === 'today' ? '今天' : '设置', () => this.navigate(this.reminderBackPage))
    this.heading('提醒', '到点系统提醒你，不用一直开着本子。')
    if (!this.busy && !this.calendarAllowed) {
      Button('允许日历权限', { type: ButtonType.Capsule }).height(TAP_TARGET)
        .fontSize(15).fontColor(this.tone().accent).backgroundColor(this.tone().tint).onClick(() => this.openReminderPermissions())
    }
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Column({ space: 4 }) {
          Text('每天记一下').fontSize(17).fontColor(this.tone().ink)
          Text(this.schedules.some((item: ScheduledReminder) => !item.owner) ?
            '每天 ' + clockText(new Date(this.schedules.find((item: ScheduledReminder) => !item.owner)?.at ?? 0)) :
            '还没开启')
            .fontSize(14).fontColor(this.tone().muted)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.schedules.some((item: ScheduledReminder) => !item.owner) })
          .id('reminder-daily-toggle').enabled(!this.busy)
          .selectedColor(this.tone().accent)
          .onChange((enabled: boolean) => {
            const on = this.schedules.some((item: ScheduledReminder) => !item.owner);
            if (enabled === on) {
              return;
            }
            if (enabled) {
              this.editReminder('');
            } else {
              this.cancelReminderFor('');
            }
          })
      }.width('100%').padding({ left: 16, right: 16, top: 13, bottom: 13 })
    }.width('100%').backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
    Row({ space: 8 }) {
      Text('笔记提醒').fontSize(20).fontWeight(700).fontColor(this.tone().ink).letterSpacing(-0.3).layoutWeight(1)
      if (this.schedules.filter((item: ScheduledReminder) => Boolean(item.owner)).length > 0) {
        Text(this.schedules.filter((item: ScheduledReminder) => Boolean(item.owner)).length.toString())
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.tone().muted)
          .borderRadius(9).backgroundColor(this.tone().tint).padding({ left: 7, right: 7, top: 2, bottom: 2 })
      }
    }.width('100%').constraintSize({ minHeight: 36 })
    if (!this.busy && this.schedules.filter((item: ScheduledReminder) => Boolean(item.owner)).length === 0) {
      this.empty('还没有单条提醒', '写笔记时点「日期与提醒」，就能给这一条定个时间。')
    }
    ForEach(this.schedules.filter((item: ScheduledReminder) => Boolean(item.owner)), (item: ScheduledReminder) => {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 4 }) {
            Text(this.reminderName(item.owner)).fontSize(17).fontColor(this.tone().ink)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.reminderWhen(item.at))
              .fontSize(14).fontColor(item.at <= Date.now() ? this.tone().muted : this.tone().accent)
          }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, top: 13, bottom: 13 })
        }.layoutWeight(1).padding(0).backgroundColor(Color.Transparent).enabled(!this.busy)
          .onClick(() => this.editReminder(item.owner))
        Button('取消', { type: ButtonType.Capsule }).height(34).fontSize(13)
          .fontColor(this.tone().muted).backgroundColor(this.tone().fieldSheet)
          .enabled(!this.busy).accessibilityText('取消这条提醒')
          .onClick(() => {
            this.cancelReminderFor(item.owner);
          })
      }.width('100%').backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
        .padding({ right: 10 })
    }, (item: ScheduledReminder) => item.owner + '-' + item.at.toString())
    if (this.reminderError) {
      Text(this.reminderError).fontSize(15).fontColor(this.tone().danger).lineHeight(22)
    }
    Column({ space: 10 }) {
      Text('没收到通知？').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.tone().ink)
      Text('系统日历负责发送提醒。请在手机设置的通知管理中找到「日历」，确认允许通知、横幅和锁屏显示。').fontSize(13)
        .fontColor(this.tone().muted).lineHeight(20)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
      .backgroundColor(this.tone().fieldSheet).borderRadius(RADIUS_GROUP)
  }

  @Builder reminderEditorPage() {
    Row() {
      this.backButton('返回', () => this.closeReminder())
    }.width('100%').padding({ left: 12, right: 16, top: 4, bottom: 4 })
    Scroll() {
      Column({ space: 16 }) {
        if (this.reminderOwner) {
          this.heading('定时提醒', '选择一个日期和时间，到点提醒一次。')
        } else {
          this.heading('每天提醒', '选择一个时间，每天提醒你记一下。')
        }
        if (this.reminderOwner) {
          Text(this.reminderName(this.reminderOwner)).fontSize(17).fontColor(this.tone().ink)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Button('日期 · ' + this.reminderDay, { type: ButtonType.Capsule }).height(46)
            .fontColor(this.tone().accent).fontSize(16).backgroundColor(this.tone().tint).enabled(!this.busy)
            .onClick(() => this.chooseReminderDay())
        }
        Button('时间 · ' + this.reminderHour.toString().padStart(2, '0') + ':' +
          this.reminderMinute.toString().padStart(2, '0'), { type: ButtonType.Capsule }).height(46)
          .fontColor(this.tone().accent).fontSize(16).backgroundColor(this.tone().tint).enabled(!this.busy)
          .onClick(() => this.chooseReminderClock())
        this.empty('系统通知', '到点由系统日历发出通知，即使没打开本子也能收到。日历只保存通用标题、提醒时间、重复规则和本机记录标识。')
        Button(this.busy ? '正在处理…' : '保存提醒', { type: ButtonType.Capsule })
          .width('100%').height(48).fontColor(this.tone().onAccent).fontSize(16).backgroundColor(this.tone().accent)
          .enabled(!this.busy).onClick(() => this.saveReminder())
        if (this.schedules.some((entry: ScheduledReminder) => entry.owner === this.reminderOwner)) {
          Button('取消这条提醒', { type: ButtonType.Capsule }).height(44).fontColor(this.tone().accent).backgroundColor(this.tone().tint)
            .enabled(!this.busy).onClick(() => this.cancelReminder())
        }
        if (this.reminderError) {
          Text(this.reminderError).fontSize(14).fontColor(this.tone().accent).lineHeight(22)
        }
        if (!this.calendarAllowed) {
          Button('允许日历权限', { type: ButtonType.Capsule }).height(44)
            .fontColor(this.tone().accent).backgroundColor(this.tone().tint).enabled(!this.busy).onClick(() => this.openReminderPermissions())
        }
      }.width('100%').constraintSize({ maxWidth: 620 }).alignItems(HorizontalAlign.Start).padding(16)
    }.width('100%').layoutWeight(1).align(Alignment.Top)
  }

  @Builder trashPage() {
    this.backButton('设置', () => this.navigate('data'))
    this.heading('回收站', '恢复后回到原来的日期。内容在这里保留到手动删除。')
    if (!this.notes.some((note: Note) => note.deletedAt > 0)) {
      this.empty('回收站是空的', '移进来的记录会出现在这里。')
    }
    ForEach(this.notes.filter((note: Note) => note.deletedAt > 0), (note: Note) => {
      Column({ space: 10 }) {
        Text(this.titleFor(note)).fontColor(this.tone().ink).fontSize(17).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('原日期 ' + note.day).fontColor(this.tone().muted).fontSize(13)
        Row({ space: 9 }) {
          this.button('恢复', () => this.changeTrash(note, 'restore'), true)
          this.dangerButton('彻底删除', () => {
            this.getUIContext().showAlertDialog({
              title: '彻底删除这条记录？', message: '删除后只能从已有的备份找回。',
              primaryButton: { value: '取消', action: () => {} },
              secondaryButton: { value: '彻底删除', action: () => this.changeTrash(note, 'purge') }
            });
          })
        }
      }.alignItems(HorizontalAlign.Start).padding(16).width('100%').backgroundColor(this.tone().sheet).borderRadius(RADIUS_CARD)
    }, (note: Note) => note.id)
  }

  private dockSelected(destination: string): boolean {
    if (destination === 'today') {
      return this.page === 'today';
    }
    if (destination === 'data') {
      return this.page === 'data' || this.page === 'reminders' || this.page === 'trash';
    }
    if (destination === 'footprints') {
      return this.page === 'footprints';
    }
    return this.page === 'book' || this.page === 'notebook' || this.page === 'search';
  }

  private dockSymbol(destination: string): Resource {
    const active = this.dockSelected(destination);
    if (destination === 'today') {
      return active ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
    }
    if (destination === 'data') {
      return active ? $r('sys.symbol.gearshape_fill') : $r('sys.symbol.gearshape');
    }
    if (destination === 'footprints') {
      return $r('sys.symbol.map');
    }
    return active ? $r('sys.symbol.notepad_fill') : $r('sys.symbol.notepad');
  }

  @Builder dockTab(label: string, destination: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 6 }) {
        SymbolGlyph(this.dockSymbol(destination)).fontSize(DOCK_ICON)
          .fontColor([this.dockSelected(destination) ? this.tone().ink : this.tone().muted])
          .accessibilityLevel('no')
        Text(label).fontSize(DOCK_LABEL).fontWeight(this.dockSelected(destination) ? 600 : 400)
          .fontColor(this.dockSelected(destination) ? this.tone().ink : this.tone().muted)
      }.height(DOCK_HEIGHT - 8).padding({ left: 10, right: 10 })
        .justifyContent(FlexAlign.Center).borderRadius((DOCK_HEIGHT - 8) / 2)
        .backgroundColor(this.dockSelected(destination) ? this.tone().dockActive : Color.Transparent)
    }.id('nav-' + destination).height(DOCK_HEIGHT - 8).layoutWeight(1).padding(0)
      .backgroundColor(Color.Transparent).accessibilityText(label).enabled(!this.busy)
      .onClick(() => this.navigate(destination))
  }

  @Builder mainDock() {
    Row({ space: 2 }) {
      this.dockTab('今天', 'today')
      this.dockTab('本子', 'book')
      this.dockTab('足迹', 'footprints')
      this.dockTab('设置', 'data')
    }.id('notebook-bottom-nav').width('86%').constraintSize({ maxWidth: 380 })
      .height(DOCK_HEIGHT).padding(4)
      .backgroundColor(this.tone().dock)
      .backgroundBlurStyle(DOCK_BLUR, { colorMode: this.isDark() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .borderRadius(DOCK_HEIGHT / 2)
      .border({ width: 0.5, color: this.tone().line })
      .margin({ bottom: Math.max(24, this.getUIContext().px2vp(this.bottomInset) - 2) })
      .accessibilityLevel(this.editing || this.hasSecondaryPanel() ? 'no-hide-descendants' : 'auto')
  }

  private showComposeFab(): boolean {
    // The floating pen would sit on top of the 移出/归入 buttons inside a notebook,
    // so that page gets its own button instead.
    return this.page === 'today' || this.page === 'book' || this.page === 'search';
  }

  @Builder composeFab() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.square_and_pencil')).fontSize(24).fontColor([Color.White])
        .accessibilityLevel('no')
    }.id('nav-compose').width(FAB_SIZE).height(FAB_SIZE).padding(0)
      .backgroundColor(this.isDark() ? '#2EFFFFFF' : '#26000000')
      .backgroundBlurStyle(DOCK_BLUR, { colorMode: this.isDark() ? ThemeColorMode.DARK : ThemeColorMode.LIGHT })
      .accessibilityText('记一下').enabled(!this.busy).onClick(() => this.startEditor())
      .margin({ right: 22, bottom: 10 })
      .accessibilityLevel(this.editing || this.hasSecondaryPanel() ? 'no-hide-descendants' : 'auto')
  }

  @Builder photoEditor() {
    Column({ space: 9 }) {
      Row({ space: 8 }) {
        Text('照片').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.tone().ink).layoutWeight(1)
        Text((this.draft.photoIds?.length ?? 0).toString() + '/' + PHOTOS_PER_NOTE.toString())
          .fontSize(13).fontColor(this.tone().muted)
      }.width('100%')
      if (this.editorPhotos.length > 0) {
        Scroll() {
          Row({ space: 10 }) {
            ForEach(this.editorPhotos, (asset: PhotoAsset, index: number) => {
              Column() {
                Image(photoSource(asset)).width(104).height(92).objectFit(ImageFit.Cover).borderRadius(12)
                  .accessibilityText('第 ' + (index + 1).toString() + ' 张照片，查看大图')
                  .onClick(() => {
                    if (!this.busy) {
                      this.animateChange(180, () => this.previewPhoto = asset.id);
                    }
                  })
              }
            }, (asset: PhotoAsset) => asset.id)
          }
        }.width('100%').scrollable(ScrollDirection.Horizontal).align(Alignment.Start).scrollBar(BarState.Off)
      }
      if ((this.draft.photoIds?.length ?? 0) < PHOTOS_PER_NOTE) {
        Row({ space: 8 }) {
          Button('从相册选', { type: ButtonType.Capsule }).fontSize(15).height(TAP_TARGET).fontColor(this.tone().accent)
            .backgroundColor(this.tone().tint).enabled(!this.busy).onClick(() => this.addPhotos(false))
          Button('拍照', { type: ButtonType.Capsule }).fontSize(15).height(TAP_TARGET).fontColor(this.tone().accent)
            .backgroundColor(this.tone().tint).enabled(!this.busy).onClick(() => this.addPhotos(true))
        }.width('100%')
        Button('拍照并记录地点', { type: ButtonType.Capsule }).fontSize(15).height(TAP_TARGET).fontColor(this.tone().accent)
          .backgroundColor(this.tone().tint).enabled(!this.busy).onClick(() => this.addPhotos(true, true))
      }
      if (this.busy) {
        Text('正在处理照片…').fontSize(13).fontColor(this.tone().muted)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
      .backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP)
  }

  @Builder photoPreviewPage() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        this.backButton('返回', () => this.closePhotoPreview())
        Text('照片').fontSize(20).fontWeight(700).fontColor(this.tone().ink).layoutWeight(1).letterSpacing(-0.3)
        this.button('移除照片', () => this.confirmRemovePhoto(this.previewPhoto))
      }.width('100%')
      if (this.editorError) {
        Text(this.editorError).fontSize(15).fontColor(this.tone().accent)
      }
      ForEach(this.editorPhotos.filter((asset: PhotoAsset) => asset.id === this.previewPhoto), (asset: PhotoAsset) => {
        Image(photoSource(asset)).width('100%').layoutWeight(1).objectFit(ImageFit.Contain)
          .backgroundColor(this.tone().field).borderRadius(RADIUS_CARD).accessibilityText('笔记照片大图')
      }, (asset: PhotoAsset) => asset.id)
    }.width('100%').layoutWeight(1).padding(16)
  }

  @Builder checklistEditor() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('清单').fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.tone().ink).layoutWeight(1)
        Text((this.draft.items ?? []).filter((item: ChecklistItem) => item.done && item.text.trim()).length.toString() +
          ' / ' + (this.draft.items ?? []).filter((item: ChecklistItem) => item.text.trim().length > 0).length.toString())
          .fontSize(13).fontColor(this.tone().muted)
      }.width('100%')
      ForEach(this.draft.items ?? [], (item: ChecklistItem) => {
        Row({ space: 4 }) {
          Checkbox({ name: item.id, group: 'note-items' }).width(42).height(TAP_TARGET)
            .select(item.done).selectedColor(this.tone().accent)
            .accessibilityText('完成清单项')
            .enabled(!this.busy).onChange((checked: boolean) => this.updateChecklistItem(item.id, undefined, checked))
          TextInput({ text: item.text, placeholder: '写一项要做的事' }).layoutWeight(1).height(TAP_TARGET)
            .fontSize(16).fontColor(this.tone().ink).placeholderColor(this.tone().muted)
            .backgroundColor(this.tone().paper).borderRadius(8)
            .maxLength(CHECKLIST_TEXT_LIMIT).enabled(!this.busy)
            .onChange((value: string) => this.updateChecklistItem(item.id, value))
          Button('移除', { type: ButtonType.Capsule }).fontSize(13).height(TAP_TARGET).fontColor(this.tone().accent)
            .backgroundColor(Color.Transparent).enabled(!this.busy).onClick(() => {
              this.changeChecklist((this.draft.items ?? []).filter((entry: ChecklistItem) => entry.id !== item.id));
            })
        }.width('100%')
      }, (item: ChecklistItem) => item.id)
      Button('添加清单项', { type: ButtonType.Capsule }).fontSize(15).height(TAP_TARGET).fontColor(this.tone().accent)
        .backgroundColor(this.tone().tint).enabled(!this.busy && (this.draft.items?.length ?? 0) < CHECKLIST_LIMIT)
        .onClick(() => this.addChecklistItem())
    }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
      .backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP)
  }

  @Builder editorToolButton(label: string, tool: string) {
    Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(TAP_TARGET).padding({ left: 4, right: 4 })
      .fontSize(13).fontWeight(FontWeight.Medium)
      .fontColor(this.editorTool === tool ? this.tone().accent : this.tone().muted)
      .backgroundColor(this.editorTool === tool ? this.tone().tint : this.tone().fieldSheet)
      .enabled(!this.busy).onClick(() => {
        this.getUIContext().getFocusController().clearFocus();
        this.animateChange(155, () => this.editorTool = this.editorTool === tool ? '' : tool);
      })
  }

  @Builder notebookPicker() {
    Column({ space: 8 }) {
      Text(this.draft.notebookId ? '现在放在「' + this.notebookTitle(this.draft.notebookId) + '」' : '还没放进本子')
        .fontSize(15).fontColor(this.tone().muted)
      if (this.notebooks.length === 0) {
        Text('还没有本子。到「本子」页新建一个，就能把记录归到一起。').fontSize(14).fontColor(this.tone().muted)
          .lineHeight(20)
      }
      ForEach(this.notebooks, (book: Notebook) => {
        Button(book.name, { type: ButtonType.Capsule }).width('100%').height(TAP_TARGET).fontSize(15)
          .fontColor(this.draft.notebookId === book.id ? this.tone().onAccent : this.tone().ink)
          .backgroundColor(this.draft.notebookId === book.id ? this.tone().accent : this.tone().fieldSheet)
          .enabled(!this.busy).onClick(() => this.changeDraftNotebook(book.id))
      }, (book: Notebook) => book.id + '-' + (this.draft.notebookId === book.id ? 'on' : 'off'))
      if (this.draft.notebookId) {
        this.button('不放进本子', () => this.changeDraftNotebook(''))
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(14)
      .backgroundColor(this.tone().sheet).borderRadius(RADIUS_GROUP)
  }

  @Builder editorDetailButton(place: boolean) {
    Button(place ? (this.draft.place ? '地点 · ' + placeLabel(this.draft.place) : '添加地点') :
      this.draft.day + '  更改日期', { type: ButtonType.Capsule })
      .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.tone().accent).backgroundColor(this.tone().tint)
      .constraintSize({ minHeight: TAP_TARGET }).padding({ left: 18, right: 18 }).enabled(!this.busy)
      .onClick(() => {
        if (place) {
          this.openPlacePicker();
        } else {
          this.pickDay();
        }
      })
  }

  @Builder editorPage() {
    Column().width(36).height(4).backgroundColor(this.tone().line).borderRadius(2).margin({ top: 10, bottom: 10 })
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(this.draft.id ? '编辑记录' : '记一下').fontColor(this.tone().ink).fontSize(22).fontWeight(700)
          .letterSpacing(-0.4)
        Text(this.dateCaption(this.draft.day)).fontSize(13).fontColor(this.tone().muted)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      this.button('收起', () => this.closeEditor())
    }.width('100%').padding({ bottom: 12 })
    Scroll() {
      Column({ space: 10 }) {
        TextInput({ text: this.draft.title, placeholder: '标题（选填）' })
          .fontColor(this.tone().ink).placeholderColor(this.tone().muted).fontSize(17).maxLength(TITLE_LIMIT).height(48)
          .backgroundColor(this.tone().fieldSheet).borderRadius(RADIUS_FIELD).padding({ left: 14, right: 14 })
          .onChange((value: string) => this.changeDraft(this.draft.day, value, this.draft.body))
        TextArea({ text: this.draft.body, placeholder: '这一刻，记点什么…' })
          .fontColor(this.tone().ink).placeholderColor(this.tone().muted).fontSize(17).lineHeight(24).maxLength(BODY_LIMIT)
          .constraintSize({ minHeight: 132 }).backgroundColor(this.tone().fieldSheet).borderRadius(RADIUS_FIELD)
          .padding(14)
          .onChange((value: string) => this.changeDraft(this.draft.day, this.draft.title, value))
        Row({ space: 6 }) {
          this.editorToolButton('清单', 'checklist')
          this.editorToolButton('照片', 'photos')
          this.editorToolButton('地点', 'place')
          this.editorToolButton('本子', 'notebook')
          this.editorToolButton('日期', 'date')
        }.width('100%')
        ForEach(this.editorTool ? [this.editorTool] : [], (tool: string) => {
          Column({ space: 10 }) {
            if (tool === 'checklist') {
              this.checklistEditor()
            } else if (tool === 'photos') {
              this.photoEditor()
            } else if (tool === 'place') {
              this.editorDetailButton(true)
            } else if (tool === 'notebook') {
              this.notebookPicker()
            } else if (tool === 'date') {
              this.editorDetailButton(false)
              if (this.draft.id || hasNoteContent(this.draft)) {
                this.button(this.draft.id ? '定时提醒' : '保存并设置提醒', () => this.configureNoteReminder())
              }
            }
          }.width('100%').alignItems(HorizontalAlign.Start).transition(this.reveal(6))
        }, (tool: string) => tool)
        if (this.editorError || this.notice) {
          Text(this.editorError || this.notice).fontSize(14).fontColor(this.tone().accent)
        }
        if (this.savedDraft) {
          this.button('放弃草稿', () => {
            this.getUIContext().showAlertDialog({
              title: '放弃未保存的更改？', message: '已保存的记录可以继续查看。',
              primaryButton: { value: '继续编辑', action: () => {} },
              secondaryButton: { value: '放弃', action: () => this.discardDraft() }
            });
          })
        }
        if (this.draft.id) {
          this.dangerButton('移入回收站', () => {
            const note = this.notes.find((entry: Note) => entry.id === this.draft.id);
            if (note) {
              this.askDelete(note);
            }
          })
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 10 })
    }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    Button('保存到本机', { type: ButtonType.Capsule }).width('100%').height(48).margin({ top: 8 })
      .fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.tone().onAccent).backgroundColor(this.tone().accent)
      .enabled(!this.busy && hasNoteContent(this.draft)).onClick(() => this.saveNote())
  }

  @Builder editorSheet() {
    Column().width('100%').height('100%').backgroundColor(this.tone().dim)
      .accessibilityLevel('no').onClick(() => this.closeEditor())
      .transition(this.appearance.reduceMotion ? TransitionEffect.IDENTITY : TransitionEffect.OPACITY)
    Column() {
      this.editorPage()
    }.id('editor-sheet').width('100%').height('69%').constraintSize({ maxWidth: 540, maxHeight: 660 })
      .padding({ left: this.getUIContext().px2vp(this.leftInset) + 18,
        right: this.getUIContext().px2vp(this.rightInset) + 18, bottom: this.getUIContext().px2vp(this.bottomInset) + 8 })
      .backgroundColor(this.tone().editor).borderRadius({ topLeft: 22, topRight: 22 })
      .clip(true).accessibilityLevel(this.hasSecondaryPanel() ? 'no-hide-descendants' : 'auto')
      .transition(this.appearance.reduceMotion ? TransitionEffect.IDENTITY :
        TransitionEffect.translate({ y: 42 }).combine(TransitionEffect.opacity(0.2)))
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // The cover wallpaper now sits behind every inner page and fills the
      // immersive window, so the status-bar and gesture areas are not black bands.
      if (this.privacyAccepted && !this.loading && !this.storageError && !this.readingPrivacy && !this.choosingWallpaper &&
        !this.coverVisible && this.profileConfigured && !this.editingProfile) {
        // 方案 B：壁纸只当一层轻纹理底 —— 重模糊 + 78% 压暗，卡片保持不透明。
        Image(this.wallpaper().photo).width('100%').height('100%').objectFit(ImageFit.Cover)
          .blur(22).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        Column().width('100%').height('100%').backgroundColor(this.isDark() ? '#C7000000' : '#C7FFFFFF')
          .hitTestBehavior(HitTestMode.None)
      }
      if (this.readingPrivacy) {
        this.privacyPage()
      } else if (!this.privacyAccepted) {
        this.privacyPrompt()
      } else if (this.loading || this.storageError) {
        Column({ space: 14 }) {
          Text(this.loading ? '正在打开本子…' : '暂时读不到本地本子').fontSize(20).fontColor(this.tone().ink)
          if (this.storageError) {
            this.button('重试', () => this.openStore(), true)
          }
        }.width('100%').height('100%').backgroundColor(this.tone().paper).justifyContent(FlexAlign.Center)
      } else if (this.choosingWallpaper) {
        this.wallpaperPanel()
      } else if (this.editingProfile || !this.profileConfigured) {
        this.profilePanel(!this.profileConfigured)
      } else if (this.coverVisible) {
        Stack() {
          Image(this.wallpaper().photo).width('100%').height('100%').objectFit(ImageFit.Cover)
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          this.introPage()
        }.width('100%').height('100%')
          .transition(this.appearance.reduceMotion ? TransitionEffect.IDENTITY : TransitionEffect.asymmetric(
            TransitionEffect.IDENTITY, TransitionEffect.opacity(0).combine(TransitionEffect.scale({ x: 0.98, y: 0.98 }))))
      } else {
        Column() {
          Stack({ alignContent: Alignment.BottomEnd }) {
            if (this.page === 'footprints') {
              this.footprintsPage()
            } else {
              Scroll(this.pageScroller) {
                Column({ space: 13 }) {
                  if (this.notice) {
                    Text(this.notice).fontSize(15).lineHeight(21).fontColor(this.tone().accent)
                      .width('100%').padding(14).backgroundColor(this.tone().tint).borderRadius(RADIUS_GROUP)
                  }
                  ForEach([this.mainPage()], (page: string) => {
                    Column({ space: 13 }) {
                      if (page === 'today') {
                        this.todayPage()
                      } else if (page === 'book') {
                        this.notebookPage()
                      } else if (page === 'notebook') {
                        this.notebookDetail()
                      } else if (page === 'search') {
                        this.searchPage()
                      } else if (page === 'data') {
                        this.dataPage()
                      } else if (page === 'reminders') {
                        this.remindersPage()
                      } else {
                        this.trashPage()
                      }
                    }.width('100%').alignItems(HorizontalAlign.Start).transition(this.reveal(8))
                  }, (page: string) => page)
                }.width('100%').constraintSize({ maxWidth: 620 })
                  .alignItems(HorizontalAlign.Start).padding({ left: this.getUIContext().px2vp(this.leftInset) + 18,
                    right: this.getUIContext().px2vp(this.rightInset) + 18, top: 12, bottom: 18 })
              }.id('notebook-content').width('100%').height('100%').align(Alignment.Top)
                .accessibilityLevel(this.editing || this.hasSecondaryPanel() ? 'no-hide-descendants' : 'auto')
              if (this.showComposeFab()) {
                this.composeFab()
              }
            }
          }.width('100%').layoutWeight(1).clip(true)
            .padding({ top: this.page === 'footprints' ? 0 : this.getUIContext().px2vp(this.topInset) })
          this.mainDock()
        }.width('100%').height('100%').transition(this.reveal(12))
        if (this.editing) {
          this.editorSheet()
        }
        if (this.hasSecondaryPanel()) {
          Column() {
            if (this.previewPhoto) {
              this.photoPreviewPage()
            } else if (this.configuringReminder) {
              this.reminderEditorPage()
            } else {
              this.placePickerPage()
            }
          }.width('100%').height('100%').backgroundColor(this.tone().paper)
            .padding({ left: this.getUIContext().px2vp(this.leftInset), right: this.getUIContext().px2vp(this.rightInset),
              top: this.getUIContext().px2vp(this.topInset), bottom: this.getUIContext().px2vp(this.bottomInset) })
            .transition(this.appearance.reduceMotion ? TransitionEffect.IDENTITY : TransitionEffect.OPACITY)
        }
      }
    }.width('100%').height('100%').backgroundColor(this.tone().paper)
  }
}
