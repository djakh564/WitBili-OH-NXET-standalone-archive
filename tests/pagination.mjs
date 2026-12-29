import test from 'node:test';
import assert from 'node:assert/strict';
import { stripTypeScriptTypes } from 'node:module';
import { readFileSync } from 'node:fs';

async function load(file, mocks = '') {
  const code = readFileSync(new URL(`../entry/src/main/ets/${file}.ets`, import.meta.url), 'utf8');
  return import('data:text/javascript;charset=utf-8,' + encodeURIComponent(stripTypeScriptTypes(mocks + code.replace(/^import .*;$/gm, ''))));
}
const { PageGate } = await load('utils/PageGate');

test('layout and repeated bottom callbacks cannot chain requests after a fast response', () => {
  const gate = new PageGate();
  assert.equal(gate.take(), false);
  for (let page = 0; page < 12; page++) {
    gate.start(false);
    assert.equal(gate.take(), true);
    gate.start(true);
    for (let i = 0; i < 20; i++) assert.equal(gate.take(), false);
  }
});

test('refresh consumes the scroll and needs another pull to refresh again', () => {
  const gate = new PageGate();
  gate.start(false);
  gate.pull(false);
  assert.equal(gate.take(true), true);
  assert.equal(gate.take(), false);
  assert.equal(gate.take(true), false);
  gate.pull(true);
  assert.equal(gate.take(true), false);
});

test('refresh starts a new feed; failed refresh preserves the next page and row', async () => {
  const api = await load('api/RecommendApi', `
    export const calls = [];
    const signWBI = async url => url;
    const decodeHTML = text => text;
    class VideoCard {}
    async function httpGet(url) {
      const params = new URL(url).searchParams;
      calls.push([Number(params.get('fresh_idx')), Number(params.get('fetch_row'))]);
      return {code: 0, data:{item: calls.length === 3 ? [] : [{bvid:'BV1'}, {}]}};
    }
  `);
  for (const refresh of [true, false, true, false, true]) await api.getRecommend(refresh);
  assert.deepEqual(api.calls, [[1,1],[2,3],[1,1],[3,5],[1,1]]);
});
