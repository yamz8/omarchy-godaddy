// Parsing, validation and the expiry arithmetic behind the GoDaddy plugin. Everything
// the plugin decides about GoDaddy's answers lives here, in plain JavaScript,
// so tests/godaddy.test.mjs can check it without a shell running.
//
// Every answer comes from bin/godaddy, which wraps the GoDaddy CLI (gddy).
// It is still remote data: fields are type-checked, strings are cut to length,
// and lists are bounded before anything reaches the panel.

var PORTFOLIO_URL = "https://dcc.godaddy.com/control/portfolio"
var SEARCH_URL = "https://www.godaddy.com/domainsearch/find?domainToCheck="
var CLI_SETUP_URL = "https://developer.godaddy.com/docs/api-users/cli/set-up"

var MAX_DOMAINS = 2000
var MAX_RECORDS = 1000
var MAX_TERMS = 10
var MAX_SUGGESTIONS = 50
var MAX_TEXT = 512
var DAY_MS = 86400000

// The order DNS records are listed in: what a site resolves to first, then
// mail, then the rest.
var RECORD_ORDER = ["A", "AAAA", "CNAME", "MX", "TXT", "SRV", "CAA", "HTTPS", "SVCB", "TLSA", "NS", "SOA"]

function text(value, limit) {
  if (typeof value !== "string") return ""
  var max = limit || MAX_TEXT
  return value.length > max ? value.slice(0, max - 1) + "…" : value
}

function wholeNumber(value) {
  return typeof value === "number" && isFinite(value) ? Math.round(value) : null
}

// bin/godaddy and gddy both answer {"data": ...} or {"error": {...}}.
// Anything else, or nothing, is unreadable.
function parseEnvelope(raw) {
  var parsed
  try {
    parsed = JSON.parse(String(raw || ""))
  } catch (error) {
    return { ok: false, code: "UNREADABLE", message: "" }
  }
  if (!parsed || typeof parsed !== "object") return { ok: false, code: "UNREADABLE", message: "" }
  if (parsed.error && typeof parsed.error === "object") {
    return {
      ok: false,
      code: text(parsed.error.code, 64) || "ERROR",
      message: text(parsed.error.message, 300)
    }
  }
  if (!parsed.hasOwnProperty("data")) return { ok: false, code: "UNREADABLE", message: "" }
  return { ok: true, data: parsed.data }
}

// What the panel says for an error code. Codes the plugin knows get their own
// sentence; anything else falls back to gddy's message under a general title.
var ERROR_KEYS = {
  NO_GDDY: "error.noGddy",
  SIGNED_OUT: "error.signedOut",
  BAD_DOMAIN: "error.badDomain",
  BAD_TLD: "error.badTld",
  ZONE_NOT_FOUND: "error.zoneNotFound",
  TIMEOUT: "error.timeout",
  OVERSIZED: "error.oversized",
  UNREADABLE: "error.unreadable"
}

function errorKey(code) {
  return ERROR_KEYS.hasOwnProperty(code) ? ERROR_KEYS[code] : "error.generic"
}

// Exit codes the helper's own pipeline can end with before gddy writes JSON:
// 124 is timeout(1) giving up, 141 a SIGPIPE once head -c reached its cap.
function codeForExit(exitCode) {
  if (exitCode === 124) return "TIMEOUT"
  if (exitCode === 141) return "OVERSIZED"
  return "UNREADABLE"
}

function parseTime(value) {
  if (typeof value !== "string" || value === "") return null
  var ms = Date.parse(value)
  return isFinite(ms) ? ms : null
}

// Whole days from now until the moment given, rounded up, so a domain
// expiring later today reads "0 days" and one that has passed is negative.
function daysUntil(ms, nowMs) {
  if (ms === null) return null
  return Math.ceil((ms - nowMs) / DAY_MS)
}

function stripDot(host) {
  return String(host || "").toLowerCase().replace(/\.$/, "")
}

// A domain's records at GoDaddy are only the live ones while its nameservers
// are GoDaddy's (domaincontrol.com). Pointed anywhere else, GoDaddy still
// keeps a zone for it, but nobody is resolving from it.
function usesGoDaddyDns(nameServers) {
  if (!Array.isArray(nameServers) || nameServers.length === 0) return false
  for (var i = 0; i < nameServers.length; i++) {
    if (!/(^|\.)domaincontrol\.com$/.test(stripDot(nameServers[i]))) return false
  }
  return true
}

