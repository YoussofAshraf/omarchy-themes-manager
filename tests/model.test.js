const test = require("node:test")
const assert = require("node:assert")
const path = require("node:path")
const M = require(path.join(__dirname, "..", "Model.js"))

test("safe slugs", () => {
  for (const ok of ["tokyo-night", "catppuccin-latte", "retro_82", "a.b+c"]) assert.ok(M.isSafeSlug(ok), ok)
  for (const bad of ["", "-rf", ".hidden", "..", "a/b", "../x", "a\nb", "a;b", "$(id)", "x".repeat(101), null, 3])
    assert.ok(!M.isSafeSlug(bad), String(bad))
})

test("display names match omarchy theme list", () => {
  assert.strictEqual(M.displayName("tokyo-night"), "Tokyo Night")
  assert.strictEqual(M.displayName("windows11-dark"), "Windows11 Dark")
})

test("parseThemes validates, dedupes and sorts", () => {
  const raw = JSON.stringify([
    { slug: "zeta", kind: "git", mode: "light", dir: "/x/zeta", preview: "/x/zeta/preview.png", repo: "git@github.com:me/omarchy-zeta-theme.git",
      colors: { background: "#000000", accent: "#ff0000", red: "red", blue: "#00f" } },
    { slug: "alpha", kind: "weird", colors: { accent: "#123456" }, preview: "https://tracker.example/x.png", dir: "relative" },
    { slug: "../evil", kind: "local" },
    { slug: "alpha", kind: "local" },
    { slug: "<img src=x>", kind: "local" },
    null
  ])
  const out = M.parseThemes(raw)
  assert.deepStrictEqual(out.map(t => t.slug), ["alpha", "zeta"])
  assert.strictEqual(out[0].kind, "builtin")
  assert.strictEqual(out[0].mode, "dark")
  assert.strictEqual(out[0].preview, "", "remote preview URLs are refused")
  assert.strictEqual(out[0].dir, "")
  assert.strictEqual(out[1].mode, "light")
  assert.strictEqual(out[1].repo, "https://github.com/me/omarchy-zeta-theme")
  assert.strictEqual(out[1].background, "#000000")
  assert.deepStrictEqual(out[1].swatches, ["#ff0000"])
})

test("parseThemes survives garbage and caps size", () => {
  assert.deepStrictEqual(M.parseThemes("not json"), [])
  assert.deepStrictEqual(M.parseThemes("{}"), [])
  const many = Array.from({ length: 900 }, (_, i) => ({ slug: "t" + i }))
  assert.strictEqual(M.parseThemes(JSON.stringify(many)).length, M.MAX_THEMES)
})

test("webRepoUrl only allows https on known hosts", () => {
  assert.strictEqual(M.webRepoUrl("https://github.com/a/b.git"), "https://github.com/a/b")
  assert.strictEqual(M.webRepoUrl("git@gitlab.com:a/b.git"), "https://gitlab.com/a/b")
  for (const bad of ["http://github.com/a/b", "https://evil.com/a/b", "javascript:alert(1)", "https://github.com/a", "file:///etc", ""])
    assert.strictEqual(M.webRepoUrl(bad), "", bad)
})

test("install slug mirrors omarchy-theme-install", () => {
  assert.strictEqual(M.installSlugFromRepo("https://github.com/x/omarchy-Cairo-Dusk-theme"), "cairo-dusk")
  assert.strictEqual(M.installSlugFromRepo("https://github.com/eldritch-theme/omarchy"), "omarchy")
  assert.strictEqual(M.installSlugFromRepo("https://github.com/a/black_arch"), "black_arch")
})

