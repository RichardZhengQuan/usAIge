import { createHash } from "node:crypto";
import { cp, mkdir, readFile, rm, writeFile } from "node:fs/promises";
import { resolve } from "node:path";

const basePath = "/project/usaige";
const currentReleaseOrigin = "https://usaige-macos.richardqz.chatgpt.site";
const legacyReleaseOrigin = "https://pmrichq.com/project/usaige";
const outputRoot = resolve("out");
const siteRoot = resolve(`out${basePath}`);

const workerUrl = new URL(`../dist/server/index.js?export=${Date.now()}`, import.meta.url);
const { default: worker } = await import(workerUrl.href);
const response = await worker.fetch(
  new Request(`http://localhost${basePath}/`, {
    headers: { accept: "text/html" },
  }),
  { ASSETS: { fetch: async () => new Response("Not found", { status: 404 }) } },
  { waitUntil() {}, passThroughOnException() {} },
);

if (!response.ok) {
  throw new Error(`Could not render ${basePath}/: HTTP ${response.status}`);
}

// Keep the reviewed vendor build and the loader off the shared layout, Workers and error pages.
const visitFiles = new URL("../landing-visits/", import.meta.url);
const sdkName = "vibeloft-v1.090137471593.js";
const sdk = await readFile(new URL(sdkName, visitFiles));
if (createHash("sha256").update(sdk).digest("hex") !== "0901374715934a0234cda527cd95fd4d3c66c989fddd672d06c9df3f43d05bf5") {
  throw new Error("The VibeLoft SDK differs from the reviewed build");
}
const loader = await readFile(new URL("loader.js", visitFiles));
const loaderName = `usaige-landing-visits.${createHash("sha256").update(loader).digest("hex").slice(0, 16)}.js`;
const loaderIntegrity = `sha384-${createHash("sha384").update(loader).digest("base64")}`;
const landingHead = [
  `<meta http-equiv="Content-Security-Policy" content="script-src 'self' 'unsafe-inline'; connect-src 'self' https://api.vibeloft.ai/api/v1/telemetry/events">`,
  '<meta name="referrer" content="no-referrer">',
  `<script defer src="${basePath}/assets/${loaderName}" integrity="${loaderIntegrity}" crossorigin="anonymous" referrerpolicy="no-referrer"></script>`,
].join("");
const rendered = await response.text();
if (rendered.split("<head>").length !== 2) throw new Error("Expected one landing-page head");
const html = rendered
  .replace("<head>", "<head>" + landingHead)
  .replaceAll("/assets/_vinext_fonts/", `${basePath}/assets/_vinext_fonts/`)
  .replaceAll(currentReleaseOrigin, legacyReleaseOrigin);

await rm(outputRoot, { recursive: true, force: true });
await mkdir(siteRoot, { recursive: true });
await cp(resolve("dist/client"), siteRoot, { recursive: true });
await writeFile(resolve(siteRoot, "assets", sdkName), sdk);
await writeFile(resolve(siteRoot, "assets", loaderName), loader);
const legacyManifestPath = resolve(siteRoot, "update.json");
const legacyManifest = JSON.parse(await readFile(legacyManifestPath, "utf8"));
legacyManifest.downloadURL = `${legacyReleaseOrigin}/usAIge-${legacyManifest.version}-alpha.dmg`;
await writeFile(legacyManifestPath, `${JSON.stringify(legacyManifest, null, 2)}\n`);
await writeFile(resolve(siteRoot, "index.html"), html);

console.log(`Exported ${basePath}/ to ${siteRoot}`);
