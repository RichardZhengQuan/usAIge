import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import test from "node:test";

async function render() {
  const workerUrl = new URL("../dist/server/index.js", import.meta.url);
  workerUrl.searchParams.set("test", `${process.pid}-${Date.now()}`);
  const { default: worker } = await import(workerUrl.href);

  return worker.fetch(
    new Request("http://localhost/project/usaige/", { headers: { accept: "text/html" } }),
    { ASSETS: { fetch: async () => new Response("Not found", { status: 404 }) } },
    { waitUntil() {}, passThroughOnException() {} },
  );
}

test("server-renders the current usAIge release", async () => {
  const response = await render();
  assert.equal(response.status, 200);
  assert.match(response.headers.get("content-type") ?? "", /^text\/html\b/i);

  const html = await response.text();
  assert.match(html, /<title>usAIge — AI usage and agent status, always in sight<\/title>/i);
  assert.match(
    html,
    /https:\/\/pmrichq\.com\/project\/usaige\/usAIge-0\.2\.39-alpha\.dmg/,
  );
  assert.match(
    html,
    /https:\/\/pmrichq\.com\/project\/usaige\/usAIge-0\.2\.39-alpha\.dmg\.sha256/,
  );
  assert.match(html, /Up to 100 active tasks/i);
  assert.match(html, /15 AI tools/i);
  for (const tool of [
    "ChatGPT · Codex", "Claude", "Cursor", "Grok Build", "JetBrains AI", "Windsurf",
    "GitHub Copilot", "Antigravity", "Kiro", "Amp", "Muse Code", "Oh My Pi",
    "Command Code", "Cline", "OpenCode Go",
  ]) {
    assert.ok(html.includes(`<li>${tool}</li>`), `lists ${tool}`);
  }
  assert.match(html, /<h3>Error<\/h3>.*<h3>Finished<\/h3>.*<h3>Needs you<\/h3>.*<h3>Running<\/h3>/s);
  assert.match(html, /Click the ring to reopen the exact task/i);
  assert.match(html, /0–100%/i);
  assert.match(html, /0\.5× to 1\.5×/i);
  assert.doesNotMatch(html, /50–250%|10–100% resting/i);
  assert.match(html, /another 5, 10, 20, or 50% of use/i);
  assert.match(html, /New in v0\.2\.39/i);
  assert.match(html, /floating Mac panel is narrower/i);
  assert.match(html, /more room for your work/i);
  assert.match(html, /quota labels and reset times in view/i);
  assert.match(html, /Worktrees are grouped by project/i);
  assert.match(html, /docked screen edge to reopen the floating panel/i);
  assert.match(html, /⌘1–⌘9 to switch pages/i);
  assert.doesNotMatch(html, /layered glass paperweights|Turn or zoom the view/i);
  for (const image of [
    "app-icon-256.png",
    "product-mac-overview.png",
    "product-rail.png",
    "product-mac-storage.png",
    "product-settings-tools.png",
    "product-iphone-usage.png",
    "product-watch.png",
  ]) {
    assert.ok(html.includes(`/project/usaige/${image}`), `shows ${image}`);
    await readFile(new URL(`../public/${image}`, import.meta.url));
  }
  assert.doesNotMatch(html, /codex-preview|starter loading skeleton/i);
});

test("links Apple's official App Store badges to the usAIge listing, one per layout", async () => {
  const source = await readFile(new URL("../app/page.tsx", import.meta.url), "utf8");
  const html = await (await render()).text();
  // Mac, iPhone and iPad share this one App Store listing.
  const listing = "https://apps.apple.com/us/app/usaige/id6838612177";
  const badgesIn = (fragment) =>
    [...fragment.matchAll(/<a class="store-badge" href="([^"]+)"><img src="\/project\/usaige\/([^"]+)" alt="([^"]+)"/g)].map(
      ([, href, file, alt]) => `${href}|${file}|${alt}`,
    );
  const section = (id) => html.slice(html.indexOf(`id="${id}"`), html.indexOf("</section>", html.indexOf(`id="${id}"`)));
  const mac = `${listing}|mac-app-store-badge.svg|Download on the Mac App Store`;
  const ios = `${listing}|app-store-badge.svg|Download on the App Store`;

  assert.deepEqual(badgesIn(section("top")), [mac]);
  assert.deepEqual(badgesIn(section("devices")), [ios]);
  for (const card of section("get").split('<article class="card get-card').slice(1)) {
    assert.ok(badgesIn(card).length <= 1, "each Get card shows at most one badge");
  }
  assert.deepEqual(badgesIn(section("get")), [mac, ios]);
  assert.equal(badgesIn(html).length, 4);
  assert.match(source, new RegExp(`const appStoreUrl = "${listing.replaceAll(".", "\\.")}";`));
  assert.doesNotMatch(html, /Get from App Store/);

  for (const [file, title] of [
    ["mac-app-store-badge.svg", "Download_on_the_Mac_App_Store_Badge"],
    ["app-store-badge.svg", "Download_on_the_App_Store_Badge"],
  ]) {
    const svg = await readFile(new URL(`../public/${file}`, import.meta.url), "utf8");
    assert.match(svg, new RegExp(`<title>${title}`));
    assert.doesNotMatch(svg, /<script|on[a-z]+=/i);
  }
  assert.match(html, /Includes the Apple Watch app/i);
  assert.match(html, /Apple, the Apple logo, iPhone, iPad, Mac, and Apple Watch are trademarks of Apple Inc\./);
  assert.match(html, /App Store is a service mark of Apple Inc\./);
  assert.match(html, /Mac App Store is a service mark of Apple Inc\./);
});