test("parseCatalog decodes names and refuses bad hosts", () => {
  const raw = JSON.stringify([
    { name: "Synthwave &#39;84", repo: "https://github.com/a/omarchy-synthwave-84-theme/", preview: "https://omarchy.org/assets/themes/synthwave-84.webp" },
    { name: "Evil", repo: "https://evil.com/a/b", preview: "https://omarchy.org/assets/themes/e.webp" },
    { name: "Tracker", repo: "https://github.com/a/t", preview: "https://tracker.example/t.webp" },
    { name: "Dup", repo: "https://github.com/a/omarchy-synthwave-84-theme" },
    { name: "", repo: "https://github.com/a/empty" }
  ])
  const out = M.parseCatalog(raw)
  assert.deepStrictEqual(out.map(e => e.name), ["Synthwave '84", "Tracker"])
  assert.strictEqual(out[0].slug, "synthwave-84")
  assert.strictEqual(out[0].owner, "a")
  assert.strictEqual(out[1].preview, "")
})

test("filters", () => {
  const themes = M.parseThemes(JSON.stringify([
    { slug: "tokyo-night", kind: "builtin", mode: "dark" },
    { slug: "white", kind: "builtin", mode: "light" },
    { slug: "cairo-dusk", kind: "git", mode: "dark", repo: "https://github.com/x/omarchy-cairo-dusk-theme.git" }
  ]))
  assert.deepStrictEqual(M.filterInstalled(themes, "", "all", "light").map(t => t.slug), ["white"])
  assert.deepStrictEqual(M.filterInstalled(themes, "tok ni", "all", "all").map(t => t.slug), ["tokyo-night"])
  assert.deepStrictEqual(M.filterInstalled(themes, "", "git", "all").map(t => t.slug), ["cairo-dusk"])
  const catalog = M.parseCatalog(JSON.stringify([
    { name: "Cairo Dusk", repo: "https://github.com/x/omarchy-cairo-dusk-theme" },
    { name: "Ash", repo: "https://github.com/y/omarchy-ash-theme" }
  ]))
  const idx = M.installedIndex(themes)
  assert.deepStrictEqual(M.filterCatalog(catalog, idx, "", "installed", "az").map(e => e.name), ["Cairo Dusk"])
  assert.deepStrictEqual(M.filterCatalog(catalog, idx, "", "available", "az").map(e => e.name), ["Ash"])
  assert.deepStrictEqual(M.filterCatalog(catalog, idx, "", "all", "za").map(e => e.name), ["Cairo Dusk", "Ash"])
  assert.strictEqual(M.nextOf(["a", "b"], "b"), "a")
})

test("parseUpdates keeps only sane counts", () => {
  const out = M.parseUpdates(JSON.stringify({ a: 3, b: 0, c: -1, d: "5", "../e": 2, f: -7 }))
  assert.deepStrictEqual(out, { a: 3, b: 0, c: -1 })
  assert.strictEqual(M.pendingCount(out), 1)
})

test("remove and update rules", () => {
  assert.ok(M.canRemove({ slug: "a", kind: "git" }, "b"))
  assert.ok(!M.canRemove({ slug: "a", kind: "git" }, "a"))
  assert.ok(!M.canRemove({ slug: "a", kind: "builtin" }, "b"))
  assert.ok(!M.canRemove({ slug: "a", kind: "linked" }, "b"))
  assert.ok(M.canUpdate({ kind: "git", slug: "a" }, { a: 2 }))
  assert.ok(!M.canUpdate({ kind: "git", slug: "a" }, { a: 0 }))
})

test("errorLine strips colour codes and keeps the last line", () => {
  assert.strictEqual(M.errorLine("warn\n  \u001b[31mfatal: nope\u001b[0m \n"), "fatal: nope")
  assert.strictEqual(M.errorLine("x".repeat(300)).length, 158)
})

test("exit codes map to the business-rule messages", () => {
  assert.strictEqual(M.errorKey(2), "err.invalid")
  assert.strictEqual(M.errorKey(3), "err.conflict")
  assert.strictEqual(M.errorKey(4), "err.notFound")
  assert.strictEqual(M.errorKey(5), "err.protected")
  assert.strictEqual(M.errorKey(6), "err.failed")
  assert.strictEqual(M.errorKey(1), "err.unknown")
  assert.strictEqual(M.errorKey(137), "err.unknown")
})
