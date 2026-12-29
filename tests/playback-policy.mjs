// Run with Node 24: node --test tests/playback-policy.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';

function source(name) {
  return readFileSync(new URL(`../entry/src/main/ets/utils/${name}.ets`, import.meta.url), 'utf8');
}
async function load(code) {
  return import('data:text/javascript;charset=utf-8,' + encodeURIComponent(stripTypeScriptTypes(code)));
}
const { resumePosition, commentIndex, retryQuality } = await load(source('PlaybackPolicy'));
const { selectWatchQn } = await load(source('QualityPolicy'));

test('skip opening seconds, completed and invalid positions', () => {
  for (const ms of [-1, 0, 4999, 55000, 62000, NaN]) assert.equal(resumePosition(ms, 60000), 0);
  assert.equal(resumePosition(24001, 60000), 24001);
});

test('jump forward and back through dense timed comments', () => {
  const list = Array.from({ length: 10000 }, (_, i) => ({ time: Math.floor(i / 10) }));
  for (const t of [0, 541, 999.5, 3.1, -2, 788, 1001, 35]) {
    assert.equal(commentIndex(list, t), list.filter(x => x.time < t).length);
  }
  assert.equal(commentIndex([], 0), 0);
});

test('quality selection never upgrades above preference or retries higher', () => {
  const choices = [120, 16, 80, 64, 116];
  assert.equal(selectWatchQn(choices, 32), 16);
  assert.equal(selectWatchQn([80, 120], 64), 0);
  assert.equal(retryQuality(80, choices), 64);
  assert.equal(retryQuality(64, choices), 16);
  assert.equal(retryQuality(16, choices), 16);
  assert.equal(retryQuality(64, []), 32);
});

test('progress: account and part isolation, newer history, offline fallback, completion', async () => {
  const mocks = `
    export let account = '123';
    export function login(id) { account = id; }
    export let history = [];
    export const sent = [];
    const AppStorage = new Map();
    const PersistentStorage = { persistProp: (k,v) => AppStorage.set(k,v) };
    function getCookieValue() { return account; }
    async function reportWatchProgress(...args) { sent.push(args); }
    async function httpGet() { return {code: 0, data: {list: history}}; }
  `;
  const m = await load(mocks + source('WatchProgress').replace(/^import .*;$/gm, ''));
  const a = new m.WatchProgress(11, 22);
  a.save(23456); a.save(23999);
  assert.equal(await a.restore(), 23456);
  assert.equal(await new m.WatchProgress(11, 23).restore(), 0);
  assert.deepEqual(m.sent, [[11,22,23]]);
  m.login('456');
  assert.equal(await new m.WatchProgress(11, 22).restore(), 0);
  m.login('123');
  m.history.push({history:{oid:11,cid:22}, progress:40, view_at: Math.floor(Date.now()/1000)+50});
  assert.equal(await a.restore(), 40000);
  m.history[0].view_at = 1;
  assert.equal(await a.restore(), 23456);
  a.save(60000,true);
  assert.equal(await a.restore(), 0);
  m.login('');
  const guest = new m.WatchProgress(11,22);
  guest.save(8000);
  assert.equal(await guest.restore(), 8000);
  assert.deepEqual(m.sent, [[11,22,23],[11,22,60]]);
});
