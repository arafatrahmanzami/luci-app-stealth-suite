(() => {
  'use strict';

  const POLICY_KEY = 'stealthSuitePolicy';
  const STYLE_ID = 'stealth-suite-cosmetic-style';
  let activeStyle = null;
  let pendingRootObserver = null;

  function matchesDomain(hostname, domain) {
    const host = String(hostname || '').toLowerCase().replace(/\.$/, '');
    const wanted = String(domain || '').toLowerCase().replace(/\.$/, '');
    return host === wanted || host.endsWith(`.${wanted}`);
  }

  function removeExistingStyle() {
    if (pendingRootObserver) {
      pendingRootObserver.disconnect();
      pendingRootObserver = null;
    }
    if (activeStyle) activeStyle.remove();
    activeStyle = null;
  }

  function installStyle(selectors) {
    removeExistingStyle();
    if (!selectors.length) return;

    const style = document.createElement('style');
    style.id = STYLE_ID;
    style.setAttribute('data-stealth-suite', 'cosmetic-filter');
    activeStyle = style;

    // Insert selectors individually. Invalid selectors are ignored without
    // discarding the rest of the policy; declarations are fixed and not user data.
    const rules = selectors.map(selector => `${selector}{display:none!important;}`);
    const append = root => {
      if (!root) return false;
      root.appendChild(style);
      for (const rule of rules) {
        try { style.sheet.insertRule(rule, style.sheet.cssRules.length); }
        catch { /* One bad selector must not disable valid selectors. */ }
      }
      return true;
    };

    if (document.documentElement) {
      append(document.documentElement);
      return;
    }

    pendingRootObserver = new MutationObserver(() => {
      if (append(document.documentElement)) {
        pendingRootObserver.disconnect();
        pendingRootObserver = null;
      }
    });
    pendingRootObserver.observe(document, { childList: true, subtree: true });
  }

  async function refreshCosmetics() {
    try {
      const stored = await chrome.storage.local.get(POLICY_KEY);
      const policy = stored[POLICY_KEY];
      if (!policy || policy.enabled !== true || !Array.isArray(policy.cosmetic)) {
        removeExistingStyle();
        return;
      }
      const selectors = policy.cosmetic
        .filter(entry => entry && matchesDomain(location.hostname, entry.domain))
        .flatMap(entry => Array.isArray(entry.selectors) ? entry.selectors : []);
      installStyle([...new Set(selectors)]);
    } catch {
      removeExistingStyle();
    }
  }

  void refreshCosmetics();
  chrome.storage.onChanged.addListener((changes, areaName) => {
    if (areaName === 'local' && changes[POLICY_KEY]) void refreshCosmetics();
  });
})();
