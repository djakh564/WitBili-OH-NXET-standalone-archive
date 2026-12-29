import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

async function load(name, mocks = '') {
  const source = readFileSync(new URL(`../entry/src/main/ets/${name}.ets`, import.meta.url), 'utf8');
  const code = stripTypeScriptTypes(mocks + source.replace(/^import .*;$/gm, ''));
  return import('data:text/javascript;charset=utf-8,' + encodeURIComponent(code));
}

test('screen stays awake only during foreground playback; repeated events are idempotent', async () => {
  const { playbackScreen: screen } = await load('utils/PlaybackScreen');
  const changes = [];
  screen.attach({ getMainWindowSync: () => ({ setWindowKeepScreenOn: async v => changes.push(v) }) });
  screen.setForeground(true);
  assert.deepEqual(changes, []);
  screen.setPlaying(true);
  screen.setPlaying(true);
  screen.setForeground(false);
  screen.setForeground(true);
  screen.setPlaying(false);
  screen.setPlaying(false);
  assert.deepEqual(changes, [true, false, true, false]);
});

test('one list request provides count and page boundary even with pinned comments', async () => {
  const api = await load('api/CommentApi', `
    export const calls = [];
    class SingleComment { hotReply = []; }
    async function httpGet(url) {
      calls.push(url);
      return {code: 0, data: {page: {count: 10, acount: 27}, upper: {top: {rpid: 99}},
        replies: Array.from({length: 10}, (_, i) => ({rpid: i+1}))}};
    }
  `);
  const page = await api.getCommentList('123', 1, 10, 1, [1, 5]);
  assert.equal(api.calls.length, 1);
  assert.equal(page.total, 10);
  assert.equal(page.allCount, 27);
  assert.equal(page.list.length, 11);
  assert.equal(page.hasMore, false);
});