function normalizeDomains(data, nowMs) {
  if (!Array.isArray(data)) return []
  var domains = []
  for (var i = 0; i < data.length && domains.length < MAX_DOMAINS; i++) {
    var item = data[i]
    if (!item || typeof item !== "object") continue
    var name = text(item.domain, 253).toLowerCase()
    if (name === "") continue
    var expiresMs = parseTime(item.expiresAt)
    var nameServers = Array.isArray(item.nameServers) ? item.nameServers.slice(0, 13) : []
    domains.push({
      domain: name,
      status: text(item.status, 40),
      expiresAt: expiresMs,
      renewBy: parseTime(item.renewBy),
      daysLeft: daysUntil(expiresMs, nowMs),
      autoRenew: item.autoRenew === true,
      goDaddyDns: usesGoDaddyDns(nameServers),
      nameServers: nameServers.map(function (ns) { return text(stripDot(ns), 253) })
    })
  }
  // Soonest to expire first; a domain with no date sorts last.
  domains.sort(function (a, b) {
    var ax = a.expiresAt === null ? Infinity : a.expiresAt
    var bx = b.expiresAt === null ? Infinity : b.expiresAt
    if (ax !== bx) return ax < bx ? -1 : 1
    return a.domain < b.domain ? -1 : a.domain > b.domain ? 1 : 0
  })
  return domains
}

// A domain needs attention when it has expired, or expires within the
// warning window without auto-renew to catch it. With alertAutoRenewing on,
// domains that will renew themselves count too.
function needsAttention(entry, warnDays, alertAutoRenewing) {
  if (entry.daysLeft === null) return false
  if (entry.daysLeft < 0) return true
  if (entry.daysLeft > warnDays) return false
  return alertAutoRenewing || !entry.autoRenew
}

function summarize(domains, warnDays, alertAutoRenewing) {
  var attention = []
  var next = null
  for (var i = 0; i < domains.length; i++) {
    var entry = domains[i]
    if (next === null && entry.daysLeft !== null && entry.daysLeft >= 0) next = entry
    if (needsAttention(entry, warnDays, alertAutoRenewing)) attention.push(entry)
  }
  return {
    count: domains.length,
    next: next,
    attention: attention,
    // The most pressing one is what the bar label counts down to.
    mostUrgent: attention.length > 0 ? attention[0] : null
  }
}

function filterDomains(domains, query) {
  var needle = String(query || "").trim().toLowerCase()
  if (needle === "") return domains
  return domains.filter(function (entry) { return entry.domain.indexOf(needle) >= 0 })
}

function recordRank(type) {
  var index = RECORD_ORDER.indexOf(type)
  return index < 0 ? RECORD_ORDER.length : index
}

function normalizeRecords(data) {
  if (!Array.isArray(data)) return []
  var records = []
  for (var i = 0; i < data.length && records.length < MAX_RECORDS; i++) {
    var item = data[i]
    if (!item || typeof item !== "object") continue
    var type = text(item.type, 12).toUpperCase()
    if (!/^[A-Z0-9]{1,12}$/.test(type)) continue
    records.push({
      type: type,
      name: text(item.name, 253) || "@",
      data: text(item.data, 2048),
      ttl: wholeNumber(item.ttl),
      priority: wholeNumber(item.priority)
    })
  }
  records.sort(function (a, b) {
    var rank = recordRank(a.type) - recordRank(b.type)
    if (rank !== 0) return rank
    if (a.name !== b.name) return a.name === "@" ? -1 : b.name === "@" ? 1 : a.name < b.name ? -1 : 1
    return a.data < b.data ? -1 : a.data > b.data ? 1 : 0
  })
  return records
}

// Typing a record type ("a", "mx", "txt") shows just that type; anything
// else is looked for in names and values.
function filterRecords(records, query) {
  var needle = String(query || "").trim().toLowerCase()
  if (needle === "") return records
  if (RECORD_ORDER.indexOf(needle.toUpperCase()) >= 0) {
    return records.filter(function (record) { return record.type.toLowerCase() === needle })
  }
  return records.filter(function (record) {
    return record.name.toLowerCase().indexOf(needle) >= 0 ||
      record.data.toLowerCase().indexOf(needle) >= 0
  })
}

// A missing price stays missing: Number("") would make it 0, a renewal that
// reads as free.
function price(value) {
  if (typeof value === "string" && value.trim() === "") return null
  if (typeof value !== "number" && typeof value !== "string") return null
  var parsed = Number(value)
  return isFinite(parsed) && parsed >= 0 && parsed < 1e9 ? parsed : null
}

