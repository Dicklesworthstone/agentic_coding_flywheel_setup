// Renders the flywheel behind every share card, one JPEG per card theme, into
// app/share-art/. Run it after changing the wheel (components/home/
// wheel-scene.ts), its pose or colours (lib/share-wheel.ts) or the exposure
// (scripts/share-art-scene.ts):
//
//   bun run generate:share-art            all themes
//   bun run generate:share-art learn      just one
//
// It needs a GPU, so it runs on a developer's machine rather than in the build.
// This writes image data only, not application source code.
import { mkdirSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { chromium } from "@playwright/test";
import { SHARE_HUES } from "../lib/share-wheel.ts";

const names = Object.keys(SHARE_HUES);
const wanted = process.argv.slice(2);
const unknown = wanted.filter((name) => !names.includes(name));
if (unknown.length) throw new Error(`Unknown theme: ${unknown.join(", ")}. Themes: ${names.join(", ")}`);

const bundle = await Bun.build({
  entrypoints: [fileURLToPath(new URL("./share-art-scene.ts", import.meta.url))],
  target: "browser",
  format: "iife",
});
if (!bundle.success) throw new AggregateError(bundle.logs, "Could not bundle the scene");

const folder = process.env.SHARE_ART_OUT ?? fileURLToPath(new URL("../app/share-art/", import.meta.url));
mkdirSync(folder, { recursive: true });
const gpu = process.platform === "darwin" ? "--use-angle=metal" : "--use-angle=gl";
const browser = await chromium.launch({ args: [gpu, "--enable-gpu", "--ignore-gpu-blocklist"] });
try {
  const page = await browser.newPage();
  page.on("console", (message) => message.type() === "error" && console.error(message.text()));
  await page.addScriptTag({ content: await bundle.outputs[0].text() });
  for (const name of wanted.length ? wanted : names) {
    const url = await page.evaluate((theme) => window.renderShareArt(theme), name);
    const bytes = Buffer.from(url.slice(url.indexOf(",") + 1), "base64");
    // An empty scene compresses to a few KB.
    if (bytes.length < 25_000) throw new Error(`The ${name} art came out blank; nothing was written for it`);
    writeFileSync(`${folder}/${name}.jpg`, bytes);
    console.log(`${name}.jpg ${(bytes.length / 1024).toFixed(0)} KB`);
  }
} finally {
  await browser.close();
}