test("follows the system font, appearance, and motion settings", async () => {
  const styles = await readFile(new URL("../app/globals.css", import.meta.url), "utf8");
  const layout = await readFile(new URL("../app/layout.tsx", import.meta.url), "utf8");

  assert.doesNotMatch(layout, /next\/font/);
  assert.match(styles, /--font:\s*-apple-system/);
  assert.match(styles, /@media \(prefers-color-scheme: dark\)/);
  assert.match(styles, /@media \(prefers-reduced-motion: reduce\)/);
  assert.match(layout, /themeColor/);
});

test("keeps menu hash navigation stable in Safari", async () => {
  const styles = await readFile(new URL("../app/globals.css", import.meta.url), "utf8");
  const sectionLink = await readFile(new URL("../app/section-link.tsx", import.meta.url), "utf8");

  assert.match(styles, /html\s*\{[^}]*scroll-behavior\s*:\s*auto\s*;/i);
  assert.doesNotMatch(styles, /scroll-behavior\s*:\s*smooth\s*;/i);
  assert.match(sectionLink, /event\.preventDefault\(\)/);
  assert.match(sectionLink, /scrollIntoView\(\{\s*behavior:\s*"auto"/);
  // A section left in the address would make every reload open at that section.
  assert.doesNotMatch(sectionLink, /history\.(replaceState|pushState)|location\.hash\s*=/);
});

test("keeps the landing page independent and explicit about the alpha", async () => {
  const source = await readFile(new URL("../app/layout.tsx", import.meta.url), "utf8");
  const response = await render();
  const html = await response.text();

  assert.doesNotMatch(source, /vibeloft|data-vl-/i);
  assert.doesNotMatch(html, /vibeloft\.ai\/telemetry|data-vl-/i);
  assert.match(html, /Independent open-source software by Richard Q/i);
  assert.match(html, /Not affiliated with OpenAI, Anthropic, Cursor, xAI, or the makers of the other AI tools it supports/i);
  assert.match(html, /without an Apple Developer ID signature or Apple notarization/i);
  assert.match(html, /Review the source and checksum before deciding whether to install/i);
  assert.doesNotMatch(html, /Control-click to open once|Choose Open on first launch/i);
  for (const destination of [
    "https://pmrichq.com/",
    "https://github.com/RichardZhengQuan/usAIge",
    "https://github.com/RichardZhengQuan/usAIge/releases",
    "https://github.com/RichardZhengQuan/usAIge/issues",
  ]) {
    assert.ok(html.includes(`href="${destination}"`));
  }
  assert.match(html, /Claude’s normal authorization and permission checks/i);
  assert.match(html, /session notifications can include task titles and workspace names/i);
  assert.match(html, /Provider credentials and conversation bodies are not sent to the relay/i);
  assert.match(html, /Task state is read locally/i);
});

test("publishes a checksum matching the current disk image", async () => {
  const dmg = await readFile(new URL("../public/usAIge-0.2.39-alpha.dmg", import.meta.url));
  const checksum = await readFile(
    new URL("../public/usAIge-0.2.39-alpha.dmg.sha256", import.meta.url),
    "utf8",
  );
  const digest = createHash("sha256").update(dmg).digest("hex");

  assert.equal(checksum.trim(), `${digest}  usAIge-0.2.39-alpha.dmg`);
});

test("publishes a valid automatic update manifest", async () => {
  const manifest = JSON.parse(
    await readFile(new URL("../public/update.json", import.meta.url), "utf8"),
  );
  const dmg = await readFile(new URL(`../public/usAIge-0.2.39-alpha.dmg`, import.meta.url));
  const digest = createHash("sha256").update(dmg).digest("hex");

  assert.deepEqual(
    {
      version: manifest.version,
      build: manifest.build,
      minimumSystemVersion: manifest.minimumSystemVersion,
      sha256: manifest.sha256,
    },
    {
      version: "0.2.39",
      build: 64,
      minimumSystemVersion: "11.0",
      sha256: digest,
    },
  );
  assert.equal(
    manifest.downloadURL,
    "https://pmrichq.com/project/usaige/usAIge-0.2.39-alpha.dmg",
  );
  // The app pins the release key, so an unsigned manifest blocks every update.
  assert.match(manifest.signature ?? "", /^[A-Za-z0-9+/]{86}==$/);
});

test("exports the current release for the public website", async () => {
  const legacyRoot = new URL("../out/project/usaige/", import.meta.url);
  const html = await readFile(new URL("index.html", legacyRoot), "utf8");
  const manifest = JSON.parse(await readFile(new URL("update.json", legacyRoot), "utf8"));
  const dmg = await readFile(new URL("usAIge-0.2.39-alpha.dmg", legacyRoot));
  const digest = createHash("sha256").update(dmg).digest("hex");

  assert.match(
    html,
    /https:\/\/pmrichq\.com\/project\/usaige\/usAIge-0\.2\.39-alpha\.dmg/,
  );
  assert.deepEqual(
    { version: manifest.version, build: manifest.build, sha256: manifest.sha256 },
    { version: "0.2.39", build: 64, sha256: digest },
  );
  assert.equal(
    manifest.downloadURL,
    "https://pmrichq.com/project/usaige/usAIge-0.2.39-alpha.dmg",
  );
  // The signature covers version, build, and sha256, so the rewritten URL keeps it valid.
  const source = JSON.parse(await readFile(new URL("../public/update.json", import.meta.url), "utf8"));
  assert.equal(manifest.signature, source.signature);
});
