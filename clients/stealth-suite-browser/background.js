import { DEFAULT_POLICY, buildDynamicRules, cosmeticHostPatterns, validatePolicy } from './policy.mjs';

const POLICY_KEY = 'stealthSuitePolicy';
const OWN_RULE_ID_MIN = 10000;
const OWN_RULE_ID_MAX = OWN_RULE_ID_MIN + 4500;
const COSMETIC_SCRIPT_ID = 'stealth-suite-cosmetic-filters';

async function loadPolicy() {
  const stored = await chrome.storage.local.get(POLICY_KEY);
  return validatePolicy(stored[POLICY_KEY] ?? DEFAULT_POLICY);
}

async function replaceOwnedRules(policy) {
  const existing = await chrome.declarativeNetRequest.getDynamicRules();
  const removeRuleIds = existing
    .filter(rule => rule.id >= OWN_RULE_ID_MIN && rule.id < OWN_RULE_ID_MAX)
    .map(rule => rule.id);
  const addRules = buildDynamicRules(policy);
  await chrome.declarativeNetRequest.updateDynamicRules({ removeRuleIds, addRules });
  return addRules.length;
}

async function replaceCosmeticScript(policy) {
  const existing = await chrome.scripting.getRegisteredContentScripts();
  if (existing.some(script => script.id === COSMETIC_SCRIPT_ID)) {
    await chrome.scripting.unregisterContentScripts({ ids: [COSMETIC_SCRIPT_ID] });
  }

  const matches = cosmeticHostPatterns(policy);
  if (matches.length === 0) return { enabled: false, reason: 'no_cosmetic_rules' };
  const hasPermission = await chrome.permissions.contains({ origins: matches });
  if (!hasPermission) return { enabled: false, reason: 'cosmetic_permission_missing' };

  await chrome.scripting.registerContentScripts([{
    id: COSMETIC_SCRIPT_ID,
    matches,
    js: ['content-script.js'],
    runAt: 'document_start',
    allFrames: true,
    persistAcrossSessions: true,
    world: 'ISOLATED'
  }]);
  return { enabled: true, reason: 'active' };
}

async function syncPolicy() {
  const policy = await loadPolicy();
  const dynamicRuleCount = await replaceOwnedRules(policy);
  let cosmetics;
  try {
    cosmetics = await replaceCosmeticScript(policy);
  } catch (error) {
    cosmetics = { enabled: false, reason: 'registration_failed', detail: String(error?.message || error) };
  }
  return { ok: true, dynamicRuleCount, cosmetics };
}

let syncQueue = Promise.resolve();

function enqueueSyncPolicy() {
  const operation = syncQueue.then(() => syncPolicy());
  syncQueue = operation.catch(() => undefined);
  return operation;
}

chrome.runtime.onInstalled.addListener(() => {
  void (async () => {
    const stored = await chrome.storage.local.get(POLICY_KEY);
    if (!stored[POLICY_KEY]) await chrome.storage.local.set({ [POLICY_KEY]: DEFAULT_POLICY });
    await enqueueSyncPolicy();
  })().catch(error => console.error('Stealth Suite policy initialization failed:', error));
});

chrome.runtime.onStartup.addListener(() => {
  void enqueueSyncPolicy().catch(error => console.error('Stealth Suite policy restore failed:', error));
});

chrome.permissions.onRemoved.addListener(() => {
  void enqueueSyncPolicy().catch(error => console.error('Stealth Suite permission refresh failed:', error));
});

chrome.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (message?.type !== 'STEALTH_SUITE_SYNC_POLICY') return false;
  if (sender.url !== chrome.runtime.getURL('options.html')) {
    sendResponse({ ok: false, error: 'Policy synchronization is available only from the extension options page.' });
    return false;
  }
  enqueueSyncPolicy().then(sendResponse).catch(error => {
    sendResponse({ ok: false, error: String(error?.message || error) });
  });
  return true;
});

chrome.storage.onChanged.addListener((changes, areaName) => {
  if (areaName === 'local' && changes[POLICY_KEY]) {
    void enqueueSyncPolicy().catch(error => console.error('Stealth Suite policy update failed:', error));
  }
});
