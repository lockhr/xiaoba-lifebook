import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

const page = readFileSync(new URL('../entry/src/main/ets/pages/Index.ets', import.meta.url), 'utf8');
const section = (start, end) => page.slice(page.indexOf(start), page.indexOf(end, page.indexOf(start) + 1));

test('the dock sits below the scrolling content on a themed system material', () => {
  const dock = section('@Builder mainDock()', '@Builder photoEditor()');
  const notebook = section('} else if (this.coverVisible) {', 'if (this.editing) {');
  assert.match(dock, /bottom:\s*Math\.max\(\s*\d+\s*,\s*this\.getUIContext\(\)\.px2vp\(this\.bottomInset\)\s*-\s*\d+\s*\)/);
  assert.match(dock, /\.backgroundColor\(this\.tone\(\)\.dock\)/);
  assert.match(dock, /\.backgroundBlurStyle\(DOCK_BLUR,\s*\{\s*colorMode:/);
  assert.doesNotMatch(dock, /linearGradient|backdropBlur/);
  assert.match(notebook, /Scroll\(this\.pageScroller\)[\s\S]*?\.layoutWeight\(1\)[\s\S]*?this\.mainDock\(\)/);
  assert.doesNotMatch(notebook, /Alignment\.Bottom\s*\}\)[\s\S]{0,80}?this\.mainDock\(\)/);
});

test('opening the notebook animates the cover and notebook as whole surfaces', () => {
  const opening = section('private enterNotebook()', 'private openProfile()');
  const coverAndNotebook = section('} else if (this.coverVisible) {', 'if (this.editing) {');
  assert.match(opening, /this\.animateChange\(300,\s*\(\)\s*=>\s*this\.coverVisible = false\)/);
  assert.match(coverAndNotebook, /this\.appearance\.reduceMotion[\s\S]*?TransitionEffect\.scale/);
  assert.match(coverAndNotebook, /this\.mainDock\(\)[\s\S]*?\.transition\(this\.reveal\(12\)\)/);
});
