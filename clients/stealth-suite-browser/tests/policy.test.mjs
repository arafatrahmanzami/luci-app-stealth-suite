import test from 'node:test';
import assert from 'node:assert/strict';
import {
  DEFAULT_POLICY, MAX_DYNAMIC_RULES, buildDynamicRules, cosmeticHostPatterns,
  cosmeticsForHost, normalizeDomain, parseUrlFilter, validatePolicy
} from '../policy.mjs';

test('default policy is disabled and creates no network rules', () => {
  assert.equal(DEFAULT_POLICY.enabled, false);
  assert.deepEqual(buildDynamicRules(DEFAULT_POLICY), []);
});

test('normalizes DNS hostnames and IDNs', () => {
  assert.equal(normalizeDomain(' Ads.Example.ORG. '), 'ads.example.org');
  assert.equal(normalizeDomain('bücher.example'), 'xn--bcher-kva.example');
});

test('rejects IP addresses, single-label names and URL-shaped inputs', () => {
  for (const value of ['192.0.2.4', 'localhost', 'https://example.org/path']) {
    assert.throws(() => normalizeDomain(value));
  }
});

test('normalizes anchored host/path URL filters', () => {
  assert.equal(parseUrlFilter('||ADS.example.org^/track/*'), '||ads.example.org^/track/*');
  assert.equal(parseUrlFilter('||example.org/ads/'), '||example.org/ads/');
});

test('Rejects unsupported URL-filter syntax', () => {
  for (const value of ['example.org', '||.example.org^', '||example..org^', '||example.org^/x|y']) {
    assert.throws(() => parseUrlFilter(value));
  }
});

test('rejects unknown fields, duplicate domains, unsafe CSS and oversized lists', () => {
  assert.throws(() => validatePolicy({ ...DEFAULT_POLICY, shell: true }), /unsupported field/);
  assert.throws(() => validatePolicy({ ...DEFAULT_POLICY, blockDomains: ['ads.example.org', 'ADS.example.org'] }), /duplicate/);
  assert.throws(() => validatePolicy({ ...DEFAULT_POLICY, cosmetic: [{ domain: 'example.org', selectors: ['.ad{color:red}'] }] }), /unsafe CSS/);
  assert.throws(() => validatePolicy({ ...DEFAULT_POLICY, blockDomains: Array(1501).fill('ads.example.org') }), /exceeds/);
});

test('generates deterministic block/allow/path rule precedence', () => {
  const rules = buildDynamicRules({ version: 1, enabled: true, blockDomains: ['ads.example.org'], allowDomains: ['trusted.example.org'], blockUrlFilters: ['||trusted.example.org/ads/*'] });
  assert.deepEqual(rules.map(rule => rule.id), [10000, 10001, 10002]);
  assert.deepEqual(rules.map(rule => rule.priority), [30, 20, 10]);
  assert.deepEqual(rules.map(rule => rule.action.type), ['block', 'allow', 'block']);
  assert.ok(rules.length <= MAX_DYNAMIC_RULES);
});

test('cosmetic selectors apply only on their configured hostname and subdomains', () => {
  const policy = { version: 1, enabled: true, cosmetic: [{ domain: 'example.org', selectors: ['.ad', '#sponsor'] }] };
  assert.deepEqual(cosmeticsForHost(policy, 'www.example.org'), ['.ad', '#sponsor']);
  assert.deepEqual(cosmeticsForHost(policy, 'notexample.org'), []);
  assert.deepEqual(cosmeticHostPatterns(policy), ['*://*.example.org/*', '*://example.org/*']);
});
