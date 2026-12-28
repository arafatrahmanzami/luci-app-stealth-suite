import test from 'node:test';
import assert from 'node:assert/strict';

const events = {};
const data = {};
let dynamic = [{ id: 7, foreign: true }, { id: 10001, owned: true }];
let scripts = [];
let cosmeticAllowed = true;
const event = name => ({ addListener: fn => { events[name] = fn; } });
globalThis.chrome = {
  runtime: {
    onInstalled: event('installed'), onStartup: event('startup'), onMessage: event('message'),
    getURL: file => `chrome-extension://test/${file}`
  },
  permissions: { onRemoved: event('permissionRemoved'), contains: async () => cosmeticAllowed },
  storage: {
    local: {
      get: async key => ({ [key]: data[key] }),
      set: async value => Object.assign(data, value)
    },
    onChanged: event('storageChanged')
  },
  declarativeNetRequest: {
    getDynamicRules: async () => structuredClone(dynamic),
    updateDynamicRules: async ({ removeRuleIds, addRules }) => {
      const removed = new Set(removeRuleIds);
      dynamic = dynamic.filter(rule => !removed.has(rule.id)).concat(structuredClone(addRules));
    }
  },
  scripting: {
    getRegisteredContentScripts: async () => structuredClone(scripts),
    unregisterContentScripts: async ({ ids }) => { scripts = scripts.filter(item => !ids.includes(item.id)); },
    registerContentScripts: async values => { scripts.push(...structuredClone(values)); }
  }
};
await import('../background.js?background-tests');

function send(senderUrl) {
  return new Promise(resolve => {
    const keepOpen = events.message({ type: 'STEALTH_SUITE_SYNC_POLICY' }, { url: senderUrl }, resolve);
    if (!keepOpen) resolve(undefined);
  });
}
const optionsUrl = chrome.runtime.getURL('options.html');

 test('rejects messages from non-options pages', async () => {
  const result = await send('https://example.org/');
  assert.equal(result.ok, false);
  assert.match(result.error, /options page/);
});

test('replaces Suite-owned rules and registers permitted cosmetic selectors', async () => {
  data.stealthSuitePolicy = { version: 1, enabled: true, blockDomains: ['ads.example.org'], allowDomains: ['trusted.example.org'], blockUrlFilters: ['||trusted.example.org/track/*'], cosmetic: [{ domain: 'news.example.org', selectors: ['.ad-slot'] }] };
  const result = await send(optionsUrl);
  assert.equal(result.ok, true);
  assert.equal(result.dynamicRuleCount, 3);
  assert.deepEqual(dynamic.map(rule => rule.id).sort((a,b) => a-b), [7, 10000, 10001, 10002]);
  assert.equal(scripts[0].id, 'stealth-suite-cosmetic-filters');
});

test('retains network rules when cosmetic site permission is denied', async () => {
  cosmeticAllowed = false;
  data.stealthSuitePolicy = { version: 1, enabled: true, blockDomains: ['ads.example.org'], cosmetic: [{ domain: 'news.example.org', selectors: ['.ad'] }] };
  const result = await send(optionsUrl);
  assert.equal(result.dynamicRuleCount, 1);
  assert.equal(result.cosmetics.reason, 'cosmetic_permission_missing');
  assert.equal(scripts.length, 0);
  cosmeticAllowed = true;
});

test('disabling policy removes only Suite-owned rules and scripts', async () => {
  data.stealthSuitePolicy = { version: 1, enabled: false };
  const result = await send(optionsUrl);
  assert.equal(result.dynamicRuleCount, 0);
  assert.deepEqual(dynamic.map(rule => rule.id), [7]);
  assert.equal(scripts.length, 0);
});
