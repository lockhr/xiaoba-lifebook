import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import test from 'node:test';

const source = readFileSync(new URL('../entry/src/main/ets/model/Appearance.ets', import.meta.url), 'utf8');
const { readAppearance, darkAppearance, nextWallpaper } =
  await import('data:text/javascript;base64,' + Buffer.from(stripTypeScriptTypes(source)).toString('base64'));

test('appearance preferences round-trip and malformed values fall back independently', () => {
  const settings = { mode: 'system', darkWallpaper: 2, lightWallpaper: 1, automatic: false, reduceMotion: true };
  assert.deepEqual(readAppearance(JSON.stringify(settings)), settings);
  assert.deepEqual(readAppearance('null'), readAppearance(''));
  assert.deepEqual(readAppearance('{"mode":"light","darkWallpaper":3,"lightWallpaper":1.5,"automatic":false}'),
    { mode: 'light', darkWallpaper: 0, lightWallpaper: 0, automatic: false, reduceMotion: false });
  assert.equal(darkAppearance('system', true), true);
  assert.equal(darkAppearance('system', false), false);
  assert.equal(darkAppearance('light', true), false);
  assert.equal(darkAppearance('dark', false), true);
});

test('changing wallpaper skips the current image and changes only the selected theme pool', () => {
  const settings = { ...readAppearance(''), lightWallpaper: 1 };
  assert.deepEqual(nextWallpaper(settings, true, 0), { ...settings, darkWallpaper: 1 });
  assert.deepEqual(nextWallpaper(settings, true, 0.99), { ...settings, darkWallpaper: 2 });
  assert.deepEqual(nextWallpaper(settings, false, 0.99), { ...settings, lightWallpaper: 0 });
});

test('the app identifies AI-generated image assets in settings', () => {
  const ui = readFileSync(new URL('../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
  assert.match(ui, /@Builder dataPage\(\) \{[\s\S]*?Text\('本应用包含 AI 生成的图片素材。'\)/);
});
