import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import test from "node:test"
import vm from "node:vm"

// Godaddy.js is a QML JavaScript resource, not a module: run it in a context
// of its own, as QML does, and read its functions off that context.
const source = readFileSync(new URL("../Godaddy.js", import.meta.url), "utf8")
const g = vm.createContext({ Array, Date, Error, Infinity, JSON, Math, Number, String, encodeURIComponent, isFinite })
vm.runInContext(source, g)

// Arrays made inside the context have that context's prototypes, so compare
// plain copies.
const plain = (value) => JSON.parse(JSON.stringify(value))

const DAY = 86400000
const NOW = Date.parse("2026-12-11T12:00:00Z")
const iso = (days) => new Date(NOW + days * DAY).toISOString()

test("parseEnvelope reads data, errors, and refuses anything else", () => {
  assert.deepEqual(JSON.parse(JSON.stringify(g.parseEnvelope('{"data":[1]}'))), { ok: true, data: [1] })
  const error = g.parseEnvelope('{"error":{"code":"ZONE_NOT_FOUND","message":"zone not found"}}')
  assert.equal(error.ok, false)
  assert.equal(error.code, "ZONE_NOT_FOUND")
  assert.equal(error.message, "zone not found")
  assert.equal(g.parseEnvelope("").code, "UNREADABLE")
  assert.equal(g.parseEnvelope("not json").code, "UNREADABLE")
  assert.equal(g.parseEnvelope("[]").code, "UNREADABLE")
  assert.equal(g.parseEnvelope('{"other":1}').code, "UNREADABLE")
  assert.equal(g.parseEnvelope('{"error":{}}').code, "ERROR")
})

test("error codes map to sentences, unknown ones to the generic one", () => {
  assert.equal(g.errorKey("SIGNED_OUT"), "error.signedOut")
  assert.equal(g.errorKey("NO_GDDY"), "error.noGddy")
  assert.equal(g.errorKey("SOMETHING_NEW"), "error.generic")
  assert.equal(g.codeForExit(124), "TIMEOUT")
  assert.equal(g.codeForExit(141), "OVERSIZED")
  assert.equal(g.codeForExit(1), "UNREADABLE")
})

test("daysUntil rounds up, is zero later today and negative once past", () => {
  assert.equal(g.daysUntil(NOW + 9 * DAY, NOW), 9)
  assert.equal(g.daysUntil(NOW + 8.2 * DAY, NOW), 9)
  assert.equal(g.daysUntil(NOW + 3600000, NOW), 1)
  assert.equal(g.daysUntil(NOW, NOW), 0)
  assert.equal(g.daysUntil(NOW - 2 * DAY, NOW), -2)
  assert.equal(g.daysUntil(null, NOW), null)
})

test("GoDaddy DNS means every nameserver is domaincontrol.com", () => {
  assert.equal(g.usesGoDaddyDns(["ns39.domaincontrol.com", "NS40.DOMAINCONTROL.COM."]), true)
  assert.equal(g.usesGoDaddyDns(["ns39.domaincontrol.com", "ada.ns.cloudflare.com"]), false)
  assert.equal(g.usesGoDaddyDns(["evil-domaincontrol.com"]), false)
  assert.equal(g.usesGoDaddyDns([]), false)
  assert.equal(g.usesGoDaddyDns(null), false)
})

test("normalizeDomains sorts by expiry, bounds fields and skips junk", () => {
  const domains = g.normalizeDomains([
    { domain: "Later.com", expiresAt: iso(200), autoRenew: true, nameServers: ["ns1.domaincontrol.com"] },
    { domain: "soon.com", expiresAt: iso(3), autoRenew: false, nameServers: ["a.ns.cloudflare.com"], status: "ACTIVE" },
    { domain: "nodate.com" },
    { domain: 42 },
    null,
    "string",
    { expiresAt: iso(1) }
  ], NOW)
  assert.deepEqual(plain(domains.map((d) => d.domain)), ["soon.com", "later.com", "nodate.com"])
  assert.equal(domains[0].daysLeft, 3)
  assert.equal(domains[0].autoRenew, false)
  assert.equal(domains[0].goDaddyDns, false)
  assert.equal(domains[1].goDaddyDns, true)
  assert.equal(domains[2].daysLeft, null)
  assert.deepEqual(plain(g.normalizeDomains({ not: "a list" }, NOW)), [])
})

test("normalizeDomains caps how many it keeps", () => {
  const many = Array.from({ length: 2500 }, (_, i) => ({ domain: `d${i}.com`, expiresAt: iso(i) }))
  assert.equal(g.normalizeDomains(many, NOW).length, 2000)
})

test("attention: expired always, lapsing inside the window, auto-renew only on request", () => {
  const entry = (daysLeft, autoRenew) => ({ daysLeft, autoRenew })
  assert.equal(g.needsAttention(entry(-1, true), 30, false), true)
  assert.equal(g.needsAttention(entry(10, false), 30, false), true)
  assert.equal(g.needsAttention(entry(10, true), 30, false), false)
  assert.equal(g.needsAttention(entry(10, true), 30, true), true)
  assert.equal(g.needsAttention(entry(31, false), 30, false), false)
  assert.equal(g.needsAttention(entry(null, false), 30, false), false)
})

