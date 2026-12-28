import test from 'node:test';
import assert from 'node:assert/strict';

class MockStyle {
  constructor() {
    this.id = '';
    this.attributes = {};
    this.sheet = {
      cssRules: [],
      insertRule(rule, index) { this.cssRules.splice(index, 0, rule); }
    };
  }
  setAttribute(name, value) { this.attributes[name] = value; }
  remove() { document.nodes = document.nodes.filter(node => node !== this); }
}

function setupPage(hostname, policy) {
  const changeListeners = [];
  globalThis.location = { hostname };
  globalThis.document = {
    nodes: [],
    documentElement: {
      appendChild(node) { document.nodes.push(node); return node; }
    },
    getElementById(id) { return document.nodes.find(node => node.id === id) || null; },
    createElement(tag) { assert.equal(tag, 'style'); return new MockStyle(); }
  };
  globalThis.chrome = {
    storage: {
      local: { get: async key => ({ [key]: policy }) },
      onChanged: { addListener: fn => changeListeners.push(fn) }
    }
  };
  return {
    setPolicy(next) {
      policy = next;
      for (const listener of changeListeners) listener({ stealthSuitePolicy: { newValue: next } }, 'local');
    }
  };
}

const tick = () => new Promise(resolve => setImmediate(resolve));

test('content script adds only domain-matched selectors and removes them after policy disable', async () => {
  const page = setupPage('news.example.org', {
    version: 1,
    enabled: true,
    cosmetic: [
      { domain: 'example.org', selectors: ['.ad-slot', '#sponsor'] },
      { domain: 'another.test', selectors: ['.unrelated'] }
    ]
  });
  await import('../content-script.js?content-test-enabled');
  await tick();
  assert.equal(document.nodes.length, 1);
  assert.deepEqual(document.nodes[0].sheet.cssRules, [
    '.ad-slot{display:none!important;}',
    '#sponsor{display:none!important;}'
  ]);

  page.setPolicy({ version: 1, enabled: false, cosmetic: [] });
  await tick();
  assert.equal(document.nodes.length, 0);
});

test('content script does not apply selectors to a neighbouring hostname', async () => {
  setupPage('notexample.org', {
    version: 1,
    enabled: true,
    cosmetic: [{ domain: 'example.org', selectors: ['.ad-slot'] }]
  });
  await import('../content-script.js?content-test-host-mismatch');
  await tick();
  assert.equal(document.nodes.length, 0);
});
