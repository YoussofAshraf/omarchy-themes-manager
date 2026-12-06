// Pure helpers for the theme manager. No Qt here, so node can test them.

var MAX_THEMES = 500
var MAX_CATALOG = 2000
var MAX_SLUG = 100
var SWATCH_KEYS = ["background", "foreground", "accent", "red", "yellow", "green", "blue", "magenta", "cyan"]
var KINDS = ["builtin", "customized", "git", "local", "linked"]
var SOURCE_FILTERS = ["all", "builtin", "git", "local", "customized", "linked"]
var MODE_FILTERS = ["all", "dark", "light"]
var AVAIL_FILTERS = ["all", "available", "installed"]
var SORTS = ["az", "za"]
var REPO_RE = /^https:\/\/(github\.com|gitlab\.com|codeberg\.org)\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+$/
var PREVIEW_RE = /^https:\/\/omarchy\.org\/assets\/themes\/[A-Za-z0-9._-]+\.(webp|png|jpg)$/

// A theme folder name we are willing to pass to a command as one argument:
// no path separators, nothing that reads as an option or a hidden file.
function isSafeSlug(slug) {
  return typeof slug === "string" && slug.length > 0 && slug.length <= MAX_SLUG &&
    /^[A-Za-z0-9_][A-Za-z0-9._+ -]*$/.test(slug)
}

// "tokyo-night" -> "Tokyo Night", the way `omarchy theme list` shows names.
function displayName(slug) {
  return String(slug || "").split("-").map(function(word) {
    return word.length ? word.charAt(0).toUpperCase() + word.slice(1) : word
  }).join(" ")
}

function isHexColor(value) {
  return typeof value === "string" && /^#[0-9a-fA-F]{6}$/.test(value)
}

function isLocalPath(value) {
  return typeof value === "string" && value.charAt(0) === "/" && value.length < 1024 && value.indexOf("\n") === -1
}