test("summarize picks the next renewal and the most urgent domain", () => {
  const domains = g.normalizeDomains([
    { domain: "gone.com", expiresAt: iso(-2), autoRenew: false },
    { domain: "renews.com", expiresAt: iso(5), autoRenew: true },
    { domain: "lapses.com", expiresAt: iso(20), autoRenew: false },
    { domain: "far.com", expiresAt: iso(300), autoRenew: false }
  ], NOW)
  const s = g.summarize(domains, 30, false)
  assert.equal(s.count, 4)
  assert.equal(s.next.domain, "renews.com")
  assert.deepEqual(plain(s.attention.map((d) => d.domain)), ["gone.com", "lapses.com"])
  assert.equal(s.mostUrgent.domain, "gone.com")
  assert.equal(g.summarize([], 30, false).mostUrgent, null)
})

test("filterDomains matches a substring, case-insensitively", () => {
  const domains = g.normalizeDomains([{ domain: "alpha.com" }, { domain: "beta.io" }], NOW)
  assert.deepEqual(plain(g.filterDomains(domains, " ALP ").map((d) => d.domain)), ["alpha.com"])
  assert.equal(g.filterDomains(domains, "").length, 2)
})

test("normalizeRecords orders by type, puts @ first, and rejects odd types", () => {
  const records = g.normalizeRecords([
    { type: "TXT", name: "@", data: "v=spf1", ttl: 3600 },
    { type: "NS", name: "@", data: "ns1.domaincontrol.com.", ttl: 3600 },
    { type: "A", name: "www", data: "1.2.3.4", ttl: 600 },
    { type: "A", name: "@", data: "Parked", ttl: 600 },
    { type: "MX", name: "@", data: "mail.example.com", priority: 10, ttl: 3600 },
    { type: "<b>x</b>", name: "@", data: "nope" },
    { type: "CNAME", data: "x.example.com" }
  ])
  assert.deepEqual(plain(records.map((r) => `${r.type} ${r.name}`)), ["A @", "A www", "CNAME @", "MX @", "TXT @", "NS @"])
  assert.equal(records[3].priority, 10)
  assert.equal(records[0].priority, null)
})

test("filterRecords matches an exact type, or a name or value", () => {
  const records = g.normalizeRecords([
    { type: "A", name: "www", data: "1.2.3.4" },
    { type: "TXT", name: "@", data: "google-site-verification=abc" },
    { type: "AAAA", name: "@", data: "::1" }
  ])
  assert.deepEqual(plain(g.filterRecords(records, "a").map((r) => r.type)), ["A"])
  assert.deepEqual(plain(g.filterRecords(records, "google").map((r) => r.type)), ["TXT"])
  assert.deepEqual(plain(g.filterRecords(records, "www").map((r) => r.type)), ["A"])
})

test("normalizeAvailability keeps sane terms and a currency code only", () => {
  const result = g.normalizeAvailability({
    available: true,
    definitive: true,
    currency: "USD",
    domain: "Brand.com",
    terms: [
      { period: 1, price: "9.19", renewalPrice: "11.59" },
      { period: 2, price: 20.78 },
      { period: 0, price: "1.00" },
      { period: 3, price: "free" },
      { period: 11, price: "5.00" }
    ]
  })
  assert.equal(result.domain, "brand.com")
  assert.equal(result.available, true)
  assert.equal(result.currency, "USD")
  assert.deepEqual(JSON.parse(JSON.stringify(result.terms)), [
    { period: 1, price: 9.19, renewal: 11.59 },
    { period: 2, price: 20.78, renewal: null }
  ])
  assert.equal(g.normalizeAvailability({ currency: "<script>" }).currency, "")
  assert.equal(g.normalizeAvailability([]), null)
  assert.equal(g.normalizeAvailability(null), null)
})

test("validDomain follows DNS label rules", () => {
  for (const ok of ["example.com", "a-b.co.uk", "xn--mnchen-3ya.de", "x1.io"]) assert.equal(g.validDomain(ok), true, ok)
  for (const bad of ["", "com", "-a.com", "a-.com", "a..com", "a.123", "exa mple.com", "a;b.com", "UPPER.COM", "a.c" + "o".repeat(70), "a$(id).com"])
    assert.equal(g.validDomain(bad), false, bad)
})

test("domainFromInput cleans pasted URLs and assumes .com for a bare name", () => {
  assert.equal(g.domainFromInput("  Brand "), "brand.com")
  assert.equal(g.domainFromInput("https://www.Brand.io/pricing?x=1"), "brand.io")
  assert.equal(g.domainFromInput("brand.co.uk."), "brand.co.uk")
  assert.equal(g.domainFromInput("not a domain"), "")
  assert.equal(g.domainFromInput("x;rm -rf ~"), "")
  assert.equal(g.domainFromInput(""), "")
})

test("text bounds strings and drops non-strings", () => {
  assert.equal(g.text("x".repeat(600)).length, 512)
  assert.equal(g.text(42), "")
  assert.equal(g.text("<img src=x>"), "<img src=x>", "markup is kept as text; QML shows it as PlainText")
})

test("searchUrl encodes the domain", () => {
  assert.equal(g.searchUrl("brand.com"), "https://www.godaddy.com/domainsearch/find?domainToCheck=brand.com")
  assert.ok(!g.searchUrl("a&b=c").includes("&b="))
})
