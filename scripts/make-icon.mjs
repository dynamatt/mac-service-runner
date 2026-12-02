// Regenerates Support/AppIcon.icns from Support/AppIcon.svg.
// Only needed when the icon changes; the .icns is committed.
// Usage: node scripts/make-icon.mjs   (needs Playwright with Chromium: npm i -g playwright)
import { readFileSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const svg = readFileSync(join(root, "Support/AppIcon.svg"), "utf8");

// icns entry types that hold PNG data, and their pixel sizes.
const entries = [
  ["icp4", 16], ["icp5", 32], ["ic11", 32], ["icp6", 64], ["ic12", 64],
  ["ic07", 128], ["ic08", 256], ["ic13", 256], ["ic09", 512], ["ic14", 512], ["ic10", 1024],
];

const browser = await chromium.launch();
const page = await browser.newPage();
const pngs = new Map();
for (const size of new Set(entries.map(([, s]) => s))) {
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(
    `<style>html,body{margin:0;background:transparent}svg{display:block;width:${size}px;height:${size}px}</style>${svg}`
  );
  pngs.set(size, await page.screenshot({ omitBackground: true }));
}
await browser.close();

const chunks = entries.map(([type, size]) => {
  const data = pngs.get(size);
  const header = Buffer.alloc(8);
  header.write(type, 0, "ascii");
  header.writeUInt32BE(data.length + 8, 4);
  return Buffer.concat([header, data]);
});
const body = Buffer.concat(chunks);
const header = Buffer.alloc(8);
header.write("icns", 0, "ascii");
header.writeUInt32BE(body.length + 8, 4);

const out = join(root, "Support/AppIcon.icns");
writeFileSync(out, Buffer.concat([header, body]));
writeFileSync(join(root, "Support/AppIcon-preview.png"), pngs.get(256));
console.log(`Wrote ${out} (${Math.round((body.length + 8) / 1024)} KB)`);
