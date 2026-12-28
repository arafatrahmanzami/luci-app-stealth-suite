export const POLICY_VERSION = 1;
export const MAX_DYNAMIC_RULES = 4500;
export const MAX_DOMAINS_PER_LIST = 1500;
export const MAX_URL_FILTERS = 1500;
export const MAX_COSMETIC_DOMAINS = 500;
export const MAX_SELECTORS_PER_DOMAIN = 100;
export const MAX_SELECTORS_TOTAL = 3000;
export const MAX_SELECTOR_LENGTH = 256;
export const MAX_URL_FILTER_LENGTH = 256;

export const DEFAULT_POLICY = Object.freeze({
  version: POLICY_VERSION,
  enabled: false,
  blockDomains: [],
  allowDomains: [],
  blockUrlFilters: [],
  cosmetic: []
});

const URL_FILTER_HOST = /^\|\|([^/^|*]+)(\^|\/)/;
const URL_FILTER_SUFFIX = /^[A-Za-z0-9._~!$&'()*+,;=:@%/?*^\-]*$/;
const IPV4 = /^(?:\d{1,3}\.){3}\d{1,3}$/;
const RESERVED_KEYS = new Set([
  'version', 'enabled', 'blockDomains', 'allowDomains', 'blockUrlFilters', 'cosmetic'
]);

function fail(message) {
  throw new TypeError(message);
}

function isPlainObject(value) {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return false;
  const proto = Object.getPrototypeOf(value);
  return proto === Object.prototype || proto === null;
}

export function normalizeDomain(value, field = 'domain') {
  if (typeof value !== 'string') fail(`${field} must be a string`);
  const input = value.trim();
  if (!input || input.length > 253 || /[\s/@:#?\\]/.test(input) || input.includes('..')) {
    fail(`${field} is not a valid hostname`);
  }

  let hostname;
  try {
    hostname = new URL(`https://${input.replace(/\.$/, '')}/`).hostname.toLowerCase();
  } catch {
    fail(`${field} is not a valid hostname`);
  }

  if (!hostname || hostname.length > 253 || !hostname.includes('.') || IPV4.test(hostname)) {
    fail(`${field} must be a DNS hostname, not an IP address or single-label name`);
  }
  const labels = hostname.split('.');
  if (labels.some(label => !label || label.length > 63 ||
      !/^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$/.test(label))) {
    fail(`${field} is not a valid hostname`);
  }
  return hostname;
}

function normalizeDomainList(value, field) {
  if (value === undefined) return [];
  if (!Array.isArray(value)) fail(`${field} must be an array`);
  if (value.length > MAX_DOMAINS_PER_LIST) fail(`${field} exceeds ${MAX_DOMAINS_PER_LIST} entries`);
  const seen = new Set();
  return value.map((item, index) => {
    const domain = normalizeDomain(item, `${field}[${index}]`);
    if (seen.has(domain)) fail(`${field} contains duplicate hostname ${domain}`);
    seen.add(domain);
    return domain;
  });
}

export function parseUrlFilter(value, field = 'URL filter') {
  if (typeof value !== 'string') fail(`${field} must be a string`);
  const filter = value.trim();
  if (!filter || filter.length > MAX_URL_FILTER_LENGTH || /[\s\\|]/.test(filter.slice(2))) {
    fail(`${field} is empty, too long or contains unsupported characters`);
  }
  const match = URL_FILTER_HOST.exec(filter);
  if (!match) fail(`${field} must start with ||hostname^ or ||hostname/`);
  const domain = normalizeDomain(match[1], `${field} hostname`);
  const suffix = filter.slice(match[0].length);
  if (!URL_FILTER_SUFFIX.test(suffix)) fail(`${field} contains unsupported URL-filter syntax`);
  return `||${domain}${match[2]}${suffix}`;
}

function normalizeUrlFilters(value) {
  if (value === undefined) return [];
  if (!Array.isArray(value)) fail('blockUrlFilters must be an array');
  if (value.length > MAX_URL_FILTERS) fail(`blockUrlFilters exceeds ${MAX_URL_FILTERS} entries`);
  const seen = new Set();
  return value.map((filter, index) => {
    const normalized = parseUrlFilter(filter, `blockUrlFilters[${index}]`);
    if (seen.has(normalized)) fail(`blockUrlFilters contains duplicate filter ${normalized}`);
    seen.add(normalized);
    return normalized;
  });
}

function normalizeSelector(value, field) {
  if (typeof value !== 'string') fail(`${field} must be a string`);
  const selector = value.trim();
  if (!selector || selector.length > MAX_SELECTOR_LENGTH || /[{};<>\\\r\n@]/.test(selector)) {
    fail(`${field} is empty, too long or contains unsafe CSS syntax`);
  }
  return selector;
}

function normalizeCosmetic(value) {
  if (value === undefined) return [];
  if (!Array.isArray(value)) fail('cosmetic must be an array');
  if (value.length > MAX_COSMETIC_DOMAINS) fail(`cosmetic exceeds ${MAX_COSMETIC_DOMAINS} domains`);
  let totalSelectors = 0;
  const seenDomains = new Set();
  return value.map((entry, index) => {
    if (!isPlainObject(entry)) fail(`cosmetic[${index}] must be an object`);
    for (const key of Object.keys(entry)) {
      if (key !== 'domain' && key !== 'selectors') fail(`cosmetic[${index}] has unsupported field ${key}`);
    }
    const domain = normalizeDomain(entry.domain, `cosmetic[${index}].domain`);
    if (seenDomains.has(domain)) fail(`cosmetic contains duplicate domain ${domain}`);
    seenDomains.add(domain);
    if (!Array.isArray(entry.selectors) || entry.selectors.length === 0 ||
        entry.selectors.length > MAX_SELECTORS_PER_DOMAIN) {
      fail(`cosmetic[${index}].selectors must contain 1-${MAX_SELECTORS_PER_DOMAIN} selectors`);
    }
    const selectors = [...new Set(entry.selectors.map((selector, selectorIndex) =>
      normalizeSelector(selector, `cosmetic[${index}].selectors[${selectorIndex}]`)))];
    totalSelectors += selectors.length;
    if (totalSelectors > MAX_SELECTORS_TOTAL) fail(`cosmetic exceeds ${MAX_SELECTORS_TOTAL} selectors`);
    return { domain, selectors };
  });
}

export function validatePolicy(input) {
  if (!isPlainObject(input)) fail('Policy must be a JSON object');
  for (const key of Object.keys(input)) {
    if (!RESERVED_KEYS.has(key)) fail(`Policy has unsupported field ${key}`);
  }
  const version = input.version ?? POLICY_VERSION;
  if (version !== POLICY_VERSION) fail(`Unsupported policy version ${version}`);
  const enabled = input.enabled ?? false;
  if (typeof enabled !== 'boolean') fail('enabled must be true or false');

  const policy = {
    version: POLICY_VERSION,
    enabled,
    blockDomains: normalizeDomainList(input.blockDomains, 'blockDomains'),
    allowDomains: normalizeDomainList(input.allowDomains, 'allowDomains'),
    blockUrlFilters: normalizeUrlFilters(input.blockUrlFilters),
    cosmetic: normalizeCosmetic(input.cosmetic)
  };
  const ruleCount = policy.blockDomains.length + policy.allowDomains.length + policy.blockUrlFilters.length;
  if (ruleCount > MAX_DYNAMIC_RULES) fail(`Policy exceeds ${MAX_DYNAMIC_RULES} dynamic rules`);
  return policy;
}

export function buildDynamicRules(input) {
  const policy = validatePolicy(input);
  if (!policy.enabled) return [];

  const rules = [];
  let id = 10000;

  // A URL-path exception is intentionally more specific than a domain allow.
  for (const urlFilter of policy.blockUrlFilters) {
    rules.push({
      id: id++,
      priority: 30,
      action: { type: 'block' },
      condition: { urlFilter }
    });
  }
  for (const domain of policy.allowDomains) {
    rules.push({
      id: id++,
      priority: 20,
      action: { type: 'allow' },
      condition: { requestDomains: [domain] }
    });
  }
  for (const domain of policy.blockDomains) {
    rules.push({
      id: id++,
      priority: 10,
      action: { type: 'block' },
      condition: { requestDomains: [domain] }
    });
  }
  if (rules.length > MAX_DYNAMIC_RULES) fail(`Policy exceeds ${MAX_DYNAMIC_RULES} dynamic rules`);
  return rules;
}

export function cosmeticHostPatterns(input) {
  const policy = validatePolicy(input);
  const domains = policy.enabled ? policy.cosmetic.map(entry => entry.domain) : [];
  const patterns = new Set();
  for (const domain of domains) {
    patterns.add(`*://${domain}/*`);
    patterns.add(`*://*.${domain}/*`);
  }
  return [...patterns].sort();
}

export function hostMatchesDomain(hostname, domain) {
  const host = String(hostname || '').toLowerCase().replace(/\.$/, '');
  const wanted = String(domain || '').toLowerCase().replace(/\.$/, '');
  return host === wanted || host.endsWith(`.${wanted}`);
}

export function cosmeticsForHost(input, hostname) {
  const policy = validatePolicy(input);
  if (!policy.enabled) return [];
  return policy.cosmetic
    .filter(entry => hostMatchesDomain(hostname, entry.domain))
    .flatMap(entry => entry.selectors);
}