function normalizeAvailability(data) {
  if (!data || typeof data !== "object" || Array.isArray(data)) return null
  var terms = []
  var source = Array.isArray(data.terms) ? data.terms : []
  for (var i = 0; i < source.length && terms.length < MAX_TERMS; i++) {
    var term = source[i]
    if (!term || typeof term !== "object") continue
    var period = wholeNumber(term.period)
    var cost = price(term.price)
    if (period === null || period < 1 || period > 10 || cost === null) continue
    terms.push({ period: period, price: cost, renewal: price(term.renewalPrice) })
  }
  return {
    domain: text(data.domain, 253).toLowerCase(),
    available: data.available === true,
    definitive: data.definitive === true,
    currency: /^[A-Z]{3}$/.test(String(data.currency || "")) ? data.currency : "",
    terms: terms
  }
}

// The same rule as bin/godaddy: ASCII labels of letters, digits and inner
// hyphens, at least two of them, the last with a letter in it.
function validDomain(name) {
  if (typeof name !== "string" || name.length < 3 || name.length > 253) return false
  if (!/^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$/.test(name)) return false
  return /[a-z]/.test(name.slice(name.lastIndexOf(".") + 1))
}

// What someone types into the availability field, made into a domain to
// check: a pasted URL loses its scheme, path and www., and a bare name is
// taken to mean .com. Returns "" when nothing checkable is left.
function domainFromInput(input) {
  var value = String(input || "").trim().toLowerCase()
  value = value.replace(/^[a-z][a-z0-9+.-]*:\/\//, "")
  value = value.replace(/[\/?#].*$/, "")
  value = value.replace(/^www\./, "")
  value = value.replace(/\.$/, "")
  if (value !== "" && value.indexOf(".") < 0) value += ".com"
  return validDomain(value) ? value : ""
}

function ownsDomain(domains, name) {
  for (var i = 0; i < domains.length; i++) if (domains[i].domain === name) return true
  return false
}

// The endings the search filter offers, and the ones it starts with. None
// ticked means any ending, as clearing GoDaddy's own filter does.
var TLD_CHOICES = ["com", "net", "org", "io", "ai", "co", "app", "dev", "xyz", "me", "info", "shop", "store", "online", "tech"]
var DEFAULT_TLDS = ["com", "net", "org", "io", "ai", "co"]

// The name part of what was typed: "omafarm" from omafarm, omafarm.io or
// https://www.omafarm.io/about. Suggestions are seeded with it.
function seedName(input) {
  var domain = domainFromInput(input)
  return domain === "" ? "" : domain.slice(0, domain.indexOf("."))
}

function validTld(tld) {
  return typeof tld === "string" && /^([a-z]{2,24}|xn--[a-z0-9-]{1,59})$/.test(tld)
}

// gddy's suggestions: available domains with first-year and renewal prices,
// as strings. A price can be missing (premium or unpriced endings).
function normalizeSuggestions(data) {
  if (!Array.isArray(data)) return []
  var seen = {}
  var list = []
  for (var i = 0; i < data.length && list.length < MAX_SUGGESTIONS; i++) {
    var item = data[i]
    if (!item || typeof item !== "object") continue
    var domain = text(item.domain, 253).toLowerCase()
    if (!validDomain(domain) || seen[domain]) continue
    seen[domain] = true
    list.push({
      domain: domain,
      price: price(item.price1Year),
      renewal: price(item.renewalPrice1Year),
      currency: /^[A-Z]{3}$/.test(String(item.currency || "")) ? item.currency : "",
      rank: list.length
    })
  }
  return list
}

// What the results list shows. "recommended" puts the typed name's own
// endings first, in GoDaddy's order, then similar names; "price" goes
// cheapest first, unpriced last. similar=false keeps only the typed name's
// endings. The domain already checked on its own is left out.
function arrangeSuggestions(list, seed, mode, similar, exclude) {
  var out = []
  for (var i = 0; i < list.length; i++) {
    var item = list[i]
    if (item.domain === exclude) continue
    var exact = item.domain.slice(0, item.domain.indexOf(".")) === seed
    if (!similar && !exact) continue
    out.push({ domain: item.domain, price: item.price, renewal: item.renewal, currency: item.currency, rank: item.rank, exact: exact })
  }
  out.sort(function (a, b) {
    if (mode === "price") {
      var ap = a.price === null ? Infinity : a.price
      var bp = b.price === null ? Infinity : b.price
      if (ap !== bp) return ap < bp ? -1 : 1
    } else if (a.exact !== b.exact) {
      return a.exact ? -1 : 1
    }
    return a.rank - b.rank
  })
  return out
}

function searchUrl(domain) {
  return SEARCH_URL + encodeURIComponent(domain)
}
