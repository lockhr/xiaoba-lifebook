export type AppearanceMode = 'dark' | 'light' | 'system';

export interface AppearancePreferences {
  mode: AppearanceMode;
  darkWallpaper: number;
  lightWallpaper: number;
  automatic: boolean;
  reduceMotion: boolean;
}

const WALLPAPERS_PER_THEME = 3;

function wallpaperIndex(index: number): number {
  return Number.isInteger(index) && index >= 0 && index < WALLPAPERS_PER_THEME ? index : 0;
}

export function readAppearance(text: string): AppearancePreferences {
  let saved: Partial<AppearancePreferences> = {};
  try {
    saved = (JSON.parse(text) as Partial<AppearancePreferences> | null) ?? {};
  } catch {
    // Start with defaults when this installation has no saved appearance.
  }
  return {
    mode: saved.mode === 'light' || saved.mode === 'system' ? saved.mode : 'dark',
    darkWallpaper: wallpaperIndex(saved.darkWallpaper ?? 0), lightWallpaper: wallpaperIndex(saved.lightWallpaper ?? 0),
    automatic: saved.automatic !== false, reduceMotion: saved.reduceMotion === true
  };
}

export function darkAppearance(mode: AppearanceMode, systemDark: boolean): boolean {
  return mode === 'system' ? systemDark : mode === 'dark';
}

export function nextWallpaper(settings: AppearancePreferences, dark: boolean,
  sample: number = Math.random()): AppearancePreferences {
  const oldIndex = dark ? settings.darkWallpaper : settings.lightWallpaper;
  const index = (oldIndex + 1 + Math.floor(sample * (WALLPAPERS_PER_THEME - 1))) % WALLPAPERS_PER_THEME;
  return {
    mode: settings.mode, darkWallpaper: dark ? index : settings.darkWallpaper,
    lightWallpaper: dark ? settings.lightWallpaper : index, automatic: settings.automatic,
    reduceMotion: settings.reduceMotion
  };
}