function decodeEntities(text) {
  return String(text || "")
    .replace(/&#(\d{1,6});/g, function(_, n) { var c = parseInt(n, 10); return c > 31 && c < 0x110000 ? String.fromCodePoint(c) : "" })
    .replace(/&#x([0-9a-fA-F]{1,6});/g, function(_, n) { var c = parseInt(n, 16); return c > 31 && c < 0x110000 ? String.fromCodePoint(c) : "" })
    .replace(/&quot;/g, "\"").replace(/&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&")
}

// Any git remote -> a canonical https web URL on an allowed host, or "".
function webRepoUrl(remote) {
  var r = String(remote || "").trim()
  var m = r.match(/^git@(github\.com|gitlab\.com|codeberg\.org):([A-Za-z0-9._-]+)\/([A-Za-z0-9._-]+?)(\.git)?\/?$/)
  if (m) r = "https://" + m[1] + "/" + m[2] + "/" + m[3]
  r = r.replace(/\.git\/?$/, "").replace(/\/$/, "")
  return REPO_RE.test(r) ? r : ""
}

// The folder omarchy-theme-install makes for a repo URL (mirrors its sed).
function installSlugFromRepo(repo) {
  var base = String(repo || "").replace(/\/$/, "").split("/").pop().replace(/\.git$/, "")
  return base.replace(/^omarchy-/, "").replace(/-theme$/, "").toLowerCase()
}

function repoOwner(repo) {
  var parts = String(repo || "").split("/")
  return parts.length >= 5 ? parts[3] : ""
}

// list-themes output -> validated, sorted rows. Anything malformed is dropped.
function parseThemes(raw) {
  var data
  try { data = JSON.parse(String(raw || "[]")) } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var seen = {}
  var out = []
  for (var i = 0; i < data.length && out.length < MAX_THEMES; i++) {
    var t = data[i]
    if (!t || !isSafeSlug(t.slug) || seen[t.slug]) continue
    seen[t.slug] = true
    var colors = {}
    var src = t.colors && typeof t.colors === "object" ? t.colors : {}
    for (var k = 0; k < SWATCH_KEYS.length; k++)
      if (isHexColor(src[SWATCH_KEYS[k]])) colors[SWATCH_KEYS[k]] = src[SWATCH_KEYS[k]]
    var swatches = ["accent", "red", "yellow", "green", "cyan", "blue", "magenta", "foreground"]
      .filter(function(key) { return !!colors[key] }).map(function(key) { return colors[key] })
    out.push({
      slug: t.slug,
      name: displayName(t.slug),
      kind: KINDS.indexOf(t.kind) >= 0 ? t.kind : "builtin",
      mode: t.mode === "light" ? "light" : "dark",
      dir: isLocalPath(t.dir) ? t.dir : "",
      preview: isLocalPath(t.preview) ? t.preview : "",
      repo: webRepoUrl(t.repo),
      background: colors.background || "",
      foreground: colors.foreground || "",
      accent: colors.accent || "",
      swatches: swatches
    })
  }
  out.sort(byName)
  return out
}

function byName(a, b) {
  var x = a.name.toLowerCase(), y = b.name.toLowerCase()
  return x < y ? -1 : x > y ? 1 : 0
}

// fetch-catalog output -> validated catalog rows, keyed on repo.
function parseCatalog(raw) {
  var data
  try { data = JSON.parse(String(raw || "[]")) } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var seen = {}
  var out = []
  for (var i = 0; i < data.length && out.length < MAX_CATALOG; i++) {
    var e = data[i]
    if (!e || typeof e.name !== "string" || typeof e.repo !== "string") continue
    var repo = e.repo.replace(/\/$/, "")
    if (!REPO_RE.test(repo) || seen[repo]) continue
    var name = decodeEntities(e.name).replace(/[\u0000-\u001f]/g, "").trim().slice(0, 80)
    var slug = installSlugFromRepo(repo)
    if (name === "" || !isSafeSlug(slug)) continue
    seen[repo] = true
    out.push({
      name: name,
      repo: repo,
      owner: repoOwner(repo),
      slug: slug,
      preview: typeof e.preview === "string" && PREVIEW_RE.test(e.preview) ? e.preview : ""
    })
  }
  return out
}

// check-updates output -> { slug: commitsBehind } with -1 meaning "could not check".
function parseUpdates(raw) {
  var data
  try { data = JSON.parse(String(raw || "{}")) } catch (e) { return {} }
  if (!data || typeof data !== "object" || Array.isArray(data)) return {}
  var out = {}
  Object.keys(data).slice(0, MAX_THEMES).forEach(function(slug) {
    var n = data[slug]
    if (isSafeSlug(slug) && typeof n === "number" && isFinite(n) && n >= -1) out[slug] = Math.min(Math.floor(n), 99999)
  })
  return out
}

function matchesQuery(text, query) {
  var q = String(query || "").trim().toLowerCase()
  if (q === "") return true
  var hay = String(text || "").toLowerCase()
  return q.split(/\s+/).every(function(word) { return hay.indexOf(word) !== -1 })
}

function filterInstalled(themes, query, source, mode) {
  return themes.filter(function(t) {
    if (source !== "all" && t.kind !== source) return false
    if (mode !== "all" && t.mode !== mode) return false
    return matchesQuery(t.name + " " + t.slug + " " + t.kind, query)
  })
}

// Installed lookups for the Browse tab: by folder name and by repo URL.
function installedIndex(themes) {
  var bySlug = {}, byRepo = {}
  themes.forEach(function(t) { bySlug[t.slug] = t; if (t.repo) byRepo[t.repo.toLowerCase()] = t })
  return { bySlug: bySlug, byRepo: byRepo }
}

function installedFor(entry, index) {
  if (!entry || !index) return null
  return index.byRepo[entry.repo.toLowerCase()] || index.bySlug[entry.slug] || null
}

function filterCatalog(catalog, index, query, availability, sort) {
  var out = catalog.filter(function(e) {
    var installed = !!installedFor(e, index)
    if (availability === "installed" && !installed) return false
    if (availability === "available" && installed) return false
    return matchesQuery(e.name + " " + e.owner + " " + e.slug, query)
  })
  out.sort(byName)
  if (sort === "za") out.reverse()
  return out
}

function nextOf(list, value) {
  var i = list.indexOf(value)
  return list[(i + 1) % list.length]
}

function canRemove(theme, currentSlug) {
  return !!theme && theme.slug !== currentSlug && (theme.kind === "git" || theme.kind === "local")
}

function canUpdate(theme, updates) {
  return !!theme && theme.kind === "git" && !!updates && updates[theme.slug] > 0
}

function pendingCount(updates) {
  var n = 0
  for (var slug in updates) if (updates[slug] > 0) n++
  return n
}

function indexOfSlug(list, slug) {
  for (var i = 0; i < list.length; i++) if (list[i].slug === slug) return i
  return -1
}

// Exit codes shared by bin/ (see bin/_rules.sh) -> the message heading.
var ERROR_KEYS = { 2: "err.invalid", 3: "err.conflict", 4: "err.notFound", 5: "err.protected", 6: "err.failed" }
function errorKey(exitCode) {
  return ERROR_KEYS[exitCode] || "err.unknown"
}

// Short, single-line error text from a command's stderr.
function errorLine(text) {
  var lines = String(text || "").split(/\r?\n/).map(function(l) { return l.replace(/\u001b\[[0-9;]*m/g, "").trim() }).filter(function(l) { return l !== "" })
  var line = lines.length ? lines[lines.length - 1] : ""
  return line.length > 160 ? line.slice(0, 157) + "…" : line
}

if (typeof module !== "undefined") {
  module.exports = { isSafeSlug: isSafeSlug, displayName: displayName, parseThemes: parseThemes,
    parseCatalog: parseCatalog, parseUpdates: parseUpdates, canRemove: canRemove, canUpdate: canUpdate,
    pendingCount: pendingCount, errorLine: errorLine, webRepoUrl: webRepoUrl, installSlugFromRepo: installSlugFromRepo,
    decodeEntities: decodeEntities, filterInstalled: filterInstalled, filterCatalog: filterCatalog,
    installedIndex: installedIndex, installedFor: installedFor, nextOf: nextOf, indexOfSlug: indexOfSlug,
    matchesQuery: matchesQuery, errorKey: errorKey, MAX_THEMES: MAX_THEMES }
}
