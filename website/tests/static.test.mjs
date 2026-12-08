import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { test } from "node:test";

const origin = "https://dewshot.deweyou.me";
const output = new URL("../.output/public/", import.meta.url);
const sitemap = readFileSync(new URL("sitemap.xml", output), "utf8");

for (const page of ["/", "/changelog/", "/privacy/"]) {
  const localizedRoutes = { "zh-CN": page, en: `/en${page}`, "x-default": page };

  for (const language of ["zh-CN", "en"]) {
    const route = localizedRoutes[language];
    test(`${route} has prerendered content and localized metadata`, () => {
      const html = readFileSync(new URL(`${route.slice(1)}index.html`, output), "utf8");
      assert.match(html, new RegExp(`<html\\b[^>]*lang="${language}"`));
      assert.match(html, /<main\b/);
      assert.match(html, /<h1\b/);
      assert.match(html, /<title>[^<]+<\/title>/);
      assert.match(html, /<meta name="description" content="[^"]+"/);
      assert.match(html, /<meta property="og:image" content="https:\/\//);
      assert.ok(html.includes(`rel="canonical" href="${origin}${route}"`));
      for (const [locale, alternate] of Object.entries(localizedRoutes)) {
        assert.ok(html.includes(`hreflang="${locale}" href="${origin}${alternate}"`));
      }
      assert.ok(sitemap.includes(`<loc>${origin}${route}</loc>`));
    });
  }
}

test("static export copies release files without changing their bytes", () => {
  const publicDirectory = new URL("../public/", import.meta.url);
  const copy = (name) => readFileSync(new URL(name, output));
  assert.deepEqual(copy("updates/latest.json"), readFileSync(new URL("updates/latest.json", publicDirectory)));
  const appcast = new URL("updates/appcast.xml", publicDirectory);
  if (existsSync(appcast)) assert.deepEqual(copy("updates/appcast.xml"), readFileSync(appcast));
  assert.match(copy("robots.txt").toString(), /Sitemap: https:\/\/dewshot\.deweyou\.me\/sitemap\.xml/);
});
