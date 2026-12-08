import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
import test from "node:test";
import vm from "node:vm";

const loader = await readFile(new URL("../landing-visits/loader.js", import.meta.url), "utf8");
const release = new URL("../out/project/usaige/", import.meta.url);
const page = "https://pmrichq.com/project/usaige/";
const digest = (algorithm, value, format) => createHash(algorithm).update(value).digest(format);

function fixture({ url = page, navigator = {}, legacyDnt, framed = false, visibility = "visible", prerender = false } = {}) {
  const scripts = [];
  const listeners = new Map();
  const document = {
    prerendering: prerender,
    visibilityState: visibility,
    head: { appendChild: (script) => scripts.push(script) },
    createElement: () => ({ dataset: {} }),
    getElementById: (id) => scripts.find((script) => script.id === id),
    addEventListener: (type, fn) => listeners.set(type, fn),
    removeEventListener: (type) => listeners.delete(type),
  };
  const window = { doNotTrack: legacyDnt };
  window.top = framed ? {} : window;
  const run = () => vm.runInNewContext(loader, { location: new URL(url), navigator, document, window });
  run();
  return { scripts, listeners, document, run };
}

test("only visible, top-level visits to the canonical page can load the SDK", () => {
  for (const url of [page + "index.html", page + "update.json", page + "api/v1/health", "https://pmrichq.com/", "https://preview.example/project/usaige/", page.replace("https:", "http:")]) {
    assert.equal(fixture({ url }).scripts.length, 0);
  }
  assert.equal(fixture({ framed: true }).scripts.length, 0);
  const hidden = fixture({ visibility: "hidden", prerender: true });
  assert.equal(hidden.scripts.length, 0);
  hidden.document.visibilityState = "visible";
  hidden.listeners.get("visibilitychange")();
  assert.equal(hidden.scripts.length, 0);
  hidden.document.prerendering = false;
  hidden.listeners.get("prerenderingchange")();
  hidden.run();
  assert.equal(hidden.scripts.length, 1);
  assert.equal(hidden.listeners.size, 0);
});

test("privacy signals prevent SDK initialization, including on visibility changes", () => {
  for (const options of [
    { navigator: { globalPrivacyControl: true } }, { navigator: { doNotTrack: "1" } },
    { navigator: { doNotTrack: "yes" } }, { navigator: { msDoNotTrack: "1" } }, { legacyDnt: "1" },
  ]) {
    const { scripts, listeners } = fixture(options);
    assert.equal(scripts.length, 0);
    assert.equal(listeners.size, 0);
  }
  const navigator = {};
  const hidden = fixture({ visibility: "hidden", navigator });
  navigator.globalPrivacyControl = true;
  hidden.document.visibilityState = "visible";
  hidden.listeners.get("visibilitychange")();
  assert.equal(hidden.scripts.length, 0);
});

test("the export pins both same-origin scripts and uses usAIge's issued web configuration", async () => {
  const html = await readFile(new URL("index.html", release), "utf8");
  const loaderName = `usaige-landing-visits.${digest("sha256", loader, "hex").slice(0, 16)}.js`;
  const entry = `<script defer src="/project/usaige/assets/${loaderName}" integrity="sha384-${digest("sha384", loader, "base64")}" crossorigin="anonymous" referrerpolicy="no-referrer"></script>`;
  assert.equal(html.split(entry).length, 2);
  assert.equal(await readFile(new URL("assets/" + loaderName, release), "utf8"), loader);
  assert.ok(html.includes('name="referrer" content="no-referrer"'));
  assert.ok(html.indexOf("Content-Security-Policy") < html.indexOf(entry));
  assert.ok(!/<script\b[^>]*\bsrc=["'](?:https?:)?\/\//i.test(html));
  assert.ok(html.includes("VibeLoft counts visits to this public product page"));
  assert.ok(!(await readFile(new URL("404.html", release), "utf8")).includes("usaige-landing-visits"));

  const [sdk] = fixture({ url: page + "?source=link#privacy" }).scripts;
  assert.equal(sdk.src, "/project/usaige/assets/vibeloft-v1.090137471593.js");
  const bytes = await readFile(new URL(sdk.src.slice("/project/usaige/".length), release));
  assert.equal(digest("sha256", bytes, "hex"), "0901374715934a0234cda527cd95fd4d3c66c989fddd672d06c9df3f43d05bf5");
  assert.equal(sdk.integrity, "sha384-" + digest("sha384", bytes, "base64"));
  assert.equal(sdk.crossOrigin, "anonymous");
  assert.equal(sdk.referrerPolicy, "no-referrer");
  assert.equal(digest("sha256", sdk.dataset.vlProductId, "hex").slice(0, 16), "7583b6099569d5ec");
  assert.equal(digest("sha256", sdk.dataset.vlAuthKey, "hex").slice(0, 16), "23fa75f5a32ce885");
});
