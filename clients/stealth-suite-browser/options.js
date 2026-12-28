import {
  DEFAULT_POLICY,
  buildDynamicRules,
  cosmeticHostPatterns,
  validatePolicy
} from './policy.mjs';

const POLICY_KEY = 'stealthSuitePolicy';
const editor = document.getElementById('policy');
const status = document.getElementById('status');
const ruleCount = document.getElementById('rule-count');
const importInput = document.getElementById('import-file');
const saveButton = document.getElementById('save');

function setStatus(message, kind = '') {
  status.textContent = message;
  status.className = `status ${kind}`.trim();
}

function pretty(value) {
  return `${JSON.stringify(value, null, 2)}\n`;
}

function displayCount(policy) {
  const rules = buildDynamicRules(policy);
  const selectorCount = policy.cosmetic.reduce((sum, entry) => sum + entry.selectors.length, 0);
  ruleCount.textContent = `${rules.length} network rules · ${selectorCount} cosmetic selectors`;
}

async function loadStoredPolicy() {
  const stored = await chrome.storage.local.get(POLICY_KEY);
  const policy = validatePolicy(stored[POLICY_KEY] ?? DEFAULT_POLICY);
  editor.value = pretty(policy);
  displayCount(policy);
}

async function savePolicy() {
  let policy;
  try {
    policy = validatePolicy(JSON.parse(editor.value));
    const rules = buildDynamicRules(policy);
    const cosmeticOrigins = cosmeticHostPatterns(policy);
    saveButton.disabled = true;
    setStatus('Checking the requested cosmetic-site permissions…');

    let cosmeticPermission = true;
    if (cosmeticOrigins.length > 0) {
      cosmeticPermission = await chrome.permissions.request({ origins: cosmeticOrigins });
    }

    await chrome.storage.local.set({ [POLICY_KEY]: policy });
    const result = await chrome.runtime.sendMessage({ type: 'STEALTH_SUITE_SYNC_POLICY' });
    if (!result?.ok) throw new Error(result?.error || 'Policy synchronization failed');

    editor.value = pretty(policy);
    displayCount(policy);
    if (!cosmeticPermission && cosmeticOrigins.length > 0) {
      setStatus(`Network rules saved (${rules.length}). Cosmetic filters are stored but inactive because site access was not granted.`, 'error');
    } else if (result.cosmetics?.reason === 'registration_failed') {
      setStatus(`Network rules saved (${rules.length}); cosmetic script registration failed: ${result.cosmetics.detail || 'unknown error'}.`, 'error');
    } else {
      setStatus(`Policy saved. ${result.dynamicRuleCount} network rules active; ${result.cosmetics?.enabled ? 'cosmetic filtering registered' : 'no cosmetic script needed'}.`, 'success');
    }
  } catch (error) {
    setStatus(error?.message || 'Could not save policy.', 'error');
  } finally {
    saveButton.disabled = false;
  }
}

function exportPolicy() {
  try {
    const policy = validatePolicy(JSON.parse(editor.value));
    const blob = new Blob([pretty(policy)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = 'stealth-suite-browser-policy.json';
    anchor.click();
    URL.revokeObjectURL(url);
    setStatus('Validated policy exported.', 'success');
  } catch (error) {
    setStatus(error?.message || 'Could not export invalid policy.', 'error');
  }
}

saveButton.addEventListener('click', () => void savePolicy());
document.getElementById('export').addEventListener('click', exportPolicy);
document.getElementById('reset').addEventListener('click', () => {
  editor.value = pretty(DEFAULT_POLICY);
  displayCount(DEFAULT_POLICY);
  setStatus('Defaults loaded in the editor. Save to disable and clear active rules.');
});
importInput.addEventListener('change', async () => {
  const file = importInput.files?.[0];
  if (!file) return;
  try {
    if (file.size > 1024 * 1024) throw new Error('Policy import is limited to 1 MiB.');
    const parsed = validatePolicy(JSON.parse(await file.text()));
    editor.value = pretty(parsed);
    displayCount(parsed);
    setStatus('Policy imported into the editor. Validate and save to activate it.', 'success');
  } catch (error) {
    setStatus(error?.message || 'Could not import policy.', 'error');
  } finally {
    importInput.value = '';
  }
});

chrome.storage.onChanged.addListener((changes, areaName) => {
  if (areaName === 'local' && changes[POLICY_KEY]) {
    try {
      const policy = validatePolicy(changes[POLICY_KEY].newValue ?? DEFAULT_POLICY);
      editor.value = pretty(policy);
      displayCount(policy);
    } catch {
      setStatus('Stored policy is invalid. Restore or import a valid version 1 policy.', 'error');
    }
  }
});

void loadStoredPolicy().catch(error => setStatus(error?.message || 'Could not load the stored policy.', 'error'));
